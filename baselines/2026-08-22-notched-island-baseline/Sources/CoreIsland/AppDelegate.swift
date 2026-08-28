import AppKit
import CoreIslandKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let reducer = IslandPresentationReducer()
    private let displays = DisplayCoordinator()
    private var statusItem: NSStatusItem?
    private var eventTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        displays.onDisplaysChanged = { [weak self] in self?.rebuildMenu() }
        displays.start()
        if
            let rawState = ProcessInfo.processInfo.environment["CORE_ISLAND_PREVIEW_STATE"],
            let state = IslandState(rawValue: rawState)
        {
            displays.apply(IslandViewModel.demoPresentation(for: state))
        }
        configureStatusItem()
        connectToCoreIfConfigured()
    }

    func applicationWillTerminate(_ notification: Notification) {
        eventTask?.cancel()
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "circle.hexagongrid.fill",
            accessibilityDescription: "Core Island"
        )
        statusItem = item
        rebuildMenu()

        if ProcessInfo.processInfo.environment["CORE_ISLAND_OPEN_CONTROLS"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak item] in
                item?.button?.performClick(nil)
            }
        }
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        menu.addItem(header("Core Island"))

        let states = NSMenuItem(title: "Preview state", action: nil, keyEquivalent: "")
        let statesMenu = NSMenu()
        for state in IslandState.allCases {
            let item = NSMenuItem(
                title: state.rawValue.capitalized,
                action: #selector(previewState(_:)),
                keyEquivalent: ""
            )
            item.representedObject = state.rawValue
            item.target = self
            statesMenu.addItem(item)
        }
        states.submenu = statesMenu
        menu.addItem(states)

        let displaysItem = NSMenuItem(title: "Displays", action: nil, keyEquivalent: "")
        let displaysMenu = NSMenu()
        for display in displays.displays() {
            let item = NSMenuItem(
                title: display.name,
                action: #selector(toggleDisplay(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = NSNumber(value: display.id)
            item.state = display.enabled ? .on : .off
            displaysMenu.addItem(item)
        }
        displaysItem.submenu = displaysMenu
        menu.addItem(displaysItem)

        menu.addItem(.separator())
        let connection = ProcessInfo.processInfo.environment["CORE_ISLAND_WS_URL"]
            .map { "Core: \($0)" } ?? "Core: preview mode"
        let connectionItem = NSMenuItem(title: connection, action: nil, keyEquivalent: "")
        connectionItem.isEnabled = false
        menu.addItem(connectionItem)
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Core Island", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem?.menu = menu
    }

    private func connectToCoreIfConfigured() {
        guard
            let rawURL = ProcessInfo.processInfo.environment["CORE_ISLAND_WS_URL"],
            let endpoint = URL(string: rawURL)
        else { return }

        let transport = WebSocketCoreTransport(endpoint: endpoint)
        eventTask = Task { [weak self] in
            let stream = await transport.events()
            for await event in stream {
                guard !Task.isCancelled, let self else { break }
                let next = reducer.reduce(current: displays.presentation, event: event)
                displays.apply(next)
            }
        }
    }

    @objc private func previewState(_ sender: NSMenuItem) {
        guard
            let rawValue = sender.representedObject as? String,
            let state = IslandState(rawValue: rawValue)
        else { return }
        displays.apply(IslandViewModel.demoPresentation(for: state))
    }

    @objc private func toggleDisplay(_ sender: NSMenuItem) {
        guard let number = sender.representedObject as? NSNumber else { return }
        let displayID = number.uint32Value
        displays.setEnabled(!displays.isEnabled(displayID), for: displayID)
        rebuildMenu()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func header(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}
