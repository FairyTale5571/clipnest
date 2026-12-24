import AppKit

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
