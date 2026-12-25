import AppKit
import Foundation

/// One stored pasteboard representation (type + blob file on disk).
struct Representation: Codable, Hashable {
    var type: String
    var file: String
}

struct ClipItem: Identifiable, Hashable {
    var id: UUID
    var kind: ClipKind
    var date: Date
    var text: String?
    var filePaths: [String]?
    var imageSize: CGSize?
    var sourceBundleID: String?
    var sourceName: String?
    var contentHash: String
    var pinboards: Set<UUID> = []
    /// Set when the item is pinned to the top of the list.
    var pinnedAt: Date? = nil
    /// Set once the page of a link has been loaded.
    var linkPreview: LinkPreview? = nil

    var linkURL: URL? {
        kind == .link ? URL(string: text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") : nil
    }

    var isPinnedToTop: Bool { pinnedAt != nil }
    /// Kept forever: pinned to the top or saved to a pinboard.
    var isKept: Bool { isPinnedToTop || !pinboards.isEmpty }

    var plainText: String? {
        switch kind {
        case .file: filePaths?.joined(separator: "\n")
        default: text
        }
    }

    var searchableText: String {
        [text, sourceName, filePaths?.map { ($0 as NSString).lastPathComponent }.joined(separator: " ")]
            .compactMap { $0 }
            .joined(separator: " ")
    }

    var footerInfo: String {
        switch kind {
        case .text:
            let n = text?.count ?? 0
            return "\(n) \(plural(n, "символ|символа|символов"))"
        case .link:
            guard let url = linkURL, let host = url.host else { return "" }
            return (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) + (url.path == "/" ? "" : url.path)
        case .image:
            if let s = imageSize { return "\(Int(s.width)) × \(Int(s.height))" }
            return ""
        case .file:
            let n = filePaths?.count ?? 0
            if n == 1, let p = filePaths?.first,
               let size = (try? FileManager.default.attributesOfItem(atPath: p))?[.size] as? Int64 {
                return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
            }
            return "\(n) \(plural(n, "файл|файла|файлов"))"
        case .color:
            if let c = NSColor(hex: text ?? "")?.usingColorSpace(.sRGB) {
                return "RGB \(Int(c.redComponent * 255)), \(Int(c.greenComponent * 255)), \(Int(c.blueComponent * 255))"
            }
            return ""
        }
    }
}
