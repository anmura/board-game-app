package org.example.boardgame.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * SSH tunnel opened on startup when the database is only reachable through an SSH server.
 * Connections to localhost:{@code localPort} are forwarded to {@code remoteHost}:{@code remotePort}
 * as seen from the SSH server.
 *
 * @param enabled               whether to open the tunnel
 * @param host                  SSH server
 * @param port                  SSH server port
 * @param username              SSH user
 * @param password              SSH password
 * @param localPort             port on this machine that the JDBC URL points to
 * @param remoteHost            database host as seen from the SSH server
 * @param remotePort            database port as seen from the SSH server
 * @param strictHostKeyChecking "yes" to only accept hosts in ~/.ssh/known_hosts, "no" to accept any host key
 */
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
