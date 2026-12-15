package org.example.boardgame.admin.game.form;

import jakarta.validation.constraints.AssertTrue;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

public class UnitInput {

    @Pattern(regexp = "|[A-Za-z0-9-]{1,20}")
    private String inventoryNumber = "";

    @Size(max = 1000)
    private String conditionNote;

    public boolean isFilled() {
        return !inventoryNumber.isEmpty();
    }

    @AssertTrue
    public boolean isNumberGivenForNote() {
        return isFilled() || conditionNote == null;
    }

    public String getInventoryNumber() { return inventoryNumber; }
    public void setInventoryNumber(String inventoryNumber) { this.inventoryNumber = FormText.trimToEmpty(inventoryNumber); }
    public String getConditionNote() { return conditionNote; }
    public void setConditionNote(String conditionNote) { this.conditionNote = FormText.blankToNull(conditionNote); }
}
