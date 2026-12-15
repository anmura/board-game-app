package org.example.boardgame.admin.game.repository;

import org.example.boardgame.admin.game.dto.GameDetailsDto;
import org.example.boardgame.admin.game.exception.GameNotFoundException;
import org.example.boardgame.admin.game.model.AdminGame;
import org.example.boardgame.admin.game.model.GameCharacteristic;
import org.example.boardgame.admin.game.model.GamePhoto;
import org.example.boardgame.admin.game.model.GameStatusCount;
import org.example.boardgame.admin.game.model.GameUnit;
import org.example.boardgame.admin.game.model.TagOption;
import org.example.boardgame.common.database.DatabaseFunctions;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.time.OffsetDateTime;
import java.util.Collection;
import java.util.List;
import java.util.stream.Collectors;

@Repository
public class AdminGameRepository {

    private final JdbcClient jdbc;
    private final DatabaseFunctions functions;

    public AdminGameRepository(JdbcClient jdbc, DatabaseFunctions functions) {
        this.jdbc = jdbc;
        this.functions = functions;
    }

    public List<AdminGame> findAll(String status, String search) {
        return jdbc.sql("""
                        SELECT * FROM admin_game
                        WHERE (CAST(:status AS TEXT) IS NULL
                               OR (:status = 'FIX' AND game_status_code = 'ACTIVE' AND missing_required_tag_count > 0)
                               OR game_status_code = :status)
                          AND (CAST(:pattern AS TEXT) IS NULL
                               OR lower(game_name) LIKE :pattern OR lower(game_code) LIKE :pattern)
                        ORDER BY lower(game_name), game_code""")
                .param("status", status)
                .param("pattern", likePattern(search))
                .query(AdminGame.class)
                .list();
    }

    public List<GameStatusCount> countByStatus() {
        return jdbc.sql("""
                        SELECT game_status_code, count(*) AS game_count FROM admin_game GROUP BY game_status_code
                        UNION ALL
                        SELECT 'FIX', count(*) FROM admin_game
                        WHERE game_status_code = 'ACTIVE' AND missing_required_tag_count > 0""")
                .query(GameStatusCount.class)
                .list();
    }

    public AdminGame getById(int gameId) {
        return jdbc.sql("SELECT * FROM admin_game WHERE game_id = ?")
                .param(gameId)
                .query(AdminGame.class)
                .optional()
                .orElseThrow(() -> new GameNotFoundException(gameId));
    }

    public List<GamePhoto> findPhotos(int gameId) {
        return findByGame("SELECT * FROM admin_game_photo WHERE game_id = ? ORDER BY sort_order",
                gameId, GamePhoto.class);
    }

    public List<GameUnit> findUnits(int gameId) {
        return findByGame("SELECT * FROM admin_game_unit WHERE game_id = ? ORDER BY lower(inventory_number)",
                gameId, GameUnit.class);
    }

    public List<GameCharacteristic> findCharacteristics(int gameId) {
        return findByGame("""
                        SELECT * FROM admin_game_characteristic WHERE game_id = ?
                        ORDER BY tag_sort_order, tag_id, option_sort_order, tag_option_id""",
                gameId, GameCharacteristic.class);
    }

    public List<TagOption> findActiveTagOptions() {
        return jdbc.sql("SELECT * FROM admin_tag_option ORDER BY tag_sort_order, tag_id, option_sort_order, tag_option_id")
                .query(TagOption.class)
                .list();
    }

    public int register(GameDetailsDto game, int adminId) {
        return functions.call("SELECT f_register_game(?, ?, ?, ?, CAST(? AS SMALLINT), ?)",
                game.code(), game.name(), game.description(), game.dailyPrice(), game.releaseYear(), adminId);
    }

    public boolean update(int gameId, OffsetDateTime updatedAt, GameDetailsDto game, int adminId) {
        return functions.call("SELECT f_update_game(?, ?, ?, ?, ?, ?, CAST(? AS SMALLINT), ?)", gameId, updatedAt,
                game.code(), game.name(), game.description(), game.dailyPrice(), game.releaseYear(), adminId) != null;
    }

    public void activate(int gameId, int adminId) {
        functions.call("SELECT f_activate_game(?, ?)", gameId, adminId);
    }

    public void deactivate(int gameId, int adminId) {
        functions.call("SELECT f_deactivate_game(?, ?)", gameId, adminId);
    }

    /** Returns false when the game was not locked because its edit form is already open (or the game is missing). */
    public boolean lockForEdit(int gameId, int adminId) {
        return functions.call("SELECT f_lock_game_for_edit(?, ?)", gameId, adminId) != null;
    }

    public void unlockForEdit(int gameId, int adminId) {
        functions.call("SELECT f_unlock_game_for_edit(?, ?)", gameId, adminId);
    }

    public void end(int gameId, int adminId) {
        functions.call("SELECT f_end_game(?, ?)", gameId, adminId);
    }

    public void addPhoto(int gameId, String imageUrl, String caption, int sortOrder, int adminId) {
        functions.call("SELECT f_add_game_photo(?, ?, ?, CAST(? AS SMALLINT), ?)",
                gameId, imageUrl, caption, sortOrder, adminId);
    }

    public void changePhoto(int gameId, int gamePhotoId, String imageUrl, String caption, int adminId) {
        functions.call("SELECT f_change_game_photo(?, ?, ?, ?, ?)", gamePhotoId, gameId, imageUrl, caption, adminId);
    }

    public void removePhoto(int gameId, int gamePhotoId, int adminId) {
        functions.call("SELECT f_remove_game_photo(?, ?, ?)", gamePhotoId, gameId, adminId);
    }

    public void setPhotoOrder(int gameId, List<Integer> photoIds, int adminId) {
        functions.call("SELECT f_set_game_photo_order(?, CAST(? AS INTEGER[]), ?)", gameId, toArray(photoIds), adminId);
    }

    public void setTagOptions(int gameId, int tagId, Collection<Integer> optionIds, int adminId) {
        functions.call("SELECT f_set_game_tag_options(?, ?, CAST(? AS INTEGER[]), ?)",
                gameId, tagId, toArray(optionIds), adminId);
    }

    public void addUnit(int gameId, String inventoryNumber, String conditionNote, int adminId) {
        functions.call("SELECT f_add_game_unit(?, ?, ?, ?)", gameId, inventoryNumber, conditionNote, adminId);
    }

    private <T> List<T> findByGame(String sql, int gameId, Class<T> rowType) {
        return jdbc.sql(sql).param(gameId).query(rowType).list();
    }

    private static String likePattern(String search) {
        return search == null || search.isBlank() ? null : "%" + search.trim().toLowerCase() + "%";
    }

    private static String toArray(Collection<Integer> ids) {
        return ids.stream().map(String::valueOf).collect(Collectors.joining(",", "{", "}"));
    }
}
