package org.example.boardgame.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

@ConfigurationProperties("app.ssh")
public record SshTunnelProperties(
        @DefaultValue("false") boolean enabled,
        String host,
        @DefaultValue("22") int port,
        String username,
        String password,
        @DefaultValue("5433") int localPort,
        @DefaultValue("localhost") String remoteHost,
        @DefaultValue("5432") int remotePort,
        @DefaultValue("no") String strictHostKeyChecking) {
}
