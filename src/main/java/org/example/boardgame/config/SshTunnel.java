package org.example.boardgame.config;

import com.jcraft.jsch.JSch;
import com.jcraft.jsch.JSchException;
import com.jcraft.jsch.Session;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.nio.file.Files;
import java.nio.file.Path;

/**
 * SSH local port forwarding: localhost:localPort -> remoteHost:remotePort through the SSH server.
 * Opened when the bean is created and closed when the application stops.
 */
public class SshTunnel implements AutoCloseable {

    private static final Logger log = LoggerFactory.getLogger(SshTunnel.class);

    private final Session session;

    public SshTunnel(SshTunnelProperties properties) {
        try {
            JSch jsch = new JSch();
            Path knownHosts = Path.of(System.getProperty("user.home"), ".ssh", "known_hosts");
            if (Files.exists(knownHosts)) {
                jsch.setKnownHosts(knownHosts.toString());
            }
            session = jsch.getSession(properties.username(), properties.host(), properties.port());
            session.setPassword(properties.password());
            session.setConfig("StrictHostKeyChecking", properties.strictHostKeyChecking());
            session.connect(15_000);
            session.setPortForwardingL(properties.localPort(), properties.remoteHost(), properties.remotePort());
            log.info("SSH tunnel localhost:{} -> {}:{} via {}@{} opened", properties.localPort(),
                    properties.remoteHost(), properties.remotePort(), properties.username(), properties.host());
        } catch (JSchException e) {
            throw new IllegalStateException("Cannot open SSH tunnel to " + properties.host(), e);
        }
    }

    @Override
    public void close() {
        session.disconnect();
        log.info("SSH tunnel closed");
    }
}
