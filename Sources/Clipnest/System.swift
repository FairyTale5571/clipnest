import AppKit
import ApplicationServices
import Carbon

// MARK: - Global hot key (Carbon, no dependencies)

final class HotKey {
    nonisolated(unsafe) private static var handlers: [UInt32: () -> Void] = [:]
    nonisolated(unsafe) private static var installed = false
    private var ref: EventHotKeyRef?
    private let id: UInt32

    init(keyCode: UInt32, modifiers: UInt32, id: UInt32 = 1, handler: @escaping () -> Void) {
        self.id = id
        HotKey.handlers[id] = handler
        HotKey.installHandler()
        let hkID = EventHotKeyID(signature: OSType(0x434C_4E53), id: id) // "CLNS"
        RegisterEventHotKey(keyCode, modifiers, hkID, GetApplicationEventTarget(), 0, &ref)
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        HotKey.handlers[id] = nil
    }

    private static func installHandler() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { HotKey.handlers[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

// MARK: - Writing to the pasteboard and pasting into the front app

@MainActor
enum Paster {
    static func write(_ item: ClipItem, plain: Bool) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if plain {
            pb.setString(item.plainText ?? "", forType: .string)
        } else {
            var objects: [NSPasteboardItem] = []
            for reps in Store.shared.representations(for: item.id) {
                let pi = NSPasteboardItem()
                for r in reps {
                    if let d = Store.shared.data(for: r) { pi.setData(d, forType: .init(r.type)) }
                }
                objects.append(pi)
            }
            if objects.isEmpty, let t = item.plainText { pb.setString(t, forType: .string) } else { pb.writeObjects(objects) }
        }
        ClipboardMonitor.shared.markOwnChange(pb.changeCount)
    }

    /// Simulates ⌘V in the frontmost app. Needs Accessibility permission.
    static func sendCmdV() {
        let src = CGEventSource(stateID: .combinedSessionState)
        let v = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: src, virtualKey: v, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: v, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Caches for app icons, their colors and image thumbnails

@MainActor
enum AppIconCache {
    private static var icons: [String: NSImage] = [:]
    private static var colors: [String: NSColor] = [:]

    static func icon(_ bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let i = icons[bundleID] { return i }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleID] = img
        return img
    }

    /// Dominant color of the app icon, tuned so white text stays readable — used for card headers.
    static func color(_ bundleID: String?) -> NSColor {
        let fallback = NSColor(srgbRed: 0.42, green: 0.45, blue: 0.52, alpha: 1)
        guard let bundleID else { return fallback }
        if let c = colors[bundleID] { return c }
        guard let icon = icon(bundleID), let rep = renderBitmap(icon, side: 24) else { return fallback }

        var r = 0.0, g = 0.0, b = 0.0, n = 0.0
        var ar = 0.0, ag = 0.0, ab = 0.0, an = 0.0
        for x in 0..<rep.pixelsWide {
            for y in 0..<rep.pixelsHigh {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 else { continue }
                ar += c.redComponent; ag += c.greenComponent; ab += c.blueComponent; an += 1
                let mx = max(c.redComponent, c.greenComponent, c.blueComponent)
                let mn = min(c.redComponent, c.greenComponent, c.blueComponent)
                if mx - mn > 0.15 { // colorful pixels only
                    r += c.redComponent; g += c.greenComponent; b += c.blueComponent; n += 1
                }
            }
        }
        var result = fallback
        if n > 3 { result = NSColor(srgbRed: r / n, green: g / n, blue: b / n, alpha: 1) }
        else if an > 0 { result = NSColor(srgbRed: ar / an, green: ag / an, blue: ab / an, alpha: 1) }

        var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
        result.getHue(&h, saturation: &s, brightness: &br, alpha: &a)
        result = NSColor(hue: h, saturation: min(max(s, n > 3 ? 0.45 : 0), 0.85), brightness: min(max(br, 0.45), 0.72), alpha: 1)
        colors[bundleID] = result
        return result
    }

    static func renderBitmap(_ image: NSImage, side: Int) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
}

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
