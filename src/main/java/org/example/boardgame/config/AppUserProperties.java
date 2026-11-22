package org.example.boardgame.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Database user the application connects as at runtime. It is created by db/init/08_security.sql as
 * {@code <owner>_admin_user}, a member of the administrator role {@code <owner>_admin}, which may only read the
 * views and run the operation functions. The owner account (spring.datasource.*) is used only to create
 * and initialize the database and to set this user's password.
 *
 * @param username login name; when empty, the application keeps using the owner account
 * @param password password set for the user on startup; required when username is given
 */
@ConfigurationProperties("app.database.app-user")
public record AppUserProperties(String username, String password) {

    public boolean enabled() {
        return username != null && !username.isBlank();
    }
}
