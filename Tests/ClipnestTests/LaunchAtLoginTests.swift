import XCTest
@testable import Clipnest

final class LaunchAtLoginTests: XCTestCase {
    func testOnlyInstalledCopiesAskToLaunchAtLogin() {
        let home = URL(fileURLWithPath: "/Users/me")
        func installed(_ path: String) -> Bool { LaunchAtLogin.isInstalled(URL(fileURLWithPath: path), home: home) }
        XCTAssertTrue(installed("/Applications/Clipnest.app"))
        XCTAssertTrue(installed("/Applications/Utilities/Clipnest.app"))
        XCTAssertTrue(installed("/Users/me/Applications/Clipnest.app"))
        XCTAssertFalse(installed("/Volumes/Clipnest/Clipnest.app"))
        XCTAssertFalse(installed("/Users/me/Downloads/Clipnest.app"))
        XCTAssertFalse(installed("/private/var/folders/x/AppTranslocation/1/d/Clipnest.app"))
    }
}
