package org.example.boardgame.admin.game.form;

import jakarta.validation.constraints.AssertTrue;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

public class PhotoInput {

    @Size(max = 500)
    @Pattern(regexp = "|https?://\\S+")
    private String imageUrl = "";

    @Size(max = 200)
    private String caption;

    public boolean isFilled() {
        return !imageUrl.isEmpty();
    }

    @AssertTrue
    public boolean isUrlGivenForCaption() {
        return isFilled() || caption == null;
    }

    public String getImageUrl() { return imageUrl; }
    public void setImageUrl(String imageUrl) { this.imageUrl = FormText.trimToEmpty(imageUrl); }
    public String getCaption() { return caption; }
    public void setCaption(String caption) { this.caption = FormText.blankToNull(caption); }
}
