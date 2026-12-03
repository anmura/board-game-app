package org.example.boardgame.admin.game.repository;

/** Rows of the admin views used next to admin_game. */
public final class GameRows {

    private GameRows() {
    }

    /** admin_game_photo */
    public record Photo(Integer gamePhotoId, Integer gameId, String gameCode, String imageUrl, String caption,
                        Integer sortOrder) {
    }

    /** admin_game_unit */
    public record Unit(Integer gameUnitId, Integer gameId, String inventoryNumber, String gameUnitStatusCode,
                       String gameUnitStatusName, String conditionNote) {
    }

    /** admin_tag_option: an active option of an active tag. */
    public record TagOption(Integer tagId, String tagTypeCode, String tagName, Integer tagSortOrder,
                            boolean isRequired, boolean isMultipleChoice,
                            Integer tagOptionId, String tagOptionName, Integer optionSortOrder) {
    }

    /** admin_game_characteristic: an option the game has, active or not. */
    public record Characteristic(Integer gameId, Integer tagId, String tagName, Integer tagSortOrder,
                                 boolean isTagActive, Integer tagOptionId, String tagOptionName,
                                 Integer optionSortOrder, boolean isOptionActive) {
    }

    /** Count of games per status for the list filters. */
    public record StatusCount(String gameStatusCode, long gameCount) {
    }
}
