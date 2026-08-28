# Core display geometry

Core has two intentional display modes. They share one state, content,
silhouette, and motion system; only the source of the top cap differs.

## Built-in hardware notch

- Detect the physical cutout with `NSScreen.safeAreaInsets.top` and the two
  auxiliary top areas.
- Compute notch width from the gap between `auxiliaryTopLeftArea` and
  `auxiliaryTopRightArea`.
- Treat the hardware cutout as an immutable origin. Software can grow around
  and below it, but never implies that the camera housing itself moved.
- Place expanded content below the cap; never center content through it.
- Keep the entire cap and body pure black so the software surface visually
  merges with the physical cutout.
- Do not stroke the top edge. Only the side and bottom software edges are
  visible.
- Compact content occupies wings to the left and right of the cutout.

## Clamshell and external displays

- When no built-in display is available, render a compact software notch at the
  exact top center of the active external screen.
- Keep the top-attached silhouette, animatable corner geometry, and open-top
  outline. Do not imitate an absent camera housing: external mode has no empty
  hardware spacer and no physical-notch content clearance.
- Expanded semantic content may use the full software surface. Only a real
  MacBook camera cutout reserves `notchHeight + contentClearance`.
- The cap and wider body remain one continuous top-attached surface; never form
  a narrow neck, detached card, or floating capsule.
- Reconcile on `NSApplication.didChangeScreenParametersNotification`; opening
  or closing the lid moves the same Core presentation to the newly preferred
  display.
- Preserve an in-progress composer and draft while handing the panel between
  the built-in and external display.

## Motion contract

- Window origin remains top-centered while width and height animate.
- Expansion is top-center anchored. Width and height grow together while the
  semantic content remains below `notchHeight + contentClearance`.
- Top and bottom corner radii are animatable values, not discrete shape swaps.
- The black silhouette moves first. Content follows after a short delay with a
  top-anchored scale, translation, blur, and opacity reveal so outgoing and
  incoming labels never remain superimposed.
- Motion profiles are semantic choices, not arbitrary themes: Fluid is the
  continuous default, Direct prioritizes operational speed, Ambient is quiet
  and measured, and Kinetic adds restrained tactile response. Every profile
  shares anticipation, expansion, signal, content, and boundary phases.
- State color is foreground information only: waveform, progress, perimeter,
  or a thin signal. It never replaces the black surface.
- Reduced Motion uses a short ease-out instead of the spring.
- Pause the timeline renderer while idle; the closed surface has no motion to
  justify a permanent 60 fps redraw loop.

## Research basis

- Apple `NSScreen.safeAreaInsets`, `auxiliaryTopLeftArea`, and
  `auxiliaryTopRightArea` define the authoritative physical geometry.
- Apple's Live Activities guidance defines compact and expanded presentations,
  demands snug concentric margins, and treats expansion as an enlarged coherent
  version of the compact activity rather than an unrelated popover.
- DynamicNotchKit demonstrates measured physical geometry, notch-height content
  inset, a continuous pure-black mask, animatable corner radii, compact wings,
  and starting animation before ordering the window onscreen to avoid stutter.

Sources:

- https://developer.apple.com/documentation/appkit/nsscreen/safeareainsets
- https://developer.apple.com/documentation/appkit/nsscreen/auxiliarytopleftarea-uglc
- https://developer.apple.com/design/human-interface-guidelines/live-activities
- https://developer.apple.com/videos/play/wwdc2023/10194/
- https://github.com/MrKai77/DynamicNotchKit

## Visual validation

The development-only environment variables below make both modes reproducible
when the laptop is currently in clamshell mode:

```bash
CORE_ISLAND_PREVIEW_PLACEMENT=notch CORE_ISLAND_PREVIEW_STATE=executing \
  open -n "dist/Core.app"

CORE_ISLAND_PREVIEW_PLACEMENT=external CORE_ISLAND_PREVIEW_SEQUENCE=1 \
  open -n "dist/Core.app"
```

Production launches leave these variables unset and use the live screens.
