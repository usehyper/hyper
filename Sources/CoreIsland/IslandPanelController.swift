import AppKit
import CoreIslandKit
import QuartzCore
import SwiftUI

@MainActor
final class IslandPanelController {
    private static let commandCenterOriginXKey = "core.commandCenterOriginX"
    private static let commandCenterOriginYKey = "core.commandCenterOriginY"
    let displayID: UInt32
    let model: IslandViewModel
    var onRequestDisplayMove: ((UInt32) -> Void)?

    private let panel: IslandPanel
    private let shadowPanel: IslandPanel
    private let missionActivityPanel: IslandPanel
    private let dockTargetPanel: IslandPanel
    private weak var screen: NSScreen?
    private var placement: IslandPlacement
    private var morphTask: Task<Void, Never>?
    private var stateMorphTask: Task<Void, Never>?
    private var transitCentered = false
    private var commandCenterOrigin: NSPoint?
    private var commandCenterRestoreFrame: NSRect?
    private var isMorphing = false
    private var isDrivingMorphFrame = false
    private var frameAnimationDuration = IslandMotion.surfaceDuration
    private var voiceAuthorizationPending = false
    private var suppressResignUntil: CFTimeInterval = 0
    private var pointerDragStartPoint: NSPoint?
    private var pointerDragStartFrame: NSRect?
    private var pointerDragProgress: CGFloat = 0
    private var pointerDragStartPhase: CGFloat = 0
    private var isPointerDragging = false
    private let magneticDocking = MagneticEdgeDocking()
    private var edgeDockFrame: NSRect?
    private var returnSurfaceMode: IslandSurfaceMode = .notch
    private let magneticEdgeVisualState = MagneticEdgeVisualState()
    private lazy var displayPulse = DisplayPulse(window: panel)
    nonisolated(unsafe) private var resignObserver: NSObjectProtocol?
    nonisolated(unsafe) private var moveObserver: NSObjectProtocol?

    init(screen: NSScreen, presentation: IslandPresentation) {
        self.screen = screen
        self.placement = IslandPlacement.resolve(for: screen)
        self.displayID = screen.coreDisplayID
        self.model = IslandViewModel()
        self.panel = IslandPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        self.shadowPanel = IslandPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        self.missionActivityPanel = IslandPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        self.dockTargetPanel = IslandPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        let defaults = UserDefaults.standard
        if
            let x = defaults.object(forKey: Self.commandCenterOriginXKey) as? NSNumber,
            let y = defaults.object(forKey: Self.commandCenterOriginYKey) as? NSNumber
        {
            self.commandCenterOrigin = NSPoint(x: x.doubleValue, y: y.doubleValue)
        }

        configurePanel()
        model.onPresentationChanged = { [weak self] presentation in
            guard let self else { return }
            // Operational state changes reshape the top-edge island. The
            // command center has one stable frame; streaming tokens, voice
            // state, and tool activity only reflow its internal layout.
            if self.model.surfaceMode != .commandCenter {
                self.resize(for: presentation, animated: true)
            }
            self.animateStateTransition()
            self.updateMissionActivityPanel(animated: true)
        }
        model.onMissionActivitiesChanged = { [weak self] in
            self?.updateMissionActivityPanel(animated: true)
        }
        model.onInteractionChanged = { [weak self] in
            guard let self else { return }
            let requestingVoiceAuthorization = self.model.voiceState == .requestingPermission
            if requestingVoiceAuthorization {
                self.voiceAuthorizationPending = true
            } else if self.voiceAuthorizationPending {
                self.voiceAuthorizationPending = false
                // UserNotificationCenter dismisses its secure sheet before
                // AppKit fully settles key-window ownership. Ignore that one
                // trailing resign instead of collapsing the voice surface.
                self.suppressResignUntil = CACurrentMediaTime() + 0.8
            }
            // System authorization sheets must remain above Core. The panel
            // normally lives at status-bar level, which can otherwise cover
            // the sheet's action buttons. Lower only for the brief permission
            // handoff, then restore the island as soon as the result returns.
            self.panel.level = requestingVoiceAuthorization
                ? .normal
                : .statusBar
            self.shadowPanel.level = self.panel.level
            self.updateResizeBehavior()
            if !self.isDrivingMorphFrame,
               self.model.surfaceMode != .commandCenter {
                self.resize(for: self.model.presentation, animated: true)
            }
            if self.model.surfaceMode == .commandCenter {
                self.panel.makeKeyAndOrderFront(nil)
            }
            self.updateMissionActivityPanel(animated: true)
        }
        model.onRequestCommandCenter = { [weak self] in self?.openCommandCenter() }
        model.onPointerDragBegan = { [weak self] point in self?.beginPointerDrag(at: point) }
        model.onPointerDragChanged = { [weak self] point in self?.updatePointerDrag(at: point) }
        model.onPointerDragEnded = { [weak self] point in self?.endPointerDrag(at: point) }
        model.onDismissCommandCenter = { [weak self] in self?.closeCommandCenter() }
        model.onMinimizeCommandCenter = { [weak self] in self?.closeCommandCenter() }
        model.onToggleCommandCenterFullscreen = { [weak self] in
            self?.toggleCommandCenterFullscreen()
        }
        model.apply(presentation)
        panel.contentViewController = NSHostingController(
            rootView: IslandView(model: model, placement: placement)
        )
        shadowPanel.contentViewController = NSHostingController(
            rootView: IslandShadowView(model: model)
        )
        missionActivityPanel.contentViewController = NSHostingController(
            rootView: MissionActivityView(model: model)
        )
        // This panel is a transient, pointer-driven attraction field. It owns
        // no Core runtime state and exists only while the compact surface is
        // physically being dragged toward an edge.
        dockTargetPanel.contentViewController = NSHostingController(
            rootView: MagneticEdgeFieldView(state: magneticEdgeVisualState)
        )
        resize(for: presentation, animated: false)
        panel.addChildWindow(shadowPanel, ordered: .below)
        panel.addChildWindow(missionActivityPanel, ordered: .above)
        panel.orderFrontRegardless()
        updateMissionActivityPanel(animated: false)
        model.resumeHandsFreeIfNeeded()
    }

