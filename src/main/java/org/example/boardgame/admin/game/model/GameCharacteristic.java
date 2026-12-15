package org.example.boardgame.admin.game.model;

public record GameCharacteristic(Integer gameId, Integer tagId, String tagName, Integer tagSortOrder,
                                 boolean isTagActive, Integer tagOptionId, String tagOptionName,
                                 Integer optionSortOrder, boolean isOptionActive) {
}
