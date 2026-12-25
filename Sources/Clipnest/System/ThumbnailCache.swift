import AppKit

/// Image thumbnails for cards.
@MainActor
enum ThumbnailCache {
    private static var thumbs: [UUID: NSImage] = [:]
    private static let imageTypes: Set<String> = ["public.png", "public.tiff", "public.jpeg", "public.heic", "com.compuserve.gif"]
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "gif", "tiff", "tif", "webp", "bmp"]

    static func forget(_ id: UUID) { thumbs[id] = nil }

    static func fullImage(for item: ClipItem) -> NSImage? {
        switch item.kind {
        case .image:
            for reps in Store.shared.representations(for: item.id) {
                for r in reps where imageTypes.contains(r.type) {
                    if let d = Store.shared.data(for: r), let img = NSImage(data: d) { return img }
                }
            }
            return nil
        case .file:
            guard item.filePaths?.count == 1, let p = item.filePaths?.first,
                  imageExtensions.contains((p as NSString).pathExtension.lowercased()) else { return nil }
            return NSImage(contentsOfFile: p)
        case .link:
            return item.linkPreview?.imageFile.flatMap { NSImage(contentsOf: Store.shared.blobURL($0)) }
        default:
            return nil
        }
    }

    static func thumbnail(for item: ClipItem) -> NSImage? {
        if let t = thumbs[item.id] { return t }
        guard let img = fullImage(for: item) else { return nil }
        let t = downscale(img, maxSide: 480)
        thumbs[item.id] = t
        return t
    }

    static func downscale(_ img: NSImage, maxSide: CGFloat) -> NSImage {
        let s = img.size
        guard s.width > 0, s.height > 0 else { return img }
        let scale = min(1, maxSide / max(s.width, s.height))
        guard scale < 1 else { return img }
        let w = Int(s.width * scale), h = Int(s.height * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return img }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        img.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        let out = NSImage(size: NSSize(width: w, height: h))
        out.addRepresentation(rep)
        return out
    }
}
