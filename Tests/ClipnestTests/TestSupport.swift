import Foundation
import XCTest
@testable import Clipnest

/// A store in its own temporary folder: tests never touch the real history.
@MainActor
class StoreTestCase: XCTestCase {
    var dir: URL!
    var limits = Store.Retention()

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ClipnestTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        limits = Store.Retention()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func makeStore() -> Store {
        Store(dir: dir, retention: { [unowned self] in self.limits })
    }

    @discardableResult
    func add(_ text: String, to store: Store, daysAgo: Double = 0, source: String? = nil) throws -> ClipItem {
        let file = UUID().uuidString
        try Data(text.utf8).write(to: store.blobURL(file))
        let item = ClipItem(id: UUID(), kind: .text, date: Date().addingTimeInterval(-daysAgo * 86_400),
                            text: text, sourceName: source, contentHash: text)
        store.add(item, reps: [[Representation(type: "public.utf8-plain-text", file: file)]])
        return item
    }

    func blobCount() throws -> Int {
        try FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("blobs").path).count
    }
}

@MainActor
extension Store {
    var texts: [String] { results.compactMap(\.text) }

    func search(_ query: String) -> [String] {
        setFilter(ClipFilter(query: query))
        return texts
    }
}
