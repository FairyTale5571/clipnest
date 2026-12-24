import AppKit
import ServiceManagement
import Combine
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: Store
    @ObservedObject private var captures = ScreenCaptureWatcher.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var trusted = Paster.isTrusted
    @State private var confirmClear = false
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("Основные") {
                Toggle("Запускать при входе в систему", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            NSLog("Clipnest: launch at login failed: \(error)")
                        }
                    }
                Picker("Открыть Clipnest", selection: $settings.hotKey) {
                    ForEach(HotKeyPreset.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Вставлять сразу в активное приложение", isOn: $settings.pasteDirectly)
                if settings.pasteDirectly {
                    HStack {
                        Image(systemName: trusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(trusted ? .green : .orange)
                        Text(trusted ? "Доступ к Универсальному доступу выдан"
                                     : "Нужен доступ в «Универсальный доступ», чтобы вставлять автоматически")
                            .font(.callout)
                        Spacer()
                        if !trusted {
                            Button("Открыть настройки") {
                                Paster.requestTrust()
                                Paster.openAccessibilitySettings()
                            }
                        }
                    }
                }
            }

            Section("История") {
                Picker("Хранить историю", selection: $settings.keepDays) {
                    ForEach(AppSettings.keepOptions, id: \.days) { Text($0.title).tag($0.days) }
                }
                Picker("Максимум записей", selection: $settings.historyLimit) {
                    ForEach(AppSettings.limitOptions, id: \.count) { Text($0.title).tag($0.count) }
                }
                Toggle("Приостановить сбор", isOn: $settings.paused)
                HStack {
                    Text("\(store.totalCount) \(ruPlural(store.totalCount, "запись", "записи", "записей")), закреплено и в пинбордах: \(store.pinnedCount)")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Очистить историю…", role: .destructive) { confirmClear = true }
                }
            }

            Section {
                Toggle("Копировать скриншоты в буфер", isOn: $settings.copyScreenshots)
                Toggle("Копировать записи экрана в буфер", isOn: $settings.copyRecordings)
                if let error = captures.error {
                    Text(error).font(.callout).foregroundStyle(.orange)
                }
            } header: {
                Text("Снимки и записи экрана")
            } footer: {
                Text("Файл по-прежнему сохраняется как обычно. Он появляется в буфере, когда исчезнет миниатюра в углу экрана. Её можно отключить: ⇧⌘5 → Параметры.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            MCPSettingsSection()

            Section {
                Toggle("Игнорировать пароли и скрытые данные", isOn: $settings.ignoreConfidential)
                ForEach(settings.excludedApps, id: \.self) { bid in
                    HStack {
                        if let icon = AppIconCache.icon(bid) {
                            Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                        } else {
                            Image(systemName: "app.dashed").frame(width: 20, height: 20)
                        }
                        Text(appName(bid))
                        Spacer()
                        Button {
                            settings.excludedApps.removeAll { $0 == bid }
                        } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                    }
                }
                Button("Добавить приложение…") { addExcludedApp() }
            } header: {
                Text("Конфиденциальность")
            } footer: {
                Text("Из этих приложений ничего не сохраняется. История хранится только на этом Mac (SQLite-база в ~/Library/Application Support/Clipnest), без синхронизации, Clipnest не обращается к сети.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 720)
        .onReceive(tick) { _ in
            trusted = Paster.isTrusted
        }
        .confirmationDialog("Очистить историю?", isPresented: $confirmClear) {
            Button("Очистить", role: .destructive) { store.clearHistory() }
        } message: {
            Text("Будут удалены все записи, кроме закреплённых и сохранённых в пинбордах. Это нельзя отменить.")
        }
    }

    private func appName(_ bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }

    private func addExcludedApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let bid = Bundle(url: url)?.bundleIdentifier, !settings.excludedApps.contains(bid) {
                settings.excludedApps.append(bid)
            }
        }
    }
}
