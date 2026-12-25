import AppKit

struct Pinboard: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var colorIndex: Int

    static let palette: [NSColor] = [
        .systemRed, .systemOrange, .systemYellow, .systemGreen,
        .systemTeal, .systemBlue, .systemPurple, .systemPink,
    ]
    static let paletteNames = [L("Красный"), L("Оранжевый"), L("Жёлтый"), L("Зелёный"), L("Бирюзовый"), L("Синий"), L("Фиолетовый"), L("Розовый")]

    var color: NSColor { Pinboard.palette[colorIndex % Pinboard.palette.count] }
}
