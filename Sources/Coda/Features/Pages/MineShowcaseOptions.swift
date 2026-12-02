import SwiftUI

/// fix6 展示合集（自选）: the Mine page buffet.
///
/// The user said the Mine page is too cluttered/messy and not good-looking
/// enough — and told us to put ALL the better-looking pages and animations
/// in, so she can keep a few / delete a few and arrange the layout later.
/// So this file is deliberately a buffet, not a minimal polish: eight
/// distinct, clearly-named option views, each a separate view with its own
/// numbered header (so she can say "把 3 号删掉" and we know which one).
/// Nothing here is the "chosen" design — the choice is hers next round.
///
/// Every option is a pure view over plain values (no stores, no network,
/// no palette), so the layout contract — "divide the width you are given,
/// never force your own" — is testable on macOS with NSHostingView
/// (Tests/CodaCoreTests/MineLayoutRegressionTests.swift). Same neutral
/// card fill as the rest of the Mine page (`mineCardFill`); the only
/// color is the app accent #FA2D48, never blue or purple. All data is
/// real, with the same honesty rules as fix3/fix5:
/// - weekly time is true accumulation from v0.3.3 on; the all-time total
///   is an estimate (Σ plays × duration) and is ALWAYS labeled 「估算」;
/// - the 24h clock and weekday heatmap come from the recent-500 plays
///   window (caption says so); the year heatmap / streak / month compare
///   come from the local day record (only since v0.3.3).
///
/// References (design only, no borrowed code):
/// - Autohop Stats page (MIT, https://github.com/kevinvperry/autohop):
///   the stats buffet itself — time listened, streak, listening heatmap,
///   monthly trend chart, 24-hour listening clock, This/Last periods.
/// - Bòcan Music (https://github.com/bocan/bocan-music/): hour-by-weekday
///   listening heatmap ("Listening Behaviour").
/// - Melodius (https://www.melodius.in/blog/understand-your-listening-stats):
///   ~1-year heatmap by intensity buckets (fix3 already used it).
/// - Spotify Wrapped / Apple Music Replay (see the digia.tech 2027
///   breakdown: https://www.digia.tech/post/spotify-wrapped-apple-music-replay-youtube-music-recap-year-in-review-2027/):
///   the share card is the product — a story card, not a report.
/// - Sherry's VinylTurntableView (own earlier project, style only):
///   spinning vinyl disc + tonearm feel, 24°/s while playing.
/// - iKoda (https://github.com/Ivorisnoob/iKoda): streaks + daily stats
///   (fix3 already used it).

/// Shared option header: a number + name so the user can point at an
/// option in chat ("把 2 号删掉"), plus a one-line caption saying where
/// the data comes from.
private struct OptionHeader: View {
    let number: Int
    let title: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(number) · \(title)")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
    }
}

/// Shared option card shell: same fill + radius as the other Mine cards.
private struct OptionCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(mineCardFill)
            }
    }
}

// MARK: - 1 · 24 小时时钟 (Autohop Stats "24-hour listening clock")

/// 24 spokes around a clock face: spoke length/opacity by how many of the
/// recent-500 plays happened in that hour. The center names the peak hour.
struct OptionListeningClockView: View {
    /// Exactly 24 counts, hour 0 first.
    let hourCounts: [Int]
    let peakHour: Int

