package org.example.boardgame.admin.game;

import org.example.boardgame.security.AdminUser;

import io.zonky.test.db.postgres.embedded.EmbeddedPostgres;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.RequestPostProcessor;

import java.io.IOException;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.hamcrest.Matchers.containsString;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestBuilders.formLogin;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.authentication;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.flash;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.redirectedUrl;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.redirectedUrlPattern;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
class AdminGamePagesTest {

    private static final EmbeddedPostgres postgres = start();

    @Autowired
    MockMvc mvc;

    @Autowired
    JdbcTemplate jdbc;

    @DynamicPropertySource
    static void datasource(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", () -> postgres.getJdbcUrl("postgres", "board_game_pages"));
        registry.add("spring.datasource.username", () -> "postgres");
        registry.add("spring.datasource.password", () -> "postgres");
        registry.add("app.database.external-data.enabled", () -> "false");
        registry.add("app.database.app-user.username", () -> "");
    }

    @AfterAll
    static void stop() throws IOException {
        postgres.close();
    }

    @Test
    void adminPagesNeedLogin() throws Exception {
        mvc.perform(get("/admin/games")).andExpect(status().is3xxRedirection())
                .andExpect(redirectedUrlPattern("**/login"));
    }

    @Test
    void pagesRender() throws Exception {
        mvc.perform(get("/login")).andExpect(status().isOk())
                .andExpect(content().string(containsString("value=\"mari.tamm@lauamang.ee\"")));
        mvc.perform(get("/login").param("error", "")).andExpect(status().isOk())
                .andExpect(content().string(containsString("Vale e-post või parool")));
        mvc.perform(get("/admin/games/new").with(admin())).andExpect(status().isOk());
        Integer tfm = jdbc.queryForObject("SELECT game_id FROM admin_game WHERE game_code = 'TFM'", Integer.class);
        mvc.perform(get("/admin/games/{id}/edit", tfm).with(admin())).andExpect(status().isOk());
        mvc.perform(get("/admin/games/{id}", tfm).param("lang", "ru").with(admin())).andExpect(status().isOk())
                .andExpect(content().string(containsString("Для активации нужно")));
        mvc.perform(get("/admin/games").with(admin()))
                .andExpect(content().string(containsString("Kõik</span> <strong>1")));
    }

    @Test
    void onlyAdministratorsCanLogIn() throws Exception {
        mvc.perform(formLogin("/login").user("email", "mari.tamm@lauamang.ee").password("Parool123"))
                .andExpect(redirectedUrl("/admin/games"));
        mvc.perform(formLogin("/login").user("email", "liis.mets@gmail.com").password("Parool123"))
                .andExpect(redirectedUrl("/login?error"));
    }

    @Test
    void listShowsGamesInEveryStatus() throws Exception {
        mvc.perform(get("/admin/games").with(admin()))
                .andExpect(status().isOk())
                .andExpect(content().string(containsString("Catani asustajad")))
                .andExpect(content().string(containsString("Tiivad")));
        mvc.perform(get("/admin/games").param("status", "CLOSED").param("lang", "en").with(admin()))
                .andExpect(status().isOk())
                .andExpect(content().string(containsString("Risk")))
                .andExpect(content().string(org.hamcrest.Matchers.not(containsString("Catani asustajad"))));
    }

