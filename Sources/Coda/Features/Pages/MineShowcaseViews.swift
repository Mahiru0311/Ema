import SwiftUI

/// Card fill for the Mine showcase cards: opaque secondary system
/// background on iOS, where these views actually render (it reads against
/// the system-background page). `Color(.secondarySystemBackground)` does
/// not resolve under the macOS Swift build (see 4537f07), so macOS — where
/// these views only exist for layout tests — uses the same cross-platform
/// equivalent that fix already established.
var mineCardFill: Color {
    #if os(iOS)
    Color(uiColor: .secondarySystemBackground)
    #else
    Color.primary.opacity(0.04)
    #endif
}

/// Shared tactile press style for Mine stat cells.
private struct MineTactilePressStyle: ButtonStyle {
    var pressScale: CGFloat = 0.94
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressScale : 1.0)
            .opacity(configuration.isPressed ? 0.82 : 1.0)
            .animation(reduceMotion ? nil : AppAnimation.snappy, value: configuration.isPressed)
    }
}

/// 4-cell quick stats card (我喜欢 / 歌单 / 历史 / 常听) with spring press
/// feedback, numeric text transitions, and haptic selection.
struct MineStatsCard: View {
    let liked: Int
    let playlists: Int
    let history: Int
    /// All-time plays; nil shows "—", never 0 (MeloX rule).
    let totalPlays: Int?
    let onLiked: () -> Void
    let onPlaylists: () -> Void
    let onHistory: () -> Void
    let onRanking: () -> Void

    @State private var tapTrigger = 0

    var body: some View {
        HStack(spacing: 0) {
            statCell(title: "我喜欢", value: "\(liked)", action: onLiked)
            Divider().frame(height: 30)
            statCell(title: "歌单", value: "\(playlists)", action: onPlaylists)
            Divider().frame(height: 30)
            statCell(title: "历史", value: "\(history)", action: onHistory)
            Divider().frame(height: 30)
            statCell(title: "常听", value: totalPlays.map(String.init) ?? "—", action: onRanking)
        }
        .padding(.vertical, 14)
        .frame(maxWidth: 340)
        .background(mineCardFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .sensoryFeedback(.selection, trigger: tapTrigger)
    }

    private func statCell(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button {
            tapTrigger += 1
            action()
        } label: {
            VStack(spacing: 2) {
                Text(value)
                    .font(.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(MineTactilePressStyle(pressScale: 0.92))
    }
}

/// Seven daily bars: counts per day, accent opacity by intensity.
/// Bars spring up from the bottom in a staggered wave, and tapping any bar
/// reveals a floating count pill via `.overlay` (preserving the exact 55pt
/// layout height pinned by `MineLayoutRegressionTests`).
struct WeekBarStrip: View {
    /// Exactly 7 counts, oldest first.
    let counts: [Int]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var barsAppeared = false
    @State private var selectedIndex: Int?

    var body: some View {
        let maxCount = max(counts.max() ?? 0, 1)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(counts.enumerated()), id: \.offset) { index, count in
                    let fraction = Double(count) / Double(maxCount)
                    let isSelected = selectedIndex == index
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(
                            Theme.accent.opacity(
                                isSelected
                                    ? 1.0
                                    : (count == 0 ? 0.12 : 0.35 + 0.65 * fraction)
                            )
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: max(6, 36 * fraction))
                        .scaleEffect(
                            x: isSelected ? 1.08 : 1.0,
                            y: barsAppeared ? 1.0 : 0.08,
                            anchor: .bottom
                        )
                        .animation(
                            reduceMotion
                                ? nil
                                : .spring(response: 0.48, dampingFraction: 0.72)
                                    .delay(Double(index) * 0.045),
                            value: barsAppeared
                        )
                        .animation(reduceMotion ? nil : AppAnimation.snappy, value: isSelected)
                        .overlay(alignment: .top) {
                            if isSelected {
                                Text("\(count) 次")
                                    .font(.system(size: 10, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.accent, in: Capsule())
                                    .fixedSize()
                                    .offset(y: -22)
                                    .transition(.scale(scale: 0.75).combined(with: .opacity))
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(AppAnimation.snappy) {
                                selectedIndex = (selectedIndex == index) ? nil : index
                            }
                        }
                }
            }
            .frame(height: 36)
            .sensoryFeedback(.selection, trigger: selectedIndex)
            .onAppear {
                DispatchQueue.main.async { barsAppeared = true }
            }
            Text("最近 7 天播放 · 基于最近 500 条记录")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// The single centerpiece listening card: weekly listening time, goal ring,
/// optional all-time estimate, streak badge, and interactive 7-day bar strip.
struct ListeningHeroCard: View {
    let weekDurationText: String
    /// Formatted all-time estimate, or nil when there is nothing to estimate.
    let totalDurationText: String?
    /// 0...1 against the 7-hour weekly goal.
    let ringProgress: Double
    let streakDays: Int
    let last7DayCounts: [Int]

    private var ringGradient: AngularGradient {
        AngularGradient(
            colors: [Theme.accentDeep, Theme.accent, Color(red: 1.0, green: 0.44, blue: 0.50)],
            center: .center,
            startAngle: .degrees(0),
            endAngle: .degrees(360)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("本周听歌")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(weekDurationText)
                        .font(.system(size: 34, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("实际收听时长 · 自本次更新起累计")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(spacing: 6) {
                    ZStack {
                        Circle()
                            .stroke(Theme.accent.opacity(0.14), lineWidth: 7)
                        Circle()
                            .trim(from: 0, to: ringProgress)
                            .stroke(ringGradient, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .shadow(color: Theme.accent.opacity(ringProgress > 0.05 ? 0.30 : 0), radius: 5)
                            .animation(.easeInOut(duration: 1.2), value: ringProgress)
                        Text("\(Int((ringProgress * 100).rounded()))%")
                            .font(.system(size: 13, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(.primary)
                    }
                    .frame(width: 64, height: 64)
                    Text("目标 7 小时/周")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if let totalDurationText {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("总共听歌")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("估算")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                    Text(totalDurationText)
                        .font(.system(size: 34, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("按播放次数 × 歌曲时长估算，切歌、跳过会高估，仅供参考。")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            if streakDays >= 1 {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(Theme.accent)
                        .symbolEffect(.bounce, value: streakDays)
                    Text("连续听歌 \(streakDays) 天")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("每天听满 1 分钟即打卡")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .staggerAppear(index: 1)
            }
            WeekBarStrip(counts: last7DayCounts)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(mineCardFill)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        }
    }
}
