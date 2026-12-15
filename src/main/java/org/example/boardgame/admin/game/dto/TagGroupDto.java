package org.example.boardgame.admin.game.dto;

import org.example.boardgame.admin.game.model.GameCharacteristic;
import org.example.boardgame.admin.game.model.TagOption;

import java.util.ArrayList;
import java.util.Collection;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Function;

public record TagGroupDto(Integer tagId, String name, boolean required, boolean multiple, List<Option> options) {

    public record Option(Integer id, String name, boolean selected) {
    }

    public boolean missing() {
        return required && options.stream().noneMatch(Option::selected);
    }

    public List<Option> selectedOptions() {
        return options.stream().filter(Option::selected).toList();
    }

    public static List<TagGroupDto> of(Collection<TagOption> tagOptions,
                                    Function<Integer, List<Integer>> selected) {
        return byTag(tagOptions).values().stream()
                .map(options -> of(options, selected.apply(options.get(0).tagId())))
                .toList();
    }

    public static Map<Integer, List<Integer>> selectedByTag(Collection<GameCharacteristic> characteristics) {
        Map<Integer, List<Integer>> selected = new LinkedHashMap<>();
        characteristics.forEach(c -> selected.computeIfAbsent(c.tagId(), k -> new ArrayList<>()).add(c.tagOptionId()));
        return selected;
    }

    private static TagGroupDto of(List<TagOption> options, List<Integer> chosen) {
        TagOption tag = options.get(0);
        List<Option> items = options.stream()
                .map(o -> new Option(o.tagOptionId(), o.tagOptionName(), chosen.contains(o.tagOptionId())))
                .toList();
        return new TagGroupDto(tag.tagId(), tag.tagName(), tag.isRequired(), tag.isMultipleChoice(), items);
    }

    private static Map<Integer, List<TagOption>> byTag(Collection<TagOption> tagOptions) {
        Map<Integer, List<TagOption>> byTag = new LinkedHashMap<>();
        tagOptions.forEach(o -> byTag.computeIfAbsent(o.tagId(), k -> new ArrayList<>()).add(o));
        return byTag;
    }
}
