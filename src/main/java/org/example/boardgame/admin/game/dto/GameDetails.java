package org.example.boardgame.admin.game.dto;

import java.math.BigDecimal;

/** The game's own data, as registered (OP6) or changed (OP7). */
public record GameDetails(String code, String name, String description, BigDecimal dailyPrice, Integer releaseYear) {
}
