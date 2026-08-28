import AppKit
import CoreIslandKit
import SwiftUI

@MainActor
final class MotionLabWindowController: NSWindowController {
    init(onProject: @escaping (IslandState) -> Void) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1240, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Core Motion Lab"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .black
        window.isOpaque = true
        window.minSize = NSSize(width: 980, height: 700)
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentViewController = NSHostingController(
            rootView: MotionLabView(onProject: onProject)
        )
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        guard let window else { return }
        let pointer = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main
        if let targetScreen {
            window.setFrame(targetScreen.visibleFrame, display: true)
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
