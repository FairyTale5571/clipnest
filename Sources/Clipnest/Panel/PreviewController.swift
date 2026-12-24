import AppKit
import SwiftUI

/// Large preview above the panel (Space).
@MainActor
final class PreviewController {
    static let shared = PreviewController()
    private var panel: NSPanel?

    var isOpen: Bool { panel?.isVisible ?? false }

    func show(_ item: ClipItem, above barFrame: NSRect) {
        let size = NSSize(width: 760, height: 500)
        let frame = NSRect(x: barFrame.midX - size.width / 2, y: barFrame.maxY + 16, width: size.width, height: size.height)
        if panel == nil {
            let p = NSPanel(contentRect: frame, styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                            backing: .buffered, defer: false)
            p.level = PanelController.aboveDockLevel
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            panel = p
        }
        panel?.contentView = NSHostingView(rootView: PreviewView(item: item))
        panel?.setFrame(frame, display: true)
        panel?.orderFront(nil)
    }

    func close() { panel?.orderOut(nil) }
}
