import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct DBError: Error, CustomStringConvertible {
    let description: String
}

/// Minimal wrapper over the system SQLite3 library (no third-party dependencies).
final class SQLite {
    private var db: OpaquePointer?

    init(path: String, readOnly: Bool = false) throws {
        let flags = (readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE) | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK else {
            let msg = db.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open \(path)"
            sqlite3_close(db)
            throw DBError(description: msg)
        }
        sqlite3_busy_timeout(db, 2000)
        registerFunctions()
    }

    deinit { sqlite3_close(db) }

    private var lastError: DBError { DBError(description: String(cString: sqlite3_errmsg(db))) }

    func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? "unknown error"
            sqlite3_free(err)
            throw DBError(description: msg)
        }
    }

    /// Runs a statement and returns the number of changed rows.
    @discardableResult
    func run(_ sql: String, _ args: [Any?] = []) throws -> Int {
        let stmt = try prepare(sql, args)
        defer { sqlite3_finalize(stmt) }
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw lastError }
        return Int(sqlite3_changes(db))
    }

    func query(_ sql: String, _ args: [Any?] = [], _ body: (Row) throws -> Void) throws {
        let stmt = try prepare(sql, args)
        defer { sqlite3_finalize(stmt) }
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { throw lastError }
            try body(Row(stmt: stmt))
        }
    }

    func scalarInt(_ sql: String, _ args: [Any?] = []) -> Int? {
        var v: Int?
        try? query(sql, args) { v = $0.isNull(0) ? nil : $0.int(0) }
        return v
    }

    func scalarString(_ sql: String, _ args: [Any?] = []) -> String? {
        var v: String?
        try? query(sql, args) { v = $0.string(0) }
        return v
    }

    func transaction(_ body: () throws -> Void) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            try body()
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    private func prepare(_ sql: String, _ args: [Any?]) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw lastError }
        for (i, arg) in args.enumerated() {
            let idx = Int32(i + 1)
            switch arg {
            case nil: sqlite3_bind_null(stmt, idx)
            case let v as Int: sqlite3_bind_int64(stmt, idx, Int64(v))
            case let v as Int64: sqlite3_bind_int64(stmt, idx, v)
            case let v as Bool: sqlite3_bind_int64(stmt, idx, v ? 1 : 0)
            case let v as Double: sqlite3_bind_double(stmt, idx, v)
            case let v as CGFloat: sqlite3_bind_double(stmt, idx, Double(v))
            case let v as String: sqlite3_bind_text(stmt, idx, v, -1, SQLITE_TRANSIENT)
            default:
                sqlite3_finalize(stmt)
                throw DBError(description: "unsupported bind type \(type(of: arg!))")
            }
        }
        return stmt
    }

    /// `ci_contains(text, query)` — Unicode case-insensitive substring match, for queries too short for FTS trigrams.
    private func registerFunctions() {
        sqlite3_create_function(db, "ci_contains", 2, SQLITE_UTF8 | SQLITE_DETERMINISTIC, nil, { ctx, _, argv in
            guard let argv, let a = sqlite3_value_text(argv[0]), let b = sqlite3_value_text(argv[1]) else {
                sqlite3_result_int(ctx, 0)
                return
            }
            let found = String(cString: a).localizedCaseInsensitiveContains(String(cString: b))
            sqlite3_result_int(ctx, found ? 1 : 0)
        }, nil, nil)
    }

    struct Row {
        let stmt: OpaquePointer?

        func isNull(_ i: Int32) -> Bool { sqlite3_column_type(stmt, i) == SQLITE_NULL }

        func string(_ i: Int32) -> String? {
            guard !isNull(i), let c = sqlite3_column_text(stmt, i) else { return nil }
            return String(cString: c)
        }

        func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
        func double(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
        func optDouble(_ i: Int32) -> Double? { isNull(i) ? nil : double(i) }
    }
}

enum Schema {
    static let version = 2

    static let v2 = """
    ALTER TABLE items ADD COLUMN pinned_at REAL;
    PRAGMA user_version = 2;
    """

    static let v1 = """
    CREATE TABLE items (
        seq           INTEGER PRIMARY KEY AUTOINCREMENT,
        id            TEXT NOT NULL UNIQUE,
        kind          TEXT NOT NULL,
        date          REAL NOT NULL,
        text          TEXT,
        file_paths    TEXT,
        file_names    TEXT,
        image_w       REAL,
        image_h       REAL,
        source_bundle TEXT,
        source_name   TEXT,
        content_hash  TEXT NOT NULL UNIQUE
    );
    CREATE INDEX items_date ON items(date DESC);
    CREATE INDEX items_kind_date ON items(kind, date DESC);

    CREATE TABLE representations (
        item_id    TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
        item_index INTEGER NOT NULL,
        rep_index  INTEGER NOT NULL,
        type       TEXT NOT NULL,
        file       TEXT NOT NULL,
        PRIMARY KEY (item_id, item_index, rep_index)
    );

    CREATE TABLE pinboards (
        id          TEXT PRIMARY KEY,
        name        TEXT NOT NULL,
        color_index INTEGER NOT NULL,
        sort_order  INTEGER NOT NULL
    );

    CREATE TABLE item_pinboards (
        item_id     TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
        pinboard_id TEXT NOT NULL REFERENCES pinboards(id) ON DELETE CASCADE,
        PRIMARY KEY (item_id, pinboard_id)
    );
    CREATE INDEX item_pinboards_board ON item_pinboards(pinboard_id);

    -- Substring search (any language, case-insensitive) via trigram full-text index.
    CREATE VIRTUAL TABLE items_fts USING fts5(
        text, source_name, file_names,
        content='items', content_rowid='seq', tokenize='trigram'
    );
    CREATE TRIGGER items_ai AFTER INSERT ON items BEGIN
        INSERT INTO items_fts(rowid, text, source_name, file_names)
        VALUES (new.seq, new.text, new.source_name, new.file_names);
    END;
    CREATE TRIGGER items_ad AFTER DELETE ON items BEGIN
        INSERT INTO items_fts(items_fts, rowid, text, source_name, file_names)
        VALUES ('delete', old.seq, old.text, old.source_name, old.file_names);
    END;
    CREATE TRIGGER items_au AFTER UPDATE OF text, source_name, file_names ON items BEGIN
        INSERT INTO items_fts(items_fts, rowid, text, source_name, file_names)
        VALUES ('delete', old.seq, old.text, old.source_name, old.file_names);
        INSERT INTO items_fts(rowid, text, source_name, file_names)
        VALUES (new.seq, new.text, new.source_name, new.file_names);
    END;

    PRAGMA user_version = 1;
    """
}
