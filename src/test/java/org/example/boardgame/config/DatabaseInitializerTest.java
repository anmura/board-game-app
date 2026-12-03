package org.example.boardgame.config;

import io.zonky.test.db.postgres.embedded.EmbeddedPostgres;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Disabled;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.core.io.support.PathMatchingResourcePatternResolver;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.DriverManagerDataSource;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.transaction.annotation.Transactional;

import java.io.IOException;
import java.math.BigDecimal;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.Properties;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

@SpringBootTest
class DatabaseInitializerTest {

    private static final EmbeddedPostgres postgres = start();

    @Autowired
    JdbcTemplate jdbcTemplate;

    @DynamicPropertySource
    static void datasource(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", DatabaseInitializerTest::url);
        registry.add("spring.datasource.username", () -> "postgres");
        registry.add("spring.datasource.password", () -> "postgres");
        // A developer's .env must not make the tests connect to apex2
        registry.add("app.database.external-data.enabled", () -> "false");
        registry.add("app.database.app-user.username", () -> "");
    }

    @AfterAll
    static void stop() throws IOException {
        postgres.close();
    }

    @Test
    void createsDatabaseAndRunsScripts() {
        assertThat(jdbcTemplate.queryForObject("SELECT current_database()", String.class)).isEqualTo("board_game_test");
        assertThat(jdbcTemplate.queryForObject("SELECT count(*) FROM user_role", Integer.class)).isPositive();
        assertThat(jdbcTemplate.queryForObject(
                "SELECT count(*) FROM pg_proc WHERE proname = 'f_is_app_user_authenticated'", Integer.class)).isEqualTo(1);
    }

    @Test
    void skipsExistingDatabase() {
        int roles = jdbcTemplate.queryForObject("SELECT count(*) FROM user_role", Integer.class);

        initializer(url()).initialize();

        assertThat(jdbcTemplate.queryForObject("SELECT count(*) FROM user_role", Integer.class)).isEqualTo(roles);
    }

    @Test
    void runsScriptsOnExistingEmptyDatabase() {
        jdbcTemplate.execute("CREATE DATABASE existing_empty");
        String existingUrl = postgres.getJdbcUrl("postgres", "existing_empty");

        initializer(existingUrl).initialize();

        JdbcTemplate existing = new JdbcTemplate(new DriverManagerDataSource(existingUrl, "postgres", "postgres"));
        assertThat(existing.queryForObject("SELECT count(*) FROM user_role", Integer.class)).isPositive();
    }

    @Test
    void catalogViewsShowOnlyBookableGames() {
        assertThat(jdbcTemplate.queryForList("SELECT game_code FROM catalog_game", String.class))
                .containsExactlyInAnyOrder("CATAN", "CARC", "TTR-EU", "DIXIT", "CODENAMES", "PANDEMIC",
                        "7WONDERS", "AZUL", "ALIAS");
        assertThat(jdbcTemplate.queryForObject(
                "SELECT count(*) FROM game_daily_availability WHERE free_unit_count > total_unit_count", Integer.class))
                .isZero();
        assertThat(jdbcTemplate.queryForList(
                "SELECT game_code FROM game_missing_required_tag", String.class)).contains("TFM");
        assertThat(jdbcTemplate.queryForObject("SELECT count(*) FROM overdue_booking", Integer.class)).isEqualTo(1);
    }

    @Test
    @Disabled("Broneeringute FAS: trigerid ja f_submit_booking on välja kommenteeritud (07_booking_rules.sql, 03_triggers.sql)")
    void submitBookingAssignsUnitsAndPrices() {
        Integer bookingId = jdbcTemplate.queryForObject("""
                SELECT f_submit_booking(booking_id, app_user_id)
                FROM booking INNER JOIN app_user USING (app_user_id)
                WHERE email = 'liis.mets@gmail.com' AND booking_status_code = 'DRAFT'""", Integer.class);

        assertThat(jdbcTemplate.queryForObject(
                "SELECT booking_status_code FROM booking WHERE booking_id = ?", String.class, bookingId))
                .isEqualTo("SUBMITTED");
        assertThat(jdbcTemplate.queryForObject("""
                SELECT count(*) FROM booking_line
                WHERE booking_id = ? AND game_unit_id IS NOT NULL AND daily_price IS NOT NULL""", Integer.class, bookingId))
                .isEqualTo(2);
    }

