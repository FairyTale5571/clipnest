import XCTest
@testable import Clipnest

final class AppUpdateTests: XCTestCase {
    func testVersionsAreComparedAsNumbers() {
        XCTAssertTrue(AppUpdate.isNewer("1.10", than: "1.9"))
        XCTAssertTrue(AppUpdate.isNewer("1.1.1", than: "1.1"))
        XCTAssertFalse(AppUpdate.isNewer("1.1", than: "1.1"))
        XCTAssertFalse(AppUpdate.isNewer("1.0", than: "1.1"))
    }

    private func feed(_ name: String, _ url: String) -> Data {
        Data(#"{"tag_name":"v1.3","assets":[{"name":"\#(name)","browser_download_url":"\#(url)"}]}"#.utf8)
    }

    func testFeedGivesTheDiskImageFromGitHubOnly() throws {
        let url = "https://github.com/FairyTale5571/clipnest/releases/download/v1.3/Clipnest-1.3-arm64.dmg"
        XCTAssertEqual(try AppUpdate.parse(feed("Clipnest-1.3-arm64.dmg", url)),
                       .init(version: "1.3", url: try XCTUnwrap(URL(string: url))))
        for bad in [feed("notes.txt", url), feed("Clipnest-1.3-arm64.dmg", "https://example.com/a.dmg"),
                    feed("Clipnest-1.3-arm64.dmg", "http://github.com/a.dmg"), Data("{}".utf8)] {
            XCTAssertThrowsError(try AppUpdate.parse(bad))
        }
    }

    func testAppsSignedBySomeoneElseAreRejected() {
        XCTAssertThrowsError(try AppUpdate.verify(URL(fileURLWithPath: "/System/Applications/Calculator.app")))
        XCTAssertThrowsError(try AppUpdate.verify(URL(fileURLWithPath: "/nonexistent.app")))
    }
}