    func apply(_ presentation: IslandPresentation) {
        model.apply(presentation)
    }

    func update(screen: NSScreen) {
        self.screen = screen
        let nextPlacement = IslandPlacement.resolve(for: screen)
        if nextPlacement != placement {
            placement = nextPlacement
            panel.contentViewController = NSHostingController(
                rootView: IslandView(model: model, placement: placement)
            )
        }
        resize(for: model.presentation, animated: false)
    }

    func close() {
        morphTask?.cancel()
        stateMorphTask?.cancel()
        model.stopVoiceSession()
        displayPulse.stop()
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
            self.resignObserver = nil
        }
        if let moveObserver {
            NotificationCenter.default.removeObserver(moveObserver)
            self.moveObserver = nil
        }
        panel.orderOut(nil)
        panel.removeChildWindow(shadowPanel)
        panel.removeChildWindow(missionActivityPanel)
        shadowPanel.orderOut(nil)
        shadowPanel.close()
        missionActivityPanel.orderOut(nil)
        missionActivityPanel.close()
        dockTargetPanel.orderOut(nil)
        dockTargetPanel.close()
        panel.close()
    }

    func toggleCommandCenter() {
        switch model.surfaceMode {
        case .notch, .edgeDock:
            openCommandCenter()
        case .transitOrb, .commandCenter:
            closeCommandCenter()
        }
    }

    private func configurePanel() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // A dedicated transparent child window draws the Gaussian shadow.
        // AppKit's native window shadow adds a light one-pixel contact rim,
        // which reads as an unwanted border around a pure-black island.
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.animationBehavior = .none
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true

        shadowPanel.isOpaque = false
        shadowPanel.backgroundColor = .clear
        shadowPanel.hasShadow = false
        shadowPanel.ignoresMouseEvents = true
        shadowPanel.hidesOnDeactivate = false
        shadowPanel.isMovable = false
        shadowPanel.level = .statusBar
        shadowPanel.collectionBehavior = panel.collectionBehavior
        shadowPanel.animationBehavior = .none

        missionActivityPanel.isOpaque = false
        missionActivityPanel.backgroundColor = .clear
        missionActivityPanel.hasShadow = false
        missionActivityPanel.ignoresMouseEvents = false
        missionActivityPanel.hidesOnDeactivate = false
        missionActivityPanel.isMovable = false
        missionActivityPanel.level = .statusBar
        missionActivityPanel.collectionBehavior = panel.collectionBehavior
        missionActivityPanel.animationBehavior = .none

        dockTargetPanel.isOpaque = false
        dockTargetPanel.backgroundColor = .clear
        dockTargetPanel.hasShadow = false
        dockTargetPanel.ignoresMouseEvents = true
        dockTargetPanel.hidesOnDeactivate = false
        dockTargetPanel.isMovable = false
        dockTargetPanel.level = .statusBar
        dockTargetPanel.collectionBehavior = panel.collectionBehavior
        dockTargetPanel.animationBehavior = .none
        dockTargetPanel.alphaValue = 0

        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard
                    let self,
                    self.model.surfaceMode == .commandCenter,
                    !self.isMorphing,
                    !self.model.isCommandCenterPinned,
                    // Speech and microphone authorization sheets temporarily
                    // take key focus. They are part of the voice flow, not an
                    // outside click, so preserve the command surface beneath
                    // them and restore focus when authorization returns.
                    self.model.voiceState != .requestingPermission,
                    CACurrentMediaTime() >= self.suppressResignUntil
                else { return }
                self.closeCommandCenter()
            }
        }

        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard
                    let self,
                    self.model.surfaceMode == .commandCenter,
                    !self.isDrivingMorphFrame,
                    !self.isMorphing
                else { return }
                let origin = self.panel.frame.origin
                self.commandCenterOrigin = origin
                let defaults = UserDefaults.standard
                defaults.set(origin.x, forKey: Self.commandCenterOriginXKey)
                defaults.set(origin.y, forKey: Self.commandCenterOriginYKey)
                self.shadowPanel.setFrame(
                    self.shadowFrame(for: self.panel.frame),
                    display: true
                )
            }
        }
    }


    private func updateResizeBehavior() {
        panel.setNativeResizeEnabled(false)
        if model.surfaceMode == .commandCenter && !isMorphing {
            panel.isMovable = true
            panel.isMovableByWindowBackground = true
        } else {
            panel.isMovable = false
            panel.isMovableByWindowBackground = false
        }
    }

    private func beginPointerDrag(at point: NSPoint) {
        guard (model.surfaceMode == .notch || model.surfaceMode == .edgeDock),
              !isMorphing
        else { return }
        // Mouse-down owns the surface immediately. Holding without movement
        // must not allow hover collapse, runtime presentation changes, or a
        // resize pass to pull Core back underneath the hardware notch.
        isDrivingMorphFrame = true
        model.setIdleHovering(true)
        pointerDragStartPoint = point
        pointerDragStartFrame = panel.frame
        pointerDragStartPhase = model.surfaceMode == .notch ? 0 : 1
        returnSurfaceMode = model.surfaceMode
        pointerDragProgress = 0
        suppressResignUntil = CACurrentMediaTime() + 1.5
    }

    private func updatePointerDrag(at point: NSPoint) {
        guard let startPoint = pointerDragStartPoint,
              pointerDragStartFrame != nil
        else { return }

        let distance = hypot(point.x - startPoint.x, point.y - startPoint.y)
        guard distance >= 3 || isPointerDragging else { return }

        if !isPointerDragging {
            morphTask?.cancel()
            stateMorphTask?.cancel()
            isPointerDragging = true
            isMorphing = true
            isDrivingMorphFrame = true
            model.setSurfaceMode(.transitOrb)
        }

        let progress = min(1, max(0.08, distance / 74))
        pointerDragProgress = progress
        // Follow the pointer exactly. Docking is resolved only on release;
        // dragging between displays must never be pulled back toward the
        // controller's original screen.
        let detachedSize = NSSize(
            width: max(132, pointerDragStartFrame?.width ?? 132),
            height: max(36, pointerDragStartFrame?.height ?? 36)
        )
        let detachedNotch = NSRect(
            x: point.x - detachedSize.width / 2,
            y: point.y - detachedSize.height / 2,
            width: detachedSize.width,
            height: detachedSize.height
        )
        // Geometry used to ease from `startFrame` for the first 74 points.
        // That made deliberate cross-display drags feel tethered while only
        // violent cursor throws escaped. Manual movement is authoritative:
        // after the threshold, the panel center remains under the pointer.
        setPanelFrame(detachedNotch, display: true)

        model.setLiquidGeometry(
            // Keep a low, wide notch silhouette throughout manual movement.
            // Position follows the hand; only the surface tension breathes.
            progress: 0.16,
            deformation: -0.10 * sin(.pi * progress),
            captureEdgeIntensity: 0
        )
    }

    private func endPointerDrag(at point: NSPoint) {
        guard isPointerDragging else {
            pointerDragStartPoint = nil
            pointerDragStartFrame = nil
            isDrivingMorphFrame = false
            model.setIdleHovering(false)
            updateResizeBehavior()
            return
        }

        let currentFrame = panel.frame
        let currentPhase: CGFloat = 0.16
        pointerDragStartPoint = nil
        pointerDragStartFrame = nil

        morphTask?.cancel()
        morphTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.displayPulse.pause()
                self.isPointerDragging = false
                self.isDrivingMorphFrame = false
                self.isMorphing = false
                self.pointerDragProgress = 0
                self.hideDockTarget()
                self.updateResizeBehavior()
            }

            guard let screen = self.screen else { return }
            if let destinationScreen = self.screenContainingOrNearest(to: point),
               destinationScreen.coreDisplayID != screen.coreDisplayID {
                // DisplayCoordinator recreates the one authoritative Core
                // surface on the selected display. This avoids two competing
                // islands and, critically, prevents the old controller from
                // snapping the surface back to its original screen.
                let destination = self.detachedNotchHomeFrame(on: destinationScreen)
                await self.animateLiquid(
                    from: currentFrame,
                    to: destination,
                    duration: 0.20,
                    phaseFrom: currentPhase,
                    phaseTo: 0,
                    leg: .dockNotch
                )
                guard !Task.isCancelled else { return }
                self.onRequestDisplayMove?(destinationScreen.coreDisplayID)
                return
            }
            guard let destination = self.targetFrame(
                for: self.model.presentation,
                mode: .notch,
                transitCentered: false
            ) else { return }
            await self.animateLiquid(
                from: currentFrame,
                to: destination,
                duration: 0.20,
                phaseFrom: currentPhase,
                phaseTo: 0,
                leg: .dockNotch
            )
            guard !Task.isCancelled else { return }
            self.edgeDockFrame = nil
            self.returnSurfaceMode = .notch
            self.model.setSurfaceMode(.notch)
            self.panel.orderFrontRegardless()
        }
    }

    private func detachedNotchHomeFrame(on screen: NSScreen) -> NSRect {
        let placement = IslandPlacement.resolve(for: screen)
        let size: NSSize = switch placement {
        case .builtInNotch(let width, let height): NSSize(width: width, height: height)
        case .simulatedNotch: NSSize(width: 184, height: 24)
        }
        let anchorX: CGFloat
        if case .builtInNotch = placement,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea,
           right.minX > left.maxX {
            anchorX = (left.maxX + right.minX) / 2
        } else {
            anchorX = screen.frame.midX
        }
        return NSRect(
            x: anchorX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    private func screenContainingOrNearest(to point: NSPoint) -> NSScreen? {
        if let containing = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            return containing
        }
        return NSScreen.screens.min { lhs, rhs in
            distance(from: point, to: lhs.frame) < distance(from: point, to: rhs.frame)
        }
    }

    private func distance(from point: NSPoint, to rect: NSRect) -> CGFloat {
        let x = min(max(point.x, rect.minX), rect.maxX)
        let y = min(max(point.y, rect.minY), rect.maxY)
        return hypot(point.x - x, point.y - y)
    }

    private func showDockTarget() {
        guard let screen else { return }
        dockTargetPanel.setFrame(screen.frame, display: true)
        dockTargetPanel.alphaValue = 1
        dockTargetPanel.orderFrontRegardless()
    }

    private func hideDockTarget() {
        magneticEdgeVisualState.hide()
        dockTargetPanel.alphaValue = 0
        dockTargetPanel.orderOut(nil)
        model.setLiquidGeometry(progress: model.morphProgress, captureEdgeIntensity: 0)
    }

    private func dockMagnetism(for point: NSPoint) -> CGFloat {
        guard let screen else { return 0 }
        return magneticDocking.magnetism(at: point, in: screen.frame)
    }

    private func commandFrame(centeredAt point: NSPoint, size: NSSize) -> NSRect {
        guard let screen else { return NSRect(origin: point, size: size) }
        let visible = screen.visibleFrame
        let clampedSize = clampedCommandCenterSize(size, visibleFrame: visible)
        return NSRect(
            x: min(max(point.x - clampedSize.width / 2, visible.minX), visible.maxX - clampedSize.width),
            y: min(max(point.y - clampedSize.height / 2, visible.minY), visible.maxY - clampedSize.height),
            width: clampedSize.width,
            height: clampedSize.height
        )
    }

    private func persistCommandCenterOrigin(_ origin: NSPoint) {
        commandCenterOrigin = origin
        let defaults = UserDefaults.standard
        defaults.set(origin.x, forKey: Self.commandCenterOriginXKey)
        defaults.set(origin.y, forKey: Self.commandCenterOriginYKey)
    }

    private func openCommandCenter() {
        guard (model.surfaceMode == .notch || model.surfaceMode == .edgeDock), !isMorphing else { return }
        let sourceMode = model.surfaceMode
        returnSurfaceMode = sourceMode
        morphTask?.cancel()
        stateMorphTask?.cancel()
        isMorphing = true
        isDrivingMorphFrame = true
        transitCentered = false
        panel.orderFrontRegardless()

        morphTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.displayPulse.pause()
                self.isDrivingMorphFrame = false
                self.isMorphing = false
                self.updateResizeBehavior()
            }

            let sourceFrame = self.panel.frame
            guard
                let topOrbFrame = self.targetFrame(for: self.model.presentation, mode: .transitOrb, transitCentered: false),
                let barFrame = self.targetFrame(for: self.model.presentation, mode: .commandCenter, transitCentered: true)
            else { return }
            let centerOrbFrame = self.orbFrame(centeredAt: NSPoint(x: barFrame.midX, y: barFrame.midY))

            self.model.setSurfaceMode(.transitOrb)
            if sourceMode == .notch {
                await self.animateLiquid(
                    from: sourceFrame,
                    to: topOrbFrame,
                    duration: 0.11,
                    phaseFrom: 0,
                    phaseTo: 1,
                    leg: .notchToOrb
                )
                guard !Task.isCancelled else { return }
            }

            self.transitCentered = true
            await self.animateLiquid(
                from: sourceMode == .notch ? topOrbFrame : sourceFrame,
                to: centerOrbFrame,
                duration: 0.16,
                phaseFrom: 1,
                phaseTo: 1,
                leg: .travelOut
            )
            guard !Task.isCancelled else { return }

            await self.animateLiquid(
                from: centerOrbFrame,
                to: barFrame,
                duration: 0.18,
                phaseFrom: 1,
                phaseTo: 2,
                leg: .spring
            )
            guard !Task.isCancelled else { return }

            self.model.setSurfaceMode(.commandCenter)
            self.panel.makeKeyAndOrderFront(nil)
        }
    }

    private func closeCommandCenter() {
        guard model.surfaceMode != .notch, !isMorphing else { return }
        morphTask?.cancel()
        stateMorphTask?.cancel()
        model.prepareForCommandCenterDismissal()
        isMorphing = true
        isDrivingMorphFrame = true
        transitCentered = true

        morphTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.displayPulse.pause()
                self.isDrivingMorphFrame = false
                self.isMorphing = false
                self.updateResizeBehavior()
            }

            let barFrame = self.panel.frame
            guard let topOrbFrame = self.targetFrame(for: self.model.presentation, mode: .transitOrb, transitCentered: false),
                  let notchFrame = self.targetFrame(for: self.model.presentation, mode: .notch, transitCentered: false)
            else { return }
            let centerOrbFrame = self.orbFrame(centeredAt: NSPoint(x: barFrame.midX, y: barFrame.midY))

            self.model.setSurfaceMode(.transitOrb)
            await self.animateLiquid(
                from: barFrame,
                to: centerOrbFrame,
                duration: 0.16,
                phaseFrom: 2,
                phaseTo: 1,
                leg: .spring
            )
            guard !Task.isCancelled else { return }

            if self.returnSurfaceMode == .edgeDock, let edgeDockFrame = self.edgeDockFrame {
                await self.animateLiquid(
                    from: centerOrbFrame,
                    to: edgeDockFrame,
                    duration: 0.20,
                    phaseFrom: 1,
                    phaseTo: 1,
                    leg: .travelHome
                )
                guard !Task.isCancelled else { return }
                self.model.setSurfaceMode(.edgeDock)
                self.panel.orderFrontRegardless()
                self.model.resumeHandsFreeIfNeeded()
                return
            }

            self.transitCentered = false
            await self.animateLiquid(
                from: centerOrbFrame,
                to: topOrbFrame,
                duration: 0.16,
                phaseFrom: 1,
                phaseTo: 1,
                leg: .travelHome
            )
            guard !Task.isCancelled else { return }

            await self.animateLiquid(
                from: topOrbFrame,
                to: notchFrame,
                duration: 0.13,
                phaseFrom: 1,
                phaseTo: 0,
                leg: .orbToNotch
            )
            await self.animateLiquid(
                from: notchFrame,
                to: notchFrame,
                duration: 0.24,
                phaseFrom: 0,
                phaseTo: 0,
                leg: .catchSettle
            )
            guard !Task.isCancelled else { return }

            self.model.setSurfaceMode(.notch)
            self.panel.orderFrontRegardless()
            self.model.resumeHandsFreeIfNeeded()
        }
    }

    private func toggleCommandCenterFullscreen() {
        guard model.surfaceMode == .commandCenter, !isMorphing, let screen else { return }

        let destination: NSRect
        if let restoreFrame = commandCenterRestoreFrame {
            destination = restoreFrame
            commandCenterRestoreFrame = nil
        } else {
            commandCenterRestoreFrame = panel.frame
            destination = screen.visibleFrame.insetBy(dx: 18, dy: 18)
        }

        persistCommandCenterOrigin(destination.origin)
        panel.setFrame(destination, display: true, animate: true)
        shadowPanel.setFrame(destination, display: true, animate: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func resize(for presentation: IslandPresentation, animated: Bool) {
        guard let target = targetFrame(for: presentation) else { return }

        guard animated else {
            setPanelFrame(target, display: true)
            updateMissionActivityPanel(animated: false)
            return
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = frameAnimationDuration
            context.timingFunction = IslandMotion.appKitTimingFunction
            panel.animator().setFrame(target, display: true)
            shadowPanel.animator().setFrame(shadowFrame(for: target), display: true)
        }
        updateMissionActivityPanel(animated: true)
    }

    private func updateMissionActivityPanel(animated: Bool) {
        // Mission progress belongs to the notch itself. A second floating
        // card duplicated the same state, obscured the current application,
        // and made bounded device actions feel heavier than they are.
        missionActivityPanel.orderOut(nil)
    }

    /// Morphs the single black silhouette between every operational state.
    /// The first lobe pinches the outgoing surface; the second redistributes
    /// that mass into the incoming geometry; the final frames damp to rest.
    /// This is intentionally independent of the per-state signal artwork so
    /// listening → approval → execution still reads as one physical object.
    private func animateStateTransition() {
        guard model.surfaceMode == .notch, !isMorphing else { return }
        stateMorphTask?.cancel()

        stateMorphTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let duration: CFTimeInterval = 0.28
            let startedAt = CACurrentMediaTime()

            while !Task.isCancelled {
                let elapsed = CACurrentMediaTime() - startedAt
                let linear = min(1, max(0, elapsed / duration))
                let t = CGFloat(linear)

                let pinchPhase = min(1, t / 0.46)
                let mergePhase = max(0, min(1, (t - 0.30) / 0.70))
                let pinch = -0.42 * sin(.pi * pinchPhase) * (1 - 0.30 * t)
                let merge = 0.31 * sin(.pi * mergePhase) * exp(-0.85 * t)
                let microRipple = 0.055 * sin(t * .pi * 6) * exp(-3.8 * t)

                self.model.setLiquidGeometry(
                    progress: 0,
                    deformation: pinch + merge + microRipple
                )

                if linear >= 1 { break }
                try? await Task.sleep(for: .milliseconds(8))
            }

            guard !Task.isCancelled else { return }
            self.model.setLiquidGeometry(progress: 0)
        }
    }

    private func targetFrame(for presentation: IslandPresentation) -> NSRect? {
        targetFrame(
            for: presentation,
            mode: model.surfaceMode,
            transitCentered: transitCentered
        )
    }

    private func targetFrame(
        for presentation: IslandPresentation,
        mode: IslandSurfaceMode,
        transitCentered: Bool
    ) -> NSRect? {
        guard let screen else { return nil }
        let contentSize: NSSize = switch mode {
        case .notch: size(for: presentation)
        case .edgeDock: NSSize(width: 58, height: 58)
        case .transitOrb: NSSize(width: 58, height: 58)
        case .commandCenter:
            clampedCommandCenterSize(
                CoreCommandCenterGeometry.preferredSize,
                visibleFrame: screen.visibleFrame
            )
        }
        let size = sizeIncludingNotchCap(contentSize, presentation: presentation, mode: mode)
        let displayFrame: NSRect
        let y: CGFloat
        displayFrame = screen.frame
        switch mode {
        case .notch:
            y = displayFrame.maxY - size.height
        case .edgeDock:
            y = edgeDockFrame?.minY ?? screen.visibleFrame.midY - size.height / 2
        case .transitOrb:
            y = transitCentered
                ? screen.visibleFrame.midY - size.height / 2
                : displayFrame.maxY - size.height
        case .commandCenter:
            // Center the complete Core surface—not only its composer row.
            // As output changes the panel height, it remains optically locked
            // to the selected display's center.
            y = screen.visibleFrame.midY - size.height / 2
        }
        let notchAnchorX: CGFloat
        if mode == .notch,
           case .builtInNotch = placement,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea,
           right.minX > left.maxX {
            // The camera housing is usually centered, but the screen APIs are
            // authoritative. Anchor Core to the measured housing—not an
            // assumption about the display midpoint.
            notchAnchorX = (left.maxX + right.minX) / 2
        } else {
            notchAnchorX = mode == .commandCenter ? screen.visibleFrame.midX : displayFrame.midX
        }
        // A detached application wing grows only to the right. Keep Core's
        // base notch locked to the measured camera housing/display center
        // instead of recentering the combined silhouette and drifting left.
        let centeredX = mode == .notch && hasDetachedSpotifyWing(in: presentation)
            ? notchAnchorX - (size.width - detachedWingExtension) / 2
            : notchAnchorX - size.width / 2
        let origin: NSPoint
        if mode == .edgeDock, let edgeDockFrame {
            origin = edgeDockFrame.origin
        } else if mode == .commandCenter, let saved = commandCenterOrigin {
            origin = NSPoint(
                x: min(max(saved.x, screen.visibleFrame.minX), screen.visibleFrame.maxX - size.width),
                y: min(max(saved.y, screen.visibleFrame.minY), screen.visibleFrame.maxY - size.height)
            )
        } else {
            origin = NSPoint(x: centeredX, y: y)
        }
        return NSRect(
            x: origin.x,
            y: origin.y,
            width: size.width,
            height: size.height
        )
    }

    private func clampedCommandCenterSize(_ requested: NSSize, visibleFrame: NSRect) -> NSSize {
        CoreCommandCenterGeometry.clampedSize(
            requested,
            visibleSize: visibleFrame.size
        )
    }

    private func orbFrame(centeredAt point: NSPoint) -> NSRect {
        NSRect(x: point.x - 29, y: point.y - 29, width: 58, height: 58)
    }

    private enum LiquidLeg: Equatable {
        case notchToOrb
        case travelOut
        case travelHome
        case spring
        case orbToNotch
        case catchSettle
        case dockNotch
    }

    /// Drives the actual NSPanel and its single vector silhouette on display
    /// vsync. Window geometry and liquid topology therefore remain phase-locked.
    private func animateLiquid(
        from start: NSRect,
        to end: NSRect,
        duration: TimeInterval,
        phaseFrom: CGFloat,
        phaseTo: CGFloat,
        leg: LiquidLeg
    ) async {
        let startedAt = CACurrentMediaTime()
        var finalCaptureEdgeIntensity: CGFloat = 0

        while !Task.isCancelled {
            let displayTimestamp = await displayPulse.nextFrame()
            let linear = min(1, max(0, (displayTimestamp - startedAt) / duration))
            let t = CGFloat(linear)
            let interpolation: CGFloat
            var deformation: CGFloat = 0
            var captureEdgeIntensity: CGFloat = 0

            switch leg {
            case .notchToOrb:
                interpolation = smoothstep(t)
                deformation = -0.68 * sin(.pi * t) + 0.22 * sin(.pi * 2 * t)
                captureEdgeIntensity = smoothstep(t) * 0.10
            case .travelOut:
                interpolation = ballisticEase(t)
                deformation = -0.82 * pow(sin(.pi * t), 0.72)
                captureEdgeIntensity = 0.10 + 0.08 * sin(.pi * t)
            case .travelHome:
                interpolation = ballisticEase(t)
                deformation = -0.94 * pow(sin(.pi * t), 0.72)
                captureEdgeIntensity = 0.14 + 0.12 * sin(.pi * t)
            case .spring:
                interpolation = impactResponse(t)
                deformation = impactWave(t) * 1.18
                captureEdgeIntensity = phaseTo > phaseFrom
                    ? (1 - smoothstep(t)) * 0.10
                    : smoothstep(t) * 0.16
            case .catchSettle:
                interpolation = 1
                deformation = sin(t * .pi * 8) * exp(-4.3 * t) * 1.08
                captureEdgeIntensity = exp(-4.6 * t) * (1 - t) * 0.09
            case .orbToNotch:
                // The returning drop spreads at contact, then its surface
                // tension pulls the merged mass into the notch silhouette.
                interpolation = smootherstep(t)
                let contact = pow(sin(.pi * t), 0.72)
                deformation = 1.08 * contact - 0.30 * sin(.pi * 2 * t)
                captureEdgeIntensity = 0.18 - smootherstep(t) * 0.09
            case .dockNotch:
                interpolation = smootherstep(t)
                deformation = 0.12 * sin(.pi * t) - 0.035 * sin(.pi * 3 * t)
                captureEdgeIntensity = 0
            }
            finalCaptureEdgeIntensity = captureEdgeIntensity

            var frame = interpolate(start, end, amount: interpolation)
            switch leg {
            case .notchToOrb:
                // Surface tension pinches the wide notch into a vertical drop
                // immediately before it breaks free from the display edge.
                deformFrame(&frame, width: -18 * sin(.pi * t), height: 11 * sin(.pi * t), anchorTop: true)
            case .travelOut, .travelHome:
                // The detached drop is intentionally rigid: it must read as a
                // perfect black circle for every frame of its flight.
                break
            case .spring:
                let wave = impactWave(t)
                deformFrame(&frame, width: 34 * wave, height: -9 * wave)
                frame.origin.y += 3 * wave
            case .orbToNotch:
                // Same-material collision: the circle flattens and spreads
                // laterally beyond the shoulders before recombining.
                let impact = pow(sin(.pi * t), 0.82)
                deformFrame(&frame, width: 38 * impact, height: -13 * impact, anchorTop: true)
            case .catchSettle:
                let wave = sin(t * .pi * 8) * exp(-4.3 * t)
                let caughtTop = end.maxY
                frame.size.width += 34 * wave
                frame.size.height += 11 * abs(wave)
                frame.origin.x = end.midX - frame.width / 2
                frame.origin.y = caughtTop - frame.height
            case .dockNotch:
                // The detached notch remains one low, wide surface while it
                // seats into the destination display. No orb intermediary.
                break
            }

            setPanelFrame(frame, display: true)
            model.setLiquidGeometry(
                progress: phaseFrom + (phaseTo - phaseFrom) * interpolation,
                deformation: deformation,
                captureEdgeIntensity: captureEdgeIntensity
            )

            if linear >= 1 { break }
        }

        setPanelFrame(end, display: true)
        model.setLiquidGeometry(
            progress: phaseTo,
            captureEdgeIntensity: finalCaptureEdgeIntensity
        )
    }

    private func setPanelFrame(_ frame: NSRect, display: Bool) {
        panel.setFrame(frame, display: display)
        shadowPanel.setFrame(shadowFrame(for: frame), display: display)
    }

    private func shadowFrame(for frame: NSRect) -> NSRect {
        NSRect(
            x: frame.minX - IslandShadowView.horizontalMargin,
            y: frame.minY - IslandShadowView.bottomMargin,
            width: frame.width + IslandShadowView.horizontalMargin * 2,
            height: frame.height + IslandShadowView.topMargin + IslandShadowView.bottomMargin
        )
    }

    private func interpolate(_ start: NSRect, _ end: NSRect, amount: CGFloat) -> NSRect {
        NSRect(
            x: start.origin.x + (end.origin.x - start.origin.x) * amount,
            y: start.origin.y + (end.origin.y - start.origin.y) * amount,
            width: start.width + (end.width - start.width) * amount,
            height: start.height + (end.height - start.height) * amount
        )
    }

    private func smoothstep(_ value: CGFloat) -> CGFloat {
        value * value * (3 - 2 * value)
    }

    private func smootherstep(_ value: CGFloat) -> CGFloat {
        value * value * value * (value * (value * 6 - 15) + 10)
    }

    private func ballisticEase(_ value: CGFloat) -> CGFloat {
        value < 0.5
            ? 2 * value * value
            : 1 - pow(-2 * value + 2, 2) / 2
    }

    /// Underdamped response with a real overshoot. The final frame is snapped
    /// exactly to its target after the display-linked loop completes.
    private func impactResponse(_ value: CGFloat) -> CGFloat {
        1 - exp(-6.4 * value) * cos(value * .pi * 2.7)
    }

    private func impactWave(_ value: CGFloat) -> CGFloat {
        sin(value * .pi * 5.2) * exp(-3.6 * value) * (1 - value)
    }

    private func deformFrame(
        _ frame: inout NSRect,
        width deltaWidth: CGFloat,
        height deltaHeight: CGFloat,
        anchorTop: Bool = false
    ) {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let top = frame.maxY
        frame.size.width = max(2, frame.width + deltaWidth)
        frame.size.height = max(2, frame.height + deltaHeight)
        frame.origin.x = center.x - frame.width / 2
        frame.origin.y = anchorTop ? top - frame.height : center.y - frame.height / 2
    }

    private func size(for presentation: IslandPresentation) -> NSSize {
        // The notch has one stable compact silhouette. Cognitive state changes
        // animate inside this footprint; they do not silently switch between a
        // cramped menu-bar sliver and an oversized card. Sixty points matches
        // the approved visual reference while preserving the real hardware
        // camera width on built-in displays.
        let compactNotchSize: NSSize = switch placement {
        case .builtInNotch:
            NSSize(width: placement.notchWidth + 256, height: max(60, placement.notchHeight))
        case .simulatedNotch:
            NSSize(width: 320, height: 60)
        }

        if presentation.state == .idle,
           presentation.activitySurfaces.isEmpty,
           !model.isIdleHoverExpanded {
            return compactNotchSize
        }
        if hasDetachedSpotifyWing(in: presentation) {
            return NSSize(
                width: compactNotchSize.width + detachedWingExtension,
                height: max(compactNotchSize.height, 60)
            )
        }
        let idleSize = compactNotchSize
        let thinkingSize = compactNotchSize
        let surfaceCount = presentation.activitySurfaces.count
        let activityWidth: CGFloat = switch surfaceCount {
        case 0: 520
        case 1: 620
        case 2: 840
        default: min(1040, (screen?.frame.width ?? 1080) - 32)
        }
        let presentedActivityWidth: CGFloat = presentation.presentationFamily == .minimal
            ? min(420, max(280, 220 + CGFloat(min(surfaceCount, 2)) * 74))
            : activityWidth
        let standardWidth = surfaceCount > 0
            ? presentedActivityWidth
            : adaptiveWidth(for: presentation, minimum: 500, chrome: 190)

        return switch presentation.state {
        case .idle: presentation.presentationFamily == .expanded
            ? NSSize(width: presentedActivityWidth, height: 100)
            : surfaceCount > 0 ? NSSize(width: presentedActivityWidth, height: max(idleSize.height, 62)) : idleSize
        case .thinking:
            thinkingSize
        case .listening:
            surfaceCount > 0
                ? NSSize(width: standardWidth, height: max(idleSize.height, 64))
                : compactNotchSize
        case .complete:
            thinkingSize
        case .failure:
            surfaceCount > 0
                ? NSSize(width: standardWidth, height: 100)
                : compactNotchSize
        case .proposing:
            surfaceCount > 0
                ? NSSize(width: standardWidth, height: 130)
                : compactNotchSize
        case .awaitingApproval:
            surfaceCount > 0
                ? NSSize(width: max(560, standardWidth), height: 154)
                : compactNotchSize
        case .executing:
            // Execution owns a separate mission activity surface below the
            // notch. Keep Core itself as compact as thinking so concurrent
            // missions never inflate the physical notch into a dashboard.
            thinkingSize
        // Compatibility only: runtime voice is projected over idle/active
        // work and no longer owns a separate surface geometry.
        case .speaking: idleSize
        }
    }

    private var detachedWingExtension: CGFloat { 96 }

    private func hasDetachedSpotifyWing(in presentation: IslandPresentation) -> Bool {
        guard IslandMotion.appActivityEnabled else { return false }
        return presentation.activitySurfaces.contains { surface in
            surface.app.localizedCaseInsensitiveContains("spotify")
                || surface.metadata.values.contains {
                    $0.localizedCaseInsensitiveContains("spotify")
                }
        }
    }

    private func sizeIncludingNotchCap(
        _ contentSize: NSSize,
        presentation: IslandPresentation,
        mode: IslandSurfaceMode
    ) -> NSSize {
        guard mode == .notch else { return contentSize }
        // Animation-only canonical states already include the physical-notch
        // continuation in their stable compact footprint. Adding a second cap
        // row here made Proposing, Awaiting, Speaking, and Repairing jump into
        // large empty panels on MacBook displays.
        if presentation.activitySurfaces.isEmpty {
            return NSSize(width: contentSize.width, height: max(contentSize.height, 60))
        }
        guard presentation.state != .idle,
              presentation.state != .thinking,
              presentation.state != .executing else {
            return NSSize(width: contentSize.width, height: max(contentSize.height, placement.notchHeight))
        }
        guard case .builtInNotch = placement else { return contentSize }
        return NSSize(
            width: contentSize.width,
            height: contentSize.height + placement.notchHeight + placement.contentClearance
        )
    }

    private func adaptiveWidth(
        for presentation: IslandPresentation,
        minimum: CGFloat,
        chrome: CGFloat
    ) -> CGFloat {
        let titleWidth = (presentation.title as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: 14.5, weight: .semibold),
        ]).width
        let detailWidth = ((presentation.detail ?? "") as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
        ]).width
        let desired = ceil(max(titleWidth, detailWidth) + chrome)
        let displayLimit = max(minimum, min(720, (screen?.frame.width ?? 768) - 48))
        return min(max(minimum, desired), displayLimit)
    }
}

/// V-sync clock for the panel's current display. The liquid animator awaits
/// the monitor itself, so geometry updates never race or drift against frames.
@MainActor
private final class DisplayPulse: NSObject {
    private var displayLink: CADisplayLink?
    private var continuation: CheckedContinuation<CFTimeInterval, Never>?

    init(window: NSWindow) {
        super.init()
        let displayLink = window.displayLink(target: self, selector: #selector(frameDidArrive(_:)))
        displayLink.isPaused = true
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
    }

    func nextFrame() async -> CFTimeInterval {
        displayLink?.isPaused = false
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }

    func pause() {
        displayLink?.isPaused = true
    }

    func stop() {
        continuation?.resume(returning: CACurrentMediaTime())
        continuation = nil
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func frameDidArrive(_ sender: CADisplayLink) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(returning: sender.timestamp)
    }
}

extension NSScreen {
    var coreDisplayID: UInt32 {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
