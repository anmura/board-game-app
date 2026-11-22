package org.example.boardgame.admin.game;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

/** Adding a photo to an existing game. */
public class PhotoForm {

    @NotBlank
    @Size(max = 500)
    @Pattern(regexp = "https?://\\S+")
    private String imageUrl;

    @Size(max = 200)
    private String caption;

    public String getImageUrl() { return imageUrl; }
    public void setImageUrl(String imageUrl) { this.imageUrl = imageUrl == null ? null : imageUrl.trim(); }
    public String getCaption() { return caption; }
    public void setCaption(String caption) { this.caption = GameForm.blankToNull(caption); }
}
