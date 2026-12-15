package org.example.boardgame.admin.game.dto;

import org.example.boardgame.admin.game.model.AdminGame;

import java.util.List;
import java.util.Map;

public record GameCatalogDto(List<AdminGame> games, String filter, List<String> filters, Map<String, Long> counts,
                           String q) {
}
