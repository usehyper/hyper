import Foundation

public enum CoreCommandCenterGeometry {
    /// The command center is one stable surface. Operational state and streamed
    /// content reflow inside it; only the notch-to-command transition changes
    /// the outer AppKit frame.
    public static let preferredSize = CGSize(width: 900, height: 560)
    public static let minimumSize = CGSize(width: 560, height: 380)
    public static let maximumSize = CGSize(width: 1120, height: 720)

    public static func clampedSize(
        _ requested: CGSize,
        visibleSize: CGSize,
        margin: CGFloat = 24
    ) -> CGSize {
        let maximumWidth = max(1, min(maximumSize.width, visibleSize.width - margin * 2))
        let maximumHeight = max(1, min(maximumSize.height, visibleSize.height - margin * 2))
        let minimumWidth = min(minimumSize.width, maximumWidth)
        let minimumHeight = min(minimumSize.height, maximumHeight)

        return CGSize(
            width: min(max(requested.width, minimumWidth), maximumWidth),
            height: min(max(requested.height, minimumHeight), maximumHeight)
        )
    }
}
