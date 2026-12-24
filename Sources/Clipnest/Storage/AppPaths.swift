import Foundation

enum AppPaths {
    /// Everything Clipnest stores: ~/Library/Application Support/Clipnest
    static let data = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Clipnest", isDirectory: true)
}
