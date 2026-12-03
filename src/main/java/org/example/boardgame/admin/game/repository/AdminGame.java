package org.example.boardgame.admin.game.repository;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.ZonedDateTime;

/** One row of the view admin_game. */
public record AdminGame(
        Integer gameId,
        String gameCode,
        String gameName,
        String gameDescription,
        BigDecimal dailyPrice,
        Integer releaseYear,
        String gameStatusCode,
        String gameStatusName,
        OffsetDateTime createdAt,
        OffsetDateTime updatedAt,
        String createdByName,
        String updatedByName,
        String createdByEmail,
        String updatedByEmail,
        String coverImageUrl,
        long photoCount,
        long totalUnitCount,
        long activeUnitCount,
        long missingRequiredTagCount) {

    /** Times are shown in the rental's time zone; the database returns them in UTC. */
    public static final ZoneId ZONE = ZoneId.of("Europe/Tallinn");

    public ZonedDateTime createdLocal() {
        return createdAt.atZoneSameInstant(ZONE);
    }

    public ZonedDateTime updatedLocal() {
        return updatedAt.atZoneSameInstant(ZONE);
    }

    public boolean closed() {
        return "CLOSED".equals(gameStatusCode);
    }

    public boolean pending() {
        return "PENDING".equals(gameStatusCode);
    }

    /** An active game whose required tags are incomplete stays in the catalog but should be completed. */
    public boolean needsWork() {
        return "ACTIVE".equals(gameStatusCode) && missingRequiredTagCount > 0;
    }
}
