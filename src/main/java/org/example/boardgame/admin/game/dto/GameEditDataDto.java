package org.example.boardgame.admin.game.dto;

import org.example.boardgame.admin.game.model.AdminGame;
import org.example.boardgame.admin.game.model.GamePhoto;
import org.example.boardgame.admin.game.model.GameUnit;

import java.util.List;

public record GameEditDataDto(AdminGame game, List<GamePhoto> photos, List<GameUnit> units,
                           List<TagGroupDto> tagGroups) {

    public static GameEditDataDto newGame(List<TagGroupDto> tagGroups) {
        return new GameEditDataDto(null, List.of(), List.of(), tagGroups);
    }
}
