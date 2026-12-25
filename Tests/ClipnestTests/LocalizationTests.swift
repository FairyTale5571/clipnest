import XCTest
@testable import Clipnest

/// Checks the translation files against the texts used in the code.
final class LocalizationTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func translations(_ language: String) throws -> [String: String] {
        let url = root.appendingPathComponent("Resources/\(language).lproj/Localizable.strings")
        return try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String])
    }

    /// Code lines without comments.
    private func codeLines() throws -> [String] {
        let sources = root.appendingPathComponent("Sources")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            .flatMap { try String(contentsOf: $0, encoding: .utf8).components(separatedBy: "\n") }
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
    }

    private func keysInCode() throws -> Set<String> {
        let regex = #/(?:\bL\(|plural\([^"]*?)"((?:[^"\\]|\\.)*)"/#
        return Set(try codeLines().flatMap { $0.matches(of: regex).map { $0.1.replacingOccurrences(of: "\\n", with: "\n") } })
    }

    func testEveryTextIsTranslated() throws {
        let keys = try keysInCode()
        XCTAssertGreaterThan(keys.count, 100)
        for language in ["en", "uk"] {
            let table = try translations(language)
            XCTAssertEqual(keys.subtracting(table.keys), [], "missing in \(language)")
            XCTAssertEqual(Set(table.keys).subtracting(keys), [], "unused in \(language)")
            for (key, text) in table {
                XCTAssertFalse(text.isEmpty, key)
                XCTAssertEqual(text.components(separatedBy: "%@").count, key.components(separatedBy: "%@").count, key)
                if key.contains("|") {
                    XCTAssertEqual(text.components(separatedBy: "|").count, language == "en" ? 2 : 3, key)
                }
            }
        }
    }

    func testTranslationsUseTheRightAlphabet() throws {
        for (key, text) in try translations("en") {
            XCTAssertNil(text.firstMatch(of: #/[А-Яа-яЁёІіЇїЄєҐґ]/#), key)
        }
        for (key, text) in try translations("uk") {
            XCTAssertNil(text.firstMatch(of: #/[ЫыЭэЪъЁё]/#), key)
        }
    }

    func testNoRussianTextBypassesLocalization() throws {
        for line in try codeLines() {
            let rest = line.replacing(#/(?:\bL\(|plural\([^"]*?)"(?:[^"\\]|\\.)*"/#, with: "")
            XCTAssertNil(rest.firstMatch(of: #/"[^"]*[А-Яа-яЁё]/#), line)
        }
    }

    func testPluralForms() {
        let ru = "файл|файла|файлов"
        let expected = [0: "файлов", 1: "файл", 2: "файла", 5: "файлов", 11: "файлов", 12: "файлов", 21: "файл", 104: "файла", 111: "файлов"]
        for (n, form) in expected { XCTAssertEqual(pluralForm(n, of: ru), form, "\(n)") }
        for (n, form) in [0: "files", 1: "file", 2: "files", 21: "files"] {
            XCTAssertEqual(pluralForm(n, of: "file|files"), form, "\(n)")
        }
    }
}
