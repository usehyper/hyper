import AppKit

/// Crisp, padding-free vector marks for application identity inside Core.
@MainActor
enum AppBrandSVGIcon {
    private static let cache = NSCache<NSString, NSImage>()

    static var spotify: NSImage {
        image(
            key: "spotify",
            document: """
            <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">
              <circle cx="12" cy="12" r="11" fill="#1ED760"/>
              <g fill="none" stroke="#050505" stroke-linecap="round">
                <path d="M5.35 9.15c4.72-1.36 9.78-1.04 13.45.92" stroke-width="1.95"/>
                <path d="M6.15 12.35c4.05-1.08 8.47-.78 11.65.87" stroke-width="1.7"/>
                <path d="M6.9 15.3c3.4-.76 7.05-.52 9.8.8" stroke-width="1.48"/>
              </g>
            </svg>
            """
        )
    }

    /// Core's quiet identity mark. Unlike the active state signals, this mark
    /// is intentionally static so presence is not mistaken for listening.
    static var coreAperture: NSImage {
        image(
            key: "core-aperture",
            document: """
            <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">
              <circle cx="12" cy="12" r="7.6" fill="none" stroke="#F5F5F7" stroke-width="1.45" opacity=".42"/>
              <circle cx="12" cy="12" r="3.35" fill="none" stroke="#F5F5F7" stroke-width="1.65"/>
              <circle cx="17.4" cy="6.6" r="1.45" fill="#0A9EFA"/>
            </svg>
            """
        )
    }

    /// A static affordance indicating that voice can be activated. Motion is
    /// reserved for an actual listening or speaking turn.
    static var voiceReady: NSImage {
        image(
            key: "voice-ready",
            document: """
            <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">
              <rect x="8.3" y="3.6" width="7.4" height="11.4" rx="3.7" fill="none" stroke="#F5F5F7" stroke-width="1.55"/>
              <path d="M5.8 11.7c0 3.6 2.55 6.15 6.2 6.15s6.2-2.55 6.2-6.15M12 17.85v2.55M8.7 20.4h6.6" fill="none" stroke="#F5F5F7" stroke-width="1.55" stroke-linecap="round"/>
              <circle cx="18.25" cy="5.75" r="1.35" fill="#0A9EFA"/>
            </svg>
            """
        )
    }

    private static func image(key: String, document: String) -> NSImage {
        let cacheKey = key as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }
        let image = NSImage(data: Data(document.utf8)) ?? NSImage(size: NSSize(width: 24, height: 24))
        image.isTemplate = false
        cache.setObject(image, forKey: cacheKey)
        return image
    }
}
