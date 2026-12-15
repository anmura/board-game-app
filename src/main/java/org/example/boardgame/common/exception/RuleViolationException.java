package org.example.boardgame.common.exception;

public class RuleViolationException extends RuntimeException {

    private static final String VALUE_TOO_LONG = "22001";

    private final String constraint;
    private final String sqlState;

    public RuleViolationException(String constraint, String sqlState, Throwable cause) {
        super(constraint != null ? "Rule " + constraint + " violated" : "Rule violated, SQLSTATE " + sqlState, cause);
        this.constraint = constraint;
        this.sqlState = sqlState;
    }

    public String getConstraint() {
        return constraint;
    }

    public boolean isValueTooLong() {
        return VALUE_TOO_LONG.equals(sqlState);
    }
}
