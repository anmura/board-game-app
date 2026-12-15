package org.example.boardgame.admin.game.service;

import org.example.boardgame.admin.game.form.PhotoForm;
import org.example.boardgame.admin.game.model.GamePhoto;
import org.example.boardgame.admin.game.repository.AdminGameRepository;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

@Service
@Transactional
public class GamePhotoService {

    private final AdminGameRepository games;

    public GamePhotoService(AdminGameRepository games) {
        this.games = games;
    }

    public void add(int gameId, PhotoForm form, int adminId) {
        games.getById(gameId);
        games.addPhoto(gameId, form.getImageUrl(), form.getCaption(), nextSortOrder(gameId), adminId);
    }

    public void change(int gameId, int gamePhotoId, PhotoForm form, int adminId) {
        games.getById(gameId);
        games.changePhoto(gameId, gamePhotoId, form.getImageUrl(), form.getCaption(), adminId);
    }

    public void move(int gameId, int gamePhotoId, boolean earlier, int adminId) {
        List<Integer> ids = photoIds(gameId);
        int from = ids.indexOf(gamePhotoId);
        int to = earlier ? from - 1 : from + 1;
        if (from >= 0 && to >= 0 && to < ids.size()) {
            Collections.swap(ids, from, to);
            games.setPhotoOrder(gameId, ids, adminId);
        }
    }

    public void remove(int gameId, int gamePhotoId, int adminId) {
        games.getById(gameId);
        games.removePhoto(gameId, gamePhotoId, adminId);
    }

    private int nextSortOrder(int gameId) {
        return games.findPhotos(gameId).stream().mapToInt(GamePhoto::sortOrder).max().orElse(0) + 1;
    }

    private List<Integer> photoIds(int gameId) {
        games.getById(gameId);
        return new ArrayList<>(games.findPhotos(gameId).stream().map(GamePhoto::gamePhotoId).toList());
    }
}
