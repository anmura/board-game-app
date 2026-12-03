package org.example.boardgame.security;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.authentication.AuthenticationProvider;
import org.springframework.security.authentication.BadCredentialsException;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.stereotype.Component;

import java.util.List;

/**
 * Checks the administrator's e-mail and password in the database (OP1 f_is_app_user_authenticated with
 * role ADMIN). The application never sees the password hash.
 */
@Component
public class AdminAuthenticationProvider implements AuthenticationProvider {

    private final JdbcClient jdbc;

    public AdminAuthenticationProvider(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    @Override
    public Authentication authenticate(Authentication authentication) {
        String email = authentication.getName();
        String password = String.valueOf(authentication.getCredentials());
        Boolean authenticated = jdbc.sql("SELECT f_is_app_user_authenticated(?, ?, 'ADMIN')")
                .params(email, password)
                .query(Boolean.class)
                .single();
        if (!Boolean.TRUE.equals(authenticated)) {
            throw new BadCredentialsException("Wrong e-mail or password");
        }
        AdminUser admin = jdbc.sql("SELECT app_user_id, email, display_name FROM admin_user WHERE lower(email) = lower(?)")
                .param(email)
                .query(AdminUser.class)
                .single();
        return UsernamePasswordAuthenticationToken.authenticated(admin, null,
                List.of(new SimpleGrantedAuthority("ROLE_ADMIN")));
    }

    @Override
    public boolean supports(Class<?> authentication) {
        return UsernamePasswordAuthenticationToken.class.isAssignableFrom(authentication);
    }
}
