import Foundation

public struct ShortcutDescriptor: Equatable, Sendable {
    public let name: String
    public let identifier: String

    public init(name: String, identifier: String) {
        self.name = name
        self.identifier = identifier
    }
}

public struct ShortcutsCatalogObservation: Equatable, Sendable {
    private static let maximumProjectedNamesBytes = 4 * 1024

    public let shortcuts: [ShortcutDescriptor]
    public let observedAt: Date

    public init(shortcuts: [ShortcutDescriptor], observedAt: Date) {
        self.shortcuts = shortcuts.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        self.observedAt = observedAt
    }

    /// Stable for the lifetime of the current shortcut catalog without putting
    /// human-readable shortcut names into the projection key.
    public var projectionFingerprint: String {
        shortcuts.map(\.identifier).sorted().joined(separator: ",")
    }

    /// Shortcut names may reveal household, workplace, or security routines.
    /// They are included only after the user explicitly enables this context.
    public func signalData(includeNames: Bool) -> [String: String] {
        let noun = shortcuts.count == 1 ? "Shortcut is" : "Shortcuts are"
        var data = [
            "application": "Shortcuts",
            "status": "available",
            "shortcut_count": String(shortcuts.count),
            "observed_at": observedAt.ISO8601Format(),
            "summary": "\(shortcuts.count) \(noun) available on this Mac.",
        ]
        if includeNames {
            let names = boundedProjectedNames()
            if let encoded = try? JSONEncoder().encode(names) {
                data["shortcut_names_json"] = String(decoding: encoded, as: UTF8.self)
                data["shortcut_names_included"] = String(names.count)
                data["shortcut_names_truncated"] = names.count == shortcuts.count ? "false" : "true"
            }
        }
        return data
    }

    private func boundedProjectedNames() -> [String] {
        var projected: [String] = []
        for shortcut in shortcuts {
            let candidate = projected + [shortcut.name]
            guard
                let encoded = try? JSONEncoder().encode(candidate),
                encoded.count <= Self.maximumProjectedNamesBytes
            else { break }
            projected = candidate
        }
        return projected
    }

    public static func parse(_ output: String, observedAt: Date) -> ShortcutsCatalogObservation {
        let descriptors = output
            .split(whereSeparator: { $0.isNewline })
            .compactMap { parseLine(String($0)) }
        return ShortcutsCatalogObservation(shortcuts: descriptors, observedAt: observedAt)
    }

    private static func parseLine(_ line: String) -> ShortcutDescriptor? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(")"), let opening = trimmed.lastIndex(of: "(") else { return nil }

        let name = trimmed[..<opening].trimmingCharacters(in: .whitespacesAndNewlines)
        let identifierStart = trimmed.index(after: opening)
        let identifierEnd = trimmed.index(before: trimmed.endIndex)
        let identifier = String(trimmed[identifierStart..<identifierEnd])
        guard !name.isEmpty, UUID(uuidString: identifier) != nil else { return nil }
        return ShortcutDescriptor(name: name, identifier: identifier.uppercased())
    }
}
