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

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    static let keepOptions: [(days: Int, title: String)] = [
        (1, "День"), (7, "Неделю"), (30, "Месяц"), (365, "Год"), (0, "Всегда"),
    ]
    static let limitOptions: [(count: Int, title: String)] = [
        (100, "100"), (500, "500"), (1000, "1 000"), (5000, "5 000"), (0, "Без ограничений"),
    ]
    static let defaultExcluded = [
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc",
    ]

    var onHotKeyChange: (() -> Void)?
    var onRetentionChange: (() -> Void)?
    var onMCPChange: (() -> Void)?
    var onCaptureChange: (() -> Void)?

    @Published var hotKey: HotKeyPreset { didSet { d.set(hotKey.rawValue, forKey: "hotKey"); onHotKeyChange?() } }
    @Published var keepDays: Int { didSet { d.set(keepDays, forKey: "keepDays"); onRetentionChange?() } }
    @Published var historyLimit: Int { didSet { d.set(historyLimit, forKey: "historyLimit"); onRetentionChange?() } }
    @Published var pasteDirectly: Bool { didSet { d.set(pasteDirectly, forKey: "pasteDirectly") } }
    @Published var ignoreConfidential: Bool { didSet { d.set(ignoreConfidential, forKey: "ignoreConfidential") } }
    @Published var excludedApps: [String] { didSet { d.set(excludedApps, forKey: "excludedApps") } }
    @Published var paused: Bool { didSet { d.set(paused, forKey: "paused") } }
    @Published var copyScreenshots: Bool { didSet { d.set(copyScreenshots, forKey: "copyScreenshots"); onCaptureChange?() } }
    @Published var copyRecordings: Bool { didSet { d.set(copyRecordings, forKey: "copyRecordings"); onCaptureChange?() } }
    @Published var mcpEnabled: Bool { didSet { d.set(mcpEnabled, forKey: "mcpEnabled"); onMCPChange?() } }
    @Published var mcpPort: Int { didSet { d.set(mcpPort, forKey: "mcpPort"); onMCPChange?() } }
    @Published var mcpAllowWrite: Bool { didSet { d.set(mcpAllowWrite, forKey: "mcpAllowWrite") } }

    private init() {
        d.register(defaults: [
            "hotKey": HotKeyPreset.shiftCmdV.rawValue,
            "keepDays": 30,
            "historyLimit": 1000,
            "pasteDirectly": true,
            "ignoreConfidential": true,
            "excludedApps": Self.defaultExcluded,
            "paused": false,
            "copyScreenshots": true,
            "copyRecordings": true,
            "mcpEnabled": false,
            "mcpAllowWrite": false,
            "mcpPort": 47325,
        ])
        hotKey = HotKeyPreset(rawValue: d.string(forKey: "hotKey") ?? "") ?? .shiftCmdV
        keepDays = d.integer(forKey: "keepDays")
        historyLimit = d.integer(forKey: "historyLimit")
        pasteDirectly = d.bool(forKey: "pasteDirectly")
        ignoreConfidential = d.bool(forKey: "ignoreConfidential")
        excludedApps = d.stringArray(forKey: "excludedApps") ?? Self.defaultExcluded
        paused = d.bool(forKey: "paused")
        copyScreenshots = d.bool(forKey: "copyScreenshots")
        copyRecordings = d.bool(forKey: "copyRecordings")
        mcpEnabled = d.bool(forKey: "mcpEnabled")
        mcpAllowWrite = d.bool(forKey: "mcpAllowWrite")
        mcpPort = d.integer(forKey: "mcpPort")
    }
}
