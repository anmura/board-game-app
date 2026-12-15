package org.example.boardgame.common.database;

import org.example.boardgame.common.exception.RuleViolationException;

import org.postgresql.util.PSQLException;
import org.postgresql.util.ServerErrorMessage;
import org.springframework.core.NestedExceptionUtils;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import java.util.List;
import java.util.function.Supplier;

@Component
public class DatabaseFunctions {

    /** SQLSTATE classes of refused rules: 22 data exception, 23 integrity constraint violation. */
    private static final List<String> RULE_CLASSES = List.of("22", "23");

    private final JdbcClient jdbc;

    public DatabaseFunctions(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    public Integer call(String sql, Object... params) {
        List<Integer> ids = translated(() -> jdbc.sql(sql).params(params).query(Integer.class).list());
        return ids.isEmpty() ? null : ids.get(0);
    }

    public void execute(String sql) {
        translated(() -> jdbc.sql(sql).update());
    }

    private static <T> T translated(Supplier<T> statement) {
        try {
            return statement.get();
        } catch (DataAccessException e) {
            throw translate(e);
        }
    }

    private static RuntimeException translate(DataAccessException exception) {
        if (!(NestedExceptionUtils.getMostSpecificCause(exception) instanceof PSQLException psql)) {
            return exception;
        }
        String constraint = constraintOf(psql);
        if (constraint == null && !isRuleState(psql.getSQLState())) {
            return exception;
        }
        return new RuleViolationException(constraint, psql.getSQLState(), exception);
    }

    private static String constraintOf(PSQLException psql) {
        ServerErrorMessage message = psql.getServerErrorMessage();
        return message == null ? null : message.getConstraint();
    }

    private static boolean isRuleState(String sqlState) {
        return sqlState != null && RULE_CLASSES.contains(sqlState.substring(0, 2));
    }
}
