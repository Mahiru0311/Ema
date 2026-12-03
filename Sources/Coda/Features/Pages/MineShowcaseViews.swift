import SwiftUI

/// Card fill for the Mine showcase cards: opaque secondary system
/// background on iOS, where these views actually render (it reads against
/// the system-background page). `Color(.secondarySystemBackground)` does
/// not resolve under the macOS Swift build (see 4537f07), so macOS — where
/// these views only exist for layout tests — uses the same cross-platform
/// equivalent that fix already established. Internal so the fix6 option
/// views (MineShowcaseOptions.swift) share the same fill.
var mineCardFill: Color {
    #if os(iOS)
    Color(uiColor: .secondarySystemBackground)
    #else
    Color.primary.opacity(0.04)
    #endif
}

/// Shared tactile press style for Mine interactive tiles & stat cells.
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

/// The Mine page's showcase pieces as pure views (fix4).
///
/// Neutral by design: plain `secondarySystemBackground` cards on the system
/// background. No avatar/cover tint anywhere on this page; the only color
/// is the app accent #FA2D48 (ring, bars, flame), never blue or purple.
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

/// Seven daily bars (iKoda "today + week" model, Melodius intensity
/// buckets): counts per day, accent opacity by intensity.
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

/// The listening hero card: this week's true listening time AND the
/// all-time total, side by side in one Replay-style card (fix5).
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

/// This week's Top 3 songs (Kugou ranking, real play counts). A grouped
/// card like the hero, not bare rows on the page background.
struct WeekTopSongsCard: View {
    let records: [PlayRecordItem]
    let onOpenRanking: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onOpenRanking) {
                HStack {
                    Text("本周常听")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            ForEach(Array(records.enumerated()), id: \.element.song.id) { index, record in
                Button(action: onOpenRanking) {
                    HStack(spacing: 12) {
                        ZStack(alignment: .topLeading) {
                            CachedAsyncImage(url: record.song.album.picUrl?.resizedImageURL(88), animated: false)
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            Text("\(index + 1)")
                                .font(.system(size: 10, weight: .black))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .frame(width: 16, height: 16)
                                .background(index == 0 ? Theme.accent : Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .offset(x: -3, y: -3)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.song.name)
                                .font(Theme.Typography.cardTitle)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(record.song.artistNames)
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text("\(record.playCount) 次")
                            .font(.footnote.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(index == 0 ? Theme.accent : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                (index == 0 ? Theme.accent.opacity(0.10) : Color.primary.opacity(0.05)),
                                in: Capsule()
                            )
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(InteractiveRowStyle(cornerRadius: 12))
                .staggerAppear(index: index)
            }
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

/// Top artists by play count this week (aggregated from the ranking).
struct TopArtistsCard: View {
    let entries: [(name: String, plays: Int)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("常听歌手")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                HStack(spacing: 12) {
                    Text("\(index + 1)")
                        .font(.system(size: 13, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(index == 0 ? .white : Theme.accent)
                        .frame(width: 24, height: 24)
                        .background(
                            index == 0 ? Theme.accent : Theme.accent.opacity(0.12),
                            in: Circle()
                        )
                    Text(entry.name)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(entry.plays) 次")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .staggerAppear(index: index)
            }
            Text("按播放次数聚合")
                .font(.caption)
                .foregroundStyle(.secondary)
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

/// fix5: 发现 gets its own prominent place on the Mine page — a honeycomb
/// cluster with Apple Watch-style spring press, gentle floating bobbing,
/// symbol bounce, and haptic feedback.
struct DiscoverHoneycombSection: View {
    let onDaily: () -> Void
    let onRanking: () -> Void
    let onCollections: () -> Void
    /// Whether the ranking tile renders (provider supports playRanking).
    let showsRanking: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tapCounts: [Int: Int] = [:]

    private struct Tile {
        let title: String
        let icon: String
        let action: () -> Void
    }

    private var tiles: [Tile] {
        var list = [Tile(title: "每日推荐", icon: "calendar", action: onDaily)]
        if showsRanking {
            list.append(Tile(title: "播放排行", icon: "chart.bar.xaxis", action: onRanking))
        }
        list.append(Tile(title: "我的收藏", icon: "star.fill", action: onCollections))
        return list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("发现")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
            HStack(alignment: .top, spacing: 28) {
                ForEach(Array(tiles.enumerated()), id: \.offset) { index, tile in
                    let trigger = tapCounts[index, default: 0]
                    Button {
                        tapCounts[index, default: 0] += 1
                        tile.action()
                    } label: {
                        VStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .fill(Theme.accent.opacity(0.08))
                                    .frame(width: 68, height: 68)
                                Image(systemName: tile.icon)
                                    .font(.system(size: 28, weight: .medium))
                                    .foregroundStyle(Theme.accent)
                                    .symbolEffect(.bounce, value: trigger)
                            }
                            .frame(width: 84, height: 84)
                            .compatGlass(interactive: true, in: Circle())
                            Text(tile.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.primary)
                        }
                    }
                    .buttonStyle(HoneycombPressStyle())
                    .sensoryFeedback(.impact(weight: .medium), trigger: trigger)
                    // Hex stagger: odd tiles drop half a step, like the
                    // Watch honeycomb's offset rows.
                    .padding(.top, index % 2 == 1 ? 26 : 0)
                    .phaseAnimator([false, true]) { content, floating in
                        content.offset(y: reduceMotion ? 0 : (floating ? (index % 2 == 0 ? -3 : 3) : 0))
                    } animation: { _ in
                        .easeInOut(duration: 2.4 + Double(index) * 0.35)
                    }
                    .staggerAppear(index: index)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// Spring press for honeycomb tiles (Apple Watch tile feel): shrink to
/// 0.88 while pressed, spring back on release.
private struct HoneycombPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.88 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.62), value: configuration.isPressed)
    }
}

/// fix5: 4-week listening heatmap (28 days of real listened minutes).
/// Animated at the week-row level (4 staggered rows instead of 28 per-cell
/// modifiers) for 120Hz scroll performance.
struct ListeningHeatmapCard: View {
    /// Day key (`yyyy-MM-dd`) -> real listened seconds.
    let days: [String: TimeInterval]

    /// 4 weeks, oldest first; each week oldest day first, last cell today.
    private var weeks: [[Date]] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<4).map { weekOffset in
            (0..<7).map { dayOffset in
                let daysAgo = (3 - weekOffset) * 7 + (6 - dayOffset)
                return calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            }
        }
    }

    private func intensity(for date: Date) -> Double {
        let seconds = days[ListeningStatsStore.dayKey(for: date)] ?? 0
        if seconds <= 0 { return 0.08 }
        if seconds < 600 { return 0.3 }
        if seconds < 1800 { return 0.55 }
        if seconds < 3600 { return 0.8 }
        return 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("听歌热力")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
            VStack(spacing: 6) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { weekIndex, week in
                    HStack(spacing: 6) {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, date in
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Theme.accent.opacity(intensity(for: date)))
                                .frame(maxWidth: .infinity)
                                .frame(height: 12)
                        }
                    }
                    .staggerAppear(index: weekIndex)
                }
            }
            Text("近 4 周 · 颜色越深听得越多")
                .font(.caption)
                .foregroundStyle(.secondary)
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
