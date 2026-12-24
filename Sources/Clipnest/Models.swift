import AppKit
import Foundation

enum ClipKind: String, Codable, CaseIterable, Identifiable {
    case text, link, image, file, color

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: "Текст"
        case .link: "Ссылка"
        case .image: "Изображение"
        case .file: "Файл"
        case .color: "Цвет"
        }
    }

    var pluralTitle: String {
        switch self {
        case .text: "Текст"
        case .link: "Ссылки"
        case .image: "Изображения"
        case .file: "Файлы"
        case .color: "Цвета"
        }
    }

    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .link: "link"
        case .image: "photo"
        case .file: "doc"
        case .color: "paintpalette"
        }
    }
}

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
            return "\(n) \(ruPlural(n, "символ", "символа", "символов"))"
        case .link:
            return URL(string: text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")?.host ?? ""
        case .image:
            if let s = imageSize { return "\(Int(s.width)) × \(Int(s.height))" }
            return ""
        case .file:
            let n = filePaths?.count ?? 0
            if n == 1, let p = filePaths?.first,
               let size = (try? FileManager.default.attributesOfItem(atPath: p))?[.size] as? Int64 {
                return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
            }
            return "\(n) \(ruPlural(n, "файл", "файла", "файлов"))"
        case .color:
            if let c = NSColor(hex: text ?? "")?.usingColorSpace(.sRGB) {
                return "RGB \(Int(c.redComponent * 255)), \(Int(c.greenComponent * 255)), \(Int(c.blueComponent * 255))"
            }
            return ""
        }
    }
}

struct Pinboard: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var colorIndex: Int

    static let palette: [NSColor] = [
        .systemRed, .systemOrange, .systemYellow, .systemGreen,
        .systemTeal, .systemBlue, .systemPurple, .systemPink,
    ]
    static let paletteNames = ["Красный", "Оранжевый", "Жёлтый", "Зелёный", "Бирюзовый", "Синий", "Фиолетовый", "Розовый"]

    var color: NSColor { Pinboard.palette[colorIndex % Pinboard.palette.count] }
}

func ruPlural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
    let n10 = n % 10, n100 = n % 100
    if n10 == 1 && n100 != 11 { return one }
    if (2...4).contains(n10) && !(12...14).contains(n100) { return few }
    return many
}

extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.hasPrefix("#") else { return nil }
        s.removeFirst()
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6 || s.count == 8, let v = UInt64(s, radix: 16) else { return nil }
        let r, g, b, a: CGFloat
        if s.count == 8 {
            r = CGFloat((v >> 24) & 0xFF) / 255; g = CGFloat((v >> 16) & 0xFF) / 255
            b = CGFloat((v >> 8) & 0xFF) / 255; a = CGFloat(v & 0xFF) / 255
        } else {
            r = CGFloat((v >> 16) & 0xFF) / 255; g = CGFloat((v >> 8) & 0xFF) / 255
            b = CGFloat(v & 0xFF) / 255; a = 1
        }
        self.init(srgbRed: r, green: g, blue: b, alpha: a)
    }

    var isLight: Bool {
        guard let c = usingColorSpace(.sRGB) else { return false }
        return (0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent) > 0.6
    }
}
