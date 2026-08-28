import CoreIslandKit
import Testing

@Suite("Core command center geometry")
struct CoreCommandCenterGeometryTests {
    @Test("uses one stable preferred command-center frame")
    func preferredFrame() {
        let result = CoreCommandCenterGeometry.clampedSize(
            CoreCommandCenterGeometry.preferredSize,
            visibleSize: .init(width: 1_440, height: 900)
        )

        #expect(result.width == CoreCommandCenterGeometry.preferredSize.width)
        #expect(result.height == CoreCommandCenterGeometry.preferredSize.height)
    }

    @Test("width and height clamp independently")
    func independentAxes() {
        let result = CoreCommandCenterGeometry.clampedSize(
            .init(width: 900, height: 200),
            visibleSize: .init(width: 1_440, height: 900)
        )

        #expect(result.width == 900)
        #expect(result.height == 380)
    }

    @Test("visible display bounds win on a small screen")
    func smallDisplay() {
        let result = CoreCommandCenterGeometry.clampedSize(
            .init(width: 1_100, height: 700),
            visibleSize: .init(width: 600, height: 420)
        )

        #expect(result.width == 552)
        #expect(result.height == 372)
    }

    @Test("large dimensions remain bounded")
    func maximumDimensions() {
        let result = CoreCommandCenterGeometry.clampedSize(
            .init(width: 2_000, height: 2_000),
            visibleSize: .init(width: 2_560, height: 1_440)
        )

        #expect(result.width == CoreCommandCenterGeometry.maximumSize.width)
        #expect(result.height == CoreCommandCenterGeometry.maximumSize.height)
    }
}
