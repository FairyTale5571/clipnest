import AppKit
import Combine
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: Store
    @ObservedObject private var captures = ScreenCaptureWatcher.shared
    @ObservedObject private var launchAtLogin = LaunchAtLogin.shared
    @State private var trusted = Paster.isTrusted
    @State private var confirmClear = false
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section(L("Основные")) {
                Toggle(L("Запускать при входе в систему"), isOn: Binding(
                    get: { launchAtLogin.isOn },
                    set: { launchAtLogin.set($0) }
                ))
                if launchAtLogin.needsApproval {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(L("Автозапуск выключен в системных настройках, в разделе «Объекты входа»")).font(.callout)
                        Spacer()
                        Button(L("Открыть настройки")) { launchAtLogin.openSystemSettings() }
                    }
                }
                if let error = launchAtLogin.error {
                    Text(error).font(.callout).foregroundStyle(.orange)
                }
                Toggle(isOn: $settings.autoUpdate) {
                    Text(L("Обновлять автоматически"))
                    Text(L("Установлена версия %@", Updater.currentVersion))
                }
                Picker(L("Открыть Clipnest"), selection: $settings.hotKey) {
                    ForEach(HotKeyPreset.allCases) { Text($0.title).tag($0) }
                }
                Toggle(L("Вставлять сразу в активное приложение"), isOn: $settings.pasteDirectly)
                if settings.pasteDirectly {
                    HStack {
                        Image(systemName: trusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(trusted ? .green : .orange)
                        Text(trusted ? L("Доступ к Универсальному доступу выдан")
                                     : L("Нужен доступ в «Универсальный доступ», чтобы вставлять автоматически"))
                            .font(.callout)
                        Spacer()
                        if !trusted {
                            Button(L("Открыть настройки")) {
                                Paster.requestTrust()
                                Paster.openAccessibilitySettings()
                            }
                        }
                    }
                }
            }

            Section(L("История")) {
                Picker(L("Хранить историю"), selection: $settings.keepDays) {
                    ForEach(AppSettings.keepOptions, id: \.days) { Text($0.title).tag($0.days) }
                }
                Picker(L("Максимум записей"), selection: $settings.historyLimit) {
                    ForEach(AppSettings.limitOptions, id: \.count) { Text($0.title).tag($0.count) }
                }
                Toggle(L("Приостановить сбор"), isOn: $settings.paused)
                HStack {
                    Text(L("%@, закреплено и в пинбордах: %@", "\(store.totalCount) \(plural(store.totalCount, "запись|записи|записей"))", String(store.pinnedCount)))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Очистить историю…"), role: .destructive) { confirmClear = true }
                }
            }

            Section {
                Toggle(L("Копировать скриншоты в буфер"), isOn: $settings.copyScreenshots)
                Toggle(L("Копировать записи экрана в буфер"), isOn: $settings.copyRecordings)
                if let error = captures.error {
                    Text(error).font(.callout).foregroundStyle(.orange)
                }
            } header: {
                Text(L("Снимки и записи экрана"))
            } footer: {
                Text(L("Файл по-прежнему сохраняется как обычно. Он появляется в буфере, когда исчезнет миниатюра в углу экрана. Её можно отключить: ⇧⌘5 → Параметры."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            MCPSettingsSection()

            Section {
                Toggle(L("Игнорировать пароли и скрытые данные"), isOn: $settings.ignoreConfidential)
                Toggle(L("Загружать превью ссылок"), isOn: $settings.linkPreviews)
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
                Button(L("Добавить приложение…")) { addExcludedApp() }
            } header: {
                Text(L("Конфиденциальность"))
            } footer: {
                Text(L("Из этих приложений ничего не сохраняется. История хранится только на этом Mac (SQLite-база в ~/Library/Application Support/Clipnest), без синхронизации. Ради превью Clipnest открывает скопированные ссылки, и сайт видит ваш IP-адрес. Локальные адреса и ссылки с токенами не открываются."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 720)
        .onAppear { launchAtLogin.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launchAtLogin.refresh()
        }
        .onReceive(tick) { _ in
            trusted = Paster.isTrusted
        }
        .confirmationDialog(L("Очистить историю?"), isPresented: $confirmClear) {
            Button(L("Очистить"), role: .destructive) { store.clearHistory() }
        } message: {
            Text(L("Будут удалены все записи, кроме закреплённых и сохранённых в пинбордах. Это нельзя отменить."))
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
