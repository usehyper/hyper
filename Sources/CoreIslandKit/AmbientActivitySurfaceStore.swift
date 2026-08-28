import Foundation

/// Keeps independent ambient observers from erasing each other's projection.
/// The store is intentionally only a presentation projection; UES/HyperBus and
/// PostgreSQL remain the authority for application observations and history.
public struct AmbientActivitySurfaceStore: Sendable {
    private var surfacesBySource: [String: IslandActivitySurface] = [:]

    public init() {}

    @discardableResult
    public mutating func update(
        source: String,
        surface: IslandActivitySurface?
    ) -> [IslandActivitySurface] {
        if let surface {
            surfacesBySource[source] = surface
        } else {
            surfacesBySource.removeValue(forKey: source)
        }
        return surfaces
    }

    public var surfaces: [IslandActivitySurface] {
        surfacesBySource.values.sorted { lhs, rhs in
            let leftPriority = Int(lhs.metadata["attention_priority"] ?? "0") ?? 0
            let rightPriority = Int(rhs.metadata["attention_priority"] ?? "0") ?? 0
            if leftPriority != rightPriority { return leftPriority > rightPriority }
            if lhs.app != rhs.app { return lhs.app.localizedCaseInsensitiveCompare(rhs.app) == .orderedAscending }
            return lhs.id < rhs.id
        }
    }

    public var idleSummary: (title: String, detail: String?) {
        guard let first = surfaces.first else { return ("Core", "Available") }
        guard surfaces.count == 1 else {
            return ("Core", "\(surfaces.count) active apps")
        }

        let app = first.app.lowercased()
        if app.contains("calendar") { return ("Up next", first.title) }
        if app.contains("spotify") || app.contains("music") { return ("Now playing", first.title) }
        if app.contains("weather") { return ("Weather", first.title) }
        return (first.app, first.title)
    }
}
