import AppKit
import SwiftUI

struct CoreSettingsActions {
    let setHandsFreeVoice: (Bool) -> Void
    let setSpokenResponses: (Bool) -> Void
    let setWeatherContext: (Bool) -> Void
    let setShortcutsContext: (Bool) -> Void
    let setAppActivity: (Bool) -> Void
    let setVoiceReactiveMotion: (Bool) -> Void
    let setMotionProfile: (IslandMotionProfile) -> Void
    let openMicrophonePrivacy: () -> Void
}

@MainActor
final class CoreSettingsWindowController: NSWindowController {
    init(accountEmail: String?, connectionLabel: String, actions: CoreSettingsActions) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 470),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Core Settings"
        window.backgroundColor = .windowBackgroundColor
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 680, height: 470)
        window.maxSize = NSSize(width: 680, height: 470)
        window.contentViewController = NSHostingController(
            rootView: CoreSettingsView(
                accountEmail: accountEmail,
                connectionLabel: connectionLabel,
                actions: actions
            )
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
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

private struct CoreSettingsView: View {
    let accountEmail: String?
    let connectionLabel: String
    let actions: CoreSettingsActions

    @State private var handsFree = UserDefaults.standard.bool(
        forKey: CorePreferences.handsFreeVoiceEnabled
    )
    @State private var spokenResponses = UserDefaults.standard.object(
        forKey: CorePreferences.spokenResponsesEnabled
    ) as? Bool ?? true
    @State private var weather = UserDefaults.standard.bool(
        forKey: CorePreferences.weatherContextEnabled
    )
    @State private var shortcuts = UserDefaults.standard.bool(
        forKey: CorePreferences.shortcutsContextEnabled
    )
    @State private var appActivity = IslandMotion.appActivityEnabled
    @State private var voiceReactive = IslandMotion.voiceReactiveMotionEnabled
    @State private var motionProfile = IslandMotion.profile

    var body: some View {
        TabView {
            voicePane
                .tabItem { Label("Voice", systemImage: "waveform") }
            contextPane
                .tabItem { Label("Context", systemImage: "location") }
            appearancePane
                .tabItem { Label("Appearance", systemImage: "sparkles") }
            accountPane
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
        }
        .padding(.top, 6)
        .frame(width: 680, height: 470)
    }

    private var voicePane: some View {
        settingsForm {
            Section("Conversation") {
                settingsToggle(
                    "Hands-free listening",
                    detail: "Keep the microphone ready between turns.",
                    isOn: $handsFree
                ) { enabled in
                    if enabled, !spokenResponses {
                        spokenResponses = true
                        actions.setSpokenResponses(true)
                    }
                    actions.setHandsFreeVoice(enabled)
                }
                settingsToggle(
                    "Spoken responses",
                    detail: "Read Core's final response aloud.",
                    isOn: $spokenResponses
                ) { enabled in
                    if !enabled, handsFree {
                        handsFree = false
                        actions.setHandsFreeVoice(false)
                    }
                    actions.setSpokenResponses(enabled)
                }
            }
            Section {
                LabeledContent("Shortcut", value: "Hold Option")
                Button("Open Microphone Privacy Settings", action: actions.openMicrophonePrivacy)
            } header: {
                Text("Push to talk")
            } footer: {
                Text("Push to talk works without leaving hands-free listening enabled.")
            }
        }
    }

    private var contextPane: some View {
        settingsForm {
            Section {
                settingsToggle(
                    "Weather and location",
                    detail: "Share local conditions and coarse location context.",
                    isOn: $weather,
                    action: actions.setWeatherContext
                )
                settingsToggle(
                    "Apple Shortcuts",
                    detail: "Share the local Shortcuts catalog with Core.",
                    isOn: $shortcuts,
                    action: actions.setShortcutsContext
                )
            } header: {
                Text("Local context")
            } footer: {
                Text("Core only receives context authorized for this Mac and identity.")
            }
        }
    }

    private var appearancePane: some View {
        settingsForm {
            Section("Motion") {
                Picker("Motion profile", selection: $motionProfile) {
                    ForEach(IslandMotionProfile.allCases) { profile in
                        Text(profile.title).tag(profile)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: motionProfile) { _, value in
                    actions.setMotionProfile(value)
                }
                settingsToggle(
                    "Voice-reactive motion",
                    detail: "Animate Core's signal field with speech.",
                    isOn: $voiceReactive,
                    action: actions.setVoiceReactiveMotion
                )
            }
            Section("Application activity") {
                settingsToggle(
                    "Show live app activity",
                    detail: "Show active media and application context in the notch.",
                    isOn: $appActivity,
                    action: actions.setAppActivity
                )
            }
        }
    }

    private var accountPane: some View {
        settingsForm {
            Section("Hyper identity") {
                LabeledContent("Account", value: accountEmail ?? "Not signed in")
                LabeledContent("Core", value: connectionLabel)
            }
            Section {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("This Mac is connected").fontWeight(.medium)
                        Text("Voice, context, and actions use this device identity.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func settingsForm<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        Form(content: content)
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 42)
            .padding(.top, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func settingsToggle(
        _ title: String,
        detail: String,
        isOn: Binding<Bool>,
        action: @escaping (Bool) -> Void
    ) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.switch)
        .onChange(of: isOn.wrappedValue) { _, value in action(value) }
    }
}
