package com.nimbus.legacy;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.Statement;
import java.util.HexFormat;

/**
 * SYNTHETIC DEMO DATA seeder for the legacy MySQL 5.7 container. Not real customers.
 * Java equivalent of mysql-seed.sql.
 */
public class LegacyDatabaseSeeder {

    private static final String DEFAULT_DB_URL = "jdbc:mysql://localhost:3306/?useSSL=false&allowPublicKeyRetrieval=true";
    private static final String DEFAULT_DB_USER = "root";
    private static final String DEFAULT_DB_PASS = "legacy-demo-pass";

    public static void seed() throws Exception {
        String url = System.getenv().getOrDefault("LEGACY_DB_URL", DEFAULT_DB_URL);
        String user = System.getenv().getOrDefault("LEGACY_DB_USER", DEFAULT_DB_USER);
        String pass = System.getenv().getOrDefault("LEGACY_DB_PASS", DEFAULT_DB_PASS);

        try (Connection conn = DriverManager.getConnection(url, user, pass);
             Statement stmt = conn.createStatement()) {

            stmt.executeUpdate("CREATE DATABASE IF NOT EXISTS corebank");
            stmt.executeUpdate("USE corebank");

            stmt.executeUpdate("""
                CREATE TABLE IF NOT EXISTS accounts (
                  acct_no       VARCHAR(12) PRIMARY KEY,
                  holder        VARCHAR(64) NOT NULL,
                  balance       DECIMAL(12,2) NOT NULL,
                  pin_md5       CHAR(32) NOT NULL
                )
                """);

            stmt.executeUpdate("""
                CREATE TABLE IF NOT EXISTS card_vault (
                  card_ref      VARCHAR(16) PRIMARY KEY,
                  pan_3des      VARBINARY(64) NOT NULL
                )
                """);

            String insertAccountSql = """
                INSERT INTO accounts (acct_no, holder, balance, pin_md5)
                VALUES (?, ?, ?, ?)
                ON DUPLICATE KEY UPDATE holder = VALUES(holder), balance = VALUES(balance), pin_md5 = VALUES(pin_md5)
                """;

            try (PreparedStatement ps = conn.prepareStatement(insertAccountSql)) {
                insertAccount(ps, "000111222", "Jane Synthetic", 1043.22, "1234");
                insertAccount(ps, "000111223", "John Synthetic", 88.10, "0000");
                insertAccount(ps, "000111224", "Ava Synthetic", 5120.00, "4321");
            }

            String insertCardSql = """
                INSERT INTO card_vault (card_ref, pan_3des)
                VALUES (?, ?)
                ON DUPLICATE KEY UPDATE pan_3des = VALUES(pan_3des)
                """;

            try (PreparedStatement ps = conn.prepareStatement(insertCardSql)) {
                insertCard(ps, "CARD-0001", HexFormat.of().parseHex("A1B2C3D4E5F60718"));
                insertCard(ps, "CARD-0002", HexFormat.of().parseHex("0F1E2D3C4B5A6978"));
            }
        }
    }

    private static void insertAccount(PreparedStatement ps, String acctNo, String holder, double balance, String rawPin)
            throws Exception {
        // Intentional finding: MD5-hashed PIN
        MessageDigest md5 = MessageDigest.getInstance("MD5");
        String pinMd5 = HexFormat.of().formatHex(md5.digest(rawPin.getBytes(StandardCharsets.UTF_8)));

        ps.setString(1, acctNo);
        ps.setString(2, holder);
        ps.setDouble(3, balance);
        ps.setString(4, pinMd5);
        ps.executeUpdate();
    }

    private static void insertCard(PreparedStatement ps, String cardRef, byte[] pan3des) throws Exception {
        // Intentional finding: 3DES-encrypted PAN bytes
        ps.setString(1, cardRef);
        ps.setBytes(2, pan3des);
        ps.executeUpdate();
    }

    public static void main(String[] args) throws Exception {
        seed();
        System.out.println("Legacy corebank database seeded successfully.");
    }
}
