import AppKit
import SwiftUI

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
