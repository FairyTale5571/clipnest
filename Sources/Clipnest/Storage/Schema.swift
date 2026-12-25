/// Database schema, one script per version (PRAGMA user_version).
enum Schema {
    static let v3 = """
    CREATE TABLE link_previews (
        item_id TEXT PRIMARY KEY REFERENCES items(id) ON DELETE CASCADE,
        title   TEXT,
        file    TEXT
    );
    PRAGMA user_version = 3;
    """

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
