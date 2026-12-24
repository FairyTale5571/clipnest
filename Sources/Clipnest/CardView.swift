import AppKit
import SwiftUI

enum TimeAgo {
    private static let formatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.unitsStyle = .full
        return f
    }()

    static func string(_ date: Date, now: Date = Date()) -> String {
        if now.timeIntervalSince(date) < 60 { return "Только что" }
        let s = formatter.localizedString(for: date, relativeTo: now)
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}

struct CardView: View {
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var store: Store
    let item: ClipItem
    let index: Int
    let selected: Bool

    static let size = CGSize(width: 232, height: 254)

    var body: some View {
        let header = AppIconCache.color(item.sourceBundleID)
        VStack(spacing: 0) {
            // Header: type, time, source app icon
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        if item.isPinnedToTop {
                            Image(systemName: "pin.fill").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(45))
                        }
                        Text(item.kind.title).font(.system(size: 13, weight: .semibold))
                    }
                    TimelineView(.periodic(from: .now, by: 30)) { ctx in
                        Text(TimeAgo.string(item.date, now: ctx.date)).font(.system(size: 11)).opacity(0.85)
                    }
                }
                Spacer(minLength: 0)
                if let icon = AppIconCache.icon(item.sourceBundleID) {
                    Image(nsImage: icon).resizable().frame(width: 38, height: 38)
                        .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                        .help(item.sourceName ?? "")
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 58)
            .background(Color(nsColor: header))

            CardContent(item: item)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()

            HStack(spacing: 5) {
                ForEach(item.pinboards.compactMap { store.pinboard($0) }) { pb in
                    Circle().fill(Color(nsColor: pb.color)).frame(width: 7, height: 7)
                }
                Text(item.footerInfo).lineLimit(1)
                Spacer(minLength: 0)
                if state.cmdHeld && index < 9 {
                    Text("⌘\(index + 1)").fontWeight(.semibold)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.1)))
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(item.kind == .color ? colorTextStyle : AnyShapeStyle(.secondary))
            .padding(.horizontal, 12)
            .frame(height: 28)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(item.kind == .color ? Color(nsColor: NSColor(hex: item.text ?? "") ?? .gray) : Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 3 : 0.5)
        )
        .shadow(color: .black.opacity(selected ? 0.28 : 0.15), radius: selected ? 8 : 4, y: 2)
        .scaleEffect(selected ? 1.0 : 0.98)
        .animation(.easeOut(duration: 0.12), value: selected)
        .contentShape(Rectangle())
    }

    private var colorTextStyle: AnyShapeStyle {
        let light = NSColor(hex: item.text ?? "")?.isLight ?? false
        return AnyShapeStyle(light ? Color.black.opacity(0.65) : Color.white.opacity(0.85))
    }
}

struct CardContent: View {
    let item: ClipItem

    var body: some View {
        switch item.kind {
        case .text:
            Text(String((item.text ?? "").prefix(800)))
                .font(.system(size: 12))
                .lineSpacing(1.5)
                .foregroundStyle(.primary)
                .padding(12)
        case .link:
            let raw = item.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "globe").font(.system(size: 30, weight: .light)).foregroundStyle(.blue)
                Text(URL(string: raw)?.host ?? raw).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                Text(raw).font(.system(size: 11)).foregroundStyle(.blue).lineLimit(4)
            }
            .padding(12)
        case .image:
            if let img = ThumbnailCache.thumbnail(for: item) {
                Image(nsImage: img).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(6)
            } else {
                placeholder("photo")
            }
        case .file:
            FileContent(paths: item.filePaths ?? [], item: item)
        case .color:
            let light = NSColor(hex: item.text ?? "")?.isLight ?? false
            Text((item.text ?? "").uppercased())
                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                .foregroundStyle(light ? Color.black.opacity(0.75) : Color.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func placeholder(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 36, weight: .light)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FileContent: View {
    let paths: [String]
    let item: ClipItem

    var body: some View {
        if paths.count == 1, let thumb = ThumbnailCache.thumbnail(for: item) {
            VStack(spacing: 6) {
                Image(nsImage: thumb).resizable().scaledToFit().frame(maxHeight: 120)
                Text((paths[0] as NSString).lastPathComponent).font(.system(size: 12, weight: .medium)).lineLimit(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(10)
        } else if paths.count == 1 {
            VStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: paths[0])).resizable().frame(width: 72, height: 72)
                Text((paths[0] as NSString).lastPathComponent).font(.system(size: 12, weight: .medium))
                    .multilineTextAlignment(.center).lineLimit(3)
                Text((paths[0] as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(10)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(paths.prefix(5), id: \.self) { p in
                    HStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable().frame(width: 20, height: 20)
                        Text((p as NSString).lastPathComponent).font(.system(size: 12)).lineLimit(1)
                    }
                }
                if paths.count > 5 {
                    Text("и ещё \(paths.count - 5)").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(12)
        }
    }
}

// MARK: - Preview window content

struct PreviewView: View {
    let item: ClipItem

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if let icon = AppIconCache.icon(item.sourceBundleID) {
                    Image(nsImage: icon).resizable().frame(width: 26, height: 26)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.kind.title).font(.system(size: 13, weight: .semibold))
                    Text([item.sourceName, TimeAgo.string(item.date), item.footerInfo]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Text("Пробел — закрыть").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(VisualEffectBackground(material: .popover))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .text, .link:
            ScrollView {
                Text(item.text ?? "")
                    .font(.system(size: 13, design: item.kind == .text ? .monospaced : .default))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
        case .image:
            if let img = ThumbnailCache.fullImage(for: item) {
                Image(nsImage: img).resizable().scaledToFit().padding(16)
            }
        case .file:
            if let img = ThumbnailCache.fullImage(for: item) {
                Image(nsImage: img).resizable().scaledToFit().padding(16)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(item.filePaths ?? [], id: \.self) { p in
                            HStack(spacing: 10) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable().frame(width: 32, height: 32)
                                VStack(alignment: .leading) {
                                    Text((p as NSString).lastPathComponent).font(.system(size: 13, weight: .medium))
                                    Text(p).font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
            }
        case .color:
            let c = NSColor(hex: item.text ?? "") ?? .gray
            ZStack {
                Color(nsColor: c)
                Text((item.text ?? "").uppercased())
                    .font(.system(size: 40, weight: .semibold, design: .monospaced))
                    .foregroundStyle(c.isLight ? Color.black.opacity(0.75) : .white)
            }
        }
    }
}
