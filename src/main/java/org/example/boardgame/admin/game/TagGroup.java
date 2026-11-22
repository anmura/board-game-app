package org.example.boardgame.admin.game;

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

    /** Groups the active tag options; {@code selected} tells which option ids the game has. */
    public static List<TagGroup> of(Collection<GameRows.TagOption> tagOptions, Function<Integer, List<Integer>> selected) {
        Map<Integer, List<GameRows.TagOption>> byTag = new LinkedHashMap<>();
        for (GameRows.TagOption o : tagOptions) {
            byTag.computeIfAbsent(o.tagId(), k -> new ArrayList<>()).add(o);
        }
        List<TagGroup> groups = new ArrayList<>();
        for (List<GameRows.TagOption> options : byTag.values()) {
            GameRows.TagOption first = options.get(0);
            List<Integer> chosen = selected.apply(first.tagId());
            groups.add(new TagGroup(first.tagId(), first.tagName(), first.isRequired(), first.isMultipleChoice(),
                    options.stream()
                            .map(o -> new Option(o.tagOptionId(), o.tagOptionName(), chosen.contains(o.tagOptionId())))
                            .toList()));
        }
        return groups;
    }
}
