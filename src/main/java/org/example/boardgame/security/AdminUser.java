package org.example.boardgame.security;

import java.io.Serializable;

/**
 * Logged-in administrator, read from the view admin_user after f_is_app_user_authenticated accepted
 * the e-mail and password for the ADMIN role. Kept in the HTTP session as the authentication principal.
 */
public record AdminUser(Integer appUserId, String email, String displayName) implements Serializable {

    @Override
    public String toString() {
        return email;
    }
}
