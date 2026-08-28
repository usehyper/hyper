import CoreIslandKit
import SwiftUI

enum CompactIslandStudy: String, CaseIterable, Identifiable {
    case voice
    case mission
    case media
    case upcoming

    var id: String { rawValue }

    var index: String {
        switch self {
        case .voice: "01"
        case .mission: "02"
        case .media: "03"
        case .upcoming: "04"
        }
    }

    var title: String {
        switch self {
        case .voice: "Voice"
        case .mission: "Mission"
        case .media: "Now playing"
        case .upcoming: "Upcoming"
        }
    }

    var detail: String {
        switch self {
        case .voice: "Listening and speaking"
        case .mission: "Progress and intervention"
        case .media: "Playback without opening an app"
        case .upcoming: "Time-sensitive context"
        }
    }
}

struct CompactIslandStudyCard: View {
    let study: CompactIslandStudy
    let selected: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(study.index)
                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(CorePalette.cyan.opacity(0.72))
                    Text(study.title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                    Text(study.detail)
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.38))
                }
                Spacer()
                Circle()
                    .fill(selected ? CorePalette.cyan : .white.opacity(0.14))
                    .frame(width: 6, height: 6)
            }

            CompactIslandPreview(study: study, reduceMotion: reduceMotion)
                .frame(height: 82)
        }
        .padding(14)
        .background(selected ? CorePalette.cyan.opacity(0.065) : .white.opacity(0.025))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(selected ? CorePalette.cyan.opacity(0.72) : .white.opacity(0.08))
        }
        .contentShape(.rect)
    }
}

private struct CompactIslandPreview: View {
    let study: CompactIslandStudy
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(red: 0.075, green: 0.08, blue: 0.095))

                compactSurface(width: min(proxy.size.width - 28, 390))
                    .frame(height: 53)
            }
        }
    }

    private func compactSurface(width: CGFloat) -> some View {
        ZStack {
            UnevenRoundedRectangle(
                bottomLeadingRadius: 18,
                bottomTrailingRadius: 18
            )
            .fill(.black)

            switch study {
            case .voice:
                voiceSurface
            case .mission:
                missionSurface
            case .media:
                mediaSurface
            case .upcoming:
                upcomingSurface
            }
        }
        .frame(width: width)
    }

    private var voiceSurface: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(CorePalette.cyan)
                        .frame(width: 6, height: 6)
                    Text("0:08")
                        .foregroundStyle(CorePalette.cyan)
                }
                .font(.system(size: 11, weight: .medium, design: .rounded))

                hardwareGap

                HStack(alignment: .center, spacing: 2) {
                    ForEach(0..<12, id: \.self) { index in
                        let phase = time * 3.2 + Double(index) * 0.56
                        let envelope = 0.35 + 0.65 * CGFloat((sin(phase) + 1) / 2)
                        Capsule()
                            .fill(voiceColor(index))
                            .frame(width: 2.2, height: reduceMotion ? 7 : 4 + envelope * 14)
                    }
                }
                .frame(width: 48, height: 22)
            }
            .padding(.horizontal, 15)
        }
    }

    private var missionSurface: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: "hammer.fill")
                    .foregroundStyle(CorePalette.gold)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Building interface")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    Text("Validating candidate")
                        .font(.system(size: 7.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.42))
                }
                Spacer()
                Text("72%")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(CorePalette.gold)
                Image(systemName: "pause.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.72))
            }

            GeometryReader { proxy in
                Capsule().fill(.white.opacity(0.11))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(LinearGradient(colors: [CorePalette.gold, CorePalette.pink], startPoint: .leading, endPoint: .trailing))
                            .frame(width: proxy.size.width * 0.72)
                    }
            }
            .frame(height: 2)
        }
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 15)
    }

    private var mediaSurface: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(LinearGradient(colors: [CorePalette.blue, CorePalette.pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay { Image(systemName: "waveform").font(.system(size: 11, weight: .bold)) }
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text("Party Over")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                Text("Mobb Deep")
                    .font(.system(size: 7.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.42))
            }

            Spacer()
            HStack(spacing: 12) {
                Image(systemName: "backward.fill")
                Image(systemName: "pause.fill")
                Image(systemName: "forward.fill")
            }
            .font(.system(size: 9, weight: .bold))
        }
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 15)
    }

    private var upcomingSurface: some View {
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                Text("SUN")
                    .font(.system(size: 6.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(CorePalette.gold)
                Text("5")
                    .font(.system(size: 21, weight: .medium, design: .rounded))
            }

            Rectangle().fill(CorePalette.pink).frame(width: 2, height: 27)

            VStack(alignment: .leading, spacing: 2) {
                Text("Run with Steve")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                Text("12:00 – 13:00")
                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(CorePalette.pink)
            }
            Spacer()
            Text("15m")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.58))
        }
        .foregroundStyle(.white.opacity(0.92))
        .padding(.horizontal, 15)
    }

    private var hardwareGap: some View {
        Capsule()
            .fill(Color(red: 0.025, green: 0.026, blue: 0.03))
            .overlay(alignment: .trailing) {
                Circle().fill(.black).overlay { Circle().stroke(.white.opacity(0.07), lineWidth: 1) }
                    .frame(width: 10, height: 10)
                    .padding(.trailing, 7)
            }
            .frame(width: 74, height: 26)
    }

    private func voiceColor(_ index: Int) -> Color {
        if index < 4 { return CorePalette.cyan }
        if index < 8 { return CorePalette.blue }
        if index < 10 { return CorePalette.pink }
        return CorePalette.gold
    }
}
