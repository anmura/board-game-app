package org.example.boardgame.admin.game.form;

import org.example.boardgame.admin.game.dto.GameDetailsDto;
import org.example.boardgame.admin.game.dto.TagGroupDto;
import org.example.boardgame.admin.game.model.AdminGame;
import org.example.boardgame.admin.game.model.GameCharacteristic;

import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import org.springframework.format.annotation.DateTimeFormat;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

public class GameForm {

    @NotBlank
    @Pattern(regexp = "[A-Za-z0-9-]{1,20}")
    private String code;

    @NotBlank
    @Size(max = 100)
    private String name;

    private String description;

    @NotNull
    @DecimalMin("0.01")
    @Digits(integer = 6, fraction = 2)
    private BigDecimal dailyPrice;

    @Min(1900)
    @Max(2100)
    private Integer releaseYear;

    /** Last change time of the game when the form was opened (optimistic locking); null when creating. */
    @DateTimeFormat(iso = DateTimeFormat.ISO.DATE_TIME)
    private OffsetDateTime updatedAt;

    /** End time of the edit lock taken when this form window was opened: identifies the window; null when creating. */
    @DateTimeFormat(iso = DateTimeFormat.ISO.DATE_TIME)
    private OffsetDateTime editLock;

    private Map<Integer, List<Integer>> tagOptions = new HashMap<>();

    @Valid
    private List<PhotoInput> photos = new ArrayList<>(List.of(new PhotoInput()));

    @Valid
    private List<UnitInput> units = new ArrayList<>();

    public static GameForm of(AdminGame game, List<GameCharacteristic> characteristics) {
        GameForm form = new GameForm();
        form.code = game.gameCode();
        form.name = game.gameName();
        form.description = game.gameDescription();
        form.dailyPrice = game.dailyPrice();
        form.releaseYear = game.releaseYear();
        form.updatedAt = game.updatedAt();
        form.editLock = game.editLockedUntil();
        form.tagOptions = TagGroupDto.selectedByTag(characteristics);
        return form;
    }

    public GameDetailsDto toDetails() {
        return new GameDetailsDto(code, name, description, dailyPrice, releaseYear);
    }

    public List<Integer> selectedOptions(Integer tagId) {
        List<Integer> ids = tagOptions.get(tagId);
        return ids == null ? List.of() : ids.stream().filter(Objects::nonNull).toList();
    }

    public List<PhotoInput> filledPhotos() {
        return photos.stream().filter(Objects::nonNull).filter(PhotoInput::isFilled).toList();
    }

    public List<UnitInput> filledUnits() {
        return units.stream().filter(Objects::nonNull).filter(UnitInput::isFilled).toList();
    }

    public String getCode() { return code; }
    public void setCode(String code) { this.code = FormText.trim(code); }
    public String getName() { return name; }
    public void setName(String name) { this.name = FormText.trim(name); }
    public String getDescription() { return description; }
    public void setDescription(String description) { this.description = FormText.blankToNull(description); }
    public BigDecimal getDailyPrice() { return dailyPrice; }
    public void setDailyPrice(BigDecimal dailyPrice) { this.dailyPrice = dailyPrice; }
    public Integer getReleaseYear() { return releaseYear; }
    public void setReleaseYear(Integer releaseYear) { this.releaseYear = releaseYear; }
    public OffsetDateTime getUpdatedAt() { return updatedAt; }
    public void setUpdatedAt(OffsetDateTime updatedAt) { this.updatedAt = updatedAt; }
    public Map<Integer, List<Integer>> getTagOptions() { return tagOptions; }
    public void setTagOptions(Map<Integer, List<Integer>> tagOptions) { this.tagOptions = tagOptions; }
    public List<PhotoInput> getPhotos() { return photos; }
    public void setPhotos(List<PhotoInput> photos) { this.photos = photos; }
    public List<UnitInput> getUnits() { return units; }
    public void setUnits(List<UnitInput> units) { this.units = units; }

    public OffsetDateTime getEditLock() { return editLock; }
    public void setEditLock(OffsetDateTime editLock) { this.editLock = editLock; }
}
