package org.example.boardgame.admin.game.model;

public record GameUnit(Integer gameUnitId, Integer gameId, String inventoryNumber, String gameUnitStatusCode,
                       String gameUnitStatusName, String conditionNote) {
}
