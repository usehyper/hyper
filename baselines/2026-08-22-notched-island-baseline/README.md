# Core Island for macOS

Core Island is Core PID1's native macOS presence. It is a transparent AppKit
panel rendered with SwiftUI, not a second agent or a separate conversation
runtime.

## Product surface

Core Island treats the real macOS desktop as its canvas. The idle surface stays
small and glanceable at the top center of each enabled display. Cognitive, voice,
mission, approval, result, and repair events morph that same surface into a
continuous-corner graphite panel with semantic edge light, progress, and native
controls. It is intentionally an ambient status and control surface rather than
a second chat window.

![Core Island listening animation](docs/core-island-listening.gif)

## Current prototype

- One non-activating `NSPanel` per enabled `NSScreen`
- Reconciles panels when displays connect, disconnect, or move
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

## Run

```bash
swift run CoreIsland
```

Use the menu-bar icon to preview every state and enable or disable individual
displays.

## Build the application bundle

```bash
./scripts/build-app.sh
open "dist/Core Island.app"
```

## Connect to Core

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
  "metadata": { "label": "Building application" }
}
```

Run the bundle with an endpoint:

```bash
CORE_ISLAND_WS_URL=wss://core.example/events open "dist/Core Island.app"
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
