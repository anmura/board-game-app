package org.example.boardgame.admin.game;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Optional;

/**
 * Game registration and editing by an administrator. Each use case runs in one transaction, so a rule
 * the database rejects (in any of the operation functions) leaves no partial change behind.
 */
@Service
public class AdminGameService {

    private final AdminGameRepository games;

    public AdminGameService(AdminGameRepository games) {
        this.games = games;
    }

    /** Registers the game (status Ootel) with its tag options and an optional first photo. */
    @Transactional
    public int register(GameForm form, int adminId) {
        int gameId = games.register(form.getCode(), form.getName(), form.getDescription(), form.getDailyPrice(),
                form.getReleaseYear(), adminId);
        setTagOptions(gameId, form, adminId);
        if (form.getPhotoUrl() != null && !form.getPhotoUrl().isEmpty()) {
            games.addPhoto(gameId, form.getPhotoUrl(), form.getPhotoCaption(), 1, adminId);
        }
        return gameId;
    }

    /** @return false when someone changed the game after the form was opened; nothing is saved then */
    @Transactional
    public boolean update(int gameId, GameForm form, int adminId) {
        boolean updated = games.update(gameId, form.getUpdatedAt(), form.getCode(), form.getName(),
                form.getDescription(), form.getDailyPrice(), form.getReleaseYear(), adminId);
        if (updated) {
            setTagOptions(gameId, form, adminId);
        }
        return updated;
    }

    /** Activates a pending game; fails when a tag option, a photo or an active unit is missing. */
    @Transactional
    public void activate(int gameId, int adminId) {
        games.activate(gameId, adminId);
    }

    /** Adds the photo after the game's current last photo. */
    @Transactional
    public void addPhoto(int gameId, PhotoForm form, int adminId) {
        int nextOrder = games.findPhotos(gameId).stream()
                .mapToInt(GameRows.Photo::sortOrder)
                .max()
                .orElse(0) + 1;
        games.addPhoto(gameId, form.getImageUrl(), form.getCaption(), nextOrder, adminId);
    }

    /** Moves the photo one place earlier (towards the cover) or later. */
    @Transactional
    public void movePhoto(int gameId, int gamePhotoId, boolean earlier, int adminId) {
        List<Integer> ids = new java.util.ArrayList<>(games.findPhotos(gameId).stream()
                .map(GameRows.Photo::gamePhotoId).toList());
        int from = ids.indexOf(gamePhotoId);
        int to = earlier ? from - 1 : from + 1;
        if (from < 0 || to < 0 || to >= ids.size()) {
            return;
        }
        java.util.Collections.swap(ids, from, to);
        games.setPhotoOrder(gameId, ids, adminId);
    }

    @Transactional
    public void removePhoto(int gameId, int gamePhotoId, int adminId) {
        games.removePhoto(gameId, gamePhotoId, adminId);
    }

    public Optional<AdminGame> find(int gameId) {
        return games.findById(gameId);
    }

    public List<GameRows.Photo> photos(int gameId) {
        return games.findPhotos(gameId);
    }

    public List<GameRows.Characteristic> characteristics(int gameId) {
        return games.findCharacteristics(gameId);
    }

    /** Active tags with the options selected in the form. */
    public List<TagGroup> tagGroups(GameForm form) {
        return TagGroup.of(games.findActiveTagOptions(), form::selectedOptions);
    }

    private void setTagOptions(int gameId, GameForm form, int adminId) {
        for (TagGroup group : tagGroups(new GameForm())) {
            games.setTagOptions(gameId, group.tagId(), form.selectedOptions(group.tagId()), adminId);
        }
    }
}
