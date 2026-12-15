package org.example.boardgame.admin.game.service;

import org.example.boardgame.admin.game.dto.GameEditDataDto;
import org.example.boardgame.admin.game.dto.GameCatalogDto;
import org.example.boardgame.admin.game.dto.GameOverviewDto;
import org.example.boardgame.admin.game.dto.TagGroupDto;
import org.example.boardgame.admin.game.form.GameForm;
import org.example.boardgame.admin.game.model.AdminGame;
import org.example.boardgame.admin.game.model.GameCharacteristic;
import org.example.boardgame.admin.game.model.GameStatusCount;
import org.example.boardgame.admin.game.repository.AdminGameRepository;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Function;

@Service
@Transactional(readOnly = true)
public class GameQueryService {

    static final String ALL = "ALL";
    static final String FIX = "FIX";
    static final List<String> FILTERS = List.of(ALL, "PENDING", "ACTIVE", "INACTIVE", "CLOSED", FIX);

    private final AdminGameRepository games;

    public GameQueryService(AdminGameRepository games) {
        this.games = games;
    }

    public GameCatalogDto catalog(String status, String search) {
        String filter = FILTERS.contains(status) ? status : ALL;
        List<AdminGame> found = games.findAll(ALL.equals(filter) ? null : filter, search);
        return new GameCatalogDto(found, filter, FILTERS, countsByFilter(), search);
    }

    public GameOverviewDto overview(int gameId) {
        AdminGame game = games.getById(gameId);
        List<GameCharacteristic> characteristics = games.findCharacteristics(gameId);
        Map<Integer, List<Integer>> selected = TagGroupDto.selectedByTag(characteristics);
        return new GameOverviewDto(game, games.findPhotos(gameId),
                tagGroups(tagId -> selected.getOrDefault(tagId, List.of())), inactive(characteristics));
    }

    public GameForm formOf(int gameId) {
        return GameForm.of(games.getById(gameId), games.findCharacteristics(gameId));
    }

    public GameEditDataDto editData(Integer gameId, GameForm form) {
        List<TagGroupDto> tagGroups = tagGroups(form::selectedOptions);
        if (gameId == null) {
            return GameEditDataDto.newGame(tagGroups);
        }
        return new GameEditDataDto(games.getById(gameId), games.findPhotos(gameId), games.findUnits(gameId), tagGroups);
    }

    public boolean isClosed(int gameId) {
        return games.getById(gameId).closed();
    }

    private List<TagGroupDto> tagGroups(Function<Integer, List<Integer>> selected) {
        return TagGroupDto.of(games.findActiveTagOptions(), selected);
    }

    private static List<GameCharacteristic> inactive(List<GameCharacteristic> characteristics) {
        return characteristics.stream().filter(c -> !c.isTagActive() || !c.isOptionActive()).toList();
    }

    private Map<String, Long> countsByFilter() {
        Map<String, Long> counts = new LinkedHashMap<>();
        FILTERS.forEach(filter -> counts.put(filter, 0L));
        games.countByStatus().forEach(count -> addCount(counts, count));
        return counts;
    }

    /** "FIX" games are active games, so they are not counted into "ALL" a second time. */
    private static void addCount(Map<String, Long> counts, GameStatusCount count) {
        counts.merge(count.gameStatusCode(), count.gameCount(), Long::sum);
        if (!FIX.equals(count.gameStatusCode())) {
            counts.merge(ALL, count.gameCount(), Long::sum);
        }
    }
}
