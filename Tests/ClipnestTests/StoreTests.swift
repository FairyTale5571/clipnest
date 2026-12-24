import XCTest
@testable import Clipnest

@MainActor
final class StoreTests: StoreTestCase {
    func testHistorySurvivesReopening() throws {
        try add("привет", to: makeStore())
        let store = makeStore()
        XCTAssertEqual(store.texts, ["привет"])
        let rep = try XCTUnwrap(store.representations(for: store.results[0].id).first?.first)
        XCTAssertEqual(store.data(for: rep), Data("привет".utf8))
    }

    func testSearchIgnoresCaseIncludingCyrillic() throws {
        let store = makeStore()
        try add("Базы данных", to: store, source: "Google Chrome")
        try add("другое", to: store)
        XCTAssertEqual(store.search("БАЗЫ"), ["Базы данных"])
        XCTAssertEqual(store.search("бА"), ["Базы данных"], "short queries do not use the index")
        XCTAssertEqual(store.search("chrome"), ["Базы данных"], "source app is searchable")
        XCTAssertEqual(store.search("нет такого"), [])
    }

    func testSearchTreatsSpecialCharactersAsText() throws {
        let store = makeStore()
        try add("say \"hello\" OR 100%_*", to: store)
        try add("другое", to: store)
        for q in ["\"hello\"", "OR 100", "%_*", "%"] { XCTAssertEqual(store.search(q).count, 1, q) }
    }

    func testSameContentMovesUpInsteadOfDuplicating() throws {
        let store = makeStore()
        try add("первый", to: store, daysAgo: 2)
        try add("второй", to: store, daysAgo: 1)
        XCTAssertTrue(store.bump(hash: "первый", sourceBundleID: nil, sourceName: nil))
        XCTAssertFalse(store.bump(hash: "третий", sourceBundleID: nil, sourceName: nil))
        XCTAssertEqual(store.texts, ["первый", "второй"])
    }

    func testPinnedItemsComeFirst() throws {
        let store = makeStore()
        let old = try add("старый", to: store, daysAgo: 5)
        try add("новый", to: store)
        store.togglePinToTop(old.id)
        XCTAssertEqual(store.texts, ["старый", "новый"])
        store.togglePinToTop(old.id)
        XCTAssertEqual(store.texts, ["новый", "старый"])
    }

    func testClearHistoryKeepsPinnedAndPinboardItems() throws {
        let store = makeStore()
        let pinned = try add("закреплён", to: store)
        let saved = try add("в пинборде", to: store)
        try add("обычный", to: store)
        store.togglePinToTop(pinned.id)
        store.togglePin(saved.id, board: store.addPinboard().id)
        store.clearHistory()
        XCTAssertEqual(Set(store.texts), ["закреплён", "в пинборде"])
        XCTAssertEqual(try blobCount(), 2, "files of deleted items must go too")
    }

    func testRetentionByAgeAndCount() throws {
        let store = makeStore()
        let pinned = try add("закреплён", to: store, daysAgo: 100)
        store.togglePinToTop(pinned.id)
        try add("старый", to: store, daysAgo: 40)
        for i in 1...3 { try add("новый \(i)", to: store, daysAgo: Double(i)) }

        limits.keepDays = 30
        store.applyRetention()
        XCTAssertEqual(store.texts, ["закреплён", "новый 1", "новый 2", "новый 3"])

        limits.limit = 2
        store.applyRetention()
        XCTAssertEqual(store.texts, ["закреплён", "новый 1", "новый 2"])
    }

    func testPinboardFilterAndDeletion() throws {
        let store = makeStore()
        let item = try add("в пинборде", to: store)
        try add("обычный", to: store)
        let board = store.addPinboard(name: "Работа")
        store.togglePin(item.id, board: board.id)
        store.setFilter(ClipFilter(tab: .pinboard(board.id)))
        XCTAssertEqual(store.texts, ["в пинборде"])

        store.deletePinboard(board.id)
        store.setFilter(ClipFilter())
        XCTAssertEqual(store.texts.count, 2, "deleting a pinboard keeps its items")
        XCTAssertTrue(store.results.allSatisfy { $0.pinboards.isEmpty })
    }

    func testLoadsNextPages() throws {
        let store = makeStore()
        for i in 0..<250 { try add("запись \(i)", to: store, daysAgo: Double(i) / 1000) }
        store.setFilter(ClipFilter(query: "запись"))
        XCTAssertEqual(store.results.count, 200)
        store.loadMoreIfNeeded(currentIndex: 199)
        XCTAssertEqual(store.results.count, 250)
        XCTAssertEqual(Set(store.results.map(\.id)).count, 250)
    }

    func testUpgradesVersion1Database() throws {
        do {
            let db = try SQLite(path: dir.appendingPathComponent("clipnest.sqlite").path)
            try db.exec(Schema.v1)
            try db.run("INSERT INTO items (id, kind, date, text, content_hash) VALUES (?, 'text', 1000, 'из v1', 'h')",
                       [UUID().uuidString])
        }
        let store = makeStore()
        XCTAssertEqual(store.texts, ["из v1"])
        store.togglePinToTop(store.results[0].id)
        XCTAssertTrue(store.results[0].isPinnedToTop)
    }

    func testImportsLegacyJSON() throws {
        let board = UUID(), json = dir.appendingPathComponent("index.json")
        try Data("""
        {"pinboards": [{"id": "\(board)", "name": "Старый", "colorIndex": 1}],
         "items": [{"id": "\(UUID())", "kind": "text", "date": 0, "text": "из json", "items": [],
                    "contentHash": "h", "pinboards": ["\(board)"]}]}
        """.utf8).write(to: json)
        let store = makeStore()
        XCTAssertEqual(store.texts, ["из json"])
        XCTAssertEqual(store.pinboards.map(\.name), ["Старый"])
        XCTAssertEqual(store.results[0].pinboards, [board])
        XCTAssertFalse(FileManager.default.fileExists(atPath: json.path))
    }
}