    @Test
    void adminCreatesThenEditsGame() throws Exception {
        Integer difficulty = jdbc.queryForObject(
                "SELECT tag_option_id FROM admin_tag_option WHERE tag_name = 'Raskusaste' AND tag_option_name = 'Lihtne'",
                Integer.class);
        Integer difficultyTag = jdbc.queryForObject(
                "SELECT tag_id FROM admin_tag_option WHERE tag_option_id = ?", Integer.class, difficulty);
        String editLocation = mvc.perform(post("/admin/games").with(admin()).with(csrf())
                        .param("code", "UNO-01").param("name", "Uno").param("dailyPrice", "1.50")
                        .param("photos[0].imageUrl", "https://pildid.lauamang.ee/uno.jpg")
                        .param("tagOptions[" + difficultyTag + "]", String.valueOf(difficulty)))
                .andExpect(status().is3xxRedirection())
                .andExpect(flash().attribute("activationFailed", true))
                .andReturn().getResponse().getRedirectedUrl();
        assertThat(editLocation).matches("/admin/games/[0-9]+/edit");
        String location = editLocation.substring(0, editLocation.length() - "/edit".length());

        mvc.perform(get(editLocation).with(admin()).flashAttr("activationFailed", true))
                .andExpect(status().isOk())
                .andExpect(content().string(containsString("Mustand on salvestatud (seisund „Ootel“)")))
                .andExpect(content().string(containsString("lisa vähemalt üks aktiivne eksemplar")));
        mvc.perform(get(location).with(admin()))
                .andExpect(status().isOk())
                .andExpect(content().string(containsString("UNO-01")))
                .andExpect(content().string(containsString("Lihtne")));
        Integer id = Integer.valueOf(location.substring(location.lastIndexOf('/') + 1));
        assertThat(jdbc.queryForObject("SELECT photo_count FROM admin_game WHERE game_id = ?", Long.class, id)).isEqualTo(1L);
        assertThat(jdbc.queryForObject("SELECT game_status_code FROM admin_game WHERE game_id = ?", String.class, id))
                .isEqualTo("PENDING");

        String updatedAt = jdbc.queryForObject("SELECT updated_at FROM admin_game WHERE game_id = ?",
                java.time.OffsetDateTime.class, id).toString();
        mvc.perform(post(location).with(admin()).with(csrf())
                        .param("updatedAt", updatedAt).param("code", "UNO-01").param("name", "Uno klassika")
                        .param("dailyPrice", "2"))
                .andExpect(redirectedUrl(editLocation))
                .andExpect(flash().attribute("activationFailed", true));
        assertThat(jdbc.queryForObject("SELECT game_name FROM admin_game WHERE game_id = ?", String.class, id))
                .isEqualTo("Uno klassika");
        assertThat(jdbc.queryForList("SELECT tag_option_id FROM admin_game_characteristic WHERE game_id = ?",
                Integer.class, id)).isEqualTo(List.of());
    }

    @Test
    void databaseRuleViolationIsShownAtTheField() throws Exception {
        mvc.perform(post("/admin/games").with(admin()).with(csrf())
                        .param("code", "catan").param("name", "Teine Catan").param("dailyPrice", "3"))
                .andExpect(status().isOk())
                .andExpect(content().string(containsString("Selline kood on juba kasutusel")));
        mvc.perform(post("/admin/games").with(admin()).with(csrf())
                        .param("code", "BAD CODE").param("name", " ").param("dailyPrice", "0"))
                .andExpect(status().isOk())
                .andExpect(content().string(containsString("Sisesta mängu nimi")))
                .andExpect(content().string(containsString("Hind peab olema suurem kui 0")));
    }

    @Test
    void draftStaysInTheForm() throws Exception {
        String location = mvc.perform(post("/admin/games").with(admin()).with(csrf())
                        .param("code", "DRAFT-01").param("name", "Mustand").param("dailyPrice", "1").param("draft", "true"))
                .andExpect(redirectedUrlPattern("/admin/games/*/edit"))
                .andReturn().getResponse().getRedirectedUrl();
        assertThat(jdbc.queryForObject("SELECT game_status_code FROM admin_game WHERE game_code = 'DRAFT-01'", String.class))
                .isEqualTo("PENDING");
        mvc.perform(get(location).with(admin())).andExpect(status().isOk());
    }

    @Test
    void photoMovesToCover() throws Exception {
        Integer catan = jdbc.queryForObject("SELECT game_id FROM admin_game WHERE game_code = 'CATAN'", Integer.class);
        List<Integer> before = jdbc.queryForList(
                "SELECT game_photo_id FROM admin_game_photo WHERE game_id = ? ORDER BY sort_order", Integer.class, catan);
        assertThat(before).hasSize(2);
        mvc.perform(post("/admin/games/{id}/photos/{pid}/move", catan, before.get(1))
                        .param("direction", "earlier").with(admin()).with(csrf()))
                .andExpect(redirectedUrl("/admin/games/" + catan + "/edit#photos"));
        assertThat(jdbc.queryForList(
                "SELECT game_photo_id FROM admin_game_photo WHERE game_id = ? ORDER BY sort_order", Integer.class, catan))
                .containsExactly(before.get(1), before.get(0));
        assertThat(jdbc.queryForObject("SELECT sort_order FROM admin_game_photo WHERE game_photo_id = ?",
                Integer.class, before.get(1))).isEqualTo(1);
    }

