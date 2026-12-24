import AppKit

@MainActor
enum DragProvider {
    static func provider(for item: ClipItem) -> NSItemProvider {
        switch item.kind {
        case .file:
            if let p = item.filePaths?.first, let provider = NSItemProvider(contentsOf: URL(fileURLWithPath: p)) {
                return provider
            }
        case .image:
            if let img = ThumbnailCache.fullImage(for: item) { return NSItemProvider(object: img) }
        case .link:
            if let t = item.text, let u = URL(string: t.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return NSItemProvider(object: u as NSURL)
            }
        default:
            break
        }
        return NSItemProvider(object: (item.plainText ?? "") as NSString)
    }
}
