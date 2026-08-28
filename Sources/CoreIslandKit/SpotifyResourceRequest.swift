import Foundation

public enum SpotifyResourceRequest {
    public static func searchURL(for rawQuery: String) -> URL? {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.count <= 256 else { return nil }
        let reserved = CharacterSet(charactersIn: ":/?#[]@!$&'()*+,;=")
        let allowed = CharacterSet.urlPathAllowed.subtracting(reserved)
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return URL(string: "spotify:search:\(encoded)")
    }

    public static func validatedTrackURI(_ rawValue: String) -> String? {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.range(
            of: #"^spotify:track:[A-Za-z0-9]{22}$"#,
            options: .regularExpression
        ) != nil else { return nil }
        return value
    }
}
