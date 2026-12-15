package org.example.boardgame.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

@ConfigurationProperties("app.database.init")
public record DatabaseInitProperties(
        @DefaultValue("true") boolean enabled,
        @DefaultValue("postgres") String maintenanceDb,
        @DefaultValue("classpath:db/init/*.sql") String scripts,
        @DefaultValue("app_user") String markerTable) {
}
