package org.example.boardgame.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

@ConfigurationProperties("app.database.external-data")
public record ExternalDataProperties(
        @DefaultValue("true") boolean enabled,
        @DefaultValue("classpath:db/external/load_testandmed.sql") String script,
        @DefaultValue("valine.isik_sisend") String markerTable,
        @DefaultValue("apex2.taltech.ee") String host,
        @DefaultValue("5432") String port,
        @DefaultValue("testandmed") String dbname,
        String username,
        String password) {
}
