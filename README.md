# Core for macOS

Core is Core PID1's native macOS presence. It is a transparent AppKit
panel rendered with SwiftUI, not a second agent or a separate conversation
runtime.

## Product surface

Core treats the real macOS desktop as its canvas. The idle surface stays
small and glanceable at the top center of the active display. On a notched
MacBook it merges with the hardware cutout and expands below it. In clamshell
mode it becomes a compact software notch attached to the top edge of the active
external display, without reserving space for hardware that is not present.
Cognitive, voice, mission, approval, result, and repair events morph that same
pure-black surface with restrained foreground signals, progress, and native
controls. It is intentionally an ambient status and control surface rather than
a second chat window.

![Core listening animation](docs/core-island-listening.gif)

## Current prototype

- One non-activating `NSPanel` on the preferred active `NSScreen`
- Uses the physical notch width and `safeAreaInsets.top` on the built-in display
- Uses a top-attached software-notch silhouette on external displays, with no fake camera gap
- Reconciles and hands off the panel when displays connect, disconnect, or move
- Runs as an accessory application with no Dock icon
- Joins every Space and appears beside full-screen applications
- Runs a 60 fps spectral field using the supplied blue, cyan, violet, pink,
  coral, gold, and cream palette
- Gives listening, thinking, proposing, awaiting approval, executing, and
  complete states distinct motion signatures instead of recoloring one effect
- Keeps speaking and failure states for voice output and recovery events
- Per-display enable/disable controls in the menu bar
- File drop support for future Core context ingestion
- Typed HyperBus event projection boundary
- Optional WebSocket transport via `CORE_ISLAND_WS_URL`
- `Command-Shift-Space` notch → pure-black liquid orb → centered Core command surface morph
- Escape or clicking another app reverses the bar → orb → notch choreography
- V-sync-driven continuous geometry with one uninterrupted notch/orb/bar vector silhouette
- Fixed-geometry centered conversation surface with internal scrolling and a spatially fixed composer
- Readable live Core state, progress, recent requests, and Core output in the same surface
- Authenticated SSE projection of Core iteration, tool, verification, token, and terminal activity
- Generic multi-app activity projection for any Core-controlled macOS app, with native running-app icons when available
- One unified notch composition across idle, listening, thinking, proposing, approval, execution, speaking, completion, and recovery
- A voice-reactive liquid light seam reserved exclusively for Core speech; non-speaking states remain visually still
- Text and pure-voice modes with native speech recognition, microphone lifecycle,
  automatic voice submission, and spoken Core output
- Durable command submission to Core PID1 with Return-to-send and Escape-to-close

## Run

```bash
swift run CoreIsland
```

Use the menu-bar icon to preview every state. Press `Command-Shift-Space` to
open or dismiss Core. The notch compresses into a black liquid orb, the orb travels
to the center of the active display, and then stretches into the command bar.
Dismissal runs the same spatial transition in reverse.

Inside the expanded surface, the composer remains fixed while Core activity and
conversation history grow upward above it. Select the waveform control to enter
pure voice mode. macOS requests Microphone and Speech Recognition access the
first time; leaving the surface always stops capture.

### Animation studio

Launch the full native Motion Lab without moving or replacing the live top-edge
island:

```bash
open -n -F "dist/Core.app" \
  --env CORE_ISLAND_STUDIO=1
```

The lab renders every cognitive-state animation simultaneously, switches
between a composite and five-layer exploded inspection, compares Fluid,
Direct, Ambient, and Kinetic motion languages, replays compact-to-expanded transitions,
and projects a clicked state onto the real island. It is also available from
**Open Motion Lab** in the menu-bar controls.

## Build the application bundle

```bash
./scripts/build-app.sh
```

Local development builds select an Apple Development identity by default. A
distribution candidate must opt into the release contract explicitly:

```bash
candidate="$PWD/dist/candidates/release-$(date -u +%Y%m%dT%H%M%SZ)/Core.app"
CORE_ISLAND_SIGNING_MODE=distribution \
CORE_ISLAND_APP_DIR="$candidate" \
./scripts/build-app.sh
./scripts/package-beta.sh --app "$candidate"
```

Distribution mode fails closed unless the selected certificate is a
`Developer ID Application` identity. Packaging also requires an exact app path
so it cannot silently archive a stale `dist/Core.app`.

When the declared live app is not running, the default output remains
`dist/Core.app`. When it is running, the script refuses to overwrite
that bundle and instead prints the path to an isolated signed candidate under
`dist/candidates/<release-id>/`. An explicitly requested output path is never
replaced while a Core process is executing from it.

`VERSION` is the semantic application version and `BUILD_NUMBER` is the
monotonic bundle build number. The build embeds a deterministic source digest,
content-derived build ID, and human release ID in both `Info.plist` and
`Resources/build-identity.json`.

