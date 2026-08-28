import CoreIslandKit
import QuartzCore
import SwiftUI

enum IslandMotionProfile: String, CaseIterable, Identifiable {
    case fluid
    case direct
    case ambient
    case kinetic

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var detail: String {
        switch self {
        case .fluid: "Native · continuous"
        case .direct: "Fast · decisive"
        case .ambient: "Quiet · measured"
        case .kinetic: "Tactile · responsive"
        }
    }
}

enum IslandMotion {
    static let profileKey = "core.motionProfile.v2"
    static let appActivityKey = "core.presentation.appActivityEnabled"
    static let voiceReactiveKey = "core.presentation.voiceReactiveMotionEnabled"

    static var appActivityEnabled: Bool {
        UserDefaults.standard.object(forKey: appActivityKey) as? Bool ?? true
    }

    static var voiceReactiveMotionEnabled: Bool {
        UserDefaults.standard.object(forKey: voiceReactiveKey) as? Bool ?? true
    }

    static var profile: IslandMotionProfile {
        guard
            let rawValue = UserDefaults.standard.string(forKey: profileKey),
            let profile = IslandMotionProfile(rawValue: rawValue)
        else { return .fluid }
        return profile
    }

    static func select(_ profile: IslandMotionProfile) {
        UserDefaults.standard.set(profile.rawValue, forKey: profileKey)
    }

    static var surfaceDuration: Double {
        switch profile {
        case .fluid: 0.24
        case .direct: 0.24
        case .ambient: 0.58
        case .kinetic: 0.38
        }
    }

    static var contentDuration: Double {
        switch profile {
        case .fluid: 0.14
        case .direct: 0.14
        case .ambient: 0.30
        case .kinetic: 0.20
        }
    }

    static var contentDelay: Double {
        switch profile {
        case .fluid: 0.055
        case .direct: 0.045
        case .ambient: 0.18
        case .kinetic: 0.10
        }
    }

    static var signalDelay: Double {
        switch profile {
        case .fluid: 0.025
        case .direct: 0.01
        case .ambient: 0.14
        case .kinetic: 0.055
        }
    }

    static var fenceDelay: Double {
        switch profile {
        case .fluid: 0.085
        case .direct: 0.07
        case .ambient: 0.34
        case .kinetic: 0.17
        }
    }

    static var anticipationDelay: Double {
        switch profile {
        case .fluid: 0.02
        case .direct: 0.025
        case .ambient: 0.07
        case .kinetic: 0.045
        }
    }

    static var surface: Animation {
        switch profile {
        case .fluid:
            .interpolatingSpring(mass: 0.86, stiffness: 238, damping: 27, initialVelocity: 0)
        case .direct:
            .timingCurve(0.2, 0.82, 0.24, 1, duration: surfaceDuration)
        case .ambient:
            .timingCurve(0.22, 1, 0.36, 1, duration: surfaceDuration)
        case .kinetic:
            .spring(response: 0.38, dampingFraction: 0.82, blendDuration: 0.06)
        }
    }

    static var contentReveal: Animation {
        .timingCurve(0.22, 1, 0.36, 1, duration: max(0.20, contentDuration))
    }

    static var signalReveal: Animation {
        .timingCurve(0.22, 1, 0.36, 1, duration: max(0.24, contentDuration))
    }

    static var fenceReveal: Animation {
        .timingCurve(0.22, 1, 0.36, 1, duration: profile == .direct ? 0.14 : 0.24)
    }

    /// State motion is semantic rather than a single generic spring. Voice
    /// needs immediate feedback, cognition should feel continuous, and
    /// terminal states get enough time to settle without becoming theatrical.
    static func stateTransition(to state: IslandState) -> Animation {
        switch state {
        case .listening, .speaking:
            .interpolatingSpring(mass: 0.62, stiffness: 340, damping: 31, initialVelocity: 0)
        case .thinking, .proposing:
            .timingCurve(0.18, 0.88, 0.24, 1, duration: 0.42)
        case .awaitingApproval:
            .timingCurve(0.22, 1, 0.36, 1, duration: 0.50)
        case .executing:
            .interpolatingSpring(mass: 0.78, stiffness: 250, damping: 27, initialVelocity: 0)
        case .complete:
            .interpolatingSpring(mass: 0.84, stiffness: 205, damping: 22, initialVelocity: 0)
        case .failure:
            .timingCurve(0.34, 0, 0.24, 1, duration: 0.34)
        case .idle:
            .interpolatingSpring(mass: 0.92, stiffness: 190, damping: 25, initialVelocity: 0)
        }
    }

    static let atmosphereEnter = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.38)
    static let atmosphereExit = Animation.timingCurve(0.4, 0, 1, 1, duration: 0.18)
    static let voiceEngage = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.12)
    static let voiceRelease = Animation.timingCurve(0.4, 0, 1, 1, duration: 0.24)
    static let hover = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.22)
    static let surfaceMode = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.34)
    static let applicationWing = Animation.interpolatingSpring(
        mass: 0.84,
        stiffness: 210,
        damping: 25,
        initialVelocity: 0
    )

    static var appKitTimingFunction: CAMediaTimingFunction {
        switch profile {
        case .fluid:
            CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
        case .direct:
            CAMediaTimingFunction(controlPoints: 0.2, 0.82, 0.24, 1)
        case .ambient:
            CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
        case .kinetic:
            CAMediaTimingFunction(controlPoints: 0.18, 0.9, 0.28, 1)
        }
    }

    static var hiddenSignalScale: CGFloat {
        switch profile {
        case .fluid: 0.86
        case .direct: 0.97
        case .ambient: 0.92
        case .kinetic: 0.80
        }
    }

    static var hiddenContentScale: CGFloat {
        switch profile {
        case .fluid: 0.94
        case .direct: 0.98
        case .ambient: 0.96
        case .kinetic: 0.91
        }
    }

    static var hiddenContentOffset: CGFloat {
        switch profile {
        case .fluid: -6
        case .direct: -2
        case .ambient: -9
        case .kinetic: -5
        }
    }

    static var hiddenContentBlur: CGFloat {
        switch profile {
        case .fluid: 2.5
        case .direct: 0
        case .ambient: 2
        case .kinetic: 1.5
        }
    }

    static var anticipationScale: CGSize {
        switch profile {
        case .fluid: CGSize(width: 0.975, height: 0.94)
        case .direct: CGSize(width: 0.99, height: 0.97)
        case .ambient: CGSize(width: 0.985, height: 0.96)
        case .kinetic: CGSize(width: 0.965, height: 0.92)
        }
    }
}
