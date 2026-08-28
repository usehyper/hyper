import AppKit

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    @inline(never)
    func setNativeResizeEnabled(_ enabled: Bool) {
        if enabled {
            styleMask.insert(.resizable)
        } else {
            styleMask.remove(.resizable)
        }
    }
}