    @Test
    @Disabled("Broneeringute FAS: trigerid ja f_submit_booking on välja kommenteeritud (07_booking_rules.sql, 03_triggers.sql)")
    void submitBookingFailsWhenUnitIsAlreadyBooked() {
        // Karl's abandoned cart gets a Catan box that Liis has already booked for these days.
        jdbcTemplate.update("""
                UPDATE booking SET rental_start = CURRENT_DATE + 5, rental_end = CURRENT_DATE + 6
                WHERE booking_status_code = 'DRAFT'
                  AND app_user_id = (SELECT app_user_id FROM app_user WHERE email = 'karl.saar@gmail.com')""");
        jdbcTemplate.update("""
                INSERT INTO booking_line (booking_id, game_unit_id)
                SELECT booking_id, (SELECT game_unit_id FROM game_unit WHERE inventory_number = 'CATAN-001')
                FROM booking
                WHERE booking_status_code = 'DRAFT'
                  AND app_user_id = (SELECT app_user_id FROM app_user WHERE email = 'karl.saar@gmail.com')""");

        assertThatThrownBy(() -> jdbcTemplate.queryForObject("""
                SELECT f_submit_booking(booking_id, app_user_id)
                FROM booking INNER JOIN app_user USING (app_user_id)
                WHERE email = 'karl.saar@gmail.com' AND booking_status_code = 'DRAFT'""", Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23P01"));
    }

    @Test
    void unitNoteIsUniquePerUnitAndTime() {
        assertThatThrownBy(() -> jdbcTemplate.update("""
                INSERT INTO game_unit_note (game_unit_id, game_unit_note_type_code, game_unit_note_description, created_at)
                SELECT game_unit_id, game_unit_note_type_code, 'Kordus', created_at
                FROM game_unit_note
                FETCH FIRST 1 ROW ONLY"""))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23505"));
    }

    @Test
    void moneyColumnsRejectNaN() {
        assertThatThrownBy(() -> jdbcTemplate.update("UPDATE game SET daily_price = 'NaN' WHERE game_code = 'CARC'"))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"))
                .hasMessageContaining("chk_daily_price_amount_not_nan");
        assertThatThrownBy(() -> jdbcTemplate.update(
                "UPDATE booking SET total_price = 'NaN' WHERE booking_status_code = 'RETURNED'"))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"))
                .hasMessageContaining("chk_money_amount_not_nan");
    }

    @Test
    void phoneNeedsDigits() {
        assertThatThrownBy(() -> jdbcTemplate.update(
                "UPDATE app_user SET phone = '       ' WHERE email = 'liis.mets@gmail.com'"))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
    }

    @Test
    void activatingGameRequiresActiveUnit() {
        // Terraforming Mars has tags and a photo but no units yet.
        assertThatThrownBy(() -> jdbcTemplate.queryForObject(
                "SELECT f_activate_game(game_id, updated_by_app_user_id) FROM game WHERE game_code = 'TFM'", Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"))
                .hasMessageContaining("aktiivne eksemplar");
    }

    @Test
    void gameWithFutureBookingCannotBeDeactivatedOrEnded() {
        // Liis has a confirmed booking for two Catan boxes starting in five days.
        assertThatThrownBy(() -> jdbcTemplate.queryForObject(
                "SELECT f_deactivate_game(game_id, updated_by_app_user_id) FROM game WHERE game_code = 'CATAN'", Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"))
                .hasMessageContaining("broneeringuid");
        assertThatThrownBy(() -> jdbcTemplate.queryForObject(
                "SELECT f_end_game(game_id, updated_by_app_user_id) FROM game WHERE game_code = 'CATAN'", Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
    }

    @Test
    @Transactional
    void endingGameClosesUnitsAndFreezesGame() {
        jdbcTemplate.queryForObject(
                "SELECT f_end_game(game_id, updated_by_app_user_id) FROM game WHERE game_code = 'MONOPOLY'", Integer.class);

        assertThat(jdbcTemplate.queryForList("""
                SELECT DISTINCT game_unit.game_unit_status_code
                FROM game_unit INNER JOIN game USING (game_id)
                WHERE game.game_code = 'MONOPOLY'""", String.class)).containsExactly("CLOSED");
        jdbcTemplate.execute("SAVEPOINT before_edit");
        assertThatThrownBy(() -> jdbcTemplate.update("UPDATE game SET game_name = 'Uus' WHERE game_code = 'MONOPOLY'"))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
        jdbcTemplate.execute("ROLLBACK TO SAVEPOINT before_edit");
        assertThatThrownBy(() -> jdbcTemplate.update("""
                UPDATE game_unit SET game_unit_status_code = 'ACTIVE'
                WHERE inventory_number = 'MONOPOLY-001'"""))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
    }

    @Test
    void gameIsOnlySoftDeletedAndCodeChangesOnlyWhilePending() {
        assertThatThrownBy(() -> jdbcTemplate.update("DELETE FROM game WHERE game_code = 'TFM'"))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
        assertThatThrownBy(() -> jdbcTemplate.update("UPDATE game SET game_code = 'CATAN-2' WHERE game_code = 'CATAN'"))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
    }

    private static final String MARI = "(SELECT app_user_id FROM app_user WHERE email = 'mari.tamm@lauamang.ee')";
    private static final String LIIS = "(SELECT app_user_id FROM app_user WHERE email = 'liis.mets@gmail.com')";

    @Test
    @Transactional
    void adminRegistersAndEditsPendingGame() {
        Integer id = jdbcTemplate.queryForObject(
                "SELECT f_register_game('Wingspan-EE', 'Tiivad EE', NULL, 4.50, 2019::SMALLINT, " + MARI + ")", Integer.class);
        assertThat(jdbcTemplate.queryForObject("SELECT game_status_code FROM admin_game WHERE game_id = ?", String.class, id))
                .isEqualTo("PENDING");
        // Code is unique case-insensitively
        jdbcTemplate.execute("SAVEPOINT before_duplicate");
        assertThatThrownBy(() -> jdbcTemplate.queryForObject(
                "SELECT f_register_game('wingspan-ee', 'X', NULL, 1, NULL, " + MARI + ")", Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23505"));
        jdbcTemplate.execute("ROLLBACK TO SAVEPOINT before_duplicate");

        jdbcTemplate.queryForObject("SELECT f_add_game_photo(?, 'https://pildid.lauamang.ee/tiivad.jpg', 'Karp', 1::SMALLINT, "
                + MARI + ")", Integer.class, id);
        jdbcTemplate.queryForObject("""
                SELECT f_set_game_tag_options(?, tag_id, ARRAY(SELECT tag_option_id FROM admin_tag_option o
                                                             WHERE o.tag_id = t.tag_id AND tag_option_name = 'Keskmine'), """
                + MARI + ") FROM tag t WHERE tag_name = 'Raskusaste'", Integer.class, id);
        assertThat(jdbcTemplate.queryForList("SELECT tag_option_name FROM admin_game_characteristic WHERE game_id = ?",
                String.class, id)).containsExactly("Keskmine");
        assertThat(jdbcTemplate.queryForObject("SELECT photo_count FROM admin_game WHERE game_id = ?", Long.class, id))
                .isEqualTo(1L);

        Object updatedAt = jdbcTemplate.queryForObject("SELECT updated_at FROM admin_game WHERE game_id = ?",
                java.time.OffsetDateTime.class, id);
        assertThat(jdbcTemplate.queryForObject("SELECT f_update_game(?, ?, 'WINGSPAN-EE', 'Tiivad', 'Lindude mäng', 5, NULL, "
                + MARI + ")", Integer.class, id, updatedAt)).isEqualTo(id);
        // The form was opened before the change above: optimistic locking refuses the second save
        assertThat(jdbcTemplate.queryForObject("SELECT f_update_game(?, ?, 'WINGSPAN-EE', 'Vana', NULL, 5, NULL, "
                + MARI + ")", Integer.class, id, java.time.OffsetDateTime.parse("2025-01-01T00:00:00Z"))).isNull();
        assertThat(jdbcTemplate.queryForObject("SELECT game_name FROM admin_game WHERE game_id = ?", String.class, id))
                .isEqualTo("Tiivad");
    }

    @Test
    @Transactional
    void activeGameKeepsAnOptionOfEveryRequiredTag() {
        String difficulty = "(SELECT tag_id FROM tag WHERE tag_name = 'Raskusaste')";
        String option = "ARRAY(SELECT tag_option_id FROM tag_option WHERE tag_id = " + difficulty
                + " AND tag_option_name = 'Keskmine')";
        // Replacing the value is allowed: the deferred check sees the new option
        jdbcTemplate.queryForObject("SELECT f_set_game_tag_options(game_id, " + difficulty + ", " + option + ", "
                + MARI + ") FROM game WHERE game_code = 'DIXIT'", Integer.class);
        jdbcTemplate.execute("SET CONSTRAINTS trg_game_characteristic_required_tag IMMEDIATE");
        assertThat(jdbcTemplate.queryForList("""
                SELECT tag_option_name FROM admin_game_characteristic
                WHERE game_id = (SELECT game_id FROM game WHERE game_code = 'DIXIT') AND tag_name = 'Raskusaste'""",
                String.class)).containsExactly("Keskmine");

        // An inactive game may lose it
        jdbcTemplate.queryForObject("SELECT f_set_game_tag_options(game_id, " + difficulty + ", '{}', " + MARI
                + ") FROM game WHERE game_code = 'MONOPOLY'", Integer.class);

        jdbcTemplate.execute("SAVEPOINT before_removal");
        assertThatThrownBy(() -> jdbcTemplate.queryForObject("SELECT f_set_game_tag_options(game_id, " + difficulty
                + ", '{}', " + MARI + ") FROM game WHERE game_code = 'DIXIT'", Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"))
                .hasMessageContaining("kohustusliku sildi");
        jdbcTemplate.execute("ROLLBACK TO SAVEPOINT before_removal");
    }

    @Test
    void onlyActiveAdminRegistersPendingGames() {
        assertThatThrownBy(() -> jdbcTemplate.queryForObject(
                "SELECT f_register_game('PLAYER-GAME', 'X', NULL, 1, NULL, " + LIIS + ")", Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"))
                .hasMessageContaining("haldur");
        assertThatThrownBy(() -> jdbcTemplate.update("""
                INSERT INTO game (game_code, game_name, daily_price, game_status_code, created_by_app_user_id, updated_by_app_user_id)
                SELECT 'DIRECT', 'Otse', 1, 'ACTIVE', app_user_id, app_user_id FROM app_user WHERE email = 'mari.tamm@lauamang.ee'"""))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"))
                .hasMessageContaining("ootel");
    }

    @Test
    void closedGameGetsNoPhotosOrTags() {
        assertThatThrownBy(() -> jdbcTemplate.queryForObject(
                "SELECT f_add_game_photo(game_id, 'https://x.ee/a.jpg', NULL, 9::SMALLINT, " + MARI
                + ") FROM game WHERE game_code = 'RISK'", Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
        assertThatThrownBy(() -> jdbcTemplate.queryForObject(
                "SELECT f_set_game_tag_options(game_id, 1, '{}', " + MARI + ") FROM game WHERE game_code = 'RISK'",
                Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
        assertThatThrownBy(() -> jdbcTemplate.queryForObject(
                "SELECT f_add_game_unit(game_id, 'RISK-002', NULL, " + MARI + ") FROM game WHERE game_code = 'RISK'",
                Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
    }

    @Test
    void onlyActiveAdminAddsUnits() {
        assertThatThrownBy(() -> jdbcTemplate.queryForObject(
                "SELECT f_add_game_unit(game_id, 'CARC-009', NULL, " + LIIS + ") FROM game WHERE game_code = 'CARC'",
                Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"))
                .hasMessageContaining("haldur");
    }

    @Test
    @Disabled("Broneeringute FAS: trigerid ja f_submit_booking on välja kommenteeritud (07_booking_rules.sql, 03_triggers.sql)")
    void bookingStatusFollowsStateDiagram() {
        assertThatThrownBy(() -> jdbcTemplate.update(
                "UPDATE booking SET booking_status_code = 'CONFIRMED' WHERE booking_status_code = 'RETURNED'"))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
    }

    @Test
    void everyRaisedExceptionHasFormattedDetail() {
        // Same pattern as the Design Checker query "Missing dynamic values in exception details"
        assertThat(jdbcTemplate.queryForList("""
                SELECT proname FROM pg_proc
                WHERE pronamespace = 'public'::regnamespace
                  AND prolang = (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
                  AND prosrc ~* 'RAISE[[:space:]]+EXCEPTION(?![^;]*\\yDETAIL\\y[^'';]*''[^'']*%)'""",
                String.class)).isEmpty();
    }

    @Test
    void stringConcatenationUsesOneMethod() {
        // Design Checker "Inconsistent usage of string concatenation methods": exactly one of
        // concat()/concat_ws() and || is used in views and routines (format() does not count).
        String definitions = """
                SELECT pg_get_viewdef(oid, TRUE) AS def FROM pg_class
                WHERE relnamespace = 'public'::regnamespace AND relkind IN ('v', 'm')
                UNION ALL
                SELECT pg_get_functiondef(oid) FROM pg_proc
                WHERE pronamespace = 'public'::regnamespace AND prokind <> 'a'""";
        assertThat(jdbcTemplate.queryForObject("SELECT count(*) FROM (" + definitions + ") d "
                + "WHERE def ~* '[[:space:]](concat|concat_ws)[[:space:]]*[(]'", Integer.class)).isPositive();
        assertThat(jdbcTemplate.queryForObject("SELECT count(*) FROM (" + definitions + ") d "
                + "WHERE def ~ '\\|\\|'", Integer.class)).isZero();
        assertThat(jdbcTemplate.queryForObject(
                "SELECT borrower_name FROM overdue_booking", String.class)).isNotBlank();
    }

    @Test
    void sortPositionDomainRejectsZero() {
        assertThat(jdbcTemplate.queryForObject("SELECT 1::sort_position", Integer.class)).isEqualTo(1);
        assertThatThrownBy(() -> jdbcTemplate.queryForObject("SELECT 0::sort_position", Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
        // No column repeats the domain's check (exercise 6: "once and only once")
        assertThat(jdbcTemplate.queryForObject(
                "SELECT count(*) FROM pg_constraint WHERE conname LIKE 'chk_%sort_order%'", Integer.class)).isZero();
    }

    @Test
    void dropDomainsScriptRemovesAllDomainsOnceTablesAreGone() throws Exception {
        jdbcTemplate.execute("CREATE DATABASE domain_drop");
        String dropUrl = postgres.getJdbcUrl("postgres", "domain_drop");
        initializer(dropUrl).initialize();
        JdbcTemplate drop = new JdbcTemplate(new DriverManagerDataSource(dropUrl, "postgres", "postgres"));
        String script = Files.readString(Path.of("sql-tools/drop_domains.sql"));

        // While tables use the domains, the script fails and keeps the data
        assertThatThrownBy(() -> runSimple(dropUrl, script))
                .satisfies(e -> assertThat(((SQLException) e).getSQLState()).isEqualTo("2BP01"));

        drop.execute("""
                DROP TABLE game_unit_note, booking_line, booking, game_unit, game_characteristic, tag_option, tag,
                    game_photo, game, role_assignment, app_user, app_user_status, user_role, game_status, tag_type,
                    game_unit_status, game_unit_note_type, booking_status CASCADE""");
        runSimple(dropUrl, script);
        assertThat(drop.queryForObject(
                "SELECT count(*) FROM pg_type WHERE typtype = 'd' AND typnamespace = 'public'::regnamespace",
                Integer.class)).isZero();
    }

    @Test
    void viewAndRoutineScriptsRunOnFreshDatabase() throws Exception {
        jdbcTemplate.execute("CREATE DATABASE tools_check");
        String url = postgres.getJdbcUrl("postgres", "tools_check");
        initializer(url).initialize();
        JdbcTemplate tools = new JdbcTemplate(new DriverManagerDataSource(url, "postgres", "postgres"));

        // Test scripts: every statement runs, every view has rows, the routine tests change nothing
        runSimple(url, Files.readString(Path.of("sql-tools/test_routines.sql")));
        runSimple(url, Files.readString(Path.of("sql-tools/test_views.sql")));
        assertThat(tools.queryForObject("SELECT count(*) FROM game WHERE game_code = 'GLOOM'", Integer.class)).isZero();
        for (String view : tools.queryForList(
                "SELECT table_name FROM information_schema.views WHERE table_schema = 'public'", String.class)) {
            assertThat(tools.queryForObject("SELECT count(*) FROM " + view, Integer.class)).as(view).isPositive();
        }

        // Drop scripts remove every view and every operation function (trigger functions stay with the triggers)
        runSimple(url, Files.readString(Path.of("sql-tools/drop_views.sql")));
        runSimple(url, Files.readString(Path.of("sql-tools/drop_routines.sql")));
        assertThat(tools.queryForList("SELECT viewname FROM pg_views WHERE schemaname = 'public'", String.class))
                .isEmpty();
        assertThat(tools.queryForList("""
                SELECT proname FROM pg_proc
                WHERE pronamespace = 'public'::regnamespace AND prorettype <> 'trigger'::regtype""", String.class))
                .isEmpty();
    }

    private static void runSimple(String url, String sql) throws SQLException {
        Properties props = new Properties();
        props.setProperty("user", "postgres");
        props.setProperty("password", "postgres");
        props.setProperty("preferQueryMode", "simple");
        try (Connection connection = DriverManager.getConnection(url, props);
             Statement statement = connection.createStatement()) {
            statement.execute(sql);
        }
    }

    @Test
    void passwordHashNeedsBcryptCostOfAtLeastTwelve() {
        assertThat(jdbcTemplate.queryForList(
                "SELECT DISTINCT substr(password_hash, 5, 2) FROM app_user", String.class)).containsExactly("12");
        assertThatThrownBy(() -> jdbcTemplate.update("""
                INSERT INTO app_user (email, given_name, password_hash)
                VALUES ('nork@test.ee', 'Nõrk', extensions.crypt('Parool123', extensions.gen_salt('bf', 10)))"""))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
    }

    @Test
    void authenticationChecksPasswordStatusAndRole() {
        String sql = "SELECT f_is_app_user_authenticated(?, ?, ?)";
        // Mari is an admin and a player, Liis only a player, Peeter is blocked.
        assertThat(jdbcTemplate.queryForObject(sql, Boolean.class, "Mari.Tamm@lauamang.ee", "Parool123", "ADMIN")).isTrue();
        assertThat(jdbcTemplate.queryForObject(sql, Boolean.class, "mari.tamm@lauamang.ee", "Parool123", "PLAYER")).isTrue();
        assertThat(jdbcTemplate.queryForObject(sql, Boolean.class, "liis.mets@gmail.com", "Parool123", "PLAYER")).isTrue();
        assertThat(jdbcTemplate.queryForObject(sql, Boolean.class, "liis.mets@gmail.com", "Parool123", "ADMIN")).isFalse();
        assertThat(jdbcTemplate.queryForObject(sql, Boolean.class, "mari.tamm@lauamang.ee", "vale", "ADMIN")).isFalse();
        assertThat(jdbcTemplate.queryForObject(sql, Boolean.class, "peeter.pold@gmail.com", "Parool123", "PLAYER")).isFalse();
    }

    @Test
    @Disabled("Broneeringute FAS: trigerid ja f_submit_booking on välja kommenteeritud (07_booking_rules.sql, 03_triggers.sql)")
    void totalPriceFollowsLinesAndRentalPeriod() {
        Integer bookingId = jdbcTemplate.queryForObject("""
                SELECT booking_id FROM booking INNER JOIN app_user USING (app_user_id)
                WHERE email = 'liis.mets@gmail.com' AND booking_status_code = 'CONFIRMED'""", Integer.class);
        // Two Catan boxes at 3.00 for three days.
        assertThat(jdbcTemplate.queryForObject(
                "SELECT total_price FROM booking WHERE booking_id = ?", BigDecimal.class, bookingId))
                .isEqualByComparingTo("18.00");

        Integer draftId = jdbcTemplate.queryForObject("""
                SELECT booking_id FROM booking INNER JOIN app_user USING (app_user_id)
                WHERE email = 'anna.lepp@hot.ee' AND booking_status_code = 'SUBMITTED'""", Integer.class);
        jdbcTemplate.update("UPDATE booking_line SET line_late_fee = 1 WHERE booking_id = ?", draftId);
        assertThat(jdbcTemplate.queryForObject(
                "SELECT total_price FROM booking WHERE booking_id = ?", BigDecimal.class, draftId))
                .isEqualByComparingTo("9.00");
    }

    @Test
    void publicHasNoPrivilegesButAppRoleUsesViewsAndOperations() {
        assertThat(jdbcTemplate.queryForObject(
                "SELECT has_function_privilege('public', 'f_trg_game_closed_immutable()', 'EXECUTE')", Boolean.class)).isFalse();
        assertThat(jdbcTemplate.queryForObject("""
                SELECT has_schema_privilege('public', 'public', 'USAGE')
                    OR has_schema_privilege('public', 'public', 'CREATE')""", Boolean.class)).isFalse();
        assertThat(jdbcTemplate.queryForObject(
                "SELECT has_schema_privilege('postgres_admin', 'public', 'USAGE')", Boolean.class)).isTrue();
        assertThat(jdbcTemplate.queryForObject(
                "SELECT has_table_privilege('postgres_admin', 'catalog_game', 'SELECT')", Boolean.class)).isTrue();
        assertThat(jdbcTemplate.queryForObject(
                "SELECT has_table_privilege('postgres_admin', 'app_user', 'SELECT')", Boolean.class)).isFalse();
        assertThat(jdbcTemplate.queryForObject("""
                SELECT has_function_privilege('postgres_admin',
                    'f_register_game(identifier_text, character varying, not_empty_text, daily_price_amount, smallint, integer)',
                    'EXECUTE')""", Boolean.class)).isTrue();
    }

    @Test
    void appUserReadsViewsAndRunsOperationsButCannotTouchTables() {
        assertThat(jdbcTemplate.queryForObject(
                "SELECT pg_has_role('postgres_admin_user', 'postgres_admin', 'USAGE')", Boolean.class)).isTrue();
        assertThat(jdbcTemplate.queryForObject(
                "SELECT rolcanlogin FROM pg_roles WHERE rolname = 'postgres_admin'", Boolean.class)).isFalse();

        // getJdbcUrl puts the user into the URL, where it overrides the DataSource user
        JdbcTemplate app = new JdbcTemplate(new DriverManagerDataSource(
                postgres.getJdbcUrl("postgres_admin_user", "board_game_test"), "postgres_admin_user", "unused"));
        assertThat(app.queryForObject("SELECT current_user", String.class)).isEqualTo("postgres_admin_user");
        assertThat(app.queryForObject("SELECT count(*) FROM catalog_game", Integer.class)).isPositive();
        assertThat(app.queryForObject("SELECT f_is_app_user_authenticated(?, ?, ?)", Boolean.class,
                "mari.tamm@lauamang.ee", "Parool123", "ADMIN")).isTrue();
        assertThatThrownBy(() -> app.queryForObject("SELECT count(*) FROM app_user", Integer.class))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("42501"));
        assertThatThrownBy(() -> app.update("UPDATE game SET daily_price = 1"))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("42501"));
    }

    @Test
    void viewsAreReadOnly() {
        // Data is changed only through the operation functions, never through a view
        assertThat(jdbcTemplate.queryForList("""
                SELECT table_name FROM information_schema.views
                WHERE table_schema = 'public'
                  AND (is_updatable = 'YES' OR is_insertable_into = 'YES'
                       OR is_trigger_updatable = 'YES' OR is_trigger_deletable = 'YES'
                       OR is_trigger_insertable_into = 'YES')""", String.class)).isEmpty();
        assertThatThrownBy(() -> jdbcTemplate.update("UPDATE catalog_game SET game_name = 'x'"))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("55000"));
    }

    @Test
    void scriptsRunAsNonSuperuserAndResetRemovesEverything() throws Exception {
        jdbcTemplate.execute("CREATE ROLE student LOGIN PASSWORD 'student'");
        jdbcTemplate.execute("CREATE DATABASE student OWNER student");
        String studentUrl = postgres.getJdbcUrl("student", "student");
        new DatabaseInitializer(studentUrl, "student", "student",
                new DatabaseInitProperties(true, "postgres", "classpath:db/init/*.sql", "app_user"),
                new PathMatchingResourcePatternResolver()).initialize();
        JdbcTemplate student = new JdbcTemplate(new DriverManagerDataSource(studentUrl, "student", "student"));
        assertThat(student.queryForObject("SELECT count(*) FROM catalog_game", Integer.class)).isEqualTo(9);

        Properties props = new Properties();
        props.setProperty("user", "student");
        props.setProperty("password", "student");
        props.setProperty("preferQueryMode", "simple");
        try (Connection connection = DriverManager.getConnection(studentUrl, props);
             Statement statement = connection.createStatement()) {
            statement.execute(Files.readString(Path.of("sql-tools/reset_database.sql")));
        }

        assertThat(student.queryForObject("""
                SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                WHERE n.nspname = 'public' AND c.relkind IN ('r', 'v')""", Integer.class)).isZero();
        assertThat(student.queryForObject(
                "SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace", Integer.class)).isZero();
    }

    @Test
    void externalPersonsLoadAsActivePlayers() {
        // A local database plays apex2's testandmed; the foreign table reaches it through postgres_fdw.
        jdbcTemplate.execute("CREATE DATABASE testandmed");
        JdbcTemplate source = new JdbcTemplate(new DriverManagerDataSource(
                postgres.getJdbcUrl("postgres", "testandmed"), "postgres", "postgres"));
        source.execute("CREATE TABLE isik_jsonb (isik JSONB)");
        source.update("""
                INSERT INTO isik_jsonb (isik) VALUES
                ('{"riik": "EST", "isikud": [
                   {"eesnimi": "Uus", "perekonnanimi": "Mängija", "email": "uus@test.ee", "seisund": 1, "parool": "Salasona1"},
                   {"eesnimi": "", "perekonnanimi": "Ainult", "email": "ainult@test.ee", "seisund": 1, "parool": "x"},
                   {"eesnimi": "Surnud", "perekonnanimi": "Isik", "email": "surnud@test.ee", "seisund": 2, "parool": "x"},
                   {"eesnimi": "Mari", "perekonnanimi": "Tamm", "email": "MARI.TAMM@lauamang.ee", "seisund": 1, "parool": "x"}]}'),
                ('{"riik": "FIN", "isikud": [
                   {"eesnimi": "Uus", "perekonnanimi": "Kordus", "email": "Uus@test.ee", "seisund": 1, "parool": "y"}]}')""");
        jdbcTemplate.execute("CREATE DATABASE external_load");
        String loadUrl = postgres.getJdbcUrl("postgres", "external_load");
        initializer(loadUrl).initialize();
        JdbcTemplate load = new JdbcTemplate(new DriverManagerDataSource(loadUrl, "postgres", "postgres"));
        int usersBefore = load.queryForObject("SELECT count(*) FROM app_user", Integer.class);
        ExternalDataLoader loader = new ExternalDataLoader(loadUrl, "postgres", "postgres",
                new ExternalDataProperties(true, "classpath:db/external/load_testandmed.sql", "valine.isik_sisend",
                        "localhost", String.valueOf(postgres.getPort()), "testandmed", "postgres", "it's secret"),
                new PathMatchingResourcePatternResolver());

        loader.load();
        loader.load(); // second start: the foreign table exists, nothing is loaded again

        assertThat(load.queryForObject("SELECT count(*) FROM app_user", Integer.class)).isEqualTo(usersBefore + 2);
        assertThat(load.queryForList("SELECT foreign_table_name FROM information_schema.foreign_tables", String.class))
                .containsExactly("isik_sisend");
        assertThat(load.queryForObject("SELECT f_is_app_user_authenticated(?, ?, ?)", Boolean.class,
                "uus@test.ee", "Salasona1", "PLAYER")).isTrue();
        assertThat(load.queryForObject(
                "SELECT given_name IS NULL FROM app_user WHERE email = 'ainult@test.ee'", Boolean.class)).isTrue();
    }

    private static String sqlState(Throwable e) {
        return e.getCause() instanceof SQLException sqlException ? sqlException.getSQLState() : null;
    }

    private static DatabaseInitializer initializer(String url) {
        return new DatabaseInitializer(url, "postgres", "postgres",
                new DatabaseInitProperties(true, "postgres", "classpath:db/init/*.sql", "app_user"),
                new PathMatchingResourcePatternResolver());
    }

    private static String url() {
        return postgres.getJdbcUrl("postgres", "board_game_test");
    }

    private static EmbeddedPostgres start() {
        try {
            return EmbeddedPostgres.start();
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
    }
}
