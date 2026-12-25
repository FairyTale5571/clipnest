import Foundation

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    static let keepOptions: [(days: Int, title: String)] = [
        (1, L("День")), (7, L("Неделю")), (30, L("Месяц")), (365, L("Год")), (0, L("Всегда")),
    ]
    static let limitOptions: [(count: Int, title: String)] = [
        (100, "100"), (500, "500"), (1000, number(1000)), (5000, number(5000)), (0, L("Без ограничений")),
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
    @Published var linkPreviews: Bool { didSet { d.set(linkPreviews, forKey: "linkPreviews") } }
    @Published var autoUpdate: Bool { didSet { d.set(autoUpdate, forKey: "autoUpdate"); if autoUpdate { Updater.shared.checkInBackground() } } }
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
            "linkPreviews": true,
            "autoUpdate": true,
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
        autoUpdate = d.bool(forKey: "autoUpdate")
        linkPreviews = d.bool(forKey: "linkPreviews")
        excludedApps = d.stringArray(forKey: "excludedApps") ?? Self.defaultExcluded
        paused = d.bool(forKey: "paused")
        copyScreenshots = d.bool(forKey: "copyScreenshots")
        copyRecordings = d.bool(forKey: "copyRecordings")
        mcpEnabled = d.bool(forKey: "mcpEnabled")
        mcpAllowWrite = d.bool(forKey: "mcpAllowWrite")
        mcpPort = d.integer(forKey: "mcpPort")
    }
}
