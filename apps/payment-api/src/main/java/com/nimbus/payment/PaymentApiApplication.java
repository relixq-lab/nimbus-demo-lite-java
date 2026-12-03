package com.nimbus.payment;

import com.azure.core.credential.TokenCredential;
import com.azure.data.tables.TableClient;
import com.azure.data.tables.TableClientBuilder;
import com.azure.data.tables.models.TableEntity;
import com.azure.identity.DefaultAzureCredentialBuilder;
import com.azure.security.keyvault.keys.KeyClient;
import com.azure.security.keyvault.keys.KeyClientBuilder;
import com.azure.security.keyvault.keys.cryptography.CryptographyClient;
import com.azure.security.keyvault.keys.cryptography.CryptographyClientBuilder;
import com.azure.security.keyvault.keys.cryptography.models.SignResult;
import com.azure.security.keyvault.keys.cryptography.models.SignatureAlgorithm;
import com.azure.security.keyvault.keys.models.KeyVaultKey;
import com.azure.security.keyvault.secrets.SecretClient;
import com.azure.security.keyvault.secrets.SecretClientBuilder;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.SerializationFeature;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Instant;
import java.util.Base64;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executors;

/**
 * Nimbus Payment API (modern, Azure edition) - SYNTHETIC DEMO for RelixQ.
 *
 * Clean, modern crypto posture:
 *   * Served behind nginx with TLS 1.3 only (see nginx-modern.conf)
 *   * SHA-256 / HMAC-SHA256 for integrity
 *   * Azure Key Vault ECC P-256 (ES256 / ECDSA_SHA_256) for token signing via Managed Identity
 *   * Secrets from Azure Key Vault Secrets, never hardcoded
 */
public class PaymentApiApplication {

    private static final String KEY_VAULT_URI = System.getenv().getOrDefault("KEY_VAULT_URI", "");
    private static final String TOKEN_SIGNING_KEY_NAME = System.getenv().getOrDefault("TOKEN_SIGNING_KEY_NAME", "");
    private static final String ACQUIRER_SECRET_NAME = System.getenv().getOrDefault("ACQUIRER_SECRET_NAME", "acquirer-api-key");
    private static final String STORAGE_TABLE_ENDPOINT = System.getenv().getOrDefault("STORAGE_TABLE_ENDPOINT", "");
    private static final String TOKENS_TABLE = System.getenv().getOrDefault("TOKENS_TABLE", "paymenttokens");
    private static final int PORT = Integer.parseInt(System.getenv().getOrDefault("PORT", "8080"));

    private static final String SIGNING_ALGORITHM = "ES256 (ECDSA_SHA_256)";
    private static final Map<String, byte[]> ACQUIRER_KEY_CACHE = new ConcurrentHashMap<>();
    private static final SecureRandom SECURE_RANDOM = new SecureRandom();

    private static final ObjectMapper MAPPER = new ObjectMapper()
        .enable(SerializationFeature.INDENT_OUTPUT);
    private static final ObjectMapper CANONICAL_MAPPER = new ObjectMapper()
        .configure(SerializationFeature.ORDER_MAP_ENTRIES_BY_KEYS, true);

    private static TokenCredential credential;
    private static SecretClient secretClient;
    private static CryptographyClient cryptoClient;
    private static TableClient tableClient;

    private static synchronized TokenCredential getCredential() {
        if (credential == null) {
            credential = new DefaultAzureCredentialBuilder().build();
        }
        return credential;
    }

    private static synchronized SecretClient getSecretClient() {
        if (secretClient == null && !KEY_VAULT_URI.isBlank()) {
            secretClient = new SecretClientBuilder()
                .vaultUrl(KEY_VAULT_URI)
                .credential(getCredential())
                .buildClient();
        }
        return secretClient;
    }

