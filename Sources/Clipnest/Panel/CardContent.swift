import AppKit
import SwiftUI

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
                    Text(L("и ещё %@", String(paths.count - 5))).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(12)
        }
    }
}
