package org.example.boardgame.config;

import com.zaxxer.hikari.HikariDataSource;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.boot.autoconfigure.jdbc.DataSourceProperties;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.io.support.ResourcePatternResolver;

import javax.sql.DataSource;

@Configuration
public class DataSourceConfig {

    @Bean
    @ConditionalOnProperty(name = "app.ssh.enabled", havingValue = "true")
    public SshTunnel sshTunnel(SshTunnelProperties properties) {
        return new SshTunnel(properties);
    }

    /**
     * Opens the SSH tunnel (if enabled) and creates the database (if needed) before the connection pool,
     * so everything that uses the DataSource sees a ready database.
     */
    @Bean
    @ConfigurationProperties("spring.datasource.hikari")
    public HikariDataSource dataSource(DataSourceProperties dataSourceProperties,
                                       DatabaseInitProperties initProperties,
                                       ExternalDataProperties externalDataProperties,
                                       ResourcePatternResolver resourceResolver,
                                       ObjectProvider<SshTunnel> sshTunnel) {
        // Creates the tunnel bean first, so the database is reachable below
        sshTunnel.getIfAvailable();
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
        return dataSourceProperties.initializeDataSourceBuilder().type(HikariDataSource.class).build();
    }
}
