package org.example.boardgame.admin.game.model;

public record TagOption(Integer tagId, String tagTypeCode, String tagName, Integer tagSortOrder,
                        boolean isRequired, boolean isMultipleChoice,
                        Integer tagOptionId, String tagOptionName, Integer optionSortOrder) {
}
