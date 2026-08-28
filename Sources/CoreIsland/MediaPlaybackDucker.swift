import AppKit

/// Temporarily lowers active media without lowering Core's own system voice.
///
/// NSSpeechSynthesizer and media share the Mac's master output. Changing the
/// master volume would make both quieter, so duck supported players at their
/// application volume instead and restore only if the user did not change it
/// while Core was speaking.
@MainActor
final class MediaPlaybackDucker {
    private struct Snapshot {
        let application: String
        let originalVolume: Int
        let duckedVolume: Int
    }

    private var snapshot: Snapshot?

    func begin() {
        guard snapshot == nil else { return }
        guard let result = run(Self.duckScript), !result.isEmpty else { return }
        let fields = result.split(separator: "|", omittingEmptySubsequences: false)
        guard fields.count == 3,
              let originalVolume = Int(fields[1]),
              let duckedVolume = Int(fields[2])
        else { return }

        snapshot = Snapshot(
            application: String(fields[0]),
            originalVolume: originalVolume,
            duckedVolume: duckedVolume
        )
    }

    func restore() {
        guard let snapshot else { return }
        self.snapshot = nil

        guard snapshot.application == "Spotify" || snapshot.application == "Music" else { return }
        let application = snapshot.application
        // Spotify reports a truncated integer but applies setters on a slightly
        // different scale. Advancing the setter by one restores the exact
        // observed level instead of returning one point quieter.
        let restoreVolume = application == "Spotify"
            ? min(snapshot.originalVolume + 1, 100)
            : snapshot.originalVolume
        let source = """
        if application "\(application)" is running then
          tell application "\(application)"
            set currentVolume to sound volume
            set volumeDelta to currentVolume - \(snapshot.duckedVolume)
            if volumeDelta < 0 then set volumeDelta to volumeDelta * -1
            if volumeDelta is less than or equal to 2 then set sound volume to \(restoreVolume)
          end tell
        end if
        """
        _ = run(source)
    }

    private func run(_ source: String) -> String? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard error == nil else {
            NSLog("Core media ducking failed: %@", error?.description ?? "Unknown AppleScript error")
            return nil
        }
        return result?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let duckScript = """
    if application "Spotify" is running then
      tell application "Spotify"
        if player state is playing then
          set originalVolume to sound volume
          set duckedVolume to originalVolume * 0.28 as integer
          if duckedVolume < 12 then set duckedVolume to 12
          if duckedVolume > originalVolume then set duckedVolume to originalVolume
          set sound volume to duckedVolume
          return "Spotify|" & originalVolume & "|" & duckedVolume
        end if
      end tell
    end if
    if application "Music" is running then
      tell application "Music"
        if player state is playing then
          set originalVolume to sound volume
          set duckedVolume to originalVolume * 0.28 as integer
          if duckedVolume < 12 then set duckedVolume to 12
          if duckedVolume > originalVolume then set duckedVolume to originalVolume
          set sound volume to duckedVolume
          return "Music|" & originalVolume & "|" & duckedVolume
        end if
      end tell
    end if
    return ""
    """
}
