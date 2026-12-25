import XCTest
@testable import Clipnest

final class BackspaceRuleTests: XCTestCase {
    func testDeletesItemsWhenSearchIsEmpty() {
        var rule = BackspaceRule()
        XCTAssertEqual(rule.action(queryIsEmpty: true, isRepeat: false, at: 1), .deleteItem)
        XCTAssertEqual(rule.action(queryIsEmpty: true, isRepeat: false, at: 1.2), .deleteItem, "several items in a row")
    }

    func testHoldingTheKeyDeletesOnlyOneItem() {
        var rule = BackspaceRule()
        XCTAssertEqual(rule.action(queryIsEmpty: true, isRepeat: false, at: 1), .deleteItem)
        XCTAssertEqual(rule.action(queryIsEmpty: true, isRepeat: true, at: 5), .ignore)
    }

    func testErasingSearchDoesNotRunOnIntoItems() {
        var rule = BackspaceRule()
        XCTAssertEqual(rule.action(queryIsEmpty: false, isRepeat: false, at: 1), .editSearch)
        XCTAssertEqual(rule.action(queryIsEmpty: true, isRepeat: false, at: 1.2), .ignore)
        XCTAssertEqual(rule.action(queryIsEmpty: true, isRepeat: false, at: 1.6), .ignore)
        XCTAssertEqual(rule.action(queryIsEmpty: true, isRepeat: false, at: 3), .deleteItem)
    }
}
