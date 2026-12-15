package org.example.boardgame.admin.game.model;

public record GamePhoto(Integer gamePhotoId, Integer gameId, String gameCode, String imageUrl, String caption,
                        Integer sortOrder) {
}
