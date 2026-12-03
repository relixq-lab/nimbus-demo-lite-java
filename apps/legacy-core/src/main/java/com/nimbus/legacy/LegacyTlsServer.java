package com.nimbus.legacy;

import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.SSLServerSocket;
import javax.net.ssl.SSLServerSocketFactory;
import javax.net.ssl.SSLSocket;
import java.io.ByteArrayInputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyFactory;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.SecureRandom;
import java.security.Security;
import java.security.cert.Certificate;
import java.security.cert.CertificateFactory;
import java.security.spec.PKCS8EncodedKeySpec;
import java.util.Base64;

/**
 * INTENTIONALLY INSECURE - SYNTHETIC DEMO for RelixQ. Do not copy to production.
 * Java equivalent of nginx-legacy.conf:
 * Legacy "acquired bank" core endpoint on port 8443 using TLS 1.0/1.1 and 3DES/CBC.
 */
public class LegacyTlsServer {

    public static final int PORT = 8443;
    public static final String CERT_PATH = "/etc/nginx/certs/legacy.crt";
    public static final String KEY_PATH = "/etc/nginx/certs/legacy.key";

    public static final String[] LEGACY_PROTOCOLS = {"TLSv1", "TLSv1.1"};
    public static final String[] LEGACY_CIPHERS = {
        "TLS_RSA_WITH_3DES_EDE_CBC_SHA",
        "TLS_ECDHE_RSA_WITH_3DES_EDE_CBC_SHA",
        "TLS_RSA_WITH_AES_128_CBC_SHA",
        "TLS_RSA_WITH_AES_256_CBC_SHA"
    };

    private static final String RESPONSE_BODY =
        "{\"service\":\"legacy-core\",\"bank\":\"Acquired Legacy Bank\",\"data_class\":\"SYNTHETIC\",\"tls\":\"TLSv1.0/1.1\",\"cipher\":\"3DES-CBC\"}";

    static {
        Security.setProperty("jdk.tls.disabledAlgorithms", "");
    }

    public static SSLContext createLegacyServerContext(Path certPath, Path keyPath) throws Exception {
        byte[] certBytes = Files.readAllBytes(certPath);
        CertificateFactory cf = CertificateFactory.getInstance("X.509");
        Certificate cert = cf.generateCertificate(new ByteArrayInputStream(certBytes));

        String keyPem = Files.readString(keyPath, StandardCharsets.UTF_8)
            .replace("-----BEGIN PRIVATE KEY-----", "")
            .replace("-----END PRIVATE KEY-----", "")
            .replaceAll("\\s+", "");
        byte[] keyDer = Base64.getDecoder().decode(keyPem);
        PrivateKey privateKey = KeyFactory.getInstance("RSA").generatePrivate(new PKCS8EncodedKeySpec(keyDer));

        char[] keystorePassword = LegacyClient.KEYSTORE_PASSWORD.toCharArray();
        KeyStore ks = KeyStore.getInstance("PKCS12");
        ks.load(null, keystorePassword);
        ks.setKeyEntry("legacy-bank", privateKey, keystorePassword, new Certificate[]{cert});

        KeyManagerFactory kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        kmf.init(ks, keystorePassword);

        SSLContext ctx = SSLContext.getInstance("TLSv1.1");
        ctx.init(kmf.getKeyManagers(), null, new SecureRandom());
        return ctx;
    }

    public static void start() throws Exception {
        String certPath = System.getenv().getOrDefault("LEGACY_CERT_PATH", CERT_PATH);
        String keyPath = System.getenv().getOrDefault("LEGACY_KEY_PATH", KEY_PATH);

        SSLContext ctx = createLegacyServerContext(Path.of(certPath), Path.of(keyPath));
        SSLServerSocketFactory ssf = ctx.getServerSocketFactory();

        try (SSLServerSocket serverSocket = (SSLServerSocket) ssf.createServerSocket(PORT)) {
            SSLParameters sslParams = serverSocket.getSSLParameters();
            sslParams.setProtocols(LEGACY_PROTOCOLS);
            sslParams.setCipherSuites(LEGACY_CIPHERS);
            sslParams.setUseCipherSuitesOrder(true);
            serverSocket.setSSLParameters(sslParams);

            System.out.println("Legacy TLS endpoint listening on port " + PORT + " (TLSv1.0/1.1, 3DES-CBC)");

            while (true) {
                try (SSLSocket client = (SSLSocket) serverSocket.accept();
                     InputStream in = client.getInputStream();
                     OutputStream out = client.getOutputStream()) {

                    byte[] buf = new byte[1024];
                    in.read(buf);

                    byte[] bodyBytes = RESPONSE_BODY.getBytes(StandardCharsets.UTF_8);
                    String httpResponse =
                        "HTTP/1.1 200 OK\r\n" +
                        "Content-Type: application/json\r\n" +
                        "Content-Length: " + bodyBytes.length + "\r\n" +
                        "Connection: close\r\n\r\n" +
                        RESPONSE_BODY;

                    out.write(httpResponse.getBytes(StandardCharsets.UTF_8));
                    out.flush();
                } catch (Exception ignored) {
                }
            }
        }
    }

    public static void main(String[] args) throws Exception {
        start();
    }
}
