package org.example.boardgame.config;

import com.zaxxer.hikari.HikariDataSource;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.boot.autoconfigure.jdbc.DataSourceProperties;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.io.support.ResourcePatternResolver;

import org.postgresql.PGConnection;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;

@Configuration
public class DataSourceConfig {

    @Bean
    @ConditionalOnProperty(name = "app.ssh.enabled", havingValue = "true")
    public SshTunnel sshTunnel(SshTunnelProperties properties) {
        return new SshTunnel(properties);
    }

    @Bean
    @ConfigurationProperties("spring.datasource.hikari")
    public HikariDataSource dataSource(DataSourceProperties dataSourceProperties,
                                       DatabaseInitProperties initProperties,
                                       ExternalDataProperties externalDataProperties,
                                       AppUserProperties appUserProperties,
                                       ResourcePatternResolver resourceResolver,
                                       ObjectProvider<SshTunnel> sshTunnel) {
        openSshTunnel(sshTunnel);
        if (initProperties.enabled()) {
            new DatabaseInitializer(
                    dataSourceProperties.determineUrl(),
                    dataSourceProperties.determineUsername(),
                    dataSourceProperties.determinePassword(),
                    initProperties,
                    resourceResolver).initialize();
            new ExternalDataLoader(
                    dataSourceProperties.determineUrl(),
                    dataSourceProperties.determineUsername(),
                    dataSourceProperties.determinePassword(),
                    externalDataProperties,
                    resourceResolver).load();
        }
        if (!appUserProperties.enabled()) {
            return dataSourceProperties.initializeDataSourceBuilder().type(HikariDataSource.class).build();
        }
        if (appUserProperties.password() == null || appUserProperties.password().isEmpty()) {
            throw new IllegalStateException("APP_DB_PASSWORD must be set when APP_DB_USERNAME is given");
        }
        setPassword(dataSourceProperties.determineUrl(), dataSourceProperties.determineUsername(),
                dataSourceProperties.determinePassword(), appUserProperties);
        return dataSourceProperties.initializeDataSourceBuilder()
                .type(HikariDataSource.class)
                .username(appUserProperties.username())
                .password(appUserProperties.password())
                .build();
    }

    private static void setPassword(String url, String ownerUsername, String ownerPassword, AppUserProperties appUser) {
        try (Connection connection = DriverManager.getConnection(url, ownerUsername, ownerPassword)) {
            // The driver hashes the password (SCRAM-SHA-256) before sending ALTER ROLE,
            // so the plain password never reaches the server or its logs
            connection.unwrap(PGConnection.class)
                    .alterUserPassword(appUser.username(), appUser.password().toCharArray(), null);
        } catch (SQLException e) {
            throw new IllegalStateException("Cannot set the password of database user " + appUser.username()
                    + "; does it exist (db/init/08_security.sql needs CREATEROLE)?", e);
        }
    }

    private static void openSshTunnel(ObjectProvider<SshTunnel> sshTunnel) {
        sshTunnel.getIfAvailable();
    }
}
