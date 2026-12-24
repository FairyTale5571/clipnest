import AppKit
import Combine
import SwiftUI

/// "MCP и ИИ-инструменты" block of the Settings window.
struct MCPSettingsSection: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject private var status = MCPStatus.shared
    @State private var clients: [(name: String, seen: Date)] = []
    @State private var lastAccess = ""
    @State private var editingPort = false
    @State private var portDraft = ""
    @State private var copied = false
    @State private var message: String?
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            Section {
                Toggle(isOn: $settings.mcpEnabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Включить MCP")
                        Text("Разрешите ИИ-приложениям подключаться к Clipnest. Доступ к истории и пинбордам получат только одобренные вами приложения.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                if settings.mcpEnabled {
                    if editingPort {
                        HStack {
                            Text("Порт")
                            TextField("", text: $portDraft)
                                .frame(width: 90)
                                .onSubmit(savePort)
                            Spacer()
                            Button("Отмена") { editingPort = false }
                            Button("Сохранить", action: savePort).keyboardShortcut(.defaultAction)
                        }
                    } else {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(status.running ? Color.green : Color.red)
                                .frame(width: 8, height: 8)
                            Text(MCPConnect.url)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                            Spacer()
                            Button(copied ? "Скопировано" : "Копировать") {
                                MCPConnect.copy(MCPConnect.url)
                                copied = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                            }
                            Button("Изменить") {
                                portDraft = String(settings.mcpPort)
                                editingPort = true
                            }
                        }
                    }
                    if let error = status.error {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                    Toggle("Разрешить агентам записывать в буфер обмена", isOn: $settings.mcpAllowWrite)
                }
            } header: {
                Text("MCP и ИИ-инструменты")
            }

            if settings.mcpEnabled {
                Section {
                    if clients.isEmpty {
                        Text("Ничего не подключено")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 10)
                    } else {
                        ForEach(clients, id: \.name) { client in
                            HStack {
                                Image(systemName: "sparkles").foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(client.name)
                                    Text("Активность: \(TimeAgo.string(client.seen).lowercased())")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Отключить") {
                                    MCPServer.removeClient(client.name)
                                    MCPHTTPServer.shared.revoke(client.name)
                                    refresh()
                                }
                            }
                        }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(lastAccess).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Menu("Подключить ИИ-инструмент…") {
                                ForEach(MCPConnect.Tool.allCases) { tool in
                                    Button(tool.title) { message = MCPConnect.connect(tool) }
                                }
                                Divider()
                                Button("Скопировать JSON-конфигурацию") {
                                    MCPConnect.copyJSONConfig()
                                    message = "Конфигурация скопирована. Вставьте её в настройки MCP вашего приложения."
                                }
                            }
                            .fixedSize()
                        }
                        if !MCPConnect.isInApplications {
                            Text("Перенесите Clipnest в папку «Программы» перед подключением — иначе пути в настройках сломаются при переносе.")
                                .font(.caption).foregroundStyle(.orange)
                        }
                        Text("Всё, что прочитает агент, может уйти в облачную модель. Пароли и данные из исключённых приложений в историю не попадают.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onAppear(perform: refresh)
        .onReceive(tick) { _ in refresh() }
        .alert("Подключение", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private func refresh() {
        clients = MCPServer.clients.map { ($0.key, $0.value) }.sorted { $0.seen > $1.seen }
        if let date = UserDefaults.standard.object(forKey: "mcpLastAccess") as? Date {
            let tool = UserDefaults.standard.string(forKey: "mcpLastTool") ?? ""
            lastAccess = "Последний запрос \(TimeAgo.string(date).lowercased()): \(tool)"
        } else {
            lastAccess = ""
        }
    }

    private func savePort() {
        if let p = Int(portDraft), (1024...65535).contains(p) {
            settings.mcpPort = p
            editingPort = false
        } else {
            message = "Порт должен быть числом от 1024 до 65535."
        }
    }
}
