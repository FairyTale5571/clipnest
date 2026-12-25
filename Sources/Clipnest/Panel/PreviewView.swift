import AppKit
import SwiftUI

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
                Text(L("Пробел — закрыть")).font(.system(size: 11)).foregroundStyle(.tertiary)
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
                VStack(alignment: .leading, spacing: 12) {
                    if let img = ThumbnailCache.fullImage(for: item) {
                        Image(nsImage: img).resizable().scaledToFit()
                            .frame(maxWidth: img.size.width, maxHeight: 320, alignment: .leading)
                    }
                    if let title = item.linkPreview?.title {
                        Text(title).font(.system(size: 16, weight: .semibold)).textSelection(.enabled)
                    }
                    Text(item.text ?? "")
                        .font(.system(size: 13, design: item.kind == .text ? .monospaced : .default))
                        .textSelection(.enabled)
                }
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
