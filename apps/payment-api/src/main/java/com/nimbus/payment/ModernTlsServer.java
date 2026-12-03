package com.nimbus.payment;

import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.SSLServerSocket;
import java.io.ByteArrayInputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyFactory;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.SecureRandom;
import java.security.cert.Certificate;
import java.security.cert.CertificateFactory;
import java.security.spec.PKCS8EncodedKeySpec;
import java.util.Base64;

/**
 * Modern TLS 1.3 helper representing nginx-modern.conf posture in Java:
 * TLS 1.3 only, ECDSA P-256 certificate, X25519 / secp256r1 named groups.
 */
public class ModernTlsServer {

    public static final int TLS_PORT = 443;
    public static final String CERT_PATH = "/etc/nginx/certs/server.crt";
    public static final String KEY_PATH = "/etc/nginx/certs/server.key";
    public static final String[] MODERN_PROTOCOLS = {"TLSv1.3"};
    public static final String[] MODERN_CIPHERS = {
        "TLS_AES_256_GCM_SHA384",
        "TLS_CHACHA20_POLY1305_SHA256",
        "TLS_AES_128_GCM_SHA256"
    };

    public static SSLContext createModernTlsContext(Path certPath, Path keyPath) throws Exception {
        byte[] certBytes = Files.readAllBytes(certPath);
        Certificate cert = CertificateFactory.getInstance("X.509")
            .generateCertificate(new ByteArrayInputStream(certBytes));

        String keyPem = Files.readString(keyPath, StandardCharsets.UTF_8)
            .replace("-----BEGIN PRIVATE KEY-----", "")
            .replace("-----END PRIVATE KEY-----", "")
            .replaceAll("\\s+", "");
        byte[] keyDer = Base64.getDecoder().decode(keyPem);
        PrivateKey privateKey = KeyFactory.getInstance("EC").generatePrivate(new PKCS8EncodedKeySpec(keyDer));

        char[] ephemeralPass = new char[0];
        KeyStore ks = KeyStore.getInstance("PKCS12");
        ks.load(null, ephemeralPass);
        ks.setKeyEntry("modern-api", privateKey, ephemeralPass, new Certificate[]{cert});

        KeyManagerFactory kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        kmf.init(ks, ephemeralPass);

        SSLContext ctx = SSLContext.getInstance("TLSv1.3");
        ctx.init(kmf.getKeyManagers(), null, new SecureRandom());
        return ctx;
    }

    public static void configureSocket(SSLServerSocket serverSocket) {
        SSLParameters params = serverSocket.getSSLParameters();
        params.setProtocols(MODERN_PROTOCOLS);
        params.setCipherSuites(MODERN_CIPHERS);
        params.setNamedGroups(new String[]{"x25519", "secp256r1"});
        serverSocket.setSSLParameters(params);
    }
}
