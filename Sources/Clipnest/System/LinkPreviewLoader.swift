import AppKit
import LinkPresentation

/// Loads link previews from the web, a few at a time. A failed link is tried again after a restart.
@MainActor
final class LinkPreviewLoader {
    static let shared = LinkPreviewLoader()
    private static let maxRunning = 2

    private var tried = Set<UUID>()
    private var queue: [(item: ClipItem, url: URL, store: Store)] = []
    private var running = 0

    func loadIfNeeded(_ item: ClipItem, store: Store = .shared) {
        guard AppSettings.shared.linkPreviews, item.kind == .link, item.linkPreview == nil, !tried.contains(item.id),
              let url = item.linkURL, LinkPreview.isAllowed(url) else { return }
        tried.insert(item.id)
        queue.append((item, url, store))
        startNext()
    }

    private func startNext() {
        guard running < Self.maxRunning, !queue.isEmpty else { return }
        guard AppSettings.shared.linkPreviews else {
            for next in queue { tried.remove(next.item.id) }
            queue = []
            return
        }
        let next = queue.removeLast() // the newest request is the one on screen
        running += 1
        Task {
            await Self.load(next.item.id, next.url, into: next.store)
            running -= 1
            startNext()
        }
        startNext()
    }

    static func load(_ id: UUID, _ url: URL, into store: Store) async {
        let provider = LPMetadataProvider()
        provider.timeout = 15
        do {
            let page = try await provider.startFetchingMetadata(for: url)
            var image: Data?
            for source in [page.imageProvider, page.iconProvider].compactMap({ $0 }) where image == nil {
                image = await png(from: source)
            }
            store.setLinkPreview(id, title: page.title, image: image)
        } catch {
            NSLog("Clipnest: no link preview: \((error as NSError).domain) \((error as NSError).code)") // no URL in the log
        }
    }

    private static func png(from provider: NSItemProvider) async -> Data? {
        let data: Data? = await withCheckedContinuation { done in
            _ = provider.loadDataRepresentation(forTypeIdentifier: "public.image") { data, _ in done.resume(returning: data) }
        }
        guard let data, let image = NSImage(data: data), image.isValid,
              let tiff = ThumbnailCache.downscale(image, maxSide: 1200).tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }
}
