package org.example.boardgame.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Settings for creating and initializing the application database on startup.
 *
 * @param enabled       whether to create the database and run the init scripts
 * @param maintenanceDb database used to connect while the application database does not exist yet
 * @param scripts       location pattern of the SQL scripts, executed in file name order
 * @param markerTable   table created by the scripts; when it already exists, the scripts are not run
 */
@ConfigurationProperties("app.database.init")
public record DatabaseInitProperties(
        @DefaultValue("true") boolean enabled,
        @DefaultValue("postgres") String maintenanceDb,
        @DefaultValue("classpath:db/init/*.sql") String scripts,
        @DefaultValue("app_user") String markerTable) {
}
