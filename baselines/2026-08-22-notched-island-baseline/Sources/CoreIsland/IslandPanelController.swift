import AppKit
import CoreIslandKit
import QuartzCore
import SwiftUI

@MainActor
final class IslandPanelController {
    let displayID: UInt32
    let model: IslandViewModel

    private let panel: IslandPanel
    private weak var screen: NSScreen?

    init(screen: NSScreen, presentation: IslandPresentation) {
        self.screen = screen
        self.displayID = screen.coreDisplayID
        self.model = IslandViewModel()
        self.panel = IslandPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )

        configurePanel()
        model.onPresentationChanged = { [weak self] presentation in
            self?.resize(for: presentation, animated: true)
        }
        model.apply(presentation)
        panel.contentViewController = NSHostingController(rootView: IslandView(model: model))
        resize(for: presentation, animated: false)
        panel.orderFrontRegardless()
    }

    func apply(_ presentation: IslandPresentation) {
        model.apply(presentation)
    }

    func update(screen: NSScreen) {
        self.screen = screen
        resize(for: model.presentation, animated: false)
    }

    func close() {
        panel.orderOut(nil)
        panel.close()
    }

    private func configurePanel() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.animationBehavior = .none
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
    }

    private func resize(for presentation: IslandPresentation, animated: Bool) {
        guard let screen else { return }
        let size = size(for: presentation.state)
        let frame = screen.visibleFrame
        let target = NSRect(
            x: frame.midX - size.width / 2,
            y: frame.maxY - size.height - 10,
            width: size.width,
            height: size.height
        )

        guard animated else {
            panel.setFrame(target, display: true)
            return
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.42
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            panel.animator().setFrame(target, display: true)
        }
    }

    private func size(for state: IslandState) -> NSSize {
        switch state {
        case .idle: NSSize(width: 162, height: 41)
        case .listening: NSSize(width: 340, height: 78)
        case .thinking: NSSize(width: 230, height: 64)
        case .proposing: NSSize(width: 400, height: 132)
        case .awaitingApproval: NSSize(width: 450, height: 188)
        case .executing: NSSize(width: 400, height: 118)
        case .complete: NSSize(width: 320, height: 84)
        case .speaking: NSSize(width: 360, height: 102)
        case .failure: NSSize(width: 420, height: 126)
        }
    }
}

extension NSScreen {
    var coreDisplayID: UInt32 {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
