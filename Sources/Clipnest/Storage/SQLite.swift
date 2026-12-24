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
