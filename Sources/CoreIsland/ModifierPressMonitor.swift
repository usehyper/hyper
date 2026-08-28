import AppKit
import CoreIslandKit

/// Distinguishes a bare Option tap from press-to-talk without hijacking
/// Option-modified keyboard, pointer, or scroll gestures.
@MainActor
final class ModifierPressMonitor {
    nonisolated(unsafe) private var globalMonitor: Any?
    nonisolated(unsafe) private var localMonitor: Any?
    nonisolated(unsafe) private var globalInputMonitor: Any?
    nonisolated(unsafe) private var localInputMonitor: Any?
    private var gesture = OptionGestureClassifier()
    private var activationTask: Task<Void, Never>?
    private let holdDelay: Duration
    private let onTapped: () -> Void
    private let onBegan: () -> Void
    private let onEnded: () -> Void

    init(
        holdDelay: Duration = .milliseconds(180),
        onTapped: @escaping () -> Void,
        onBegan: @escaping () -> Void,
        onEnded: @escaping () -> Void
    ) {
        self.holdDelay = holdDelay
        self.onTapped = onTapped
        self.onBegan = onBegan
        self.onEnded = onEnded
    }

    func start() {
        stop()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            // AppKit owns `event` only for the duration of this callback. Copy
            // the value before hopping to the main actor instead of retaining
            // the NSEvent across an asynchronous boundary.
            let flags = event.modifierFlags
            DispatchQueue.main.async { [weak self] in self?.handle(flags) }
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let flags = event.modifierFlags
            DispatchQueue.main.async { [weak self] in self?.handle(flags) }
        }
        let inputMask: NSEvent.EventTypeMask = [
            .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel
        ]
        localInputMonitor = NSEvent.addLocalMonitorForEvents(matching: inputMask) { [weak self] event in
            let flags = event.modifierFlags
            DispatchQueue.main.async { [weak self] in self?.markModifierUsedIfNeeded(flags) }
            return event
        }
        globalInputMonitor = NSEvent.addGlobalMonitorForEvents(matching: inputMask) { [weak self] event in
            let flags = event.modifierFlags
            DispatchQueue.main.async { [weak self] in self?.markModifierUsedIfNeeded(flags) }
        }
    }

    func stop() {
        activationTask?.cancel()
        activationTask = nil
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localInputMonitor { NSEvent.removeMonitor(localInputMonitor) }
        if let globalInputMonitor { NSEvent.removeMonitor(globalInputMonitor) }
        localMonitor = nil
        globalMonitor = nil
        localInputMonitor = nil
        globalInputMonitor = nil
        perform(gesture.reset())
    }

    private func handle(_ flags: NSEvent.ModifierFlags) {
        let pressed = flags.intersection(.deviceIndependentFlagsMask).contains(.option)
        if pressed {
            guard !gesture.isPressed else { return }
            perform(gesture.optionPressed())
            activationTask?.cancel()
            activationTask = Task { @MainActor [weak self] in
                guard let self else { return }
                try? await Task.sleep(for: self.holdDelay)
                guard !Task.isCancelled else { return }
                self.perform(self.gesture.holdDelayElapsed())
            }
        } else {
            guard gesture.isPressed else { return }
            activationTask?.cancel()
            activationTask = nil
            perform(gesture.optionReleased())
        }
    }

    private func markModifierUsedIfNeeded(_ flags: NSEvent.ModifierFlags) {
        guard gesture.isPressed else { return }
        if flags.intersection(.deviceIndependentFlagsMask).contains(.option) {
            perform(gesture.modifierUsed())
        }
    }

    private func perform(_ action: OptionGestureClassifier.Action) {
        switch action {
        case .none: break
        case .tapped: onTapped()
        case .holdBegan: onBegan()
        case .holdEnded: onEnded()
        }
    }

    deinit {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localInputMonitor { NSEvent.removeMonitor(localInputMonitor) }
        if let globalInputMonitor { NSEvent.removeMonitor(globalInputMonitor) }
    }
}
