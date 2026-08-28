import CoreIslandKit
import SwiftUI
import UniformTypeIdentifiers

struct IslandView: View {
    @ObservedObject var model: IslandViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var presentation: IslandPresentation { model.presentation }
    private var expanded: Bool { presentation.state != .idle }

    var body: some View {
        ZStack {
            SpectralField(state: presentation.state, reduceMotion: reduceMotion)
            stateContent
                .id(presentation.state)
                .transition(
                    .asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.93, anchor: .center)),
                        removal: .opacity.combined(with: .scale(scale: 1.025, anchor: .center))
                    )
                )
        }
        .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.white.opacity(0.13), lineWidth: 0.7)
        }
        .shadow(color: shadowColor.opacity(hovering ? 0.34 : 0.22), radius: hovering ? 30 : 22, y: 9)
        .shadow(color: .black.opacity(0.66), radius: 28, y: 15)
        .scaleEffect(hovering ? 1.01 : 1)
        .contentShape(.rect)
        .dropDestination(for: URL.self) { urls, _ in model.acceptDroppedFiles(urls) }
        .onHover { hovering = $0 }
        .animation(reduceMotion ? .easeOut(duration: 0.16) : .spring(response: 0.56, dampingFraction: 0.82, blendDuration: 0.1), value: presentation.state)
        .animation(.easeOut(duration: 0.18), value: hovering)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Core status: \(presentation.title)")
    }

    @ViewBuilder
    private var stateContent: some View {
        switch presentation.state {
        case .idle:
            HStack(spacing: 8) {
                Image(systemName: "circle.hexagongrid.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.88))
                Text("Core")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                Spacer(minLength: 4)
                Text("PID1")
                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.43))
            }
            .padding(.horizontal, 13)
        case .listening:
            HStack {
                statusCopy(overline: "VOICE INPUT")
                Spacer()
                Image(systemName: "waveform")
                    .font(.system(size: 15, weight: .medium))
                    .symbolEffect(.variableColor.iterative, options: .repeating)
            }
            .padding(.horizontal, 21)
        case .thinking:
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .symbolEffect(.variableColor.iterative, options: .repeating)
                Text(presentation.title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(.white.opacity(0.94))
            .padding(.horizontal, 20)
        case .proposing:
            VStack(alignment: .leading, spacing: 12) {
                statusCopy(overline: "PROPOSAL")
                HStack(spacing: 7) {
                    chip("3 steps", symbol: "list.number")
                    chip("Reversible", symbol: "arrow.uturn.backward")
                    chip("Verified", symbol: "checkmark.shield")
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 17)
        case .awaitingApproval:
            VStack(alignment: .leading, spacing: 17) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        Circle().fill(.white.opacity(0.13))
                        Image(systemName: "hand.raised.fill")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .frame(width: 36, height: 36)
                    statusCopy(overline: "HUMAN GATE")
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    approvalButton("Deny", symbol: "xmark", prominent: false) {
                        model.respondToApproval(false)
                    }
                    approvalButton("Modify", symbol: "slider.horizontal.3", prominent: false) {
                        model.modifyApproval()
                    }
                    approvalButton("Approve", symbol: "checkmark", prominent: true) {
                        model.respondToApproval(true)
                    }
                }
            }
            .padding(22)
        case .executing:
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    statusCopy(overline: "MISSION ACTIVE")
                    Spacer(minLength: 8)
                    if let progress = presentation.progress {
                        Text("\(Int(progress * 100))%")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.66))
                    }
                }
                progressBar
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        case .complete:
            HStack(spacing: 13) {
                ZStack {
                    Circle().fill(.white.opacity(0.15))
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                }
                .frame(width: 38, height: 38)
                statusCopy(overline: "VERIFIED")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
        case .speaking:
            HStack {
                statusCopy(overline: "VOICE OUTPUT")
                Spacer()
                Image(systemName: "speaker.wave.2.fill")
                    .symbolEffect(.variableColor.iterative, options: .repeating)
            }
            .padding(.horizontal, 22)
        case .failure:
            HStack(spacing: 13) {
                ZStack {
                    Circle().fill(.white.opacity(0.12))
                    Image(systemName: "exclamationmark")
                        .font(.system(size: 15, weight: .bold))
                }
                .frame(width: 38, height: 38)
                statusCopy(overline: "REPAIRING")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
        }
    }

    private func statusCopy(overline: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(overline)
                .font(.system(size: 7.5, weight: .bold, design: .rounded))
                .tracking(1.15)
                .foregroundStyle(.white.opacity(0.5))
            Text(presentation.title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
            if let detail = presentation.detail {
                Text(detail)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.66))
                    .lineLimit(1)
            }
        }
    }

    private func chip(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(.white.opacity(0.78))
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(.black.opacity(0.28), in: .capsule)
            .overlay { Capsule().strokeBorder(.white.opacity(0.11)) }
    }

    private func approvalButton(_ title: String, symbol: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(prominent ? Color.white : Color.white.opacity(0.1), in: .capsule)
                .foregroundStyle(prominent ? Color.black : Color.white.opacity(0.88))
                .overlay { Capsule().strokeBorder(.white.opacity(prominent ? 0 : 0.12)) }
        }
        .buttonStyle(.plain)
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            let progress = min(max(presentation.progress ?? 0.14, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.11))
                Capsule()
                    .fill(LinearGradient(colors: [CorePalette.blue, CorePalette.pink, CorePalette.gold], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(5, proxy.size.width * progress))
                    .overlay(alignment: .trailing) {
                        Circle()
                            .fill(.white)
                            .frame(width: 5, height: 5)
                            .shadow(color: CorePalette.gold, radius: 7)
                    }
            }
        }
        .frame(height: 4)
    }

    private var cornerRadius: CGFloat {
        switch presentation.state {
        case .idle: 20
        case .listening, .thinking, .complete: 31
        default: 29
        }
    }

    private var shadowColor: Color {
        switch presentation.state {
        case .listening, .speaking: CorePalette.cyan
        case .thinking: CorePalette.violet
        case .proposing, .awaitingApproval: CorePalette.coral
        case .executing: CorePalette.blue
        case .complete: CorePalette.gold
        case .failure: .red
        case .idle: CorePalette.violet
        }
    }
}
