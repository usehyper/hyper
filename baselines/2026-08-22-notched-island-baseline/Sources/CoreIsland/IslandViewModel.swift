import AppKit
import CoreIslandKit
import SwiftUI

@MainActor
final class IslandViewModel: ObservableObject {
    @Published private(set) var presentation: IslandPresentation = .idle

    var onPresentationChanged: ((IslandPresentation) -> Void)?
    var onApproval: ((Bool) -> Void)?
    var onModifyApproval: (() -> Void)?

    func apply(_ presentation: IslandPresentation) {
        withAnimation(.spring(response: 0.44, dampingFraction: 0.82)) {
            self.presentation = presentation
        }
        onPresentationChanged?(presentation)
    }

    func setState(_ state: IslandState) {
        apply(Self.demoPresentation(for: state))
    }

    func respondToApproval(_ approved: Bool) {
        onApproval?(approved)
        apply(IslandPresentation(
            state: approved ? .executing : .idle,
            title: approved ? "Approved" : "Dismissed",
            detail: approved ? "Core is continuing" : "No action was taken"
        ))
    }

    func modifyApproval() {
        onModifyApproval?()
        apply(IslandPresentation(
            state: .proposing,
            title: "Modify the plan",
            detail: "Core is waiting for your changes"
        ))
    }

    func acceptDroppedFiles(_ urls: [URL]) -> Bool {
        guard let first = urls.first else { return false }
        apply(IslandPresentation(
            state: .executing,
            title: "Added to Core",
            detail: urls.count == 1 ? first.lastPathComponent : "\(urls.count) files"
        ))
        return true
    }

    static func demoPresentation(for state: IslandState) -> IslandPresentation {
        switch state {
        case .idle: .idle
        case .listening: IslandPresentation(state: .listening, title: "Listening", detail: "Ask Core anything")
        case .thinking: IslandPresentation(state: .thinking, title: "Thinking", detail: "Understanding the objective")
        case .proposing: IslandPresentation(state: .proposing, title: "Core has a plan", detail: "3 reversible steps ready for review")
        case .awaitingApproval: IslandPresentation(state: .awaitingApproval, title: "Approval required", detail: "Publish the verified release?")
        case .executing: IslandPresentation(state: .executing, title: "Building the application", detail: "Validating the current candidate", progress: 0.64)
        case .complete: IslandPresentation(state: .complete, title: "Complete", detail: "Build and verification passed")
        case .speaking: IslandPresentation(state: .speaking, title: "Core", detail: "I found the problem and I’m repairing it now.")
        case .failure: IslandPresentation(state: .failure, title: "Build failed", detail: "Core is diagnosing the failure")
        }
    }
}
