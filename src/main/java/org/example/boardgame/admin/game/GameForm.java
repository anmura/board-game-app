package org.example.boardgame.admin.game;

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

/**
 * Game create/edit form. The checks repeat the database rules so the form can show messages at once;
 * the database stays the final guard (see GameErrors).
 */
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

    /** Selected options per tag id. */
    private Map<Integer, List<Integer>> tagOptions = new HashMap<>();

    /** Optional first photo when creating. */
    @Size(max = 500)
    @Pattern(regexp = "|https?://\\S+")
    private String photoUrl;

    @Size(max = 200)
    private String photoCaption;

    public static GameForm of(AdminGame game, List<GameRows.Characteristic> characteristics) {
        GameForm form = new GameForm();
        form.code = game.gameCode();
        form.name = game.gameName();
        form.description = game.gameDescription();
        form.dailyPrice = game.dailyPrice();
        form.releaseYear = game.releaseYear();
        form.updatedAt = game.updatedAt();
        for (GameRows.Characteristic c : characteristics) {
            form.tagOptions.computeIfAbsent(c.tagId(), k -> new ArrayList<>()).add(c.tagOptionId());
        }
        return form;
    }

    public List<Integer> selectedOptions(Integer tagId) {
        List<Integer> ids = tagOptions.get(tagId);
        return ids == null ? List.of() : ids.stream().filter(java.util.Objects::nonNull).toList();
    }

    static String blankToNull(String value) {
        return value == null || value.isBlank() ? null : value.trim();
    }

    public String getCode() { return code; }
    public void setCode(String code) { this.code = code == null ? null : code.trim(); }
    public String getName() { return name; }
    public void setName(String name) { this.name = name == null ? null : name.trim(); }
    public String getDescription() { return description; }
    public void setDescription(String description) { this.description = blankToNull(description); }
    public BigDecimal getDailyPrice() { return dailyPrice; }
    public void setDailyPrice(BigDecimal dailyPrice) { this.dailyPrice = dailyPrice; }
    public Integer getReleaseYear() { return releaseYear; }
    public void setReleaseYear(Integer releaseYear) { this.releaseYear = releaseYear; }
    public OffsetDateTime getUpdatedAt() { return updatedAt; }
    public void setUpdatedAt(OffsetDateTime updatedAt) { this.updatedAt = updatedAt; }
    public Map<Integer, List<Integer>> getTagOptions() { return tagOptions; }
    public void setTagOptions(Map<Integer, List<Integer>> tagOptions) { this.tagOptions = tagOptions; }
    public String getPhotoUrl() { return photoUrl; }
    public void setPhotoUrl(String photoUrl) { this.photoUrl = photoUrl == null ? "" : photoUrl.trim(); }
    public String getPhotoCaption() { return photoCaption; }
    public void setPhotoCaption(String photoCaption) { this.photoCaption = blankToNull(photoCaption); }
}
