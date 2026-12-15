package org.example.boardgame.admin.game.dto;

import java.math.BigDecimal;

public record GameDetailsDto(String code, String name, String description, BigDecimal dailyPrice, Integer releaseYear) {
}