    @Test
    void activeGameKeepsRequiredTags() throws Exception {
        Integer dixit = jdbc.queryForObject("SELECT game_id FROM admin_game WHERE game_code = 'DIXIT'", Integer.class);
        String updatedAt = jdbc.queryForObject("SELECT updated_at FROM admin_game WHERE game_id = ?",
                java.time.OffsetDateTime.class, dixit).toString();
        mvc.perform(post("/admin/games/{id}", dixit).with(admin()).with(csrf())
                        .param("updatedAt", updatedAt).param("code", "DIXIT").param("name", "Dixit uus")
                        .param("dailyPrice", "2.50"))
                .andExpect(status().isOk())
                .andExpect(content().string(containsString("Aktiivselt mängult ei saa eemaldada")));
        assertThat(jdbc.queryForObject("SELECT game_name FROM admin_game WHERE game_id = ?", String.class, dixit))
                .isEqualTo("Dixit");
        assertThat(jdbc.queryForObject("SELECT missing_required_tag_count FROM admin_game WHERE game_id = ?",
                Long.class, dixit)).isZero();
    }

    @Test
    void adminDeactivatesAndReactivatesGame() throws Exception {
        Integer carc = jdbc.queryForObject("SELECT game_id FROM admin_game WHERE game_code = 'CARC'", Integer.class);
        mvc.perform(get("/admin/games/{id}", carc).with(admin()))
                .andExpect(content().string(containsString("Muuda mitteaktiivseks")));
        mvc.perform(post("/admin/games/{id}/deactivate", carc).with(admin()).with(csrf()))
                .andExpect(redirectedUrl("/admin/games/" + carc))
                .andExpect(flash().attribute("notice", "notice.game.deactivated"));
        assertThat(jdbc.queryForObject("SELECT game_status_code FROM admin_game WHERE game_id = ?", String.class, carc))
                .isEqualTo("INACTIVE");
        mvc.perform(post("/admin/games/{id}/activate", carc).with(admin()).with(csrf()))
                .andExpect(flash().attribute("notice", "notice.game.activated"));
        assertThat(jdbc.queryForObject("SELECT game_status_code FROM admin_game WHERE game_id = ?", String.class, carc))
                .isEqualTo("ACTIVE");
    }

    @Test
    void gameWithFutureBookingsStaysActive() throws Exception {
        Integer catan = jdbc.queryForObject("SELECT game_id FROM admin_game WHERE game_code = 'CATAN'", Integer.class);
        mvc.perform(post("/admin/games/{id}/deactivate", catan).with(admin()).with(csrf()))
                .andExpect(redirectedUrl("/admin/games/" + catan))
                .andExpect(flash().attribute("error", "error.game.futureBookings"));
        assertThat(jdbc.queryForObject("SELECT game_status_code FROM admin_game WHERE game_id = ?", String.class, catan))
                .isEqualTo("ACTIVE");
    }

    @Test
    void adminAddsUnitsInTheForm() throws Exception {
        Integer tfm = jdbc.queryForObject("SELECT game_id FROM admin_game WHERE game_code = 'TFM'", Integer.class);
        mvc.perform(post("/admin/games/{id}/units", tfm).with(admin()).with(csrf())
                        .param("inventoryNumber", "TFM-001").param("conditionNote", "Uus"))
                .andExpect(redirectedUrl("/admin/games/" + tfm + "/edit#units"))
                .andExpect(flash().attribute("notice", "notice.unit.added"));
        assertThat(jdbc.queryForObject("SELECT active_unit_count FROM admin_game WHERE game_id = ?", Long.class, tfm))
                .isEqualTo(1L);
        mvc.perform(get("/admin/games/{id}/edit", tfm).with(admin()))
                .andExpect(content().string(containsString("TFM-001")));

        assertUnitRefused(tfm, "catan-001", "Selline inventarinumber on juba kasutusel");
        assertUnitRefused(tfm, "TFM 002", "Inventarinumber võib sisaldada ainult");
        assertThat(jdbc.queryForObject("SELECT total_unit_count FROM admin_game WHERE game_id = ?", Long.class, tfm))
                .isEqualTo(1L);
    }

