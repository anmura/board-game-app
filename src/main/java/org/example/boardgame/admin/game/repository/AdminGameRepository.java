package org.example.boardgame.admin.game.repository;

import org.example.boardgame.admin.game.dto.GameDetails;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.time.OffsetDateTime;
import java.util.Collection;
import java.util.List;
import java.util.stream.Collectors;

/**
 * Reads games through the admin views and changes them only through the operation functions
 * (OP6-OP10); the application role has no rights on the base tables.
 */
@Repository
public class AdminGameRepository {

    private final JdbcClient jdbc;

    public AdminGameRepository(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    /**
     * @param status a game status code, "FIX" for active games with missing required tags, or null for all
     * @param search part of the name or code, or null
     */
    public List<AdminGame> findAll(String status, String search) {
        String pattern = search == null || search.isBlank() ? null : "%" + search.trim().toLowerCase() + "%";
        return jdbc.sql("""
                        SELECT * FROM admin_game
                        WHERE (CAST(:status AS TEXT) IS NULL
                               OR (:status = 'FIX' AND game_status_code = 'ACTIVE' AND missing_required_tag_count > 0)
                               OR game_status_code = :status)
                          AND (CAST(:pattern AS TEXT) IS NULL
                               OR lower(game_name) LIKE :pattern OR lower(game_code) LIKE :pattern)
                        ORDER BY lower(game_name), game_code""")
                .param("status", status)
                .param("pattern", pattern)
                .query(AdminGame.class)
                .list();
    }

    public List<GameRows.StatusCount> countByStatus() {
        return jdbc.sql("""
                        SELECT game_status_code, count(*) AS game_count FROM admin_game GROUP BY game_status_code
                        UNION ALL
                        SELECT 'FIX', count(*) FROM admin_game
                        WHERE game_status_code = 'ACTIVE' AND missing_required_tag_count > 0""")
                .query(GameRows.StatusCount.class)
                .list();
    }

    /** @throws GameNotFoundException when there is no such game */
    public AdminGame getById(int gameId) {
        return jdbc.sql("SELECT * FROM admin_game WHERE game_id = ?")
                .param(gameId)
                .query(AdminGame.class)
                .optional()
                .orElseThrow(GameNotFoundException::new);
    }

    public List<GameRows.Photo> findPhotos(int gameId) {
        return jdbc.sql("SELECT * FROM admin_game_photo WHERE game_id = ? ORDER BY sort_order")
                .param(gameId)
                .query(GameRows.Photo.class)
                .list();
    }

    public List<GameRows.Unit> findUnits(int gameId) {
        return jdbc.sql("SELECT * FROM admin_game_unit WHERE game_id = ? ORDER BY lower(inventory_number)")
                .param(gameId)
                .query(GameRows.Unit.class)
                .list();
    }

    public List<GameRows.TagOption> findActiveTagOptions() {
        return jdbc.sql("SELECT * FROM admin_tag_option ORDER BY tag_sort_order, tag_id, option_sort_order, tag_option_id")
                .query(GameRows.TagOption.class)
                .list();
    }

    public List<GameRows.Characteristic> findCharacteristics(int gameId) {
        return jdbc.sql("""
                        SELECT * FROM admin_game_characteristic WHERE game_id = ?
                        ORDER BY tag_sort_order, tag_id, option_sort_order, tag_option_id""")
                .param(gameId)
                .query(GameRows.Characteristic.class)
                .list();
    }

    /** OP6: the new game is pending. */
    public int register(GameDetails game, int adminId) {
        return jdbc.sql("SELECT f_register_game(?, ?, ?, ?, CAST(? AS SMALLINT), ?)")
                .params(game.code(), game.name(), game.description(), game.dailyPrice(), game.releaseYear(), adminId)
                .query(Integer.class)
                .single();
    }

    /** @return false when the game was changed after {@code updatedAt} (or no longer exists) */
    public boolean update(int gameId, OffsetDateTime updatedAt, GameDetails game, int adminId) {
        List<Integer> ids = call("SELECT f_update_game(?, ?, ?, ?, ?, ?, CAST(? AS SMALLINT), ?)", gameId, updatedAt,
                game.code(), game.name(), game.description(), game.dailyPrice(), game.releaseYear(), adminId);
        return !ids.isEmpty() && ids.get(0) != null;
    }

    /** OP2: the activation preconditions are checked by triggers, which raise an error when one fails. */
    public void activate(int gameId, int adminId) {
        call("SELECT f_activate_game(?, ?)", gameId, adminId);
    }

    /** OP3: the preconditions (status, no future bookings) are checked by triggers. */
    public void deactivate(int gameId, int adminId) {
        call("SELECT f_deactivate_game(?, ?)", gameId, adminId);
    }

    /**
     * Runs the deferred tag rule (an active game keeps an option of every required tag) now instead of
     * at commit, so a violation reaches the form as an ordinary database error.
     */
    public void checkRequiredTags() {
        jdbc.sql("SET CONSTRAINTS trg_game_characteristic_required_tag IMMEDIATE").update();
    }

    public void addPhoto(int gameId, String imageUrl, String caption, int sortOrder, int adminId) {
        call("SELECT f_add_game_photo(?, ?, ?, CAST(? AS SMALLINT), ?)", gameId, imageUrl, caption, sortOrder, adminId);
    }

    /** OP11: renumbers the game's photos 1, 2, 3 ... in the given order; the first is the cover. */
    public void setPhotoOrder(int gameId, List<Integer> photoIds, int adminId) {
        call("SELECT f_set_game_photo_order(?, CAST(? AS INTEGER[]), ?)", gameId, toArray(photoIds), adminId);
    }

    /** OP12: the new unit is active, so it can be booked and lets the game be activated. */
    public void addUnit(int gameId, String inventoryNumber, String conditionNote, int adminId) {
        call("SELECT f_add_game_unit(?, ?, ?, ?)", gameId, inventoryNumber, conditionNote, adminId);
    }

    public void removePhoto(int gameId, int gamePhotoId, int adminId) {
        call("SELECT f_remove_game_photo(?, ?, ?)", gamePhotoId, gameId, adminId);
    }

    public void setTagOptions(int gameId, int tagId, Collection<Integer> optionIds, int adminId) {
        call("SELECT f_set_game_tag_options(?, ?, CAST(? AS INTEGER[]), ?)", gameId, tagId, toArray(optionIds), adminId);
    }

    /** Calls an operation function; they all return the changed row's id (or nothing). */
    private List<Integer> call(String sql, Object... params) {
        return jdbc.sql(sql).params(params).query(Integer.class).list();
    }

    /** An INTEGER[] literal such as {3,1,2}. */
    private static String toArray(Collection<Integer> ids) {
        return ids.stream().map(String::valueOf).collect(Collectors.joining(",", "{", "}"));
    }
}
