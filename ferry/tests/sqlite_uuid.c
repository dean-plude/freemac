/* SQLite's uuid(), uuid_str() and uuid_blob() (freemac 1.367: Clipy's
 * tables take uuid() as their keys' default). A Mac's SQLite has them; where
 * this system's lacks them, Ferry adds them to each database opened. A
 * snapshot call answers an error rather than being missing, and a database
 * closes cleanly after the functions were used. */
#include <stdio.h>
#include <string.h>

typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt sqlite3_stmt;
typedef struct sqlite3_snapshot sqlite3_snapshot;
extern int sqlite3_open(const char *, sqlite3 **);
extern int sqlite3_close(sqlite3 *);
extern int sqlite3_exec(sqlite3 *, const char *, void *, void *, char **);
extern int sqlite3_prepare_v2(sqlite3 *, const char *, int, sqlite3_stmt **, const char **);
extern int sqlite3_step(sqlite3_stmt *);
extern int sqlite3_finalize(sqlite3_stmt *);
extern const unsigned char *sqlite3_column_text(sqlite3_stmt *, int);
extern int sqlite3_snapshot_get(sqlite3 *, const char *, sqlite3_snapshot **);

static void show(sqlite3 *db, const char *what, const char *sql)
{
    sqlite3_stmt *st = NULL;
    if (sqlite3_prepare_v2(db, sql, -1, &st, NULL) != 0 || sqlite3_step(st) != 100 /* SQLITE_ROW */) {
        printf("%s: failed\n", what);
    } else {
        const unsigned char *t = sqlite3_column_text(st, 0);
        printf("%s: %s\n", what, t ? (const char *)t : "NULL");
    }
    sqlite3_finalize(st);
}

int main(void)
{
    for (int round = 0; round < 2; round++) {
        sqlite3 *db = NULL;
        if (sqlite3_open(":memory:", &db) != 0) {
            printf("open failed\n");
            return 1;
        }
        show(db, "uuid is 36 characters", "SELECT length(uuid())");
        show(db, "version 4", "SELECT substr(uuid(), 15, 1)");
        show(db, "two differ", "SELECT uuid() != uuid()");
        show(db, "text to text", "SELECT uuid_str('{0E3A8F2C4B5D4E6F8A9B0C1D2E3F4A5B}')");
        show(db, "blob is 16 bytes", "SELECT length(uuid_blob('0e3a8f2c-4b5d-4e6f-8a9b-0c1d2e3f4a5b'))");
        show(db, "and back", "SELECT uuid_str(uuid_blob('0e3a8f2c-4b5d-4e6f-8a9b-0c1d2e3f4a5b'))");
        show(db, "not a uuid", "SELECT uuid_str('garden')");
        sqlite3_exec(db, "CREATE TABLE t (id TEXT PRIMARY KEY DEFAULT (uuid()), name TEXT)", NULL, NULL, NULL);
        sqlite3_exec(db, "INSERT INTO t (name) VALUES ('a'), ('b')", NULL, NULL, NULL);
        show(db, "default keys", "SELECT count(DISTINCT id) FROM t WHERE length(id) = 36");
        sqlite3_snapshot *snap = NULL;
        printf("snapshot outside WAL: %s\n", sqlite3_snapshot_get(db, "main", &snap) ? "error" : "taken");
        printf("closed: %d\n", sqlite3_close(db));
    }
    return 0;
}
