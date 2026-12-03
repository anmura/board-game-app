package org.example.boardgame.admin.game.dto;

import org.example.boardgame.admin.game.repository.GameRows;

import java.util.ArrayList;
import java.util.Collection;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Function;

/** One tag with its options, as shown in the game form and the game view. */
public record TagGroup(Integer tagId, String name, boolean required, boolean multiple, List<Option> options) {

    public record Option(Integer id, String name, boolean selected) {
    }

    public boolean missing() {
        return required && options.stream().noneMatch(Option::selected);
    }

    public List<Option> selectedOptions() {
        return options.stream().filter(Option::selected).toList();
    }

    /** Groups the active tag options; {@code selected} tells which option ids the game has for a tag id. */
    public static List<TagGroup> of(Collection<GameRows.TagOption> tagOptions,
                                    Function<Integer, List<Integer>> selected) {
        return byTag(tagOptions).values().stream()
                .map(options -> of(options, selected.apply(options.get(0).tagId())))
                .toList();
    }

    /** Option ids of the game's characteristics per tag id. */
    public static Map<Integer, List<Integer>> selectedByTag(Collection<GameRows.Characteristic> characteristics) {
        Map<Integer, List<Integer>> selected = new LinkedHashMap<>();
        characteristics.forEach(c -> selected.computeIfAbsent(c.tagId(), k -> new ArrayList<>()).add(c.tagOptionId()));
        return selected;
    }

    private static TagGroup of(List<GameRows.TagOption> options, List<Integer> chosen) {
        GameRows.TagOption tag = options.get(0);
        List<Option> items = options.stream()
                .map(o -> new Option(o.tagOptionId(), o.tagOptionName(), chosen.contains(o.tagOptionId())))
                .toList();
        return new TagGroup(tag.tagId(), tag.tagName(), tag.isRequired(), tag.isMultipleChoice(), items);
    }

    private static Map<Integer, List<GameRows.TagOption>> byTag(Collection<GameRows.TagOption> tagOptions) {
        Map<Integer, List<GameRows.TagOption>> byTag = new LinkedHashMap<>();
        tagOptions.forEach(o -> byTag.computeIfAbsent(o.tagId(), k -> new ArrayList<>()).add(o));
        return byTag;
    }
}
