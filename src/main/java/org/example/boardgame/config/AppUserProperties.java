package org.example.boardgame.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

@ConfigurationProperties("app.database.app-user")
public record AppUserProperties(String username, String password) {

    public boolean enabled() {
        return username != null && !username.isBlank();
    }
}
