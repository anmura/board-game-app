package org.example.boardgame.admin.game.service;

import org.example.boardgame.admin.game.dto.GameFormPage;
import org.example.boardgame.admin.game.dto.GameListPage;
import org.example.boardgame.admin.game.dto.GameViewPage;
import org.example.boardgame.admin.game.dto.TagGroup;
import org.example.boardgame.admin.game.form.GameForm;
import org.example.boardgame.admin.game.repository.AdminGame;
import org.example.boardgame.admin.game.repository.AdminGameRepository;
import org.example.boardgame.admin.game.repository.GameRows;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Function;

/** Collects what the administrator's game pages show. */
@Service
@Transactional(readOnly = true)
public class GamePageService {

    static final String ALL = "ALL";
    static final String FIX = "FIX";
    /** Filters of the games list: all games, a status, or active games with missing required tags. */
    static final List<String> FILTERS = List.of(ALL, "PENDING", "ACTIVE", "INACTIVE", "CLOSED", FIX);

    private final AdminGameRepository games;

    public GamePageService(AdminGameRepository games) {
        this.games = games;
    }

    /** @param status a filter from {@link #FILTERS}; anything else shows all games */
    public GameListPage list(String status, String search) {
        String filter = FILTERS.contains(status) ? status : ALL;
        List<AdminGame> found = games.findAll(ALL.equals(filter) ? null : filter, search);
        return new GameListPage(found, filter, FILTERS, countsByFilter(), search);
    }

    public GameViewPage view(int gameId) {
        AdminGame game = games.getById(gameId);
        List<GameRows.Characteristic> characteristics = games.findCharacteristics(gameId);
        Map<Integer, List<Integer>> selected = TagGroup.selectedByTag(characteristics);
        return new GameViewPage(game, games.findPhotos(gameId),
                tagGroups(tagId -> selected.getOrDefault(tagId, List.of())), inactive(characteristics));
    }

    /** The form filled with the game's current data. */
    public GameForm formOf(int gameId) {
        return GameForm.of(games.getById(gameId), games.findCharacteristics(gameId));
    }

    /** @param gameId null for a new game */
    public GameFormPage formPage(Integer gameId, GameForm form) {
        List<TagGroup> tagGroups = tagGroups(form::selectedOptions);
        if (gameId == null) {
            return GameFormPage.newGame(tagGroups);
        }
        return new GameFormPage(games.getById(gameId), games.findPhotos(gameId), games.findUnits(gameId), tagGroups);
    }

    /** A closed game is kept only for history and cannot be edited. */
    public boolean isClosed(int gameId) {
        return games.getById(gameId).closed();
    }

    private List<TagGroup> tagGroups(Function<Integer, List<Integer>> selected) {
        return TagGroup.of(games.findActiveTagOptions(), selected);
    }

    /** Options the game still has although the option or its tag has been deactivated. */
    private static List<GameRows.Characteristic> inactive(List<GameRows.Characteristic> characteristics) {
        return characteristics.stream().filter(c -> !c.isTagActive() || !c.isOptionActive()).toList();
    }

    private Map<String, Long> countsByFilter() {
        Map<String, Long> counts = new LinkedHashMap<>();
        FILTERS.forEach(filter -> counts.put(filter, 0L));
        games.countByStatus().forEach(count -> addCount(counts, count));
        return counts;
    }

    /** "FIX" games are active games, so they are not counted into "ALL" a second time. */
    private static void addCount(Map<String, Long> counts, GameRows.StatusCount count) {
        counts.merge(count.gameStatusCode(), count.gameCount(), Long::sum);
        if (!FIX.equals(count.gameStatusCode())) {
            counts.merge(ALL, count.gameCount(), Long::sum);
        }
    }
}
