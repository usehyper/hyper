# Core design research

Core borrows the interaction grammar of Dynamic Island and macOS notch
utilities without copying their product scope or source code. Core is an
executive status and control surface, not a media shelf or widget drawer.

## References reviewed

### Apple Live Activities and Dynamic Island

- Compact, minimal, and expanded presentations must remain recognizable as the
  same activity.
- Expansion should preserve spatial continuity rather than present an unrelated
  popover.
- The surface is glanceable first. Detail appears only when state or intent
  warrants expansion.

Sources:

- https://developer.apple.com/design/human-interface-guidelines/live-activities
- https://developer.apple.com/videos/play/wwdc2023/10194/

### NotchNook

Strong ideas: direct notch expansion, hover and gesture access, file-drop
utility, large interactive workspace.

Avoid for Core: a permanent tabbed dashboard, broad widget density, and a large
generic panel for every event. Core should choose one semantic presentation for
the current state.

Source: https://lo.cafe/notchnook

### MediaMate

Strong ideas: compact event-specific HUDs, minimal copy, and support beyond
notched MacBooks.

Apply to Core: transient states should size to their actual information rather
than one maximum container.

Source: https://wouter01.github.io/MediaMate/

### Boring Notch and Atoll

Strong ideas: measured `NSScreen` notch geometry, separate closed/open sizing,
top-centered window ownership, responsive springs, matched content continuity,
gesture-aware hit regions, and different handling for screens without hardware
notches.

The repositories are GPL-licensed. They were inspected as behavioral references
only; no source was copied into Core.

Sources:

- https://github.com/TheBoredTeam/boring.notch
- https://github.com/Ebullioscopic/Atoll

### Notchy

Strong idea: explicitly treats non-notch displays differently and shuts down
disabled animation work.

Core decision: retain a top-attached *software notch* on external displays
instead of Notchy's detached pill. Unlike the built-in mode, the software notch
does not reserve an empty camera zone.

Source: https://notchy.dev/

## Core motion contract

Every state change uses five ordered layers:

1. **Origin** — physical notch or software top anchor remains stable.
2. **Surface** — a brief anticipation compresses the black silhouette before it
   expands from the top center.
3. **Signal** — a semantic micrographic appears. It represents listening,
   reasoning, planning, execution, completion, or repair.
4. **Content** — concise copy enters below a physical notch or directly inside
   an external software notch.
5. **Boundary** — approval and failure affordances appear last because they
   control effects rather than describe state.

The renderer is predominantly black, white, and cyan. Gold indicates attention;
coral indicates a repair condition. Rainbow ambience, decorative orbits, large
blur fields, and generic elastic bounce are intentionally excluded.

## Display-specific geometry

| Display | Compact origin | Expanded content start | Surface position |
| --- | --- | --- | --- |
| Built-in notch | Measured camera cutout | `notchHeight + clearance` | Attached to top edge |
| External | Compact software notch | Immediate internal layout | Attached to top edge |

Both modes share state, sizing logic, semantic signals, and Core transport. They
do not pretend to share hardware.
