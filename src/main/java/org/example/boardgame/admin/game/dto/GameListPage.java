package org.example.boardgame.admin.game.dto;

import org.example.boardgame.admin.game.repository.AdminGame;

import java.util.List;
import java.util.Map;

/** Data of the games list page. */
public record GameListPage(List<AdminGame> games, String filter, List<String> filters, Map<String, Long> counts,
                           String q) {
}
