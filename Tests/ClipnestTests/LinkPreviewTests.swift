import XCTest
@testable import Clipnest

@MainActor
final class LinkPreviewTests: StoreTestCase {
    private func addLink(to store: Store) -> ClipItem {
        let item = ClipItem(id: UUID(), kind: .link, date: Date(), text: "https://example.com/a", contentHash: "link")
        store.add(item, reps: [])
        return item
    }

    func testPreviewIsSavedAndDeletedWithItsLink() throws {
        let item = addLink(to: makeStore())
        makeStore().setLinkPreview(item.id, title: "Пример", image: Data([1]))
        let store = makeStore()
        let preview = try XCTUnwrap(store.results.first?.linkPreview)
        XCTAssertEqual(preview.title, "Пример")
        XCTAssertEqual(try Data(contentsOf: store.blobURL(XCTUnwrap(preview.imageFile))), Data([1]), "kept after reopening")
        store.delete(item.id)
        XCTAssertEqual(try blobCount(), 0)
    }

    func testPreviewOfDeletedLinkIsDropped() throws {
        let store = makeStore()
        let item = addLink(to: store)
        store.delete(item.id)
        store.setLinkPreview(item.id, title: "Пример", image: Data([1]))
        XCTAssertEqual(try blobCount(), 0)
    }

    func testPrivateAndOneTimeLinksAreNotOpened() throws {
        for s in ["https://github.com/FairyTale5571/clipnest", "https://www.youtube.com/watch?v=abc", "http://example.com/a#part"] {
            XCTAssertTrue(LinkPreview.isAllowed(try XCTUnwrap(URL(string: s))), s)
        }
        for s in ["http://localhost:3000/", "http://192.168.1.1/admin", "http://[::1]/", "http://nas/", "http://printer.local/",
                  "https://me:pw@example.com/", "https://example.com/?access_token=1", "https://example.com/cb#id_token=1",
                  "https://example.com/reset-password/abc", "https://example.com/verify/abc", "https://example.com/?code=1",
                  "ftp://example.com/"] {
            XCTAssertFalse(LinkPreview.isAllowed(try XCTUnwrap(URL(string: s))), s)
        }
    }
}