    private void assertUnitRefused(int gameId, String inventoryNumber, String message) throws Exception {
        MvcResult refused = mvc.perform(post("/admin/games/{id}/units", gameId).with(admin()).with(csrf())
                        .param("inventoryNumber", inventoryNumber))
                .andExpect(redirectedUrl("/admin/games/" + gameId + "/edit#units"))
                .andReturn();
        mvc.perform(get("/admin/games/{id}/edit", gameId).with(admin()).flashAttrs(refused.getFlashMap()))
                .andExpect(content().string(containsString(message)));
    }

    @Test
    void newGameWithPhotoUnitAndTagsIsActivatedAtOnce() throws Exception {
        List<Integer> options = jdbc.queryForList("""
                SELECT tag_option_id FROM admin_tag_option
                WHERE (tag_name, tag_option_name) IN (('Žanr', 'Strateegia'), ('Mängijate arv', '2'), ('Raskusaste', 'Raske'))""",
                Integer.class);
        var request = post("/admin/games").with(admin()).with(csrf())
                .param("code", "BRASS").param("name", "Brass").param("dailyPrice", "4")
                .param("photos[0].imageUrl", "https://pildid.lauamang.ee/brass.jpg")
                .param("photos[1].imageUrl", "")
                .param("photos[2].imageUrl", "https://pildid.lauamang.ee/brass-board.jpg")
                .param("photos[2].caption", "Mängulaud")
                .param("units[0].inventoryNumber", "BRASS-001");
        for (Integer option : options) {
            Integer tag = jdbc.queryForObject("SELECT tag_id FROM admin_tag_option WHERE tag_option_id = ?",
                    Integer.class, option);
            request.param("tagOptions[" + tag + "]", String.valueOf(option));
        }
        mvc.perform(request).andExpect(flash().attribute("notice", "notice.game.activated"));
        assertThat(jdbc.queryForObject("SELECT game_status_code FROM admin_game WHERE game_code = 'BRASS'", String.class))
                .isEqualTo("ACTIVE");
        assertThat(jdbc.queryForList("""
                SELECT inventory_number FROM admin_game_unit
                WHERE game_id = (SELECT game_id FROM admin_game WHERE game_code = 'BRASS')""", String.class))
                .containsExactly("BRASS-001");
        assertThat(jdbc.queryForList("""
                SELECT image_url FROM admin_game_photo
                WHERE game_id = (SELECT game_id FROM admin_game WHERE game_code = 'BRASS') ORDER BY sort_order""",
                String.class))
                .containsExactly("https://pildid.lauamang.ee/brass.jpg", "https://pildid.lauamang.ee/brass-board.jpg");
    }

    @Test
    void closedGameCannotBeEdited() throws Exception {
        Integer risk = jdbc.queryForObject("SELECT game_id FROM admin_game WHERE game_code = 'RISK'", Integer.class);
        mvc.perform(get("/admin/games/{id}/edit", risk).with(admin()))
                .andExpect(redirectedUrl("/admin/games/" + risk));
    }

    private RequestPostProcessor admin() {
        AdminUser mari = jdbc.queryForObject(
                "SELECT app_user_id, email, display_name FROM admin_user WHERE email = 'mari.tamm@lauamang.ee'",
                (rs, n) -> new AdminUser(rs.getInt(1), rs.getString(2), rs.getString(3)));
        return authentication(UsernamePasswordAuthenticationToken.authenticated(mari, null,
                List.of(new SimpleGrantedAuthority("ROLE_ADMIN"))));
    }

    private static EmbeddedPostgres start() {
        try {
            return EmbeddedPostgres.start();
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
    }
}
