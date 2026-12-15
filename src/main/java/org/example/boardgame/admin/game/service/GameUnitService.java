package org.example.boardgame.admin.game.service;

import org.example.boardgame.admin.game.form.UnitForm;
import org.example.boardgame.admin.game.repository.AdminGameRepository;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
@Transactional
public class GameUnitService {

    private final AdminGameRepository games;

    public GameUnitService(AdminGameRepository games) {
        this.games = games;
    }

    public void add(int gameId, UnitForm form, int adminId) {
        games.getById(gameId);
        games.addUnit(gameId, form.getInventoryNumber(), form.getConditionNote(), adminId);
    }
}