    private static synchronized CryptographyClient getCryptoClient() {
        if (cryptoClient == null && !KEY_VAULT_URI.isBlank() && !TOKEN_SIGNING_KEY_NAME.isBlank()) {
            KeyClient keyClient = new KeyClientBuilder()
                .vaultUrl(KEY_VAULT_URI)
                .credential(getCredential())
                .buildClient();
            KeyVaultKey key = keyClient.getKey(TOKEN_SIGNING_KEY_NAME);
            cryptoClient = new CryptographyClientBuilder()
                .keyIdentifier(key.getId())
                .credential(getCredential())
                .buildClient();
        }
        return cryptoClient;
    }

    private static synchronized TableClient getTableClient() {
        if (tableClient == null && !STORAGE_TABLE_ENDPOINT.isBlank() && !TOKENS_TABLE.isBlank()) {
            tableClient = new TableClientBuilder()
                .endpoint(STORAGE_TABLE_ENDPOINT)
                .tableName(TOKENS_TABLE)
                .credential(getCredential())
                .buildClient();
        }
        return tableClient;
    }

    /**
     * Fetch the acquirer API key from Azure Key Vault Secrets (cached).
     */
    public static byte[] acquirerKey() {
        return ACQUIRER_KEY_CACHE.computeIfAbsent("v", k -> {
            String value = null;
            if (!KEY_VAULT_URI.isBlank() && !ACQUIRER_SECRET_NAME.isBlank()) {
                try {
                    value = getSecretClient().getSecret(ACQUIRER_SECRET_NAME).getValue();
                } catch (Exception ignored) {
                    value = null;
                }
            }
            if (value == null || value.isBlank()) {
                byte[] fallback = new byte[32];
                SECURE_RANDOM.nextBytes(fallback);
                value = HexFormat.of().formatHex(fallback);
            }
            return value.getBytes(StandardCharsets.UTF_8);
        });
    }

    /**
     * Sign a SHA-256 digest with the Azure Key Vault ECC P-256 key.
     */
    public static Map<String, Object> keyVaultSign(byte[] message) {
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("algorithm", SIGNING_ALGORITHM);

        if (KEY_VAULT_URI.isBlank() || TOKEN_SIGNING_KEY_NAME.isBlank()) {
            result.put("signature", null);
            result.put("note", "key vault unavailable");
            return result;
        }

        try {
            MessageDigest sha256 = MessageDigest.getInstance("SHA-256");
            byte[] digest = sha256.digest(message);

            SignResult response = getCryptoClient().sign(SignatureAlgorithm.ES256, digest);
            result.put("signature", Base64.getEncoder().encodeToString(response.getSignature()));
        } catch (Exception ex) {
            result.put("signature", null);
            String msg = ex.getMessage() != null ? ex.getMessage() : ex.getClass().getSimpleName();
            result.put("note", msg.length() > 120 ? msg.substring(0, 120) : msg);
        }
        return result;
    }

    public static Map<String, Object> checkout(Map<String, Object> payload) throws Exception {
        byte[] randomTokenBytes = new byte[16];
        SECURE_RANDOM.nextBytes(randomTokenBytes);
        String cardToken = "tok_" + Base64.getUrlEncoder().withoutPadding().encodeToString(randomTokenBytes);

        String txnId = "TXN-" + UUID.randomUUID().toString().replace("-", "").substring(0, 12).toUpperCase();
        Object merchantId = payload.getOrDefault("merchant_id", "MRC-1001");
        Object amountUsd = payload.getOrDefault("amount_usd", 42.50);

        Map<String, Object> txn = new LinkedHashMap<>();
        txn.put("txn_id", txnId);
        txn.put("merchant_id", merchantId);
        txn.put("amount_usd", amountUsd);
        txn.put("currency", "USD");
        txn.put("card_token", cardToken);
        txn.put("ts", Instant.now().getEpochSecond());
        txn.put("data_class", "SYNTHETIC");
        txn.put("cloud", "azure");

        // Canonical sorted JSON bytes for deterministic digest & HMAC
        Map<String, Object> sortedTxn = new TreeMap<>(txn);
        byte[] body = CANONICAL_MAPPER.writeValueAsBytes(sortedTxn);

        MessageDigest sha256 = MessageDigest.getInstance("SHA-256");
        String sha256Hex = HexFormat.of().formatHex(sha256.digest(body));

        Mac hmacSha256 = Mac.getInstance("HmacSHA256");
        hmacSha256.init(new SecretKeySpec(acquirerKey(), "HmacSHA256"));
        String hmacHex = HexFormat.of().formatHex(hmacSha256.doFinal(body));

        Map<String, Object> integrity = new LinkedHashMap<>();
        integrity.put("sha256", sha256Hex);
        integrity.put("hmac_sha256", hmacHex);
        txn.put("integrity", integrity);

        txn.put("keyvault_signature", keyVaultSign(body));

        TableClient client = getTableClient();
        if (client != null) {
            try {
                TableEntity entity = new TableEntity("tokens", cardToken)
                    .addProperty("txn_id", txnId);
                client.upsertEntity(entity);
            } catch (Exception ignored) {
            }
        }

        return txn;
    }

