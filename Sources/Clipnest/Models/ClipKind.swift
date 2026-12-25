import Foundation

enum ClipKind: String, Codable, CaseIterable, Identifiable {
    case text, link, image, file, color

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: L("Текст")
        case .link: L("Ссылка")
        case .image: L("Изображение")
        case .file: L("Файл")
        case .color: L("Цвет")
        }
    }

    var pluralTitle: String {
        switch self {
        case .text: L("Текст")
        case .link: L("Ссылки")
        case .image: L("Изображения")
        case .file: L("Файлы")
        case .color: L("Цвета")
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
