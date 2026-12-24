import AppKit
import SwiftUI

enum PanelTab: Hashable {
    case history
    case pinboard(UUID)
}

@MainActor
final class PanelState: ObservableObject {
    @Published var query = "" { didSet { pushFilter() } }
    @Published var tab: PanelTab = .history { didSet { selection = 0; scrollResetToken = UUID(); pushFilter() } }
    @Published var kindFilter: ClipKind? { didSet { selection = 0; scrollResetToken = UUID(); pushFilter() } }
    private var suspendPush = false
    @Published var selection = 0 { didSet { onSelectionChange?() } }
    @Published var cmdHeld = false
    @Published var focusToken = UUID()
    @Published var scrollResetToken = UUID()
    @Published var editingPinboard: UUID?

    var onSelectionChange: (() -> Void)?

    private func pushFilter() {
        guard !suspendPush else { return }
        Store.shared.setFilter(ClipFilter(query: query, tab: tab, kind: kindFilter))
    }

    func prepareForShow() {
        suspendPush = true
        defer { suspendPush = false; pushFilter() }
        query = ""
        tab = .history
        kindFilter = nil
        selection = 0
        cmdHeld = false
        editingPinboard = nil
        focusToken = UUID()
        scrollResetToken = UUID()
    }

}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Never let AppKit push the panel out of the Dock area.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// The bar that slides up from the bottom of the screen.
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    static let shared = PanelController()

    let state = PanelState()
    private var panel: KeyPanel!
    private var keyMonitor: Any?
    private var flagsMonitor: Any?
    private let height: CGFloat = 340

    /// Above the Dock (and the menu bar), like Paste.
    static let aboveDockLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) - 1)

    func setup() {
        panel = KeyPanel(contentRect: .zero,
                         styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                         backing: .buffered, defer: false)
        // Order matters: setting isFloatingPanel resets the level to .floating (below the Dock).
        panel.isFloatingPanel = true
        panel.level = Self.aboveDockLevel
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovable = false
        panel.delegate = self

        let root = PanelView()
            .environmentObject(state)
            .environmentObject(Store.shared)
            .environmentObject(AppSettings.shared)
        panel.contentView = NSHostingView(rootView: root)

        state.onSelectionChange = { [weak self] in
            guard let self, PreviewController.shared.isOpen else { return }
            if let item = self.selectedItem { PreviewController.shared.show(item, above: self.panel.frame) }
        }
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    private var currentList: [ClipItem] { Store.shared.results }

    private var selectedItem: ClipItem? {
        let list = currentList
        return list.indices.contains(state.selection) ? list[state.selection] : nil
    }

    func toggle() { isVisible ? hide() : show() }

    func show() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let target = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: height)
        state.prepareForShow()
        panel.setFrame(target.offsetBy(dx: 0, dy: -height), display: false)
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(target, display: true)
        }
        installMonitors()
    }

    func hide(completion: (() -> Void)? = nil) {
        guard isVisible else { completion?(); return }
        removeMonitors()
        PreviewController.shared.close()
        let f = panel.frame
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(f.offsetBy(dx: 0, dy: -f.height), display: true)
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.panel.orderOut(nil)
                completion?()
            }
        })
    }

    func snapshot(to url: URL) {
        guard let view = panel.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    func windowDidResignKey(_ notification: Notification) {
        if isVisible { hide() }
    }

    // MARK: Actions

    func paste(_ item: ClipItem, plain: Bool = false) {
        hide {
            Paster.write(item, plain: plain)
            Store.shared.moveToTop(item.id)
            guard AppSettings.shared.pasteDirectly else { return }
            if Paster.isTrusted {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { Paster.sendCmdV() }
            } else {
                Paster.requestTrust()
            }
        }
    }

    func copy(_ item: ClipItem) {
        Paster.write(item, plain: false)
        Store.shared.moveToTop(item.id)
        hide()
    }

    func delete(_ item: ClipItem) {
        Store.shared.delete(item.id)
        let count = currentList.count
        if state.selection >= count { state.selection = max(0, count - 1) }
    }

    func togglePreview() {
        if PreviewController.shared.isOpen {
            PreviewController.shared.close()
        } else if let item = selectedItem {
            PreviewController.shared.show(item, above: panel.frame)
        }
    }

    private func moveSelection(_ delta: Int) {
        let count = currentList.count
        guard count > 0 else { return }
        state.selection = min(max(0, state.selection + delta), count - 1)
        Store.shared.loadMoreIfNeeded(currentIndex: state.selection)
    }

    private func cycleTab(_ delta: Int) {
        let tabs: [PanelTab] = [.history] + Store.shared.pinboards.map { .pinboard($0.id) }
        let i = tabs.firstIndex(of: state.tab) ?? 0
        state.tab = tabs[(i + delta + tabs.count) % tabs.count]
    }

    // MARK: Keyboard

    private func installMonitors() {
        removeMonitors()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handleKey(event) ?? event }
        }
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated {
                self?.state.cmdHeld = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
            }
            return event
        }
    }

    private func removeMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
        keyMonitor = nil
        flagsMonitor = nil
    }

    private static let digitKeys: [UInt16: Int] = [18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7, 25: 8]

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard event.window === panel else { return event }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let cmd = flags.contains(.command)
        let shift = flags.contains(.shift)

        // While renaming a pinboard, only Escape is ours.
        if state.editingPinboard != nil {
            if event.keyCode == 53 { state.editingPinboard = nil; return nil }
            return event
        }

        switch event.keyCode {
        case 53: // Esc
            if PreviewController.shared.isOpen { PreviewController.shared.close() }
            else if !state.query.isEmpty { state.query = "" }
            else { hide() }
            return nil
        case 123: moveSelection(cmd ? -1_000_000 : -1); return nil // ←
        case 124: moveSelection(cmd ? 1_000_000 : 1); return nil   // →
        case 36, 76: // Return
            if let item = selectedItem { paste(item, plain: shift) }
            return nil
        case 48: cycleTab(shift ? -1 : 1); return nil // Tab
        case 49 where state.query.isEmpty: togglePreview(); return nil // Space
        case 51 where cmd: // ⌘⌫
            if let item = selectedItem { delete(item) }
            return nil
        case 8 where cmd && state.query.isEmpty: // ⌘C
            if let item = selectedItem { copy(item) }
            return nil
        case 35 where cmd: // ⌘P — pin to top
            if let item = selectedItem {
                Store.shared.togglePinToTop(item.id)
                if let i = currentList.firstIndex(where: { $0.id == item.id }) { state.selection = i }
            }
            return nil
        case 43 where cmd: // ⌘,
            AppDelegate.shared.openSettings()
            return nil
        default:
            break
        }

        if cmd, let n = Self.digitKeys[event.keyCode] {
            let list = currentList
            if list.indices.contains(n) { paste(list[n], plain: shift) }
            return nil
        }
        return event
    }
}

// MARK: - Large preview (Space)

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
