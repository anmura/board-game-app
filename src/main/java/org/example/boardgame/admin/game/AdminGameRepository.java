package org.example.boardgame.admin.game;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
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

    public Optional<AdminGame> findById(int gameId) {
        return jdbc.sql("SELECT * FROM admin_game WHERE game_id = ?")
                .param(gameId)
                .query(AdminGame.class)
                .optional();
    }

    public List<GameRows.Photo> findPhotos(int gameId) {
        return jdbc.sql("SELECT * FROM admin_game_photo WHERE game_id = ? ORDER BY sort_order")
                .param(gameId)
                .query(GameRows.Photo.class)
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

    public int register(String code, String name, String description, BigDecimal dailyPrice, Integer releaseYear,
                        int adminId) {
        return jdbc.sql("SELECT f_register_game(?, ?, ?, ?, CAST(? AS SMALLINT), ?)")
                .params(code, name, description, dailyPrice, releaseYear, adminId)
                .query(Integer.class)
                .single();
    }

    /** @return false when the game was changed after {@code updatedAt} (or no longer exists) */
    public boolean update(int gameId, OffsetDateTime updatedAt, String code, String name, String description,
                          BigDecimal dailyPrice, Integer releaseYear, int adminId) {
        List<Integer> ids = jdbc.sql("SELECT f_update_game(?, ?, ?, ?, ?, ?, CAST(? AS SMALLINT), ?)")
                .params(gameId, updatedAt, code, name, description, dailyPrice, releaseYear, adminId)
                .query(Integer.class)
                .list();
        return !ids.isEmpty() && ids.get(0) != null;
    }

    /** OP2: the activation preconditions are checked by triggers, which raise an error when one fails. */
    public void activate(int gameId, int adminId) {
        jdbc.sql("SELECT f_activate_game(?, ?)")
                .params(gameId, adminId)
                .query(Integer.class)
                .list();
    }

    public void addPhoto(int gameId, String imageUrl, String caption, int sortOrder, int adminId) {
        jdbc.sql("SELECT f_add_game_photo(?, ?, ?, CAST(? AS SMALLINT), ?)")
                .params(gameId, imageUrl, caption, sortOrder, adminId)
                .query(Integer.class)
                .single();
    }

    /** OP11: renumbers the game's photos 1, 2, 3 ... in the given order; the first is the cover. */
    public void setPhotoOrder(int gameId, List<Integer> photoIds, int adminId) {
        String array = photoIds.stream().map(String::valueOf).collect(Collectors.joining(",", "{", "}"));
        jdbc.sql("SELECT f_set_game_photo_order(?, CAST(? AS INTEGER[]), ?)")
                .params(gameId, array, adminId)
                .query(Integer.class)
                .list();
    }

    public void removePhoto(int gameId, int gamePhotoId, int adminId) {
        jdbc.sql("SELECT f_remove_game_photo(?, ?, ?)")
                .params(gamePhotoId, gameId, adminId)
                .query(Integer.class)
                .list();
    }

    public void setTagOptions(int gameId, int tagId, Collection<Integer> optionIds, int adminId) {
        String array = optionIds.stream().map(String::valueOf).collect(Collectors.joining(",", "{", "}"));
        jdbc.sql("SELECT f_set_game_tag_options(?, ?, CAST(? AS INTEGER[]), ?)")
                .params(gameId, tagId, array, adminId)
                .query(Integer.class)
                .list();
    }
}
