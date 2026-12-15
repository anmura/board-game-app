package org.example.boardgame.admin.game.service;

import org.example.boardgame.admin.game.dto.SaveResultDto.Outcome;
import org.example.boardgame.admin.game.dto.SaveResultDto;
import org.example.boardgame.admin.game.form.GameForm;
import org.example.boardgame.admin.game.form.PhotoInput;
import org.example.boardgame.admin.game.model.AdminGame;
import org.example.boardgame.admin.game.model.TagOption;
import org.example.boardgame.admin.game.repository.AdminGameRepository;

import org.example.boardgame.common.exception.RuleViolationException;

import org.springframework.stereotype.Service;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.OffsetDateTime;
import java.util.List;

/**
 * Saving and activating run in separate transactions: when the database refuses the activation,
 * the saved draft stays.
 */
@Service
public class AdminGameService {

    /** Rule name of the refusal while an edit form of the game is open. */
    public static final String EDIT_FORM_OPEN = "game_edit_form_open";
    private static final String EDIT_LOCKED = "game_edit_locked";

    private final AdminGameRepository games;
    private final TransactionTemplate transaction;

    public AdminGameService(AdminGameRepository games, TransactionTemplate transaction) {
        this.games = games;
        this.transaction = transaction;
    }

    public SaveResultDto create(GameForm form, boolean draft, int adminId) {
        int gameId = transaction.execute(status -> register(form, adminId));
        return afterSave(gameId, draft, true, adminId);
    }

    public SaveResultDto update(int gameId, GameForm form, boolean draft, int adminId) {
        boolean pending = games.getById(gameId).pending();
        boolean saved = Boolean.TRUE.equals(transaction.execute(status -> saveChanges(gameId, form, adminId)));
        return saved ? afterSave(gameId, draft, pending, adminId) : new SaveResultDto(gameId, Outcome.STALE);
    }

    /** Status changes from the game view are refused while an edit form of the game is open. */
    public void activate(int gameId, int adminId) {
        checkNoEditForm(gameId, adminId);
        activateNow(gameId, adminId);
    }

    public void deactivate(int gameId, int adminId) {
        checkNoEditForm(gameId, adminId);
        transaction.executeWithoutResult(status -> games.deactivate(gameId, adminId));
    }

    /** Soft delete: the game and its units become closed, their data stays in the database. */
    public void end(int gameId, int adminId) {
        checkNoEditForm(gameId, adminId);
        transaction.executeWithoutResult(status -> games.end(gameId, adminId));
    }

    /**
     * Opening the edit form locks the game for this form window: nobody else (another admin or another
     * window) can open the form or change the game until this window saves or cancels, or for 15 minutes.
     */
    public void lockForEdit(int gameId, int adminId) {
        games.getById(gameId);
        if (!Boolean.TRUE.equals(transaction.execute(status -> games.lockForEdit(gameId, adminId)))) {
            throw new RuleViolationException(EDIT_FORM_OPEN, null, null);
        }
    }

    /** True when the edit form window opened with this lock end time may still change the game. */
    public boolean holdsEditLock(int gameId, int adminId, OffsetDateTime editLock) {
        return games.getById(gameId).editLockHeldBy(adminId, editLock);
    }

    /** Releases the edit lock when this form window holds it; a lock of another window or admin stays. */
    public void unlockForEdit(int gameId, int adminId, OffsetDateTime editLock) {
        if (holdsEditLock(gameId, adminId, editLock)) {
            transaction.executeWithoutResult(status -> games.unlockForEdit(gameId, adminId));
        }
    }

    /** Releases this admin's own edit lock whatever window holds it; a lock of another admin stays. */
    public void releaseOwnLock(int gameId, int adminId) {
        transaction.executeWithoutResult(status -> games.unlockForEdit(gameId, adminId));
    }

    private void checkNoEditForm(int gameId, int adminId) {
        AdminGame game = games.getById(gameId);
        if (game.editLocked()) {
            throw new RuleViolationException(game.lockedByOther(adminId) ? EDIT_LOCKED : EDIT_FORM_OPEN, null, null);
        }
    }

    private void activateNow(int gameId, int adminId) {
        games.getById(gameId);
        transaction.executeWithoutResult(status -> games.activate(gameId, adminId));
    }

    private SaveResultDto afterSave(int gameId, boolean draft, boolean activate, int adminId) {
        if (draft) {
            return new SaveResultDto(gameId, Outcome.DRAFT_SAVED);
        }
        if (!activate) {
            return new SaveResultDto(gameId, Outcome.SAVED);
        }
        return new SaveResultDto(gameId, tryActivate(gameId, adminId) ? Outcome.ACTIVATED : Outcome.ACTIVATION_FAILED);
    }

    private boolean tryActivate(int gameId, int adminId) {
        try {
            activateNow(gameId, adminId);
            return true;
        } catch (RuleViolationException e) {
            return false;
        }
    }

    private int register(GameForm form, int adminId) {
        int gameId = games.register(form.toDetails(), adminId);
        setTagOptions(gameId, form, adminId);
        addPhotos(gameId, form.filledPhotos(), adminId);
        form.filledUnits().forEach(unit ->
                games.addUnit(gameId, unit.getInventoryNumber(), unit.getConditionNote(), adminId));
        return gameId;
    }

    private void addPhotos(int gameId, List<PhotoInput> photos, int adminId) {
        for (int i = 0; i < photos.size(); i++) {
            games.addPhoto(gameId, photos.get(i).getImageUrl(), photos.get(i).getCaption(), i + 1, adminId);
        }
    }

    private boolean saveChanges(int gameId, GameForm form, int adminId) {
        if (!games.update(gameId, form.getUpdatedAt(), form.toDetails(), adminId)) {
            return false;
        }
        setTagOptions(gameId, form, adminId);
        return true;
    }

    private void setTagOptions(int gameId, GameForm form, int adminId) {
        games.findActiveTagOptions().stream()
                .map(TagOption::tagId)
                .distinct()
                .forEach(tagId -> games.setTagOptions(gameId, tagId, form.selectedOptions(tagId), adminId));
    }
}
