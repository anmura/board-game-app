package org.example.boardgame.admin.game.form;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

/** Adding a unit (a physical copy) to an existing game. */
public class UnitForm {

    @NotBlank
    @Pattern(regexp = "[A-Za-z0-9-]{1,20}")
    private String inventoryNumber;

    @Size(max = 1000)
    private String conditionNote;

    public String getInventoryNumber() { return inventoryNumber; }
    public void setInventoryNumber(String inventoryNumber) {
        this.inventoryNumber = FormText.trim(inventoryNumber);
    }
    public String getConditionNote() { return conditionNote; }
    public void setConditionNote(String conditionNote) { this.conditionNote = FormText.blankToNull(conditionNote); }
}
