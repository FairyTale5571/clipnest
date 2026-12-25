import Foundation
import Security

/// Finds, downloads, verifies and installs a release from GitHub. No UI here: see `Updater`.
enum AppUpdate {
    static let feed = URL(string: "https://api.github.com/repos/FairyTale5571/clipnest/releases/latest")!
    static let releasesPage = URL(string: "https://github.com/FairyTale5571/clipnest/releases/latest")!

    struct Release: Equatable {
        var version: String
        var url: URL
    }

    enum Failure: Error, Equatable {
        case badFeed, download, command(String), untrusted(OSStatus), wrongVersion
    }

    /// Only a notarized Clipnest signed with our own Developer ID may replace the app.
    private static let requirement = """
        identifier "io.github.fairytale5571.clipnest" and anchor apple generic \
        and certificate 1[field.1.2.840.113635.100.6.2.6] exists \
        and certificate leaf[field.1.2.840.113635.100.6.1.13] exists \
        and certificate leaf[subject.OU] = "TPR8N36L34" and notarized
        """

    static func isNewer(_ version: String, than current: String) -> Bool {
        version.compare(current, options: .numeric) == .orderedDescending
    }

    static func latest(from feed: URL = feed) async throws -> Release {
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.badFeed }
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> Release {
        struct Feed: Decodable {
            struct Asset: Decodable { var name: String; var browser_download_url: URL }
            var tag_name: String
            var assets: [Asset]
        }
        guard let feed = try? JSONDecoder().decode(Feed.self, from: data),
              let asset = feed.assets.first(where: { $0.name.hasSuffix("-arm64.dmg") }),
              asset.browser_download_url.scheme == "https", asset.browser_download_url.host == "github.com"
        else { throw Failure.badFeed }
        let version = feed.tag_name.hasPrefix("v") ? String(feed.tag_name.dropFirst()) : feed.tag_name
        return Release(version: version, url: asset.browser_download_url)
    }

    /// Downloads the release and returns a verified copy of the app, on the same volume as `app`.
    static func prepare(_ release: Release, toReplace app: URL, current: String) async throws -> URL {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("ClipnestUpdate-\(UUID().uuidString)")
        let mount = work.appendingPathComponent("mount")
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let (file, response) = try await URLSession.shared.download(from: release.url)
        let image = work.appendingPathComponent("Clipnest.dmg")
        try fm.moveItem(at: file, to: image)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.download }

        let staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        let staged = staging.appendingPathComponent("Clipnest.app")
        do {
            try run("/usr/bin/hdiutil", "attach", image.path, "-nobrowse", "-readonly", "-mountpoint", mount.path)
            defer { try? run("/usr/bin/hdiutil", "detach", mount.path, "-force") }
            try run("/usr/bin/ditto", mount.appendingPathComponent("Clipnest.app").path, staged.path)
            try verify(staged) // the copy, so nothing can change between the check and the install
            guard let version = version(of: staged), version == release.version, isNewer(version, than: current) else {
                throw Failure.wrongVersion
            }
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
        return staged
    }

    static func install(_ staged: URL, over app: URL) throws {
        _ = try FileManager.default.replaceItemAt(app, withItemAt: staged)
        try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
    }

    static func verify(_ app: URL) throws {
        var code: SecStaticCode?
        var rule: SecRequirement?
        var status = SecStaticCodeCreateWithPath(app as CFURL, [], &code)
        if status == errSecSuccess { status = SecRequirementCreateWithString(requirement as CFString, [], &rule) }
        guard status == errSecSuccess, let code, let rule else { throw Failure.untrusted(status) }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        status = SecStaticCodeCheckValidity(code, flags, rule)
        guard status == errSecSuccess else { throw Failure.untrusted(status) }
    }

    /// Read from the file: `Bundle` would cache the old version.
    static func version(of app: URL) -> String? {
        NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }

    private static func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.command((tool as NSString).lastPathComponent) }
    }
}
