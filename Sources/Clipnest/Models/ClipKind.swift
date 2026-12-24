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
