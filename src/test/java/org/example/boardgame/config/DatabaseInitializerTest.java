package org.example.boardgame.config;

import io.zonky.test.db.postgres.embedded.EmbeddedPostgres;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.core.io.support.PathMatchingResourcePatternResolver;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.DriverManagerDataSource;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;

import java.io.IOException;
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
    }

    @AfterAll
    static void stop() throws IOException {
        postgres.close();
    }

    @Test
    void createsDatabaseAndRunsScripts() {
        assertThat(jdbcTemplate.queryForObject("SELECT current_database()", String.class)).isEqualTo("board_game_test");
        assertThat(jdbcTemplate.queryForObject("SELECT count(*) FROM role", Integer.class)).isPositive();
        assertThat(jdbcTemplate.queryForObject(
                "SELECT count(*) FROM pg_proc WHERE proname = 'f_authenticate_app_user'", Integer.class)).isEqualTo(1);
    }

    @Test
    void skipsExistingDatabase() {
        int roles = jdbcTemplate.queryForObject("SELECT count(*) FROM role", Integer.class);

        initializer(url()).initialize();

        assertThat(jdbcTemplate.queryForObject("SELECT count(*) FROM role", Integer.class)).isEqualTo(roles);
    }

    @Test
    void runsScriptsOnExistingEmptyDatabase() {
        jdbcTemplate.execute("CREATE DATABASE existing_empty");
        String existingUrl = postgres.getJdbcUrl("postgres", "existing_empty");

        initializer(existingUrl).initialize();

        JdbcTemplate existing = new JdbcTemplate(new DriverManagerDataSource(existingUrl, "postgres", "postgres"));
        assertThat(existing.queryForObject("SELECT count(*) FROM role", Integer.class)).isPositive();
    }

    @Test
    void catalogViewsShowOnlyBookableGames() {
        assertThat(jdbcTemplate.queryForList("SELECT game_code FROM v_catalog_game", String.class))
                .containsExactlyInAnyOrder("CATAN", "CARC", "TTR-EU", "DIXIT", "CODENAMES", "PANDEMIC",
                        "7WONDERS", "AZUL", "ALIAS");
        assertThat(jdbcTemplate.queryForObject(
                "SELECT count(*) FROM v_game_daily_availability WHERE free_unit_count > total_unit_count", Integer.class))
                .isZero();
        assertThat(jdbcTemplate.queryForList(
                "SELECT game_code FROM v_game_missing_required_tag", String.class)).contains("TFM");
        assertThat(jdbcTemplate.queryForObject("SELECT count(*) FROM v_booking_overdue", Integer.class)).isEqualTo(1);
    }

    @Test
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
    void submitBookingFailsWhenNotEnoughFreeUnits() {
        // Karl's abandoned cart: three Catan boxes on days when Liis has both active Catan units booked.
        jdbcTemplate.update("""
                UPDATE booking SET rental_start = CURRENT_DATE + 5, rental_end = CURRENT_DATE + 6
                WHERE booking_status_code = 'DRAFT'
                  AND app_user_id = (SELECT app_user_id FROM app_user WHERE email = 'karl.saar@gmail.com')""");
        jdbcTemplate.update("""
                INSERT INTO booking_line (booking_id, game_id)
                SELECT booking_id, (SELECT game_id FROM game WHERE game_code = 'CATAN')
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
    void bookingStatusFollowsStateDiagram() {
        assertThatThrownBy(() -> jdbcTemplate.update(
                "UPDATE booking SET booking_status_code = 'CONFIRMED' WHERE booking_status_code = 'RETURNED'"))
                .satisfies(e -> assertThat(sqlState(e)).isEqualTo("23514"));
    }

    @Test
    void authenticationChecksPasswordStatusAndRole() {
        String sql = "SELECT f_authenticate_app_user(?, ?, ?)";
        // Mari is an admin and a player, Liis only a player, Peeter is blocked.
        assertThat(jdbcTemplate.queryForObject(sql, Boolean.class, "Mari.Tamm@lauamang.ee", "Parool123", "ADMIN")).isTrue();
        assertThat(jdbcTemplate.queryForObject(sql, Boolean.class, "mari.tamm@lauamang.ee", "Parool123", "PLAYER")).isTrue();
        assertThat(jdbcTemplate.queryForObject(sql, Boolean.class, "liis.mets@gmail.com", "Parool123", "PLAYER")).isTrue();
        assertThat(jdbcTemplate.queryForObject(sql, Boolean.class, "liis.mets@gmail.com", "Parool123", "ADMIN")).isFalse();
        assertThat(jdbcTemplate.queryForObject(sql, Boolean.class, "mari.tamm@lauamang.ee", "vale", "ADMIN")).isFalse();
        assertThat(jdbcTemplate.queryForObject(sql, Boolean.class, "peeter.pold@gmail.com", "Parool123", "PLAYER")).isFalse();
    }

    @Test
    void migrationReplacesOldTwoParameterFunction() throws Exception {
        jdbcTemplate.execute("""
                CREATE FUNCTION f_authenticate_app_user(p_email app_user.email%TYPE, p_password TEXT)
                RETURNS BOOLEAN LANGUAGE sql RETURN FALSE""");
        String migration = Files.readString(Path.of("sql-tools/migrate_authenticate_role.sql"));
        Properties props = new Properties();
        props.setProperty("user", "postgres");
        props.setProperty("password", "postgres");
        props.setProperty("preferQueryMode", "simple");
        try (Connection connection = DriverManager.getConnection(url(), props);
             Statement statement = connection.createStatement()) {
            statement.execute(migration);
        }

        assertThat(jdbcTemplate.queryForList(
                "SELECT pronargs FROM pg_proc WHERE proname = 'f_authenticate_app_user'", Integer.class))
                .containsExactly(3);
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
