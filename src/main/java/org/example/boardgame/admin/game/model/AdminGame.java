package org.example.boardgame.admin.game.model;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.ZonedDateTime;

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
        long missingRequiredTagCount,
        Integer editLockedByAppUserId,
        String editLockedByName,
        String editLockedByEmail,
        OffsetDateTime editLockedUntil) {

    public static final ZoneId RENTAL_TIME_ZONE = ZoneId.of("Europe/Tallinn");

    public ZonedDateTime createdLocal() {
        return createdAt.atZoneSameInstant(RENTAL_TIME_ZONE);
    }

    public ZonedDateTime updatedLocal() {
        return updatedAt.atZoneSameInstant(RENTAL_TIME_ZONE);
    }

    /** True when an edit form of the game is open and its edit lock has not expired. */
    public boolean editLocked() {
        return editLockedByAppUserId != null;
    }

    /** True when another admin has the edit form open and the edit lock has not expired. */
    public boolean lockedByOther(int appUserId) {
        return editLocked() && editLockedByAppUserId != appUserId;
    }

    /**
     * True when the edit form window opened with the given lock end time still holds the lock: opening
     * the form again (also in another window) gives a new end time, so an older window cannot save.
     */
    public boolean editLockHeldBy(int appUserId, OffsetDateTime editLock) {
        return editLocked() && editLockedByAppUserId == appUserId
                && editLock != null && editLockedUntil.isEqual(editLock);
    }

    public ZonedDateTime editLockedUntilLocal() {
        return editLockedUntil == null ? null : editLockedUntil.atZoneSameInstant(RENTAL_TIME_ZONE);
    }

    public boolean closed() {
        return "CLOSED".equals(gameStatusCode);
    }

    public boolean pending() {
        return "PENDING".equals(gameStatusCode);
    }

    public boolean needsWork() {
        return "ACTIVE".equals(gameStatusCode) && missingRequiredTagCount > 0;
    }
}