    private var maxCount: Int { max(hourCounts.max() ?? 0, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionHeader(number: 1, title: "24 小时时钟", caption: "最近 500 条播放的时段分布")
            OptionCard {
                ZStack {
                    ForEach(0..<24, id: \.self) { hour in
                        let fraction = Double(hourCounts[hour]) / Double(maxCount)
                        let length = 10 + 26 * fraction
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(Theme.accent.opacity(hourCounts[hour] == 0 ? 0.10 : 0.25 + 0.75 * fraction))
                            .frame(width: 4, height: length)
                            .offset(y: -(84 - length / 2))
                            .rotationEffect(.degrees(Double(hour) * 15))
                            .staggerAppear(index: hour)
                    }
                    VStack(spacing: 2) {
                        Text("最常在")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(peakHour) 点")
                            .font(.system(size: 28, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                        Text("听歌")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    // 0 / 6 / 12 / 18 around the face.
                    Text("0").font(.caption2).foregroundStyle(.tertiary).offset(y: -98)
                    Text("6").font(.caption2).foregroundStyle(.tertiary).offset(x: 98)
                    Text("12").font(.caption2).foregroundStyle(.tertiary).offset(y: 98)
                    Text("18").font(.caption2).foregroundStyle(.tertiary).offset(x: -98)
                }
                .frame(width: 200, height: 200)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - 2 · 时段热力 (Bòcan hour-by-weekday heatmap)

/// 7 rows (Mon..Sun) × 24 columns (hour): how many of the recent-500
/// plays happened in each weekday-hour cell. Bòcan's "Listening Behaviour"
/// heatmap, own implementation.
struct OptionWeekdayHourHeatmapView: View {
    /// 7 rows × 24 columns, row 0 = Monday.
    let counts: [[Int]]

    private let weekdayLabels = ["一", "二", "三", "四", "五", "六", "日"]
    private var maxCount: Int { max(counts.flatMap { $0 }.max() ?? 0, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionHeader(number: 2, title: "时段热力", caption: "最近 500 条播放 · 行是星期，列是小时")
            OptionCard {
                VStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { row in
                        HStack(spacing: 3) {
                            Text(weekdayLabels[row])
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .frame(width: 14)
                            ForEach(0..<24, id: \.self) { col in
                                let fraction = Double(counts[row][col]) / Double(maxCount)
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(Theme.accent.opacity(counts[row][col] == 0 ? 0.08 : 0.25 + 0.75 * fraction))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 10)
                            }
                        }
                        .staggerAppear(index: row)
                    }
                    HStack {
                        Text("凌晨")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Spacer()
                        Text("中午")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Spacer()
                        Text("深夜")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.leading, 17)
                }
            }
        }
    }
}

// MARK: - 3 · 全年热力 (Melodius ~1-year heatmap)

/// 26 weeks × 7 days of real listened minutes from the local day map,
/// intensity buckets in the accent red (Melodius model). The 4-week card
/// (fix5) stays; this one is the long view.
struct OptionYearHeatmapView: View {
    /// Day key (`yyyy-MM-dd`) -> real listened seconds.
    let days: [String: TimeInterval]

    /// 26 weeks, oldest first; each week oldest day first, last cell today.
    private var weeks: [[Date]] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<26).map { weekOffset in
            (0..<7).map { dayOffset in
                let daysAgo = (25 - weekOffset) * 7 + (6 - dayOffset)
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
        VStack(alignment: .leading, spacing: 12) {
            OptionHeader(number: 3, title: "全年热力", caption: "近 26 周 · 自本次更新起累计")
            OptionCard {
                VStack(spacing: 4) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { weekIndex, week in
                        HStack(spacing: 4) {
                            ForEach(Array(week.enumerated()), id: \.offset) { dayIndex, date in
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(Theme.accent.opacity(intensity(for: date)))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 9)
                                    .staggerAppear(index: weekIndex * 7 + dayIndex)
                            }
                        }
                    }
                    Text("颜色越深听得越多 · 空白是还没攒到那天")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

// MARK: - 4 · 本周 Top 5 卡片 (Wrapped-style cover carousel)

/// The week's Top 5 as a horizontal carousel of big cover cards with rank
/// numbers — the Wrapped "collect the object" model, not a report table.
struct OptionTopSongsCarouselView: View {
    let records: [PlayRecordItem]
    let onOpenRanking: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionHeader(number: 4, title: "本周 Top 5 · 卡片", caption: "本周常听前五首 · 横着滑")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(records.enumerated()), id: \.element.song.id) { index, record in
                        Button(action: onOpenRanking) {
                            VStack(alignment: .leading, spacing: 8) {
                                ZStack(alignment: .topLeading) {
                                    CachedAsyncImage(url: record.song.album.picUrl?.resizedImageURL(440), animated: false)
                                        .frame(width: 200, height: 200)
                                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    Text("\(index + 1)")
                                        .font(.system(size: 28, weight: .black))
                                        .foregroundStyle(.white)
                                        .shadow(color: .black.opacity(0.45), radius: 6, x: 0, y: 2)
                                        .padding(12)
                                }
                                Text(record.song.name)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(record.song.artistNames)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Text("\(record.playCount) 次")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.accent)
                            }
                            .frame(width: 200)
                        }
                        .buttonStyle(.plain)
                        .staggerAppear(index: index)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

// MARK: - 5 · 连续打卡 (iKoda / Autohop streak)

/// Big flame + streak days + the last 30 days as dots (filled = listened
/// ≥ 1 minute that day). Same ≥60s/day rule as the hero streak.
struct OptionStreakCalendarView: View {
    /// Day key (`yyyy-MM-dd`) -> real listened seconds.
    let days: [String: TimeInterval]
    let streakDays: Int

    private var last30Days: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<30).map { calendar.date(byAdding: .day, value: -(29 - $0), to: today) ?? today }
    }

    private func listened(on date: Date) -> Bool {
        (days[ListeningStatsStore.dayKey(for: date)] ?? 0) >= 60
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionHeader(number: 5, title: "连续打卡", caption: "每天听满 1 分钟即打卡 · 近 30 天")
            OptionCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("连续 \(streakDays) 天")
                                .font(.system(size: 28, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                            Text(streakDays >= 1 ? "别断，明天继续" : "今天听满 1 分钟就开张")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 10), spacing: 8) {
                        ForEach(Array(last30Days.enumerated()), id: \.offset) { index, date in
                            Circle()
                                .fill(listened(on: date) ? Theme.accent : Theme.accent.opacity(0.12))
                                .frame(width: 12, height: 12)
                                .staggerAppear(index: index)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 6 · 本月 vs 上月 (Autohop This/Last bar)

/// This month vs last month, real accumulated minutes from the local day
/// record, as two bars + a delta pill. Autohop's This/Last idea.
struct OptionMonthCompareView: View {
    let thisMonthSeconds: TimeInterval
    let lastMonthSeconds: TimeInterval

    private var maxSeconds: TimeInterval { max(thisMonthSeconds, lastMonthSeconds, 1) }

    private var deltaText: String? {
        guard lastMonthSeconds > 0 else { return nil }
        let delta = (thisMonthSeconds - lastMonthSeconds) / lastMonthSeconds
        if delta >= 0 { return "比上月 +\(Int((delta * 100).rounded()))%" }
        return "比上月 \(Int((delta * 100).rounded()))%"
    }

    private func minutes(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total) 分钟" }
        let minutes = total / 60
        if minutes < 60 { return "\(minutes) 分钟" }
        return "\(minutes / 60) 小时 \(minutes % 60) 分钟"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionHeader(number: 6, title: "本月 vs 上月", caption: "真实累计 · 自本次更新起")
            OptionCard {
                VStack(alignment: .leading, spacing: 14) {
                    monthRow(label: "本月", seconds: thisMonthSeconds, filled: true)
                    monthRow(label: "上月", seconds: lastMonthSeconds, filled: false)
                    if let deltaText {
                        Text(deltaText)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                }
            }
        }
    }

    private func monthRow(label: String, seconds: TimeInterval, filled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(minutes(seconds))
                    .font(.system(size: 17, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            GeometryReader { proxy in
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Theme.accent.opacity(filled ? 1 : 0.35))
                    .frame(width: max(8, proxy.size.width * CGFloat(seconds / maxSeconds)), height: 10)
            }
            .frame(height: 10)
        }
    }
}

// MARK: - 7 · 本周最爱 · 黑胶 (Sherry VinylTurntableView, style only)

/// The week's Top 1 as a spinning vinyl disc: black disc, groove rings,
/// the cover in the center, slow continuous spin (24°/s while playing is
/// Sherry's rate — here a steady 16s turn). Stops under Reduce Motion.
struct OptionVinylTopSongView: View {
    let record: PlayRecordItem
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionHeader(number: 7, title: "本周最爱 · 黑胶", caption: "本周听得最多的那首 · 转起来")
            OptionCard {
                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color.black)
                            .frame(width: 220, height: 220)
                        ForEach([92, 72, 52], id: \.self) { diameter in
                            Circle()
                                .stroke(Color.white.opacity(0.14), lineWidth: 1)
                                .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                        }
                        CachedAsyncImage(url: record.song.album.picUrl?.resizedImageURL(176), animated: false)
                            .frame(width: 84, height: 84)
                            .clipShape(Circle())
                        Circle()
                            .fill(Color.white)
                            .frame(width: 10, height: 10)
                    }
                    .rotationEffect(.degrees(spinning ? 360 : 0))
                    .animation(spinning ? .linear(duration: 16).repeatForever(autoreverses: false) : .default, value: spinning)
                    .onAppear {
                        guard !reduceMotion else { return }
                        spinning = true
                    }
                    VStack(spacing: 2) {
                        Text(record.song.name)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("\(record.song.artistNames) · \(record.playCount) 次")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - 8 · 本周回顾卡 (Spotify Wrapped / Apple Music Replay card)

/// A Wrapped-style share card, not a report table: accent gradient,
/// the week's big number, the all-time estimate (labeled 估算）, and the
/// Top-1 song + artist. The digia.tech Wrapped breakdown puts it plainly:
/// the share card is the product.
struct OptionWrappedReportView: View {
    let weekDurationText: String
    /// Formatted all-time estimate, or nil when there is nothing to estimate.
    let totalDurationText: String?
    let topSongName: String
    let topArtistName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionHeader(number: 8, title: "本周回顾卡", caption: "一张能发出去的卡 · 不是报表")
            VStack(alignment: .leading, spacing: 12) {
                Text("本周听歌报告")
                    .font(.system(size: 13, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.85))
                Text(weekDurationText)
                    .font(.system(size: 44, weight: .black))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("本周实际收听 · 自本次更新起累计")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                if let totalDurationText {
                    Divider()
                        .background(Color.white.opacity(0.35))
                    HStack(spacing: 6) {
                        Text("总共 \(totalDurationText)")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("估算")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.25), in: Capsule())
                    }
                }
                if !topSongName.isEmpty {
                    Text("最爱单曲 · \(topSongName)")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                if !topArtistName.isEmpty {
                    Text("最爱歌手 · \(topArtistName)")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
            }
            .padding(20)
            .background {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Theme.accentGradient)
            }
        }
    }
}
