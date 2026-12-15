import io.zonky.test.db.postgres.embedded.EmbeddedPostgres;
import org.example.boardgame.config.DatabaseInitProperties;
import org.example.boardgame.config.DatabaseInitializer;
import org.springframework.core.io.support.PathMatchingResourcePatternResolver;

import java.io.PrintWriter;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.Statement;

/**
 * Builds a throwaway database from db/init and writes its tables, columns, constraints and indexes
 * as tables.tsv, columns.tsv and constraints.tsv into the directory given as the first argument.
 */
public class Extract {
    public static void main(String[] args) throws Exception {
        Path out = Path.of(args[0]);
        try (EmbeddedPostgres pg = EmbeddedPostgres.builder().start()) {
            String url = pg.getJdbcUrl("postgres", "board_game_ea");
            new DatabaseInitializer(url, "postgres", "postgres",
                    new DatabaseInitProperties(true, "postgres", "classpath:db/init/*.sql", "app_user"),
                    new PathMatchingResourcePatternResolver()).initialize();
            try (Connection c = DriverManager.getConnection(url, "postgres", "postgres");
                 Statement st = c.createStatement()) {
                // table | comment
                dump(st, out.resolve("tables.tsv"), """
                        SELECT c.relname, coalesce(obj_description(c.oid, 'pg_class'), '')
                        FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
                        ORDER BY c.relname""");
                // table | position | name | type | length | precision | scale | not null | default | comment | in PK | in FK
                dump(st, out.resolve("columns.tsv"), """
                        SELECT col.table_name, col.ordinal_position - 1,
                               col.column_name,
                               coalesce(col.domain_name, upper(CASE col.data_type
                                   WHEN 'character varying' THEN 'varchar'
                                   WHEN 'timestamp without time zone' THEN 'timestamp'
                                   WHEN 'timestamp with time zone' THEN 'timestamptz'
                                   ELSE col.data_type END)),
                               CASE WHEN col.domain_name IS NULL THEN coalesce(col.character_maximum_length, 0) ELSE 0 END,
                               CASE WHEN col.domain_name IS NULL AND col.data_type = 'numeric' THEN coalesce(col.numeric_precision, 0) ELSE 0 END,
                               CASE WHEN col.domain_name IS NULL AND col.data_type = 'numeric' THEN coalesce(col.numeric_scale, 0) ELSE 0 END,
                               CASE WHEN col.is_nullable = 'NO'
                                         OR coalesce((SELECT typ.typnotnull FROM pg_type typ
                                                      WHERE typ.typname = col.domain_name
                                                        AND typ.typnamespace = 'public'::regnamespace), FALSE)
                                    THEN 1 ELSE 0 END,
                               coalesce(CASE WHEN col.is_identity = 'YES' THEN 'GENERATED ' || col.identity_generation || ' AS IDENTITY'
                                             ELSE col.column_default END, ''),
                               coalesce(col_description(format('%I', col.table_name)::regclass, col.ordinal_position::int), ''),
                               CASE WHEN EXISTS (SELECT 1 FROM pg_constraint k
                                                 WHERE k.conrelid = format('%I', col.table_name)::regclass AND k.contype = 'p'
                                                   AND col.ordinal_position::smallint = ANY (k.conkey)) THEN 1 ELSE 0 END,
                               CASE WHEN EXISTS (SELECT 1 FROM pg_constraint k
                                                 WHERE k.conrelid = format('%I', col.table_name)::regclass AND k.contype = 'f'
                                                   AND col.ordinal_position::smallint = ANY (k.conkey)) THEN 1 ELSE 0 END
                        FROM information_schema.columns col
                        INNER JOIN information_schema.tables t
                            ON t.table_schema = col.table_schema AND t.table_name = col.table_name AND t.table_type = 'BASE TABLE'
                        WHERE col.table_schema = 'public'
                        ORDER BY col.table_name, col.ordinal_position""");
                // kind | table | name | columns | definition | referenced table | referenced key
                dump(st, out.resolve("constraints.tsv"), """
                        SELECT CASE k.contype WHEN 'p' THEN 'PK' WHEN 'f' THEN 'FK' WHEN 'u' THEN 'unique'
                                              WHEN 'c' THEN 'check' WHEN 'x' THEN 'exclude' END,
                               rel.relname, k.conname,
                               (SELECT string_agg(a.attname, ',' ORDER BY u.ord)
                                FROM unnest(k.conkey) WITH ORDINALITY AS u (attnum, ord)
                                JOIN pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = u.attnum),
                               pg_get_constraintdef(k.oid),
                               coalesce(ref.relname, ''),
                               coalesce(refidx.relname, '')
                        FROM pg_constraint k
                        JOIN pg_class rel ON rel.oid = k.conrelid
                        LEFT JOIN pg_class ref ON ref.oid = k.confrelid
                        LEFT JOIN pg_class refidx ON refidx.oid = k.conindid AND k.contype = 'f'
                        WHERE rel.relnamespace = 'public'::regnamespace AND rel.relkind = 'r'
                          AND k.contype IN ('p', 'f', 'u', 'c', 'x')
                        UNION ALL
                        SELECT CASE WHEN i.indisunique THEN 'unique' ELSE 'index' END,
                               tab.relname, idx.relname,
                               coalesce((SELECT string_agg(a.attname, ',' ORDER BY u.ord)
                                         FROM unnest(i.indkey) WITH ORDINALITY AS u (attnum, ord)
                                         JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = u.attnum
                                         WHERE u.attnum > 0), ''),
                               pg_get_indexdef(i.indexrelid), '', ''
                        FROM pg_index i
                        JOIN pg_class idx ON idx.oid = i.indexrelid
                        JOIN pg_class tab ON tab.oid = i.indrelid
                        WHERE tab.relnamespace = 'public'::regnamespace AND tab.relkind = 'r'
                          AND NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conindid = i.indexrelid AND k.contype IN ('p', 'u', 'x'))
                        ORDER BY 2, 1, 3""");
            }
        }
    }

    private static void dump(Statement st, Path file, String sql) throws Exception {
        try (ResultSet rs = st.executeQuery(sql);
             PrintWriter w = new PrintWriter(Files.newBufferedWriter(file, StandardCharsets.UTF_8))) {
            int n = rs.getMetaData().getColumnCount();
            while (rs.next()) {
                StringBuilder line = new StringBuilder();
                for (int i = 1; i <= n; i++) {
                    if (i > 1) line.append('\t');
                    String v = rs.getString(i);
                    line.append(v == null ? "" : v.replace("\t", " ").replace("\r", " ").replace("\n", " "));
                }
                w.println(line);
            }
        }
    }
}
