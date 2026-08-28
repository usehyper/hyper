import Foundation

/// Applies ActivityKit's ownership rules to Core.
///
/// One activity owns the compact surface. Concurrent activities are reduced
/// to minimal presentations. Only consequential or explicitly requested
/// states expand. HyperBus/UES remains the source of truth; this type only
/// chooses a presentation.
public struct IslandActivityArbiter: Sendable {
    public init() {}

    public func project(
        base: IslandPresentation,
        ambient: [IslandActivitySurface]
    ) -> IslandPresentation {
        let ranked = rank(base: base, ambient: ambient)
        let family = family(for: base, ranked: ranked)
        let projected = ranked.enumerated().map { index, rankedSurface in
            withPresentationMetadata(
                rankedSurface.surface,
                family: index == 0 ? family : .minimal,
                role: index == 0 ? "primary" : "secondary"
            )
        }

        var title = base.title
        var detail = base.detail
        if base.state == .idle, let primary = projected.first {
            let summary = idleSummary(for: primary, count: projected.count)
            title = summary.title
            detail = summary.detail
        }

        return IslandPresentation(
            state: base.state,
            title: title,
            detail: detail,
            progress: base.progress,
            correlationID: base.correlationID,
            contextTitle: base.contextTitle,
            contextDetail: base.contextDetail,
            activitySurfaces: projected,
            presentationFamily: family
        )
    }

    private func family(
        for base: IslandPresentation,
        ranked: [RankedSurface]
    ) -> IslandPresentationFamily {
        if let explicit = ranked.first?.surface.metadata["presentation_family"],
           let family = IslandPresentationFamily(rawValue: explicit.lowercased()) {
            return family
        }

        switch base.state {
        case .proposing, .awaitingApproval, .failure:
            return .expanded
        case .thinking, .executing, .complete:
            return .compact
        case .idle, .listening, .speaking:
            return ranked.count > 1 ? .minimal : ranked.isEmpty ? .minimal : .compact
        }
    }

    private func rank(
        base: IslandPresentation,
        ambient: [IslandActivitySurface]
    ) -> [RankedSurface] {
        var byID: [String: RankedSurface] = [:]

        for surface in ambient {
            byID[surface.id] = RankedSurface(
                surface: surface,
                score: relevance(of: surface),
                operational: false
            )
        }
        for surface in base.activitySurfaces {
            let candidate = RankedSurface(
                surface: surface,
                score: relevance(of: surface) + 1_000,
                operational: true
            )
            if let existing = byID[surface.id], existing.score > candidate.score {
                continue
            }
            byID[surface.id] = candidate
        }

        return byID.values.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.operational != rhs.operational { return lhs.operational }
            return lhs.surface.id < rhs.surface.id
        }
    }

    private func relevance(of surface: IslandActivitySurface) -> Double {
        if let raw = surface.metadata["relevance_score"], let score = Double(raw) {
            return score
        }
        if let raw = surface.metadata["attention_priority"], let score = Double(raw) {
            return score
        }
        return 0
    }

    private func withPresentationMetadata(
        _ surface: IslandActivitySurface,
        family: IslandPresentationFamily,
        role: String
    ) -> IslandActivitySurface {
        var metadata = surface.metadata
        metadata["presentation_family"] = family.rawValue
        metadata["presentation_role"] = role
        return IslandActivitySurface(
            id: surface.id,
            app: surface.app,
            title: surface.title,
            detail: surface.detail,
            metadata: metadata
        )
    }

    private func idleSummary(
        for primary: IslandActivitySurface,
        count: Int
    ) -> (title: String, detail: String?) {
        if count > 1 { return ("Core", "\(count) live activities") }
        let app = primary.app.lowercased()
        if app.contains("calendar") { return ("Up next", primary.title) }
        if app.contains("spotify") || app.contains("music") { return ("Now playing", primary.title) }
        if app.contains("weather") { return ("Weather", primary.title) }
        return (primary.app, primary.title)
    }

    private struct RankedSurface: Sendable {
        let surface: IslandActivitySurface
        let score: Double
        let operational: Bool
    }
}
