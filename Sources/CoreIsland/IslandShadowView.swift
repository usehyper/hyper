import SwiftUI

/// Borderless exterior elevation for the Core surface.
///
/// This lives in a larger transparent child window so the blur has real room
/// to fall off without asking AppKit for its native rimmed window shadow.
struct IslandShadowView: View {
    static let horizontalMargin: CGFloat = 24
    static let topMargin: CGFloat = 8
    static let bottomMargin: CGFloat = 30

    @ObservedObject var model: IslandViewModel
    @State private var applicationWingProgress: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            DetachedActivityNotchShape(
                phase: model.morphProgress,
                deformation: model.liquidDeformation,
                notchBottomRadius: cornerRadius,
                splitProgress: applicationWingProgress
            )
            .fill(Color.black)
            .frame(
                width: max(1, proxy.size.width - Self.horizontalMargin * 2),
                height: max(1, proxy.size.height - Self.topMargin - Self.bottomMargin)
            )
            .shadow(
                color: .black.opacity(shadowOpacity),
                radius: shadowRadius,
                x: 0,
                y: shadowOffset
            )
            .offset(x: Self.horizontalMargin, y: Self.topMargin)
        }
        .opacity(isCollapsedIdle ? 0 : 1)
        .onAppear {
            applicationWingProgress = hasDetachedSpotifyWing ? 1 : 0
        }
        .onChange(of: hasDetachedSpotifyWing) { _, isPresent in
            withAnimation(IslandMotion.applicationWing) {
                applicationWingProgress = isPresent ? 1 : 0
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var isCollapsedIdle: Bool {
        model.surfaceMode == .notch
            && model.presentation.state == .idle
            && model.presentation.activitySurfaces.isEmpty
            && !model.isIdleHoverExpanded
    }

    private var cornerRadius: CGFloat {
        return switch model.presentation.state {
        case .idle:
            model.presentation.activitySurfaces.isEmpty ? 24 : 28
        case .awaitingApproval:
            30
        default:
            28
        }
    }

    private var hasDetachedSpotifyWing: Bool {
        guard IslandMotion.appActivityEnabled else { return false }
        return model.presentation.activitySurfaces.contains { surface in
            surface.app.localizedCaseInsensitiveContains("spotify")
                || surface.metadata.values.contains {
                    $0.localizedCaseInsensitiveContains("spotify")
                }
        }
    }

    /// The notch already has strong contrast against the menu bar. Its hover
    /// state needs only a faint contact shadow; larger detached surfaces retain
    /// enough elevation to remain legible over arbitrary desktop content.
    private var shadowOpacity: Double {
        if model.surfaceMode == .notch,
           model.presentation.state == .idle,
           model.presentation.activitySurfaces.isEmpty {
            return 0.16
        }
        return model.surfaceMode == .commandCenter ? 0.38 : 0.28
    }

    private var shadowRadius: CGFloat {
        if model.surfaceMode == .notch,
           model.presentation.state == .idle,
           model.presentation.activitySurfaces.isEmpty {
            return 5
        }
        return model.surfaceMode == .commandCenter ? 16 : 10
    }

    private var shadowOffset: CGFloat {
        if model.surfaceMode == .notch,
           model.presentation.state == .idle,
           model.presentation.activitySurfaces.isEmpty {
            return 2
        }
        return model.surfaceMode == .commandCenter ? 8 : 4
    }
}
