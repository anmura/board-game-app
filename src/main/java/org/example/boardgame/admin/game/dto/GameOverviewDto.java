package org.example.boardgame.admin.game.dto;

import org.example.boardgame.admin.game.model.AdminGame;
import org.example.boardgame.admin.game.model.GameCharacteristic;
import org.example.boardgame.admin.game.model.GamePhoto;

import java.util.List;

public record GameOverviewDto(AdminGame game, List<GamePhoto> photos, List<TagGroupDto> tagGroups,
                           List<GameCharacteristic> inactiveOptions) {
}
