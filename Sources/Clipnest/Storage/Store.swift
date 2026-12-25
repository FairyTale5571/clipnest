import AppKit
import Foundation

/// History + pinboards in SQLite (~/Library/Application Support/Clipnest/clipnest.sqlite).
/// Raw pasteboard data lives next to it in blobs/. The history itself never leaves the Mac.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    /// The page of items matching the current filter, newest first.
    @Published private(set) var results: [ClipItem] = []
    @Published private(set) var pinboards: [Pinboard] = []
    @Published private(set) var totalCount = 0
    @Published private(set) var pinnedCount = 0

    private(set) var filter = ClipFilter()
    private var hasMore = false
    private let pageSize = 200

    let dir: URL
    let blobDir: URL
    private var db: SQLite!

    /// How long and how many items to keep; 0 means no limit.
    struct Retention {
        var keepDays = 0
        var limit = 0

        @MainActor static func fromSettings() -> Retention {
            Retention(keepDays: AppSettings.shared.keepDays, limit: AppSettings.shared.historyLimit)
        }
    }

    private let retention: @MainActor () -> Retention

    /// The app uses `shared`; tests pass a temporary folder and their own limits.
    init(dir: URL = AppPaths.data, retention: @escaping @MainActor () -> Retention = Retention.fromSettings) {
        self.dir = dir
        self.retention = retention
        blobDir = dir.appendingPathComponent("blobs", isDirectory: true)
        try? FileManager.default.createDirectory(at: blobDir, withIntermediateDirectories: true)
        // History may contain sensitive data: keep the folder private to this user.
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)

        do {
            db = try SQLite(path: dir.appendingPathComponent("clipnest.sqlite").path)
            try migrateSchema()
            try importLegacyJSONIfNeeded()
        } catch {
            NSLog("Clipnest: database error, falling back to memory: \(error)")
            db = try? SQLite(path: ":memory:")
            try? migrateSchema()
        }

        loadPinboards()
        removeOrphanBlobs()
        applyRetention(reload: false)
        reload(keepLoaded: false)
    }

    // MARK: Schema & migration

    private func migrateSchema() throws {
        try db.exec("PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA foreign_keys = ON;")
        let version = db.scalarInt("PRAGMA user_version") ?? 0
        if version < 1 {
            try db.transaction { try db.exec(Schema.v1) }
        }
        if version < 2 {
            try db.transaction { try db.exec(Schema.v2) }
        }
        if version < 3 {
            try db.transaction { try db.exec(Schema.v3) }
        }
    }

    private struct LegacyItem: Decodable {
        var id: UUID
        var kind: ClipKind
        var date: Date
        var text: String?
        var filePaths: [String]?
        var imageSize: CGSize?
        var sourceBundleID: String?
        var sourceName: String?
        var items: [[Representation]]
        var contentHash: String
        var pinboards: Set<UUID>?
    }

    private struct LegacyIndex: Decodable {
        var items: [LegacyItem]
        var pinboards: [Pinboard]
    }

    /// One-time import of the old index.json store; the JSON file is removed after a successful commit.
    private func importLegacyJSONIfNeeded() throws {
        let url = dir.appendingPathComponent("index.json")
        guard let data = try? Data(contentsOf: url) else { return }
        guard let idx = try? JSONDecoder().decode(LegacyIndex.self, from: data) else {
            NSLog("Clipnest: index.json could not be read, leaving it in place")
            return
        }
        try db.transaction {
            for (n, pb) in idx.pinboards.enumerated() {
                try db.run("INSERT OR IGNORE INTO pinboards (id, name, color_index, sort_order) VALUES (?, ?, ?, ?)",
                           [pb.id.uuidString, pb.name, pb.colorIndex, n + 1])
            }
            for it in idx.items {
                let item = ClipItem(id: it.id, kind: it.kind, date: it.date, text: it.text, filePaths: it.filePaths,
                                    imageSize: it.imageSize, sourceBundleID: it.sourceBundleID,
                                    sourceName: it.sourceName, contentHash: it.contentHash,
                                    pinboards: it.pinboards ?? [])
                try insert(item, reps: it.items)
            }
        }
        try FileManager.default.removeItem(at: url)
        NSLog("Clipnest: imported \(idx.items.count) items from index.json")
    }

    // MARK: Reading

    func setFilter(_ f: ClipFilter) {
        guard f != filter else { return }
        filter = f
        reload(keepLoaded: false)
    }

    /// Re-runs the current query. `keepLoaded` keeps as many rows as are already on screen.
    func reload(keepLoaded: Bool = true) {
        let limit = keepLoaded ? max(pageSize, results.count) : pageSize
        let rows = fetch(limit: limit + 1, offset: 0)
        hasMore = rows.count > limit
        results = Array(rows.prefix(limit))
        totalCount = db.scalarInt("SELECT count(*) FROM items") ?? 0
        pinnedCount = db.scalarInt("""
            SELECT count(*) FROM items i
            WHERE i.pinned_at IS NOT NULL OR EXISTS (SELECT 1 FROM item_pinboards p WHERE p.item_id = i.id)
            """) ?? 0
    }

    /// Loads the next page when the user gets close to the end of what is loaded.
    func loadMoreIfNeeded(currentIndex: Int) {
        guard hasMore, currentIndex >= results.count - 30 else { return }
        let rows = fetch(limit: pageSize + 1, offset: results.count)
        hasMore = rows.count > pageSize
        results += rows.prefix(pageSize)
    }

    private func fetch(limit: Int, offset: Int) -> [ClipItem] {
        var conditions: [String] = []
        var args: [Any?] = []

        if case .pinboard(let id) = filter.tab {
            conditions.append("EXISTS (SELECT 1 FROM item_pinboards p WHERE p.item_id = i.id AND p.pinboard_id = ?)")
            args.append(id.uuidString)
        }
        if let k = filter.kind {
            conditions.append("i.kind = ?")
            args.append(k.rawValue)
        }
        let q = filter.query.trimmingCharacters(in: .whitespaces)
        if q.unicodeScalars.count >= 3 {
            conditions.append("i.seq IN (SELECT rowid FROM items_fts WHERE items_fts MATCH ?)")
            args.append("\"" + q.replacingOccurrences(of: "\"", with: "\"\"") + "\"")
        } else if !q.isEmpty {
            conditions.append("(ci_contains(i.text, ?) OR ci_contains(i.source_name, ?) OR ci_contains(i.file_names, ?))")
            args += [q, q, q]
        }

        var sql = """
        SELECT i.id, i.kind, i.date, i.text, i.file_paths, i.image_w, i.image_h,
               i.source_bundle, i.source_name, i.content_hash,
               (SELECT group_concat(pinboard_id) FROM item_pinboards p WHERE p.item_id = i.id),
               i.pinned_at, l.item_id, l.title, l.file
        FROM items i LEFT JOIN link_previews l ON l.item_id = i.id
        """
        if !conditions.isEmpty { sql += " WHERE " + conditions.joined(separator: " AND ") }
        // Pinned items first (most recently pinned on top), then the rest by date.
        sql += " ORDER BY i.pinned_at IS NULL, i.pinned_at DESC, i.date DESC LIMIT ? OFFSET ?"
        args += [limit, offset]

        var out: [ClipItem] = []
        do {
            try db.query(sql, args) { r in
                guard let id = r.string(0).flatMap(UUID.init(uuidString:)),
                      let kind = r.string(1).flatMap(ClipKind.init(rawValue:)) else { return }
                let paths = r.string(4).flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) }
                var size: CGSize?
                if let w = r.optDouble(5), let h = r.optDouble(6) { size = CGSize(width: w, height: h) }
                let boards = Set((r.string(10) ?? "").split(separator: ",").compactMap { UUID(uuidString: String($0)) })
                out.append(ClipItem(id: id, kind: kind, date: Date(timeIntervalSince1970: r.double(2)), text: r.string(3),
                                    filePaths: paths, imageSize: size, sourceBundleID: r.string(7),
                                    sourceName: r.string(8), contentHash: r.string(9) ?? "", pinboards: boards,
                                    pinnedAt: r.optDouble(11).map(Date.init(timeIntervalSince1970:)),
                                    linkPreview: r.isNull(12) ? nil : LinkPreview(title: r.string(13), imageFile: r.string(14))))
            }
        } catch {
            NSLog("Clipnest: query failed: \(error)")
        }
        return out
    }

    func representations(for id: UUID) -> [[Representation]] {
        var groups: [Int: [Representation]] = [:]
        try? db.query("SELECT item_index, type, file FROM representations WHERE item_id = ? ORDER BY item_index, rep_index",
                      [id.uuidString]) { r in
            groups[r.int(0), default: []].append(Representation(type: r.string(1) ?? "", file: r.string(2) ?? ""))
        }
        return groups.keys.sorted().map { groups[$0]! }
    }

    func blobURL(_ name: String) -> URL { blobDir.appendingPathComponent(name) }

    func data(for rep: Representation) -> Data? { try? Data(contentsOf: blobURL(rep.file)) }

    // MARK: Writing history

    private func insert(_ item: ClipItem, reps: [[Representation]]) throws {
        let pathsJSON = item.filePaths.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) }
        let names = item.filePaths?.map { ($0 as NSString).lastPathComponent }.joined(separator: " ")
        let changed = try db.run("""
            INSERT OR IGNORE INTO items (id, kind, date, text, file_paths, file_names, image_w, image_h,
                                         source_bundle, source_name, content_hash)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, [item.id.uuidString, item.kind.rawValue, item.date.timeIntervalSince1970, item.text, pathsJSON, names,
                  item.imageSize.map { Double($0.width) }, item.imageSize.map { Double($0.height) },
                  item.sourceBundleID, item.sourceName, item.contentHash])
        guard changed > 0 else { return } // duplicate content
        for (i, group) in reps.enumerated() {
            for (j, r) in group.enumerated() {
                try db.run("INSERT INTO representations (item_id, item_index, rep_index, type, file) VALUES (?, ?, ?, ?, ?)",
                           [item.id.uuidString, i, j, r.type, r.file])
            }
        }
        for board in item.pinboards {
            try db.run("INSERT OR IGNORE INTO item_pinboards (item_id, pinboard_id) VALUES (?, ?)",
                       [item.id.uuidString, board.uuidString])
        }
    }

    /// If identical content is already stored, move it to the top and return true.
    func bump(hash: String, sourceBundleID: String?, sourceName: String?) -> Bool {
        guard let id = db.scalarString("SELECT id FROM items WHERE content_hash = ?", [hash]) else { return false }
        _ = try? db.run("UPDATE items SET date = ?, source_bundle = ?, source_name = ? WHERE id = ?",
                    [Date().timeIntervalSince1970, sourceBundleID, sourceName, id])
        reload()
        return true
    }

    func add(_ item: ClipItem, reps: [[Representation]]) {
        do {
            try db.transaction { try insert(item, reps: reps) }
        } catch {
            NSLog("Clipnest: insert failed: \(error)")
            for group in reps { for r in group { try? FileManager.default.removeItem(at: blobURL(r.file)) } }
            return
        }
        applyRetention(reload: false)
        reload()
    }

    /// Saves a loaded preview; does nothing if the item was deleted in the meantime.
    func setLinkPreview(_ id: UUID, title: String?, image: Data?) {
        guard db.scalarInt("SELECT 1 FROM items WHERE id = ?", [id.uuidString]) != nil else { return }
        var file: String?
        if let image {
            let name = "\(id.uuidString)-preview"
            if (try? image.write(to: blobURL(name))) != nil { file = name }
        }
        do {
            try db.run("INSERT OR REPLACE INTO link_previews (item_id, title, file) VALUES (?, ?, ?)", [id.uuidString, title, file])
        } catch {
            NSLog("Clipnest: saving a link preview failed: \(error)")
            if let file { try? FileManager.default.removeItem(at: blobURL(file)) }
            return
        }
        ThumbnailCache.forget(id)
        reload()
    }

    func moveToTop(_ id: UUID) {
        _ = try? db.run("UPDATE items SET date = ? WHERE id = ?", [Date().timeIntervalSince1970, id.uuidString])
        reload()
    }

    func delete(_ id: UUID) {
        deleteItems([id.uuidString])
        reload()
    }

    func togglePinToTop(_ id: UUID) {
        _ = try? db.run("UPDATE items SET pinned_at = CASE WHEN pinned_at IS NULL THEN ? ELSE NULL END WHERE id = ?",
                    [Date().timeIntervalSince1970, id.uuidString])
        applyRetention(reload: false)
        reload()
    }

    /// Removes everything that is not pinned or saved to a pinboard.
    func clearHistory() {
        deleteItems(unpinnedIDs(""))
        reload()
    }

    func applyRetention(reload shouldReload: Bool = true) {
        let r = retention()
        var ids = Set<String>()
        if r.keepDays > 0 {
            let cutoff = Date().addingTimeInterval(-Double(r.keepDays) * 86_400).timeIntervalSince1970
            ids.formUnion(unpinnedIDs("AND date < ?", [cutoff]))
        }
        if r.limit > 0 {
            ids.formUnion(unpinnedIDs("ORDER BY date DESC LIMIT -1 OFFSET ?", [r.limit]))
        }
        guard !ids.isEmpty else { return }
        deleteItems(Array(ids))
        if shouldReload { reload() }
    }

    private func unpinnedIDs(_ suffix: String, _ args: [Any?] = []) -> [String] {
        var ids: [String] = []
        try? db.query("""
            SELECT id FROM items
            WHERE pinned_at IS NULL
              AND NOT EXISTS (SELECT 1 FROM item_pinboards p WHERE p.item_id = items.id) \(suffix)
            """,
                      args) { r in if let id = r.string(0) { ids.append(id) } }
        return ids
    }

    private func deleteItems(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        var files: [String] = []
        do {
            try db.transaction {
                for id in ids {
                    try db.query("""
                        SELECT file FROM representations WHERE item_id = ?1
                        UNION ALL SELECT file FROM link_previews WHERE item_id = ?1
                        """, [id]) { r in
                        if let f = r.string(0) { files.append(f) }
                    }
                    try db.run("DELETE FROM items WHERE id = ?", [id])
                }
            }
        } catch {
            NSLog("Clipnest: delete failed: \(error)")
            return
        }
        for f in files { try? FileManager.default.removeItem(at: blobURL(f)) }
        for id in ids { if let u = UUID(uuidString: id) { ThumbnailCache.forget(u) } }
    }

    private func removeOrphanBlobs() {
        var referenced = Set<String>()
        try? db.query("SELECT file FROM representations UNION ALL SELECT file FROM link_previews") { r in if let f = r.string(0) { referenced.insert(f) } }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: blobDir.path)) ?? []
        for f in files where !referenced.contains(f) {
            try? FileManager.default.removeItem(at: blobURL(f))
        }
    }

    // MARK: Pinboards

    private func loadPinboards() {
        var out: [Pinboard] = []
        try? db.query("SELECT id, name, color_index FROM pinboards ORDER BY sort_order") { r in
            if let id = r.string(0).flatMap(UUID.init(uuidString:)) {
                out.append(Pinboard(id: id, name: r.string(1) ?? "", colorIndex: r.int(2)))
            }
        }
        pinboards = out
    }

    func togglePin(_ id: UUID, board: UUID) {
        let removed = (try? db.run("DELETE FROM item_pinboards WHERE item_id = ? AND pinboard_id = ?",
                                   [id.uuidString, board.uuidString])) ?? 0
        if removed == 0 {
            _ = try? db.run("INSERT OR IGNORE INTO item_pinboards (item_id, pinboard_id) VALUES (?, ?)",
                        [id.uuidString, board.uuidString])
        }
        applyRetention(reload: false)
        reload()
    }

    @discardableResult
    func addPinboard(name: String = L("Новый пинборд")) -> Pinboard {
        let pb = Pinboard(name: name, colorIndex: pinboards.count % Pinboard.palette.count)
        _ = try? db.run("""
            INSERT INTO pinboards (id, name, color_index, sort_order)
            VALUES (?, ?, ?, (SELECT coalesce(max(sort_order), 0) + 1 FROM pinboards))
            """, [pb.id.uuidString, pb.name, pb.colorIndex])
        loadPinboards()
        return pb
    }

    func renamePinboard(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = try? db.run("UPDATE pinboards SET name = ? WHERE id = ?", [trimmed, id.uuidString])
        loadPinboards()
    }

    func setPinboardColor(_ id: UUID, colorIndex: Int) {
        _ = try? db.run("UPDATE pinboards SET color_index = ? WHERE id = ?", [colorIndex, id.uuidString])
        loadPinboards()
        reload()
    }

    func deletePinboard(_ id: UUID) {
        _ = try? db.run("DELETE FROM pinboards WHERE id = ?", [id.uuidString]) // item links go via ON DELETE CASCADE
        loadPinboards()
        applyRetention(reload: false)
        reload()
    }

    func pinboard(_ id: UUID) -> Pinboard? { pinboards.first { $0.id == id } }

    /// SQLite commits each write immediately; kept for the app's termination hook.
    func saveNow() {
        try? db.exec("PRAGMA wal_checkpoint(PASSIVE)")
    }
}
