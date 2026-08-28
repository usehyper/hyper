import SwiftUI

struct MagneticDockTargetView: View {
    @ObservedObject var model: IslandViewModel

    var body: some View {
        ZStack(alignment: .bottom) {
            LiquidIslandShape(
                phase: 0,
                deformation: model.captureEdgeIntensity * 0.7,
                notchBottomRadius: 24
            )
            .fill(.black.opacity(0.96))

            Capsule()
                .fill(
                    LinearGradient(
                        colors: [CorePalette.blue, CorePalette.cyan, .white, CorePalette.pink],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 2 + model.captureEdgeIntensity * 4)
                .blur(radius: 3 + model.captureEdgeIntensity * 7)
                .opacity(0.18 + model.captureEdgeIntensity * 0.72)
                .padding(.horizontal, 16)
                .padding(.bottom, 1)
        }
        .drawingGroup()
        .accessibilityHidden(true)
    }
}
