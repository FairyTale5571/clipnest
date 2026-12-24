import Carbon
import Foundation

enum HotKeyPreset: String, CaseIterable, Identifiable {
    case shiftCmdV, optCmdV, ctrlCmdV, ctrlOptV, ctrlShiftV

    var id: String { rawValue }
    var keyCode: UInt32 { UInt32(kVK_ANSI_V) }

    var modifiers: UInt32 {
        switch self {
        case .shiftCmdV: UInt32(shiftKey | cmdKey)
        case .optCmdV: UInt32(optionKey | cmdKey)
        case .ctrlCmdV: UInt32(controlKey | cmdKey)
        case .ctrlOptV: UInt32(controlKey | optionKey)
        case .ctrlShiftV: UInt32(controlKey | shiftKey)
        }
    }

    var title: String {
        switch self {
        case .shiftCmdV: "⇧⌘V"
        case .optCmdV: "⌥⌘V"
        case .ctrlCmdV: "⌃⌘V"
        case .ctrlOptV: "⌃⌥V"
        case .ctrlShiftV: "⌃⇧V"
        }
    }
}
