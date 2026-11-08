package org.example.boardgame.config;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.core.io.ResourceLoader;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.Map;
import java.util.Properties;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Runs the external test data script once: when a password is configured and the script's foreign table
 * does not exist yet. The script uses psql-style variables (:'name'), filled in here as SQL literals,
 * so the password stays in .env or the environment and out of the repository.
 * A failure is logged and the application starts without the external data.
 */
public class ExternalDataLoader {

    private static final Logger log = LoggerFactory.getLogger(ExternalDataLoader.class);

    private static final Pattern VARIABLE = Pattern.compile(":'([a-z_]+)'");

    private final String url;
    private final String username;
    private final String password;
    private final ExternalDataProperties properties;
    private final ResourceLoader resourceLoader;

    public ExternalDataLoader(String url, String username, String password,
                              ExternalDataProperties properties, ResourceLoader resourceLoader) {
        this.url = url;
        this.username = username;
        this.password = password;
        this.properties = properties;
        this.resourceLoader = resourceLoader;
    }

    public void load() {
        if (!properties.enabled() || isBlank(properties.password())) {
            log.info("External test data is not loaded: disabled or TESTANDMED_PASSWORD is not set");
            return;
        }
        Properties connectionProperties = new Properties();
        connectionProperties.setProperty("user", username);
        connectionProperties.setProperty("password", password);
        // The whole file goes to the server at once, like the init scripts
        connectionProperties.setProperty("preferQueryMode", "simple");
        try (Connection connection = DriverManager.getConnection(url, connectionProperties)) {
            if (markerTableExists(connection)) {
                log.info("Table '{}' already exists, skipping external test data", properties.markerTable());
                return;
            }
            log.info("Loading external test data from {}:{}/{}",
                    properties.host(), properties.port(), properties.dbname());
            String sql = resourceLoader.getResource(properties.script()).getContentAsString(StandardCharsets.UTF_8);
            try (Statement statement = connection.createStatement()) {
                statement.execute(render(sql, Map.of(
                        "testandmed_host", properties.host(),
                        "testandmed_port", properties.port(),
                        "testandmed_dbname", properties.dbname(),
                        "testandmed_user", isBlank(properties.username()) ? username : properties.username(),
                        "testandmed_password", properties.password())));
            }
        } catch (SQLException | IOException e) {
            // The rendered SQL holds the password, so only the error message is logged
            log.error("Loading external test data failed, starting without it: {}", e.getMessage());
        }
    }

    private boolean markerTableExists(Connection connection) throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement("SELECT to_regclass(?) IS NOT NULL")) {
            statement.setString(1, properties.markerTable());
            try (ResultSet resultSet = statement.executeQuery()) {
                resultSet.next();
                return resultSet.getBoolean(1);
            }
        }
    }

    static String render(String sql, Map<String, String> variables) {
        Matcher matcher = VARIABLE.matcher(sql);
        StringBuilder result = new StringBuilder();
        while (matcher.find()) {
            String value = variables.get(matcher.group(1));
            if (value == null) {
                throw new IllegalStateException("No value for SQL variable :" + matcher.group(1));
            }
            matcher.appendReplacement(result, Matcher.quoteReplacement("'" + value.replace("'", "''") + "'"));
        }
        return matcher.appendTail(result).toString();
    }

    private static boolean isBlank(String value) {
        return value == null || value.isBlank();
    }
}
