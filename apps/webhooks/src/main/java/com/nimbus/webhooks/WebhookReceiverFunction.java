package com.nimbus.webhooks;

import com.azure.data.tables.TableClient;
import com.azure.data.tables.TableClientBuilder;
import com.azure.data.tables.models.TableEntity;
import com.azure.identity.DefaultAzureCredentialBuilder;
import com.azure.security.keyvault.secrets.SecretClient;
import com.azure.security.keyvault.secrets.SecretClientBuilder;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.microsoft.azure.functions.ExecutionContext;
import com.microsoft.azure.functions.HttpMethod;
import com.microsoft.azure.functions.HttpRequestMessage;
import com.microsoft.azure.functions.HttpResponseMessage;
import com.microsoft.azure.functions.HttpStatus;
import com.microsoft.azure.functions.annotation.AuthorizationLevel;
import com.microsoft.azure.functions.annotation.FunctionName;
import com.microsoft.azure.functions.annotation.HttpTrigger;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Instant;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Partner webhook receiver (Azure Functions HTTP Trigger). SYNTHETIC DEMO.
 *
 * Verifies X-Nimbus-Signature: hex(HMAC-SHA256(secret, raw_body)) with a
 * constant-time compare (MessageDigest.isEqual). The shared secret lives in Azure Key Vault.
 */
public class WebhookReceiverFunction {

    private static final String KEY_VAULT_URI = System.getenv().getOrDefault("KEY_VAULT_URI", "");
    private static final String WEBHOOK_SECRET_NAME = System.getenv().getOrDefault("WEBHOOK_SECRET_NAME", "webhooks-hmac");
    private static final String STORAGE_TABLE_ENDPOINT = System.getenv().getOrDefault("STORAGE_TABLE_ENDPOINT", "");
    private static final String EVENTS_TABLE = System.getenv().getOrDefault("EVENTS_TABLE", "paymenttokens");

    private static final Map<String, byte[]> SECRET_CACHE = new ConcurrentHashMap<>();
    private static final ObjectMapper MAPPER = new ObjectMapper();

    private static SecretClient secretClient;
    private static TableClient tableClient;

    private static synchronized SecretClient getSecretClient() {
        if (secretClient == null && !KEY_VAULT_URI.isBlank()) {
            secretClient = new SecretClientBuilder()
                .vaultUrl(KEY_VAULT_URI)
                .credential(new DefaultAzureCredentialBuilder().build())
                .buildClient();
        }
        return secretClient;
    }

    private static synchronized TableClient getTableClient() {
        if (tableClient == null && !STORAGE_TABLE_ENDPOINT.isBlank() && !EVENTS_TABLE.isBlank()) {
            tableClient = new TableClientBuilder()
                .endpoint(STORAGE_TABLE_ENDPOINT)
                .tableName(EVENTS_TABLE)
                .credential(new DefaultAzureCredentialBuilder().build())
                .buildClient();
        }
        return tableClient;
    }

    private static byte[] getSecret() {
        return SECRET_CACHE.computeIfAbsent("v", k ->
            getSecretClient().getSecret(WEBHOOK_SECRET_NAME).getValue().getBytes(StandardCharsets.UTF_8)
        );
    }

    private static HttpResponseMessage jsonResponse(
        HttpRequestMessage<Optional<String>> request,
        HttpStatus status,
        Map<String, Object> body
    ) {
        try {
            return request.createResponseBuilder(status)
                .header("Content-Type", "application/json")
                .body(MAPPER.writeValueAsString(body))
                .build();
        } catch (Exception e) {
            return request.createResponseBuilder(HttpStatus.INTERNAL_SERVER_ERROR)
                .header("Content-Type", "application/json")
                .body("{\"error\":\"json serialization error\"}")
                .build();
        }
    }

    @FunctionName("webhook-receiver")
    public HttpResponseMessage run(
        @HttpTrigger(
            name = "req",
            methods = {HttpMethod.POST},
            route = "webhooks/partner",
            authLevel = AuthorizationLevel.ANONYMOUS
        ) HttpRequestMessage<Optional<String>> request,
        final ExecutionContext context
    ) {
        try {
            String raw = request.getBody().orElse("");
            byte[] body = raw.getBytes(StandardCharsets.UTF_8);

            String provided = "";
            if (request.getHeaders() != null) {
                for (Map.Entry<String, String> entry : request.getHeaders().entrySet()) {
                    if ("x-nimbus-signature".equalsIgnoreCase(entry.getKey()) && entry.getValue() != null) {
                        provided = entry.getValue();
                        break;
                    }
                }
            }

            Mac hmac = Mac.getInstance("HmacSHA256");
            hmac.init(new SecretKeySpec(getSecret(), "HmacSHA256"));
            String expected = HexFormat.of().formatHex(hmac.doFinal(body));

            // Constant-time digest comparison
            boolean valid = !provided.isEmpty() && MessageDigest.isEqual(
                expected.getBytes(StandardCharsets.UTF_8),
                provided.getBytes(StandardCharsets.UTF_8)
            );

            if (!valid) {
                Map<String, Object> err = new LinkedHashMap<>();
                err.put("error", "invalid signature");
                err.put("algorithm", "HMAC-SHA256");
                return jsonResponse(request, HttpStatus.UNAUTHORIZED, err);
            }

            String eventId = "EVT-" + UUID.randomUUID().toString().replace("-", "").substring(0, 12).toUpperCase();
            TableClient client = getTableClient();
            if (client != null) {
                TableEntity entity = new TableEntity("webhooks", eventId)
                    .addProperty("received_at", Instant.now().getEpochSecond());
                client.upsertEntity(entity);
            }

            Map<String, Object> ok = new LinkedHashMap<>();
            ok.put("accepted", eventId);
            ok.put("algorithm", "HMAC-SHA256");
            ok.put("cloud", "azure");
            ok.put("runtime", "java21");
            ok.put("data_class", "SYNTHETIC");
            return jsonResponse(request, HttpStatus.ACCEPTED, ok);
        } catch (Exception e) {
            Map<String, Object> err = new LinkedHashMap<>();
            err.put("error", "webhook processing failed");
            return jsonResponse(request, HttpStatus.INTERNAL_SERVER_ERROR, err);
        }
    }
}