Build candidates outside the launched `dist` path, then run the read-only
cutover preflight before requesting approval to replace the signed app:

```bash
candidate_dir="$(mktemp -d)/Core Candidate.app"
CORE_ISLAND_APP_DIR="$candidate_dir" ./scripts/build-app.sh
./scripts/verify-native-cutover-readiness.sh \
  --candidate-app "$candidate_dir"
```

The result must be `ready_for_explicit_native_cutover_approval` with
`mutation_performed: false`. The preflight verifies strict code signing,
bundle/team identity continuity for persistent macOS permissions, exact source
identity, embedded metadata consistency, and the currently launched app. It
also proves that the rollback bundle matches the code identity of the running
process rather than merely matching the current on-disk path. It does not stop,
replace, copy, or launch anything.

Omitting `--rollback-app` is allowed for inspection, but the result cannot be
ready for cutover. Supply an exact signed rollback bundle before requesting
approval.

The exact approval, cutover, acceptance, and rollback sequence is maintained in
[`docs/NATIVE-CANDIDATE-CUTOVER.md`](docs/NATIVE-CANDIDATE-CUTOVER.md).

### Capture the Gate A voice proof

Run the capture against the already-launched signed bundle:

```bash
./scripts/capture-gate-a-voice.sh
```

The capture arms only when exactly one `CoreIsland` process is running from the
declared signed bundle and its in-memory CDHash matches that bundle. This avoids
sealing voice evidence against a newer app copied underneath an older running
process.

Follow the printed AirPods, long-utterance, and interruption sequence, then
press Control-C. The capture stops only its observers and delegates evidence
sealing to one canonical finalizer. The finalizer snapshots the signed bundle,
checks that its executable and code-signing identity did not change during the
capture, extracts correlated latency and model records, runs the machine
verifier, and writes a deterministic checksum manifest.

An interrupted or older capture can be sealed without relaunching Core:

```bash
./scripts/finalize-gate-a-voice.sh \
  --evidence-dir /private/tmp/core-island-gate-a-voice-<timestamp>
```

Stop the old capture observers first so the snapshot is stable. A nonzero exit
means the evidence was preserved but one or more machine-observable Gate A
requirements are still missing; inspect `machine-verification.json` rather
than repeating the entire test blindly.

## Connect to Core

For the current `hyper-lan` development runtime, the app defaults to the local
Core tunnel at `http://127.0.0.1:18080/api/v1/kernel`. The numeric loopback is
intentional because the local development tunnel listens on IPv4.
Click the island, type a message, and press Return. Override every connection
coordinate explicitly when needed:

```bash
CORE_ISLAND_API_URL=http://127.0.0.1:18081/api/v1/kernel \
CORE_ISLAND_OPERATOR_TOKEN=... \
CORE_ISLAND_ENTITY_ID=user.example \
open "dist/Core.app"
```

The app persists its generated entity and conversation coordinates in
`UserDefaults`, so relaunching it does not create a new conversation each time.
The direct operator credential and cleartext private-LAN exception are for this
development runtime only. Distribution must authenticate through platform-api
over TLS.

### Event projection

The current transport accepts newline-independent JSON WebSocket messages with
the `CoreEvent` shape:

```json
{
  "id": "event-id",
  "coordinate": "agent.loop.tool.started",
  "occurredAt": "2026-08-22T18:00:00Z",
  "correlationID": "mission.123",
  "message": "Running the build",
  "progress": 0.64,
  "metadata": {
    "label": "Building application",
    "tool": "Xcode",
    "action": "Compiling Core"
  }
}
```

The island treats this context as an AI activity surface—the equivalent of a
media island's now-playing context. `app`, `tool`, or `artifact` names the
active surface, while `action` provides the compact context line. State identity
uses Core's coherent flat SVG icon system.

For more than two applications, Core can project a JSON array through the
`activity_surfaces` metadata field. Each item accepts `id`, `app`, `title`,
`detail`, and string-valued `metadata`; the native island displays up to three
simultaneous surfaces and retains the total app count in its footer.

Run the bundle with an endpoint:

```bash
CORE_ISLAND_WS_URL=wss://core.example/events open "dist/Core.app"
```

The production adapter still needs to bind this envelope to Hyper's
authenticated operator event stream and signed ingress. The client must never
bypass Core PID1 authority or claim an effect completed without a verified
receipt.

## Architecture

```text
Core PID1 -> authenticated HyperBus projection -> CoreEvent
                                               -> reducer
                                               -> one panel per display

macOS intent / voice / files -> signed ingress -> Core PID1
```

`CoreIslandKit` owns transport-neutral event contracts and presentation
reduction. `CoreIsland` owns AppKit windows, SwiftUI rendering, display
coordination, and macOS permissions.
