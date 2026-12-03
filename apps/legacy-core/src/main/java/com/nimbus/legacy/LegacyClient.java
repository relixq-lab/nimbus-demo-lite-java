package com.nimbus.legacy;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.IvParameterSpec;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.SSLSocketFactory;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509TrustManager;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.security.Security;
import java.security.cert.X509Certificate;
import java.util.HexFormat;

/**
 * Legacy core banking client - INTENTIONALLY INSECURE SYNTHETIC DEMO CODE.
 *
 * This file exists so RelixQ's code scan has realistic legacy crypto to find:
 *   * MD5 / SHA-1 hashing for "integrity"
 *   * TLS 1.0 client context, certificate verification disabled
 *   * 3DES (DESede / TLS_RSA_WITH_3DES_EDE_CBC_SHA) cipher preference
 *   * Hardcoded keystore password
 *
 * All values are fake. Do not reuse any of this in real systems.
 */
public class LegacyClient {

    // Hardcoded demo keystore password (finding: hardcoded secret, synthetic).
    public static final String KEYSTORE_PATH = "/opt/legacy/keystore.jks";
    public static final String KEYSTORE_PASSWORD = "changeit-legacy-2009";

    public static final String LEGACY_HOST = "core.legacy-bank.local";
    public static final int LEGACY_PORT = 8443;
    public static final String[] LEGACY_CIPHERS = {
        "TLS_RSA_WITH_3DES_EDE_CBC_SHA",
        "SSL_RSA_WITH_3DES_EDE_CBC_SHA"
    };

    static {
        // Re-enable legacy TLSv1 and 3DES algorithms blocked by default in modern JDKs
        Security.setProperty("jdk.tls.disabledAlgorithms", "");
    }

    /**
     * Weak integrity check (finding: MD5).
     */
    public static String recordChecksum(byte[] record) throws Exception {
        MessageDigest md5 = MessageDigest.getInstance("MD5");
        return HexFormat.of().formatHex(md5.digest(record));
    }

    /**
     * Weak fingerprint (finding: SHA-1).
     */
    public static String batchFingerprint(byte[] batch) throws Exception {
        MessageDigest sha1 = MessageDigest.getInstance("SHA-1");
        return HexFormat.of().formatHex(sha1.digest(batch));
    }

    /**
     * Legacy symmetric encryption helper (finding: 3DES / DESede).
     */
    public static byte[] encryptLegacyPayload(byte[] plaintext) throws Exception {
        KeyGenerator keyGen = KeyGenerator.getInstance("DESede");
        keyGen.init(168);
        SecretKey key = keyGen.generateKey();

        byte[] iv = new byte[8];
        new SecureRandom().nextBytes(iv);

        Cipher cipher = Cipher.getInstance("DESede/CBC/PKCS5Padding");
        cipher.init(Cipher.ENCRYPT_MODE, key, new IvParameterSpec(iv));
        return cipher.doFinal(plaintext);
    }

    /**
     * Loads the JKS keystore using the hardcoded password (finding: JKS + hardcoded secret).
     */
    public static KeyStore loadLegacyKeystore() throws Exception {
        KeyStore ks = KeyStore.getInstance("JKS");
        ks.load(null, KEYSTORE_PASSWORD.toCharArray());
        return ks;
    }

    /**
     * TLS 1.0 client with 3DES and no certificate verification (findings).
     */
    public static SSLContext legacyTlsContext() throws Exception {
        TrustManager[] trustAllCerts = new TrustManager[]{
            new X509TrustManager() {
                @Override
                public X509Certificate[] getAcceptedIssuers() {
                    return new X509Certificate[0];
                }

                @Override
                public void checkClientTrusted(X509Certificate[] certs, String authType) {
                }

                @Override
                public void checkServerTrusted(X509Certificate[] certs, String authType) {
                }
            }
        };

        SSLContext ctx = SSLContext.getInstance("TLSv1");
        ctx.init(null, trustAllCerts, new SecureRandom());
        return ctx;
    }

    /**
     * Connects to the legacy core endpoint over TLS 1.0 with 3DES cipher suites.
     */
    public static byte[] fetchAccountSnapshot(String host, int port) throws Exception {
        SSLContext ctx = legacyTlsContext();
        SSLSocketFactory factory = ctx.getSocketFactory();

        try (SSLSocket tlsSocket = (SSLSocket) factory.createSocket()) {
            tlsSocket.setEnabledProtocols(new String[]{"TLSv1"});
            tlsSocket.setEnabledCipherSuites(LEGACY_CIPHERS);
            tlsSocket.connect(new InetSocketAddress(host, port), 5000);
            tlsSocket.startHandshake();

            OutputStream out = tlsSocket.getOutputStream();
            String request = "GET / HTTP/1.0\r\nHost: " + host + "\r\n\r\n";
            out.write(request.getBytes(StandardCharsets.UTF_8));
            out.flush();

            InputStream in = tlsSocket.getInputStream();
            return in.readNBytes(4096);
        }
    }

    public static void main(String[] args) throws Exception {
        byte[] sample = "000111222,Jane Synthetic,1043.22".getBytes(StandardCharsets.UTF_8);
        System.out.println("md5 : " + recordChecksum(sample));
        System.out.println("sha1: " + batchFingerprint(sample));
    }
}
