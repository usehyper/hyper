import SwiftUI

struct MissionActivityView: View {
    @ObservedObject var model: IslandViewModel

    var body: some View {
        VStack(spacing: 10) {
            ForEach(Array(model.missionActivities.prefix(3))) { activity in
                MissionActivityCard(activity: activity) {
                    model.dismissMissionActivity(id: activity.id)
                }
            }
        }
        .padding(.vertical, 1)
        .background(Color.clear)
    }
}

private struct MissionActivityCard: View {
    let activity: CoreMissionActivity
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                statusGlyph

                VStack(alignment: .leading, spacing: 3) {
                    Text(activity.title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.96))
                        .lineLimit(1)

                    if let detail = currentDetail {
                        Text(detail)
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.48))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 10)

                if let progress = activity.progress {
                    Text("\(Int(progress.clamped(to: 0...1) * 100))%")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.64))
                }

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.48))
                        .frame(width: 22, height: 22)
                        .background(.white.opacity(0.055), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss mission notification")
            }

            pipeline
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.055), lineWidth: 0.75)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(activity.title), \(statusLabel)")
    }

    private var currentDetail: String? {
        activity.steps.last(where: { $0.status == .running })?.detail
            ?? activity.steps.last?.detail
            ?? activity.objective
    }

    private var pipeline: some View {
        HStack(spacing: 0) {
            let steps = pipelineSteps
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                pipelineNode(for: step)
                if index < steps.count - 1 {
                    Rectangle()
                        .fill(connectionColor(from: step, to: steps[index + 1]))
                        .frame(maxWidth: .infinity)
                        .frame(height: 1)
                }
            }
        }
        .frame(height: 18)
    }

    private var pipelineSteps: [CoreActivityItem] {
        let visible = Array(activity.steps.suffix(5))
        if !visible.isEmpty { return visible }
        return [CoreActivityItem(title: activity.title, detail: activity.objective, status: .running)]
    }

    @ViewBuilder
    private func pipelineNode(for step: CoreActivityItem) -> some View {
        ZStack {
            Circle()
                .fill(nodeColor(for: step).opacity(0.15))
                .frame(width: 18, height: 18)

            switch step.status {
            case .running:
                ProgressView()
                    .progressViewStyle(.circular)
                    .controlSize(.mini)
                    .tint(.white.opacity(0.92))
                    .scaleEffect(0.62)
            case .complete:
                Image(systemName: "checkmark")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.86))
            case .failed:
                Image(systemName: "exclamationmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.88))
            }
        }
        .help(step.title)
    }

    private var statusGlyph: some View {
        ZStack {
            Circle()
                .stroke(statusColor.opacity(0.24), lineWidth: 1)
                .frame(width: 30, height: 30)
            Image(systemName: statusSymbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(statusColor)
        }
    }

    private var statusColor: Color {
        switch activity.status {
        case .running: .white.opacity(0.88)
        case .complete: Color(red: 0.38, green: 0.94, blue: 0.68)
        case .failed: Color(red: 1, green: 0.40, blue: 0.36)
        }
    }

    private var statusSymbol: String {
        switch activity.status {
        case .running: "hammer.fill"
        case .complete: "checkmark"
        case .failed: "exclamationmark"
        }
    }

    private var statusLabel: String {
        switch activity.status {
        case .running: "running"
        case .complete: "complete"
        case .failed: "failed"
        }
    }

    private func nodeColor(for step: CoreActivityItem) -> Color {
        switch step.status {
        case .running: .white
        case .complete: Color(red: 0.38, green: 0.94, blue: 0.68)
        case .failed: Color(red: 1, green: 0.40, blue: 0.36)
        }
    }

    private func connectionColor(from: CoreActivityItem, to: CoreActivityItem) -> Color {
        if from.status == .complete && to.status != .failed {
            return Color.white.opacity(0.28)
        }
        return Color.white.opacity(0.10)
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
