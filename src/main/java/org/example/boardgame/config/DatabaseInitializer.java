package org.example.boardgame.config;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.core.io.Resource;
import org.springframework.core.io.support.ResourcePatternResolver;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.Arrays;
import java.util.Comparator;
import java.util.Properties;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Creates the PostgreSQL database named in the JDBC URL if it does not exist and runs the
 * init scripts on it. Scripts also run on an existing database that does not have the marker table yet;
 * a database that has it is never touched.
 * If a script fails on a newly created database, the database is dropped so the next start begins from scratch.
 */
public class DatabaseInitializer {

    private static final Logger log = LoggerFactory.getLogger(DatabaseInitializer.class);

    // jdbc:postgresql://host:port/database?params
    private static final Pattern POSTGRES_URL = Pattern.compile("^(jdbc:postgresql://[^/]*/)([^?;]+)(.*)$");

    private final String url;
    private final String username;
    private final String password;
    private final DatabaseInitProperties properties;
    private final ResourcePatternResolver resourceResolver;

    public DatabaseInitializer(String url, String username, String password,
                               DatabaseInitProperties properties, ResourcePatternResolver resourceResolver) {
        this.url = url;
        this.username = username;
        this.password = password;
        this.properties = properties;
        this.resourceResolver = resourceResolver;
    }

    public void initialize() {
        Matcher matcher = POSTGRES_URL.matcher(url);
        if (!matcher.matches()) {
            throw new IllegalStateException("Cannot read database name from JDBC URL: " + url);
        }
        String database = matcher.group(2);
        String maintenanceUrl = matcher.group(1) + properties.maintenanceDb() + matcher.group(3);

        boolean created = createDatabaseIfMissing(maintenanceUrl, database);
        if (!created && markerTableExists()) {
            log.info("Database '{}' already has table '{}', skipping init scripts", database, properties.markerTable());
            return;
        }
        try {
            runScripts();
        } catch (RuntimeException e) {
            if (created) {
                log.error("Initialization of database '{}' failed, dropping it", database);
                dropDatabase(maintenanceUrl, database);
            } else {
                log.error("Initialization of existing database '{}' failed. Scripts that finished before the "
                        + "error stay committed; remove their objects before the next start", database);
            }
            throw e;
        }
    }

    /**
     * @return true if the database was created, false if it already existed
     */
    private boolean createDatabaseIfMissing(String maintenanceUrl, String database) {
        try (Connection connection = DriverManager.getConnection(maintenanceUrl, username, password)) {
            if (databaseExists(connection, database)) {
                return false;
            }
            log.info("Database '{}' does not exist, creating it", database);
            try (Statement statement = connection.createStatement()) {
                statement.execute("CREATE DATABASE " + quoteIdentifier(database));
            }
            return true;
        } catch (SQLException e) {
            throw new IllegalStateException("Cannot create database '" + database + "'", e);
        }
    }

    private void dropDatabase(String maintenanceUrl, String database) {
        try (Connection connection = DriverManager.getConnection(maintenanceUrl, username, password);
             Statement statement = connection.createStatement()) {
            statement.execute("DROP DATABASE IF EXISTS " + quoteIdentifier(database));
        } catch (SQLException e) {
            log.error("Cannot drop database '{}'", database, e);
        }
    }

    private boolean markerTableExists() {
        try (Connection connection = DriverManager.getConnection(url, username, password);
             PreparedStatement statement = connection.prepareStatement("SELECT to_regclass(?) IS NOT NULL")) {
            statement.setString(1, properties.markerTable());
            try (ResultSet resultSet = statement.executeQuery()) {
                resultSet.next();
                return resultSet.getBoolean(1);
            }
        } catch (SQLException e) {
            throw new IllegalStateException("Cannot check for table '" + properties.markerTable() + "'", e);
        }
    }

    private void runScripts() {
        Resource[] scripts = findScripts();
        // Simple query protocol sends a whole file at once, so PostgreSQL itself parses
        // $$ bodies, BEGIN ATOMIC blocks and the BEGIN/COMMIT in the scripts.
        Properties connectionProperties = new Properties();
        connectionProperties.setProperty("user", username);
        connectionProperties.setProperty("password", password);
        connectionProperties.setProperty("preferQueryMode", "simple");
        try (Connection connection = DriverManager.getConnection(url, connectionProperties);
             Statement statement = connection.createStatement()) {
            for (Resource script : scripts) {
                log.info("Running {}", script.getFilename());
                statement.execute(script.getContentAsString(StandardCharsets.UTF_8));
            }
        } catch (SQLException | IOException e) {
            throw new IllegalStateException("Database init script failed", e);
        }
    }

    private Resource[] findScripts() {
        try {
            Resource[] scripts = resourceResolver.getResources(properties.scripts());
            Arrays.sort(scripts, Comparator.comparing(Resource::getFilename));
            return scripts;
        } catch (IOException e) {
            throw new IllegalStateException("Cannot read init scripts from " + properties.scripts(), e);
        }
    }

    private static boolean databaseExists(Connection connection, String database) throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement(
                "SELECT 1 FROM pg_database WHERE datname = ?")) {
            statement.setString(1, database);
            try (ResultSet resultSet = statement.executeQuery()) {
                return resultSet.next();
            }
        }
    }

    private static String quoteIdentifier(String identifier) {
        return '"' + identifier.replace("\"", "\"\"") + '"';
    }
}
