import AppKit
import AuthenticationServices
import Carbon
import CoreIslandKit
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let evidenceLogger = Logger(
        subsystem: "com.hyper.core-island",
        category: "acceptance"
    )
    private let reducer = IslandPresentationReducer()
    private let displays = DisplayCoordinator()
    private var statusItem: NSStatusItem?
    private var eventTask: Task<Void, Never>?
    private var activityTask: Task<Void, Never>?
    private var commandTask: Task<Void, Never>?
    private var reconciliationTask: Task<Void, Never>?
    private var activeCommandID: UUID?
    private var activeTurnID: String?
    private var trackedMissionIDs: Set<String> = []
    private var deviceActionReceipts: [String: (success: Bool, message: String)] = [:]
    private var receivedCoreMessageForActiveCommand = false
    private var lastActivityStreamFailure: String?
    private var motionLabWindowController: MotionLabWindowController?
    private var settingsWindowController: CoreSettingsWindowController?
    private var commandCenterHotKey: GlobalHotKey?
    private var optionPressMonitor: ModifierPressMonitor?
    private let identityStore = KeychainEntityIdentityStore()
    private let nativeAuthentication = NativeHyperAuthentication()
    private let spotifyObserver = SpotifyNowPlayingObserver()
    private let calendarObserver = CalendarObserver()
    private let clockObserver = ClockObserver()
    private let weatherObserver = WeatherObserver()
    private let deviceEnvironmentObserver = DeviceEnvironmentObserver()
    private let shortcutsObserver = ShortcutsObserver()
    private var ambientSurfaceStore = AmbientActivitySurfaceStore()
    private lazy var conversationID = ConversationEpochStore(defaults: .standard).startNewID(
        configuredID: ProcessInfo.processInfo.environment["CORE_ISLAND_CONVERSATION_ID"]
    )
    private lazy var entityIdentity = identityStore.resolve(
        configuredUserID: ProcessInfo.processInfo.environment["CORE_ISLAND_ENTITY_ID"],
        configuredDeviceID: ProcessInfo.processInfo.environment["CORE_ISLAND_DEVICE_ID"]
    )
    private lazy var commandTransport = makeCommandTransport()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let isMotionLab = ProcessInfo.processInfo.environment["CORE_MOTION_LAB"] == "1"
        NSApp.setActivationPolicy(isMotionLab ? .regular : .accessory)

        // Motion Lab is a dedicated design instrument. Launching it must not
        // initialize identity, observers, transport, or the live island first;
        // those systems can prompt for permissions and obscure the surface the
        // operator explicitly requested to inspect.
        if isMotionLab {
            DispatchQueue.main.async { [weak self] in self?.showMotionLab() }
            return
        }

        // Weather is a first-class Core faculty. Registering a default does
        // not overwrite an existing user choice; it only makes first launch
        // request the normal macOS location permission instead of silently
        // leaving local weather unavailable.
        UserDefaults.standard.register(defaults: [CorePreferences.weatherContextEnabled: true])
        SystemDockController.shared.applySavedPreference()
        displays.onDisplaysChanged = { [weak self] in self?.rebuildMenu() }
        displays.onLatencySnapshot = { snapshot in
            guard
                let data = try? JSONEncoder().encode(snapshot),
                let json = String(data: data, encoding: .utf8)
            else { return }
            Self.evidenceLogger.notice("Core turn latency: \(json, privacy: .public)")
        }
        displays.onRunPerformance = { performance in
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            guard
                let data = try? encoder.encode(performance),
                let json = String(data: data, encoding: .utf8)
            else { return }
            Self.evidenceLogger.notice("Core run performance: \(json, privacy: .public)")
        }
        displays.start()

        // Visual acceptance runs must be deterministic. A preview is an
        // isolated rendering contract, not a partially connected Core
        // session: starting observers or transport below can prompt for
        // Keychain access and overwrite the requested state before the first
        // frame is captured.
        if
            let rawState = ProcessInfo.processInfo.environment["CORE_ISLAND_PREVIEW_STATE"],
            let state = IslandState(rawValue: rawState)
        {
            if state == .listening || state == .speaking {
                displays.apply(.idle)
                displays.seedCanonicalVoicePreview(state)
            } else {
                displays.apply(IslandViewModel.demoPresentation(for: state))
            }
            if ProcessInfo.processInfo.environment["CORE_ISLAND_PREVIEW_ACTIVITY"] == "spotify" {
                setAmbientSurface(
                    IslandActivitySurface(
                        id: "preview-spotify-now-playing",
                        app: "Spotify",
                        title: "No Way Back",
                        detail: "Harpazz",
                        metadata: ["playback": "playing"]
                    ),
                    source: "preview.spotify"
                )
            }
            configureStatusItem()
            return
        }

        spotifyObserver.onChange = { [weak self] surface, observation in
            guard let self else { return }
            self.setAmbientSurface(surface, source: "spotify")
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.commandTransport.publishSignal(
                        type: "device.media.playback.changed",
                        data: observation,
                        validUntil: Date().addingTimeInterval(10 * 60)
                    )
                } catch {
                    NSLog("Core playback awareness publication failed: %@", error.localizedDescription)
                }
            }
        }
        spotifyObserver.start()
        calendarObserver.onChange = { [weak self] observation in
            guard let self else { return }
            let now = Date()
            self.setAmbientSurface(observation?.activitySurface(now: now), source: "calendar")
            Task { [weak self] in
                guard let self else { return }
                var data = observation?.signalData(now: now) ?? [
                    "application": "Calendar",
                    "status": "empty",
                    "observed_at": now.ISO8601Format(),
                    "summary": "No upcoming Calendar event was found in the next 24 hours.",
                ]
                data["surface_visible"] = observation?.activitySurface(now: now) == nil ? "false" : "true"
                do {
                    _ = try await self.commandTransport.publishSignal(
                        type: "user.calendar.next_event.changed",
                        data: data,
                        validUntil: observation?.end ?? now.addingTimeInterval(5 * 60)
                    )
                } catch {
                    NSLog("Core calendar awareness publication failed: %@", error.localizedDescription)
                }
            }
        }
        calendarObserver.onAuthorizationFailure = { [weak self] error in
            NSLog("Core calendar observation unavailable: %@", error)
            guard let self else { return }
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.commandTransport.publishSignal(
                        type: "user.calendar.authorization.changed",
                        data: [
                            "application": "Calendar",
                            "status": "unavailable",
                            "observed_at": Date().ISO8601Format(),
                            "summary": error,
                        ],
                        validUntil: Date().addingTimeInterval(5 * 60)
                    )
                } catch {
                    NSLog("Core calendar authorization publication failed: %@", error.localizedDescription)
                }
            }
        }
        calendarObserver.start()
        clockObserver.onChange = { [weak self] observation in
            guard let self else { return }
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.commandTransport.publishSignal(
                        type: "device.clock.context.changed",
                        data: observation.signalData,
                        validUntil: observation.observedAt.addingTimeInterval(90)
                    )
                    NSLog(
                        "Core clock context published: %@ (%@)",
                        observation.signalData["local_time"] ?? "unknown",
                        observation.signalData["timezone"] ?? "unknown"
                    )
                } catch {
                    NSLog("Core clock awareness publication failed: %@", error.localizedDescription)
                }
            }
        }
        clockObserver.start()
        weatherObserver.onChange = { [weak self] observation in
            guard let self else { return }
            self.setAmbientSurface(observation?.activitySurface, source: "weather")
            guard let observation else { return }
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.commandTransport.publishSignal(
                        type: "device.weather.current.changed",
                        data: observation.signalData,
                        validUntil: observation.observedAt.addingTimeInterval(30 * 60)
                    )
                    NSLog("Core weather context published")
                } catch {
                    NSLog("Core weather awareness publication failed: %@", error.localizedDescription)
                }
            }
        }
        weatherObserver.onLocationChange = { [weak self] observation in
            guard let self else { return }
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.commandTransport.publishSignal(
                        type: "device.location.context.changed",
                        data: observation.signalData,
                        validUntil: observation.observedAt.addingTimeInterval(30 * 60)
                    )
                    NSLog("Core coarse location context published: %@", observation.locality)
                } catch {
                    NSLog("Core location awareness publication failed: %@", error.localizedDescription)
                }
            }
        }
        weatherObserver.onAuthorizationFailure = { [weak self] error in
            guard let self else { return }
            self.setAmbientSurface(nil, source: "weather")
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.commandTransport.publishSignal(
                        type: "device.weather.authorization.changed",
                        data: [
                            "application": "Weather",
                            "status": "unavailable",
                            "observed_at": Date().ISO8601Format(),
                            "summary": error,
                        ],
                        validUntil: Date().addingTimeInterval(5 * 60)
                    )
                } catch {
                    NSLog("Core weather authorization publication failed: %@", error.localizedDescription)
                }
            }
        }
        if UserDefaults.standard.bool(forKey: CorePreferences.weatherContextEnabled) {
            weatherObserver.start()
        }
        deviceEnvironmentObserver.onChange = { [weak self] observation in
            guard let self else { return }
            self.setAmbientSurface(observation.activitySurface, source: "device-environment")
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.commandTransport.publishSignal(
                        type: "device.environment.context.changed",
                        data: observation.signalData,
                        validUntil: observation.observedAt.addingTimeInterval(2 * 60)
                    )
                } catch {
                    NSLog("Core device awareness publication failed: %@", error.localizedDescription)
                }
            }
        }
        deviceEnvironmentObserver.start()
        shortcutsObserver.onChange = { [weak self] observation in
            guard let self else { return }
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.commandTransport.publishSignal(
                        type: "apple.shortcuts.catalog.changed",
                        data: observation.signalData(includeNames: true),
                        validUntil: observation.observedAt.addingTimeInterval(10 * 60)
                    )
                } catch {
                    NSLog("Core Shortcuts awareness publication failed: %@", error.localizedDescription)
                }
            }
        }
        shortcutsObserver.onFailure = { [weak self] error in
            guard let self else { return }
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.commandTransport.publishSignal(
                        type: "apple.shortcuts.catalog.changed",
                        data: [
                            "application": "Shortcuts",
                            "status": "unavailable",
                            "observed_at": Date().ISO8601Format(),
                            "summary": error,
                        ],
                        validUntil: Date().addingTimeInterval(5 * 60)
                    )
                } catch {
                    NSLog("Core Shortcuts failure publication failed: %@", error.localizedDescription)
                }
            }
        }
        if UserDefaults.standard.bool(forKey: CorePreferences.shortcutsContextEnabled) {
            shortcutsObserver.start()
        }
        displays.onMediaPlaybackCommand = { [weak self] command in
            self?.spotifyObserver.control(command)
        }
        displays.onSubmitMessage = { [weak self] message in
            self?.sendToCore(message)
        }
        displays.onBargeIn = { [weak self] in
            self?.cancelActiveTurn(reason: "user_barge_in")
        }
        configureStatusItem()
        configureGlobalHotKey()
        configurePressToTalk()
        connectToCoreIfConfigured()
        connectToCoreActivityStream()
        reconciliationTask = Task { [weak self] in
            await self?.reconcileDurableState()
        }
        // Hands-free is a durable user preference. Relaunching Core must
        // restore the microphone session after every callback and transport
        // boundary is installed, rather than merely restoring the toggle UI.
        DispatchQueue.main.async { [weak self] in
            self?.displays.resumeHandsFreeIfNeeded()
        }

        if ProcessInfo.processInfo.environment["CORE_ISLAND_STUDIO"] == "1" {
            DispatchQueue.main.async { [weak self] in self?.showMotionLab() }
        }

        if ProcessInfo.processInfo.environment["CORE_ISLAND_PREVIEW_CONVERSATION"] == "1" {
            displays.seedConversationPreview()
        }
        if ProcessInfo.processInfo.environment["CORE_ISLAND_PREVIEW_VOICE"] == "1" {
            displays.seedVoicePreview()
        }

        if ProcessInfo.processInfo.environment["CORE_ISLAND_OPEN_COMPOSER"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.displays.presentComposer()
            }
            if ProcessInfo.processInfo.environment["CORE_ISLAND_PREVIEW_AUTO_DISMISS"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
                    self?.displays.toggleCommandCenter()
                }
            }
        }

        if ProcessInfo.processInfo.environment["CORE_ISLAND_PREVIEW_SEQUENCE"] == "1" {
            runPreviewSequence()
        }
    }

    private func configureGlobalHotKey() {
        commandCenterHotKey = GlobalHotKey(
            keyCode: UInt32(kVK_Space),
            modifiers: UInt32(cmdKey | shiftKey)
        ) { [weak self] in
            self?.displays.toggleCommandCenter()
        }
    }

    private func configurePressToTalk() {
        let monitor = ModifierPressMonitor(
            onTapped: { [weak self] in self?.displays.beginVoiceConversation() },
            onBegan: { [weak self] in self?.displays.beginPressToTalk() },
            onEnded: { [weak self] in self?.displays.endPressToTalk() }
        )
        monitor.start()
        optionPressMonitor = monitor
    }

    func applicationWillTerminate(_ notification: Notification) {
        SystemDockController.shared.restoreForTermination()
        spotifyObserver.stop()
        calendarObserver.stop()
        clockObserver.stop()
        weatherObserver.stop()
        deviceEnvironmentObserver.stop()
        shortcutsObserver.stop()
        eventTask?.cancel()
        activityTask?.cancel()
        commandTask?.cancel()
        reconciliationTask?.cancel()
        optionPressMonitor?.stop()
    }

    private func setAmbientSurface(_ surface: IslandActivitySurface?, source: String) {
        let surfaces = ambientSurfaceStore.update(source: source, surface: surface)
        displays.setAmbientActivitySurfaces(IslandMotion.appActivityEnabled ? surfaces : [])
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "circle.hexagongrid.fill",
            accessibilityDescription: "Core"
        )
        statusItem = item
        rebuildMenu()

        if ProcessInfo.processInfo.environment["CORE_ISLAND_OPEN_SETTINGS"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.showSettings()
            }
        }

        if ProcessInfo.processInfo.environment["CORE_ISLAND_OPEN_CONTROLS"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak item] in
                item?.button?.performClick(nil)
            }
        }
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        menu.addItem(header("Core"))

        let newMessage = NSMenuItem(
            title: "New message",
            action: #selector(presentComposer),
            keyEquivalent: " "
        )
        newMessage.keyEquivalentModifierMask = [.command, .shift]
        newMessage.target = self
        menu.addItem(newMessage)
        let settings = NSMenuItem(
            title: "Settings…",
            action: #selector(showSettings),
            keyEquivalent: ","
        )
        settings.keyEquivalentModifierMask = [.command]
        settings.target = self
        menu.addItem(settings)
        let motionLab = NSMenuItem(
            title: "Open Motion Lab",
            action: #selector(showMotionLab),
            keyEquivalent: "m"
        )
        motionLab.keyEquivalentModifierMask = [.command, .shift]
        motionLab.target = self
        menu.addItem(motionLab)

        let presentationItem = NSMenuItem(title: "Appearance & Motion", action: nil, keyEquivalent: "")
        let presentationMenu = NSMenu()
        presentationMenu.addItem(header("Motion profile"))
        for profile in IslandMotionProfile.allCases {
            let item = NSMenuItem(
                title: profile.title,
                action: #selector(selectMotionProfile(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = profile.rawValue
            item.state = IslandMotion.profile == profile ? .on : .off
            presentationMenu.addItem(item)
        }
        presentationMenu.addItem(.separator())
        let appActivity = NSMenuItem(
            title: "Show live app activity",
            action: #selector(toggleAppActivity(_:)),
            keyEquivalent: ""
        )
        appActivity.target = self
        appActivity.state = IslandMotion.appActivityEnabled ? .on : .off
        presentationMenu.addItem(appActivity)
        let voiceReactive = NSMenuItem(
            title: "Voice-reactive spectrum",
            action: #selector(toggleVoiceReactiveMotion(_:)),
            keyEquivalent: ""
        )
        voiceReactive.target = self
        voiceReactive.state = IslandMotion.voiceReactiveMotionEnabled ? .on : .off
        presentationMenu.addItem(voiceReactive)
        presentationItem.submenu = presentationMenu
        menu.addItem(presentationItem)
        menu.addItem(.separator())

        let displaysItem = NSMenuItem(title: "Displays", action: nil, keyEquivalent: "")
        let displaysMenu = NSMenu()
        for display in displays.displays() {
            let item = NSMenuItem(title: display.name, action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.state = display.enabled ? .on : .off
            displaysMenu.addItem(item)
        }
        let mode = NSMenuItem(title: displays.activeDisplayMode(), action: nil, keyEquivalent: "")
        mode.isEnabled = false
        displaysMenu.addItem(mode)
        displaysItem.submenu = displaysMenu
        menu.addItem(displaysItem)

        let weatherContext = NSMenuItem(
            title: "Weather context",
            action: #selector(toggleWeatherContext(_:)),
            keyEquivalent: ""
        )
        weatherContext.target = self
        weatherContext.state = UserDefaults.standard.bool(forKey: CorePreferences.weatherContextEnabled) ? .on : .off
        menu.addItem(weatherContext)

        let shortcutsContext = NSMenuItem(
            title: "Share Shortcuts with Core",
            action: #selector(toggleShortcutsContext(_:)),
            keyEquivalent: ""
        )
        shortcutsContext.target = self
        shortcutsContext.state = UserDefaults.standard.bool(forKey: CorePreferences.shortcutsContextEnabled) ? .on : .off
        menu.addItem(shortcutsContext)

        menu.addItem(.separator())

        if let email = identityStore.authenticatedEmail {
            let account = NSMenuItem(title: "Signed in as \(email)", action: nil, keyEquivalent: "")
            account.isEnabled = false
            menu.addItem(account)
            let signOut = NSMenuItem(title: "Sign out", action: #selector(signOutOfHyper), keyEquivalent: "")
            signOut.target = self
            menu.addItem(signOut)
        } else {
            let signIn = NSMenuItem(title: "Sign in to Hyper…", action: #selector(signInToHyper), keyEquivalent: "")
            signIn.target = self
            menu.addItem(signIn)
            let create = NSMenuItem(title: "Create Hyper account…", action: #selector(createHyperAccount), keyEquivalent: "")
            create.target = self
            menu.addItem(create)
        }
        menu.addItem(.separator())

        let connection = ProcessInfo.processInfo.environment["CORE_ISLAND_WS_URL"]
            .map { "Core: \($0)" } ?? "Core: preview mode"
        let connectionItem = NSMenuItem(title: connection, action: nil, keyEquivalent: "")
        connectionItem.isEnabled = false
        menu.addItem(connectionItem)
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Core", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem?.menu = menu
    }

    private func connectToCoreIfConfigured() {
        eventTask?.cancel()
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

    @objc private func signInToHyper() {
        beginHyperAuthentication(createAccount: false)
    }

    @objc private func createHyperAccount() {
        beginHyperAuthentication(createAccount: true)
    }

    private func beginHyperAuthentication(createAccount: Bool) {
        displays.apply(IslandPresentation(
            state: .thinking,
            title: createAccount ? "Create your Hyper account" : "Sign in to Hyper",
            detail: "Continue securely in your browser"
        ))
        nativeAuthentication.authenticate(
            deviceEntityID: entityIdentity.deviceEntityID,
            createAccount: createAccount
        ) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let session):
                guard let identity = self.identityStore.saveAuthenticatedSession(session) else {
                    self.displays.finishMessage(with: IslandPresentation(
                        state: .failure,
                        title: "Sign-in could not be saved",
                        detail: "Core could not write the authenticated session to Keychain."
                    ))
                    return
                }
                self.entityIdentity = identity
                self.commandTransport = self.makeCommandTransport()
                self.connectToCoreIfConfigured()
                self.connectToCoreActivityStream()
                self.reconciliationTask?.cancel()
                self.reconciliationTask = Task { [weak self] in await self?.reconcileDurableState() }
                self.rebuildMenu()
                self.displays.finishMessage(with: IslandPresentation(
                    state: .complete,
                    title: "Core is connected",
                    detail: "Signed in as \(session.email)"
                ))
            case .failure(let error):
                if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { return }
                self.displays.finishMessage(with: IslandPresentation(
                    state: .failure,
                    title: "Sign-in failed",
                    detail: error.localizedDescription
                ))
            }
        }
    }

    @objc private func signOutOfHyper() {
        identityStore.signOut()
        entityIdentity = identityStore.resolve(
            configuredUserID: ProcessInfo.processInfo.environment["CORE_ISLAND_ENTITY_ID"],
            configuredDeviceID: ProcessInfo.processInfo.environment["CORE_ISLAND_DEVICE_ID"]
        )
        commandTransport = makeCommandTransport()
        connectToCoreIfConfigured()
        connectToCoreActivityStream()
        rebuildMenu()
        displays.finishMessage(with: IslandPresentation(
            state: .idle,
            title: "Signed out",
            detail: "This Mac is using a provisional local identity."
        ))
    }

    private func connectToCoreActivityStream() {
        activityTask?.cancel()
        activityTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await reconcileDurableState(reportFailure: false)
                do {
                    let events = await commandTransport.activityEvents()
                    for try await event in events {
                        guard !Task.isCancelled else { return }
                        handleCoreActivity(event)
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    let detail = error.localizedDescription
                    if activeCommandID != nil, lastActivityStreamFailure != detail {
                        displays.recordActivity(
                            title: "Core activity stream",
                            detail: detail,
                            status: .failed
                        )
                    }
                    lastActivityStreamFailure = detail
                    if ProcessInfo.processInfo.environment["CORE_ISLAND_TRACE_ACTIVITY"] == "1" {
                        print("[CoreActivity] stream error: \(detail)")
                    }
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func handleCoreActivity(_ event: CoreActivityEvent) {
        if lastActivityStreamFailure != nil {
            if activeCommandID != nil {
                displays.recordActivity(
                    title: "Core activity stream",
                    detail: "Reconnected",
                    status: .complete
                )
            }
            lastActivityStreamFailure = nil
        }
        if ProcessInfo.processInfo.environment["CORE_ISLAND_TRACE_ACTIVITY"] == "1" {
            print("[CoreActivity] \(event)")
        }
        switch event {
        case .step(let step):
            guard step.replayed != true else { return }
            let belongsToActiveTurn = matchesActiveTurn(step.turnID)
            if
                belongsToActiveTurn,
                step.stepType == "tool_result",
                step.tool == "start_mission",
                step.ok == true,
                let launchedMissionID = step.result?.missionID
            {
                trackMission(launchedMissionID, objective: step.result?.objective)
            }
            guard CoreMissionActivityGate.acceptsProgress(
                eventTurnID: step.turnID,
                eventMissionID: step.missionID,
                activeTurnID: activeTurnID,
                hasActiveCommand: activeCommandID != nil,
                trackedMissionIDs: trackedMissionIDs
            ) else { return }
            let rawTool = step.tool == "use_tool" ? (step.arguments?.name ?? step.tool) : step.tool
            let tool = rawTool.map(humanizedToolName) ?? "Core"
            switch step.stepType {
            case "tool_start":
                let isMissionAdmission = step.tool == "start_mission"
                let activityTitle = isMissionAdmission ? "Starting durable work" : tool
                displays.recordActivity(
                    title: activityTitle,
                    detail: step.arguments?.visibleDetail ?? (isMissionAdmission ? "Persisting the mission and plan" : "Running"),
                    status: .running
                )
                if let missionID = step.missionID {
                    displays.recordMissionActivity(
                        id: missionID,
                        title: "Mission running",
                        progress: step.progress,
                        stepTitle: activityTitle,
                        stepDetail: step.arguments?.visibleDetail ?? "Running",
                        stepStatus: .running
                    )
                }
                displays.apply(IslandPresentation(
                    state: isMissionAdmission ? .thinking : .executing,
                    title: activityTitle,
                    detail: isMissionAdmission ? "Waiting for an authoritative mission receipt" : "Core is using \(tool)",
                    progress: step.progress
                ))
            case "tool_result":
                let resultDetail: String
                if step.ok == false {
                    resultDetail = step.error ?? step.result?.visibleDetail ?? "Failed"
                } else if let visibleResult = step.result?.visibleDetail {
                    resultDetail = visibleResult
                } else if let exitCode = step.result?.exitCode {
                    resultDetail = "Exited with status \(exitCode)"
                } else if let duration = step.durationMilliseconds {
                    resultDetail = "Finished in \(duration) ms"
                } else {
                    resultDetail = "Finished"
                }
                displays.recordActivity(
                    title: tool,
                    detail: resultDetail,
                    status: step.ok == false ? .failed : .complete
                )
                if let missionID = step.missionID {
                    displays.recordMissionActivity(
                        id: missionID,
                        title: "Mission running",
                        progress: step.progress,
                        stepTitle: tool,
                        stepDetail: resultDetail,
                        stepStatus: step.ok == false ? .failed : .complete,
                        status: step.ok == false ? .failed : .running
                    )
                }
            case "iteration_start":
                displays.apply(IslandPresentation(
                    state: .thinking,
                    title: "Core is reasoning",
                    detail: step.iteration.map { "Iteration \($0)" }
                ))
            case "model_output_rejected":
                displays.recordActivity(
                    title: "Tool request rejected",
                    detail: step.error ?? "Malformed arguments; reformulating",
                    status: .failed
                )
                displays.apply(IslandPresentation(
                    state: .thinking,
                    title: "Repairing tool request",
                    detail: "No malformed call was executed"
                ))
            case "verify_result":
                // Successful verification is completion telemetry, not part of
                // the conversation. Surface only failures that need attention.
                if step.verifyPassed == false {
                    displays.recordActivity(
                        title: "Verification",
                        detail: step.error ?? "Repairing",
                        status: .failed
                    )
                }
            case "finished":
                if let reason = step.stopReason, reason != "completed" {
                    displays.recordActivity(title: "Core stopped", detail: reason, status: .failed)
                } else if trackedMissionIDs.isEmpty {
                    displays.apply(.idle)
                }
            default:
                break
            }
        case .token(let token):
            guard token.replayed != true else { return }
            guard matchesActiveTurn(token.turnID) else { return }
            // Core designates assistant.speech as the canonical visible stream.
            // Rendering assistant/final too can append the same answer twice.
            guard token.channel == "assistant.speech" else { return }
            switch token.type {
            case "delta":
                if let text = token.text, !text.isEmpty {
                    displays.updateLiveCoreOutput(text, append: true)
                }
            case "discard":
                displays.recordRunPerformance(token)
                displays.discardStreamingResponse()
            case "commit":
                displays.recordRunPerformance(token)
                displays.commitStreamingResponse(token.text)
            default:
                break
            }
        case .plan(let plan):
            guard CoreMissionActivityGate.acceptsProgress(
                eventTurnID: plan.turnID,
                eventMissionID: plan.missionID,
                activeTurnID: activeTurnID,
                hasActiveCommand: activeCommandID != nil,
                trackedMissionIDs: trackedMissionIDs
            ) else { return }
            if !trackedMissionIDs.contains(plan.missionID) {
                trackMission(plan.missionID, objective: plan.currentStep?.title)
            }
            guard let step = plan.currentStep else { return }
            let detail = [
                step.title,
                step.note,
                "\(plan.completedCount)/\(plan.steps.count)",
            ].compactMap { value in
                guard let value, !value.isEmpty else { return nil }
                return value
            }.joined(separator: " · ")
            displays.recordActivity(
                title: step.title,
                detail: detail,
                status: step.status == "blocked" ? .failed : step.status == "done" ? .complete : .running
            )
            displays.recordMissionActivity(
                id: plan.missionID,
                title: "Mission running",
                progress: plan.steps.isEmpty ? nil : Double(plan.completedCount) / Double(plan.steps.count),
                stepTitle: step.title,
                stepDetail: step.note,
                stepStatus: step.status == "blocked" ? .failed : step.status == "done" ? .complete : .running,
                status: step.status == "blocked" ? .failed : .running
            )
            displays.apply(IslandPresentation(
                state: step.status == "blocked" ? .failure : step.status == "done" ? .executing : .thinking,
                title: step.status == "blocked" ? "Core needs attention" : step.title,
                detail: step.note ?? "\(plan.completedCount) of \(plan.steps.count) steps complete",
                progress: plan.steps.isEmpty ? nil : Double(plan.completedCount) / Double(plan.steps.count)
            ))
        case .coreMessage(let message):
            guard !message.replayed else { return }
            let belongsToActiveTurn = matchesActiveTurn(message.turnID)
            let completesTrackedMission = CoreMissionActivityGate.acceptsDeferredCompletion(
                missionID: message.missionID,
                deferred: message.deferred,
                trackedMissionIDs: trackedMissionIDs
            )
            guard belongsToActiveTurn || completesTrackedMission else { return }
            if belongsToActiveTurn {
                receivedCoreMessageForActiveCommand = true
            }
            // Preserve the provisional stream until the durable message has
            // reconciled it. Clearing first makes the entire committed answer
            // look unseen and can queue already-spoken sentences a second time.
            if completesTrackedMission {
                displays.appendDeferredCoreMessage(message.text, channel: message.channel)
            } else {
                displays.appendCoreMessage(message.text)
            }
            if completesTrackedMission, let missionID = message.missionID {
                let failed = message.status == "failed"
                displays.recordActivity(
                    title: failed ? "Mission failed" : "Mission complete",
                    detail: message.text,
                    status: failed ? .failed : .complete
                )
                displays.recordMissionActivity(
                    id: missionID,
                    title: failed ? "Mission failed" : "Mission complete",
                    progress: failed ? nil : 1,
                    stepTitle: failed ? "Stopped" : "Verified",
                    stepDetail: message.text,
                    stepStatus: failed ? .failed : .complete,
                    status: failed ? .failed : .complete
                )
                displays.apply(IslandPresentation(
                    state: failed ? .failure : .complete,
                    title: failed ? "Core needs attention" : "Core finished",
                    detail: message.text
                ))
                trackedMissionIDs.remove(missionID)
            }
        case .deviceAction(let action):
            handleDeviceAction(action)
        case .ceiling:
            guard activeCommandID != nil else { return }
            displays.recordActivity(title: "Spend ceiling reached", detail: "Core stopped safely", status: .failed)
            displays.apply(IslandPresentation(
                state: .failure,
                title: "Core stopped safely",
                detail: "The configured spend ceiling was reached"
            ))
        }
    }

    private func handleDeviceAction(_ action: CoreDeviceActionRequested) {
        guard
            action.entityID == entityIdentity.userEntityID,
            action.deviceID == entityIdentity.deviceEntityID,
            action.conversationID == conversationID
        else { return }

        let isOpen = action.capability == "apple.application.open" && action.action == "open_application"
        let isClose = action.capability == "apple.application.close" && action.action == "close_application"
        let isMediaControl = action.capability == "apple.media.control" && action.action == "control_media"
        let isSpotifySearch = action.capability == "spotify.catalog.search" && action.action == "search_catalog"
        let isSpotifyPlay = action.capability == "spotify.resource.play" && action.action == "play_resource"
        let isVolumeAdjustment = action.capability == "apple.audio.volume.adjust" && action.action == "adjust_volume"
        guard isOpen || isClose || isMediaControl || isSpotifySearch || isSpotifyPlay || isVolumeAdjustment else { return }

        if let prior = deviceActionReceipts[action.invocationID] {
            Task { [commandTransport] in
                try? await commandTransport.sendDeviceActionReceipt(
                    action,
                    success: prior.success,
                    message: prior.message
                )
            }
            return
        }

        guard let bundleID = NativeApplicationRegistry.authorizedBundleIdentifier(
            application: action.application,
            requestedBundleID: action.bundleID
        ) else {
            completeDeviceAction(action, success: false, message: "The application request was not authorized.")
            return
        }

        if isMediaControl {
            guard let command = mediaPlaybackCommand(action.mediaCommand) else {
                completeDeviceAction(action, success: false, message: "The media command was not supported.")
                return
            }
            spotifyObserver.control(command) { [weak self] success, message in
                Task { @MainActor [weak self] in
                    self?.completeDeviceAction(action, success: success, message: message)
                }
            }
            return
        }

        if isSpotifySearch {
            guard let query = action.query else {
                completeDeviceAction(action, success: false, message: "The Spotify search query was missing.")
                return
            }
            spotifyObserver.search(query: query) { [weak self] success, message in
                Task { @MainActor [weak self] in
                    self?.completeDeviceAction(action, success: success, message: message)
                }
            }
            return
        }

        if isSpotifyPlay {
            guard let resourceURI = action.resourceURI else {
                completeDeviceAction(action, success: false, message: "The Spotify track URI was missing.")
                return
            }
            spotifyObserver.play(resourceURI: resourceURI) { [weak self] success, message in
                Task { @MainActor [weak self] in
                    self?.completeDeviceAction(action, success: success, message: message)
                }
            }
            return
        }

        if isVolumeAdjustment {
            guard let direction = action.volumeDirection, direction == "up" || direction == "down" else {
                completeDeviceAction(action, success: false, message: "The volume direction was not supported.")
                return
            }
            Task { @MainActor [weak self] in
                let result = await SystemVolumeController.adjust(
                    direction: direction,
                    amount: min(max(action.amount ?? 10, 1), 25)
                )
                self?.completeDeviceAction(action, success: result.0, message: result.1)
            }
            return
        }

        if isClose {
            closeApplication(action, bundleID: bundleID)
            return
        }

        guard let applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            completeDeviceAction(action, success: false, message: "\(action.application) is not installed on this Mac.")
            return
        }

        displays.recordActivity(
            title: "Opening \(action.application)",
            detail: bundleID,
            status: .running
        )
        let configuration = NSWorkspace.OpenConfiguration()
        // Opening an app is usually supporting the current workflow. Launch it
        // without stealing keyboard focus or moving Core behind another app.
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: applicationURL, configuration: configuration) { [weak self] _, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let error {
                    self.completeDeviceAction(action, success: false, message: error.localizedDescription)
                } else {
                    self.completeDeviceAction(action, success: true, message: "Opened \(action.application).")
                }
            }
        }
    }

    private func mediaPlaybackCommand(_ value: String?) -> MediaPlaybackCommand? {
        switch value {
        case "previous": .previous
        case "play": .play
        case "pause", "stop": .pause
        case "toggle": .togglePlayback
        case "next": .next
        default: nil
        }
    }

    private func closeApplication(_ action: CoreDeviceActionRequested, bundleID: String) {
        let runningApplications = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { !$0.isTerminated }
        guard !runningApplications.isEmpty else {
            completeDeviceAction(action, success: true, message: "\(action.application) was already closed.")
            return
        }

        displays.recordActivity(
            title: "Closing \(action.application)",
            detail: bundleID,
            status: .running
        )
        let accepted = runningApplications.map { $0.terminate() }.allSatisfy { $0 }
        guard accepted else {
            completeDeviceAction(
                action,
                success: false,
                message: "\(action.application) did not accept the graceful close request."
            )
            return
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            let stillRunning = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .contains { !$0.isTerminated }
            self?.completeDeviceAction(
                action,
                success: !stillRunning,
                message: stillRunning
                    ? "\(action.application) is still running after the graceful close request."
                    : "Closed \(action.application)."
            )
        }
    }

    private func completeDeviceAction(
        _ action: CoreDeviceActionRequested,
        success: Bool,
        message: String
    ) {
        deviceActionReceipts[action.invocationID] = (success, message)
        if deviceActionReceipts.count > 256 {
            deviceActionReceipts.removeValue(forKey: deviceActionReceipts.keys.sorted().first!)
        }
        displays.recordActivity(
            title: action.application,
            detail: message,
            status: success ? .complete : .failed
        )
        Task { [commandTransport] in
            do {
                try await commandTransport.sendDeviceActionReceipt(action, success: success, message: message)
            } catch {
                NSLog("Core device-action receipt failed: %@", error.localizedDescription)
            }
        }
    }

    private func matchesActiveTurn(_ eventTurnID: String?) -> Bool {
        CoreTurnActivityGate.accepts(
            eventTurnID: eventTurnID,
            activeTurnID: activeTurnID,
            hasActiveCommand: activeCommandID != nil
        )
    }

    private func trackMission(_ missionID: String, objective: String? = nil) {
        guard trackedMissionIDs.insert(missionID).inserted else { return }
        displays.beginMissionActivity(
            id: missionID,
            title: missionActivityTitle(for: objective),
            objective: objective
        )
        displays.recordActivity(
            title: "Starting durable work",
            detail: "Mission receipt verified",
            status: .complete
        )
        displays.recordActivity(
            title: missionActivityTitle(for: objective),
            detail: objective ?? missionID,
            status: .running
        )
        displays.apply(IslandPresentation(
            state: .executing,
            title: missionActivityTitle(for: objective),
            detail: objective ?? "Durable work is running",
            correlationID: missionID,
            presentationFamily: .compact
        ))
    }

    private func missionActivityTitle(for objective: String?) -> String {
        let normalized = objective?.lowercased() ?? ""
        if normalized.contains("build") || normalized.contains("implement") || normalized.contains("create") {
            return "Build started"
        }
        return "Mission started"
    }

    private func trackMissions(from actions: [CoreCommandAction]?) {
        actions?.forEach { action in
            guard
                action.tool == "start_mission",
                action.ok,
                action.result?.success != false,
                let missionID = action.result?.missionID
            else { return }
            trackMission(missionID, objective: action.result?.objective)
        }
    }

    private func reconcileDurableState(reportFailure: Bool = true) async {
        do {
            let snapshot = try await commandTransport.reconcile()
            displays.restoreConversation(snapshot.entries)

            let terminal = Set(["completed", "failed", "cancelled", "canceled"])
            let activeMissions = snapshot.missions.filter { !terminal.contains($0.status.lowercased()) }
            let terminalMissions = snapshot.missions.filter { terminal.contains($0.status.lowercased()) }
            let newlyReconciledTerminal = terminalMissions.filter { trackedMissionIDs.contains($0.missionID) }
            trackedMissionIDs.subtract(terminalMissions.map(\.missionID))
            trackedMissionIDs.formUnion(activeMissions.map(\.missionID))

            for mission in newlyReconciledTerminal {
                let failed = mission.status == "failed"
                displays.recordActivity(
                    title: failed ? "Mission failed" : "Mission complete",
                    detail: mission.objective,
                    status: failed ? .failed : .complete
                )
                displays.recordMissionActivity(
                    id: mission.missionID,
                    title: failed ? "Mission failed" : "Mission complete",
                    objective: mission.objective,
                    progress: failed ? nil : 1,
                    stepTitle: failed ? "Stopped" : "Verified",
                    stepDetail: mission.objective,
                    stepStatus: failed ? .failed : .complete,
                    status: failed ? .failed : .complete
                )
            }

            for current in activeMissions {
            let planSteps = current.planSteps ?? []
            let planStep = planSteps.first { $0.status == "active" }
                ?? planSteps.first { $0.status == "pending" }
            let step = current.steps.first { current.currentStepIDs.contains($0.stepID) }
                ?? current.steps.first { $0.status == "running" || $0.status == "active" }
            let detail = planStep?.title ?? step?.title ?? current.objective
            let planProgress = planSteps.isEmpty
                ? nil
                : Double(planSteps.lazy.filter { $0.status == "done" }.count) / Double(planSteps.count)
            displays.recordActivity(title: "Mission continuing", detail: detail, status: .running)
            displays.recordMissionActivity(
                id: current.missionID,
                title: missionActivityTitle(for: current.objective),
                objective: current.objective,
                progress: planProgress ?? Double(current.progressPercentage) / 100,
                stepTitle: planStep?.title ?? step?.title ?? "Continuing",
                stepDetail: detail,
                stepStatus: .running
            )
            }
            guard let current = activeMissions.first else { return }
            let planSteps = current.planSteps ?? []
            let planStep = planSteps.first { $0.status == "active" }
                ?? planSteps.first { $0.status == "pending" }
            let step = current.steps.first { current.currentStepIDs.contains($0.stepID) }
                ?? current.steps.first { $0.status == "running" || $0.status == "active" }
            let planProgress = planSteps.isEmpty
                ? nil
                : Double(planSteps.lazy.filter { $0.status == "done" }.count) / Double(planSteps.count)
            displays.apply(IslandPresentation(
                state: .executing,
                title: planStep?.title ?? step?.title ?? "Core is working",
                detail: current.objective,
                progress: planProgress ?? Double(current.progressPercentage) / 100
            ))
        } catch {
            if reportFailure {
                NSLog("Core reconciliation failed: %@", error.localizedDescription)
            }
        }
    }

    private func humanizedToolName(_ name: String) -> String {
        name.replacingOccurrences(of: "_", with: " ").capitalized
    }

    private func sendToCore(_ message: String) {
        if activeTurnID != nil {
            cancelActiveTurn(reason: "superseded_by_new_turn")
        } else {
            commandTask?.cancel()
        }
        let commandID = UUID()
        let turnID = commandID.uuidString.lowercased()
        activeCommandID = commandID
        activeTurnID = turnID
        receivedCoreMessageForActiveCommand = false
        displays.beginLatencyTurn(turnID: turnID)
        displays.recordActivity(
            title: "Understanding request",
            detail: "Forming the next safe action",
            status: .running
        )
        displays.apply(IslandPresentation(
            state: .thinking,
            title: "Core is thinking",
            detail: "Understanding the objective"
        ))

        commandTask = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await commandTransport.send(message, turnID: turnID)
                trackMissions(from: response.actions)
                // The SSE core_message is the canonical visible/speaking
                // response. Give it a brief delivery window before using the
                // HTTP body as a fallback for disconnected activity streams.
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, activeCommandID == commandID else { return }
                defer {
                    activeCommandID = nil
                    activeTurnID = nil
                }
                guard !receivedCoreMessageForActiveCommand else { return }
                displays.finishMessage(with: IslandPresentation(
                    state: .idle,
                    title: "Core",
                    detail: response.thought,
                    correlationID: response.responseID
                ))
            } catch {
                guard !Task.isCancelled, activeCommandID == commandID else { return }
                activeCommandID = nil
                activeTurnID = nil
                let title = (error as? CoreCommandTransportError)?.operatorTitle
                    ?? "Core connection failed"
                displays.finishMessage(with: IslandPresentation(
                    state: .failure,
                    title: title,
                    detail: error.localizedDescription
                ))
            }
        }
    }

    private func cancelActiveTurn(reason: String) {
        guard let turnID = activeTurnID else {
            commandTask?.cancel()
            return
        }
        let requestID = "cancel.\(turnID).\(reason)"
        commandTask?.cancel()
        commandTask = nil
        activeCommandID = nil
        activeTurnID = nil
        receivedCoreMessageForActiveCommand = false
        displays.clearLiveCoreOutput()

        // Do not await the network before opening the microphone. The local
        // speech queue and stale-event fence are already closed; this request
        // tells PID1 to stop the exact backend run at its next safe boundary.
        Task { [commandTransport] in
            do {
                _ = try await commandTransport.cancel(
                    turnID: turnID,
                    requestID: requestID,
                    reason: reason
                )
            } catch {
                NSLog("Core cancellation request failed: %@", error.localizedDescription)
            }
        }
    }

    private func makeCommandTransport() -> CoreCommandTransport {
        let environment = ProcessInfo.processInfo.environment
        let configuredEndpoint = environment["CORE_ISLAND_API_URL"].flatMap(URL.init(string:))
        let endpoint = configuredEndpoint
            // The local Core tunnel is IPv4-only. Using `localhost` lets
            // URLSession select ::1 first, which makes startup-time one-shot
            // observations (clock, location, weather) fail before longer-lived
            // streams fall back to IPv4.
            ?? URL(string: "http://127.0.0.1:18080/api/v1/kernel")!
        // Keep one authoritative local ingress. Private-LAN addresses bypass
        // the operator tunnel and must never become silent fallbacks.
        let fallbackEndpoints: [URL] = []
        let token = environment["CORE_ISLAND_OPERATOR_TOKEN"] ?? "hyper-local-core-operator"

        return CoreCommandTransport(
            endpoint: endpoint,
            fallbackEndpoints: fallbackEndpoints,
            operatorToken: token,
            entityID: entityIdentity.userEntityID,
            deviceID: entityIdentity.deviceEntityID,
            identityAuthority: entityIdentity.authority,
            conversationID: conversationID
        )
    }

    private func runPreviewSequence() {
        let states: [IslandState] = IslandState.allCases + [.idle]
        Task { [weak self] in
            for state in states {
                guard let self, !Task.isCancelled else { return }
                self.displays.apply(IslandViewModel.demoPresentation(for: state))
                try? await Task.sleep(for: .seconds(state == .idle ? 1.0 : 1.35))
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

    @objc private func playPreviewSequence() {
        runPreviewSequence()
    }

    @objc private func showMotionLab() {
        if motionLabWindowController == nil {
            motionLabWindowController = MotionLabWindowController { [weak self] state in
                self?.displays.apply(IslandViewModel.demoPresentation(for: state))
            }
        }
        motionLabWindowController?.present()
    }

    @objc private func showSettings() {
        if settingsWindowController == nil {
            let connectionLabel = ProcessInfo.processInfo.environment["CORE_ISLAND_WS_URL"]
                .flatMap(URL.init(string:))?.host ?? "Preview mode"
            settingsWindowController = CoreSettingsWindowController(
                accountEmail: identityStore.authenticatedEmail,
                connectionLabel: connectionLabel,
                actions: CoreSettingsActions(
                    setHandsFreeVoice: { [weak self] enabled in
                        self?.displays.setHandsFreeVoiceEnabled(enabled)
                    },
                    setSpokenResponses: { [weak self] enabled in
                        self?.displays.setSpokenResponsesEnabled(enabled)
                    },
                    setWeatherContext: { [weak self] enabled in
                        self?.setWeatherContextEnabled(enabled)
                    },
                    setShortcutsContext: { [weak self] enabled in
                        self?.setShortcutsContextEnabled(enabled)
                    },
                    setAppActivity: { [weak self] enabled in
                        guard let self else { return }
                        UserDefaults.standard.set(enabled, forKey: IslandMotion.appActivityKey)
                        self.displays.setAmbientActivitySurfaces(
                            enabled ? self.ambientSurfaceStore.surfaces : []
                        )
                        self.displays.refreshInterfacePreferences()
                        self.rebuildMenu()
                    },
                    setVoiceReactiveMotion: { [weak self] enabled in
                        UserDefaults.standard.set(enabled, forKey: IslandMotion.voiceReactiveKey)
                        self?.displays.refreshInterfacePreferences()
                        self?.rebuildMenu()
                    },
                    setMotionProfile: { [weak self] profile in
                        IslandMotion.select(profile)
                        self?.displays.refreshInterfacePreferences()
                        self?.rebuildMenu()
                    },
                    openMicrophonePrivacy: {
                        guard let url = URL(
                            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
                        ) else { return }
                        NSWorkspace.shared.open(url)
                    }
                )
            )
        }
        settingsWindowController?.present()
    }

    @objc private func selectMotionProfile(_ sender: NSMenuItem) {
        guard
            let rawValue = sender.representedObject as? String,
            let profile = IslandMotionProfile(rawValue: rawValue)
        else { return }
        IslandMotion.select(profile)
        displays.refreshInterfacePreferences()
        rebuildMenu()
    }

    @objc private func toggleAppActivity(_ sender: NSMenuItem) {
        let enabled = !IslandMotion.appActivityEnabled
        UserDefaults.standard.set(enabled, forKey: IslandMotion.appActivityKey)
        displays.setAmbientActivitySurfaces(enabled ? ambientSurfaceStore.surfaces : [])
        displays.refreshInterfacePreferences()
        rebuildMenu()
    }

    @objc private func toggleVoiceReactiveMotion(_ sender: NSMenuItem) {
        let enabled = !IslandMotion.voiceReactiveMotionEnabled
        UserDefaults.standard.set(enabled, forKey: IslandMotion.voiceReactiveKey)
        displays.refreshInterfacePreferences()
        rebuildMenu()
    }

    @objc private func presentComposer() {
        displays.toggleCommandCenter()
    }

    @objc private func toggleWeatherContext(_ sender: NSMenuItem) {
        let enabled = !UserDefaults.standard.bool(forKey: CorePreferences.weatherContextEnabled)
        setWeatherContextEnabled(enabled)
    }

    private func setWeatherContextEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: CorePreferences.weatherContextEnabled)
        if enabled {
            weatherObserver.start()
        } else {
            weatherObserver.stop()
            setAmbientSurface(nil, source: "weather")
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.commandTransport.publishSignal(
                        type: "device.weather.current.changed",
                        data: [
                            "application": "Weather",
                            "status": "disabled",
                            "observed_at": Date().ISO8601Format(),
                            "summary": "Local weather context is disabled on this Mac.",
                        ],
                        validUntil: Date().addingTimeInterval(60)
                    )
                } catch {
                    NSLog("Core weather disable publication failed: %@", error.localizedDescription)
                }
            }
        }
        rebuildMenu()
    }

    @objc private func toggleShortcutsContext(_ sender: NSMenuItem) {
        let enabled = !UserDefaults.standard.bool(forKey: CorePreferences.shortcutsContextEnabled)
        setShortcutsContextEnabled(enabled)
    }

    private func setShortcutsContextEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: CorePreferences.shortcutsContextEnabled)
        if enabled {
            shortcutsObserver.start()
        } else {
            shortcutsObserver.stop()
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.commandTransport.publishSignal(
                        type: "apple.shortcuts.catalog.changed",
                        data: [
                            "application": "Shortcuts",
                            "status": "disabled",
                            "observed_at": Date().ISO8601Format(),
                            "summary": "Shortcuts context is disabled on this Mac.",
                        ],
                        validUntil: Date().addingTimeInterval(60)
                    )
                } catch {
                    NSLog("Core Shortcuts disable publication failed: %@", error.localizedDescription)
                }
            }
        }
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
