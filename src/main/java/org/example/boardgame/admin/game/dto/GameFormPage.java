package org.example.boardgame.admin.game.dto;

import org.example.boardgame.admin.game.repository.AdminGame;
import org.example.boardgame.admin.game.repository.GameRows;

import java.util.List;

/** Data of the game form page besides the forms themselves; {@code game} is null for a new game. */
public record GameFormPage(AdminGame game, List<GameRows.Photo> photos, List<GameRows.Unit> units,
                           List<TagGroup> tagGroups) {

    public static GameFormPage newGame(List<TagGroup> tagGroups) {
        return new GameFormPage(null, List.of(), List.of(), tagGroups);
    }
}
