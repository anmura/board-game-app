package org.example.boardgame.admin.game.dto;

import org.example.boardgame.admin.game.repository.AdminGame;
import org.example.boardgame.admin.game.repository.GameRows;

import java.util.List;

/** Data of the game view page. */
public record GameViewPage(AdminGame game, List<GameRows.Photo> photos, List<TagGroup> tagGroups,
                           List<GameRows.Characteristic> inactiveOptions) {
}
