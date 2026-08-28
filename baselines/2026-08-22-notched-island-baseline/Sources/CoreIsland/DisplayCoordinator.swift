import AppKit
import CoreIslandKit

@MainActor
final class DisplayCoordinator {
    private var panels: [UInt32: IslandPanelController] = [:]
    private(set) var presentation: IslandPresentation = .idle
    private let defaults: UserDefaults
    nonisolated(unsafe) private var screenObserver: NSObjectProtocol?

    var onDisplaysChanged: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reconcile()
                self?.onDisplaysChanged?()
            }
        }
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    func start() {
        reconcile()
    }

    func apply(_ presentation: IslandPresentation) {
        self.presentation = presentation
        panels.values.forEach { $0.apply(presentation) }
    }

    func displays() -> [(id: UInt32, name: String, enabled: Bool)] {
        NSScreen.screens.map { screen in
            (screen.coreDisplayID, screen.localizedName, isEnabled(screen.coreDisplayID))
        }
    }

    func setEnabled(_ enabled: Bool, for displayID: UInt32) {
        defaults.set(enabled, forKey: preferenceKey(displayID))
        reconcile()
    }

    func isEnabled(_ displayID: UInt32) -> Bool {
        let key = preferenceKey(displayID)
        return defaults.object(forKey: key) == nil ? true : defaults.bool(forKey: key)
    }

    private func reconcile() {
        let screens = Dictionary(uniqueKeysWithValues: NSScreen.screens.map { ($0.coreDisplayID, $0) })

        for (displayID, panel) in panels where screens[displayID] == nil || !isEnabled(displayID) {
            panel.close()
            panels.removeValue(forKey: displayID)
        }

        for (displayID, screen) in screens where isEnabled(displayID) {
            if let panel = panels[displayID] {
                panel.update(screen: screen)
            } else {
                panels[displayID] = IslandPanelController(screen: screen, presentation: presentation)
            }
        }
    }

    private func preferenceKey(_ displayID: UInt32) -> String {
        "display.\(displayID).enabled"
    }
}
