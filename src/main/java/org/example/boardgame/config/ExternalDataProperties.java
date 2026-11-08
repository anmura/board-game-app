package org.example.boardgame.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Settings for loading test persons from another PostgreSQL database through postgres_fdw (course exercise 5).
 *
 * @param enabled     whether to load the data on startup; loading also needs a password
 * @param script      SQL script that creates the foreign table and copies the data
 * @param markerTable table created by the script; when it already exists, the script is not run
 * @param host        host of the source database, as seen from the application database server
 * @param port        port of the source database
 * @param dbname      name of the source database
 * @param username    user in the source database
 * @param password    password of that user; loading is skipped when it is empty
 */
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
