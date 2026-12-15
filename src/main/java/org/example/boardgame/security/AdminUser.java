package org.example.boardgame.security;

import java.io.Serializable;

public record AdminUser(Integer appUserId, String email, String displayName) implements Serializable {

    @Override
    public String toString() {
        return email;
    }
}
