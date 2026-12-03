package org.example.boardgame.admin.game.service;

import org.example.boardgame.admin.game.dto.SaveResult;
import org.example.boardgame.admin.game.dto.SaveResult.Outcome;
import org.example.boardgame.admin.game.form.GameForm;
import org.example.boardgame.admin.game.repository.AdminGameRepository;
import org.example.boardgame.admin.game.repository.GameRows;

import org.springframework.dao.DataAccessException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Registering, editing, activating and deactivating a game. Saving and activating run in separate
 * transactions: when the database refuses the activation, the saved draft stays.
 * The rules themselves are checked by the database functions and triggers.
 */
@Service
public class AdminGameService {

    private final AdminGameRepository games;
    private final TransactionTemplate transaction;

    public AdminGameService(AdminGameRepository games, TransactionTemplate transaction) {
        this.games = games;
        this.transaction = transaction;
    }

    /** Registers the game; unless it is a draft, also activates it at once. */
    public SaveResult create(GameForm form, boolean draft, int adminId) {
        int gameId = transaction.execute(status -> register(form, adminId));
        return afterSave(gameId, draft, true, adminId);
    }

    /** Saves the changes; a pending game is also activated unless it is a draft. */
    public SaveResult update(int gameId, GameForm form, boolean draft, int adminId) {
        boolean pending = games.getById(gameId).pending();
        boolean saved = Boolean.TRUE.equals(transaction.execute(status -> saveChanges(gameId, form, adminId)));
        return saved ? afterSave(gameId, draft, pending, adminId) : new SaveResult(gameId, Outcome.STALE);
    }

    /** OP2: fails when a tag option, a photo or an active unit is missing. */
    public void activate(int gameId, int adminId) {
        games.getById(gameId);
        transaction.executeWithoutResult(status -> games.activate(gameId, adminId));
    }

    /** OP3: fails when the game's units have bookings starting today or later. */
    public void deactivate(int gameId, int adminId) {
        games.getById(gameId);
        transaction.executeWithoutResult(status -> games.deactivate(gameId, adminId));
    }

    private SaveResult afterSave(int gameId, boolean draft, boolean activate, int adminId) {
        if (draft) {
            return new SaveResult(gameId, Outcome.DRAFT_SAVED);
        }
        if (!activate) {
            return new SaveResult(gameId, Outcome.SAVED);
        }
        return new SaveResult(gameId, tryActivate(gameId, adminId) ? Outcome.ACTIVATED : Outcome.ACTIVATION_FAILED);
    }

    private boolean tryActivate(int gameId, int adminId) {
        try {
            activate(gameId, adminId);
            return true;
        } catch (DataAccessException e) {
            return false;
        }
    }

    /** OP6 with the tag options, an optional first photo and an optional first unit. */
    private int register(GameForm form, int adminId) {
        int gameId = games.register(form.toDetails(), adminId);
        setTagOptions(gameId, form, adminId);
        if (form.hasPhoto()) {
            games.addPhoto(gameId, form.getPhotoUrl(), form.getPhotoCaption(), 1, adminId);
        }
        if (form.hasUnit()) {
            games.addUnit(gameId, form.getUnitNumber(), null, adminId);
        }
        return gameId;
    }

    /** OP7 with the tag options; false when someone changed the game after the form was opened. */
    private boolean saveChanges(int gameId, GameForm form, int adminId) {
        if (!games.update(gameId, form.getUpdatedAt(), form.toDetails(), adminId)) {
            return false;
        }
        setTagOptions(gameId, form, adminId);
        games.checkRequiredTags();
        return true;
    }

    /** OP10 for every active tag; a tag left empty in the form loses its options. */
    private void setTagOptions(int gameId, GameForm form, int adminId) {
        games.findActiveTagOptions().stream()
                .map(GameRows.TagOption::tagId)
                .distinct()
                .forEach(tagId -> games.setTagOptions(gameId, tagId, form.selectedOptions(tagId), adminId));
    }
}