    private static void sendJson(HttpExchange exchange, int statusCode, Object payload) throws IOException {
        byte[] data = MAPPER.writeValueAsBytes(payload);
        exchange.getResponseHeaders().set("Content-Type", "application/json");
        exchange.getResponseHeaders().set("Strict-Transport-Security", "max-age=31536000");
        exchange.getResponseHeaders().set("Server", "NimbusPaymentAPI/1.0-Azure-Java21");
        exchange.sendResponseHeaders(statusCode, data.length);
        try (OutputStream os = exchange.getResponseBody()) {
            os.write(data);
        }
    }

    public static void main(String[] args) throws Exception {
        HttpServer server = HttpServer.create(new InetSocketAddress("0.0.0.0", PORT), 0);
        server.setExecutor(Executors.newVirtualThreadPerTaskExecutor());

        server.createContext("/", exchange -> {
            String path = exchange.getRequestURI().getPath();
            String method = exchange.getRequestMethod();

            try {
                if ("GET".equalsIgnoreCase(method)) {
                    switch (path) {
                        case "/", "/health" -> sendJson(exchange, 200, Map.of(
                            "service", "nimbus-payment-api",
                            "cloud", "azure",
                            "runtime", "java-21",
                            "status", "ok",
                            "data_class", "SYNTHETIC"
                        ));
                        case "/crypto" -> sendJson(exchange, 200, Map.of(
                            "tls", "TLSv1.3 (nginx front end)",
                            "integrity", List.of("SHA-256", "HMAC-SHA256"),
                            "signing", Map.of(
                                "key_vault_key", TOKEN_SIGNING_KEY_NAME.isBlank() ? "unset" : TOKEN_SIGNING_KEY_NAME,
                                "algorithm", SIGNING_ALGORITHM
                            ),
                            "secrets", "Azure Key Vault Secrets (Managed Identity)"
                        ));
                        case "/checkout" -> sendJson(exchange, 200, checkout(Map.of()));
                        default -> sendJson(exchange, 404, Map.of("error", "not found"));
                    }
                } else if ("POST".equalsIgnoreCase(method)) {
                    if (!"/checkout".equals(path)) {
                        sendJson(exchange, 404, Map.of("error", "not found"));
                        return;
                    }
                    byte[] rawBody = exchange.getRequestBody().readAllBytes();
                    Map<String, Object> payload;
                    if (rawBody.length == 0) {
                        payload = Map.of();
                    } else {
                        try {
                            payload = MAPPER.readValue(rawBody, new TypeReference<>() {});
                        } catch (Exception e) {
                            sendJson(exchange, 400, Map.of("error", "invalid json"));
                            return;
                        }
                    }
                    sendJson(exchange, 201, checkout(payload));
                } else {
                    sendJson(exchange, 405, Map.of("error", "method not allowed"));
                }
            } catch (Exception e) {
                sendJson(exchange, 500, Map.of("error", "internal server error"));
            }
        });

        System.out.println("NimbusPaymentAPI (Azure Java 21) listening on port " + PORT);
        server.start();
    }
}
