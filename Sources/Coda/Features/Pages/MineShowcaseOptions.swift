import SwiftUI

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
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(Color.primary.opacity(0.06), lineWidth: 1)
            }
    }
}

// MARK: - 1 · 24 小时时钟 (Autohop Stats "24-hour listening clock")

/// 24 spokes around a clock face: spokes spring outward clockwise from the
/// center, a gentle radar sweep circles the dial, and tapping any spoke
/// inspects that hour's count in the center.
struct OptionListeningClockView: View {
    /// Exactly 24 counts, hour 0 first.
    let hourCounts: [Int]
    let peakHour: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spokesAppeared = false
    @State private var radarSpinning = false
    @State private var selectedHour: Int?

    private var maxCount: Int { max(hourCounts.max() ?? 0, 1) }
    private var displayedHour: Int { selectedHour ?? peakHour }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionHeader(number: 1, title: "24 小时时钟", caption: "最近 500 条播放的时段分布 · 点击辐条查看")
            OptionCard {
                ZStack {
                    if !reduceMotion {
                        Circle()
                            .fill(
                                AngularGradient(
                                    colors: [.clear, Theme.accent.opacity(0.08), .clear],
                                    center: .center
                                )
                            )
                            .frame(width: 176, height: 176)
                            .rotationEffect(.degrees(radarSpinning ? 360 : 0))
                            .animation(.linear(duration: 12).repeatForever(autoreverses: false), value: radarSpinning)
                    }
                    Circle()
                        .stroke(Theme.accent.opacity(0.10), lineWidth: 1)
                        .frame(width: 112, height: 112)
                    ForEach(0..<24, id: \.self) { hour in
                        let count = hour < hourCounts.count ? hourCounts[hour] : 0
                        let fraction = Double(count) / Double(maxCount)
                        let length = 10 + 26 * fraction
                        let isHighlighted = displayedHour == hour
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(
                                Theme.accent.opacity(
                                    isHighlighted
                                        ? 1.0
                                        : (count == 0 ? 0.12 : 0.25 + 0.72 * fraction)
                                )
                            )
                            .frame(width: isHighlighted ? 5.5 : 4, height: length)
                            .scaleEffect(y: spokesAppeared ? 1.0 : 0.1, anchor: .bottom)
                            .offset(y: -(84 - length / 2))
                            .rotationEffect(.degrees(Double(hour) * 15))
                            .animation(
                                reduceMotion
                                    ? nil
                                    : .spring(response: 0.45, dampingFraction: 0.75)
                                        .delay(Double(hour) * 0.022),
                                value: spokesAppeared
                            )
                            .animation(reduceMotion ? nil : AppAnimation.snappy, value: selectedHour)
                            .contentShape(Rectangle().size(width: 14, height: 50))
                            .onTapGesture {
                                withAnimation(AppAnimation.snappy) {
                                    selectedHour = (selectedHour == hour) ? nil : hour
                                }
                            }
                    }
                    VStack(spacing: 2) {
                        Text(selectedHour == nil ? "最常在" : "该时段")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(displayedHour) 点")
                            .font(.system(size: 28, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(.primary)
                        Text(selectedHour == nil ? "听歌" : "\(displayedHour < hourCounts.count ? hourCounts[displayedHour] : 0) 次")
                            .font(.caption)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(selectedHour == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.accent))
                    }
                    // 0 / 6 / 12 / 18 around the face.
                    Text("0").font(.caption2).foregroundStyle(.tertiary).offset(y: -98)
                    Text("6").font(.caption2).foregroundStyle(.tertiary).offset(x: 98)
                    Text("12").font(.caption2).foregroundStyle(.tertiary).offset(y: 98)
                    Text("18").font(.caption2).foregroundStyle(.tertiary).offset(x: -98)
                }
                .frame(width: 200, height: 200)
                .frame(maxWidth: .infinity)
                .sensoryFeedback(.selection, trigger: selectedHour)
                .onAppear {
                    DispatchQueue.main.async {
                        spokesAppeared = true
                        if !reduceMotion { radarSpinning = true }
                    }
                }
            }
        }
    }
}

// MARK: - 2 · 时段热力 (Bòcan hour-by-weekday heatmap)

/// 7 rows (Mon..Sun) × 24 columns (hour): how many of the recent-500
/// plays happened in each weekday-hour cell.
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

/// 26 weeks × 7 days of real listened minutes from the local day map.
/// Animated at the week-row level (26 rows instead of 182 per-cell
/// modifiers) for smooth 120Hz scrolling.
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
                            ForEach(Array(week.enumerated()), id: \.offset) { _, date in
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(Theme.accent.opacity(intensity(for: date)))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 9)
                            }
                        }
                        .staggerAppear(index: min(weekIndex, 10))
                    }
                    Text("颜色越深听得越多 · 空白是还没攒到那天")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 2)
                }
            }
        }
    }
}

// MARK: - 4 · 本周 Top 5 卡片 (Wrapped-style 3D cover-flow carousel)

/// The week's Top 5 as a snap-aligned 3D cover-flow carousel: cards tilt
/// and scale smoothly as they glide past the center using `.scrollTransition`.
struct OptionTopSongsCarouselView: View {
    let records: [PlayRecordItem]
    let onOpenRanking: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionHeader(number: 4, title: "本周 Top 5 · 卡片", caption: "本周常听前五首 · 横着滑")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(Array(records.enumerated()), id: \.element.song.id) { index, record in
                        Button(action: onOpenRanking) {
                            VStack(alignment: .leading, spacing: 8) {
                                ZStack(alignment: .topLeading) {
                                    CachedAsyncImage(url: record.song.album.picUrl?.resizedImageURL(440), animated: false)
                                        .frame(width: 200, height: 200)
                                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                        .shadow(color: .black.opacity(0.14), radius: 10, x: 0, y: 6)
                                    Text("#\(index + 1)")
                                        .font(.system(size: 16, weight: .black))
                                        .monospacedDigit()
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(
                                            (index == 0 ? Theme.accent : Color.black.opacity(0.55)),
                                            in: Capsule()
                                        )
                                        .padding(10)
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
                                    .font(.caption.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.accent)
                            }
                            .frame(width: 200)
                        }
                        .buttonStyle(.interactiveCard)
                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                            content
                                .scaleEffect(reduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.91))
                                .opacity(phase.isIdentity ? 1.0 : 0.72)
                                .rotation3DEffect(
                                    reduceMotion ? .zero : .degrees(phase.value * -8),
                                    axis: (x: 0, y: 1, z: 0),
                                    perspective: 0.6
                                )
                        }
                        .staggerAppear(index: index)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }
}

// MARK: - 5 · 连续打卡 (iKoda / Autohop streak)

/// Big pulsing flame + streak days + the last 30 days as wave-lit dots.
struct OptionStreakCalendarView: View {
    /// Day key (`yyyy-MM-dd`) -> real listened seconds.
    let days: [String: TimeInterval]
    let streakDays: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dotsAppeared = false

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
                            .symbolEffect(.pulse, options: .repeating, isActive: streakDays > 0 && !reduceMotion)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("连续 \(streakDays) 天")
                                .font(.system(size: 28, weight: .bold))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(.primary)
                            Text(streakDays >= 1 ? "别断，明天继续" : "今天听满 1 分钟就开张")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 10), spacing: 8) {
                        ForEach(Array(last30Days.enumerated()), id: \.offset) { index, date in
                            let active = listened(on: date)
                            Circle()
                                .fill(active ? Theme.accent : Theme.accent.opacity(0.12))
                                .frame(width: 12, height: 12)
                                .scaleEffect(dotsAppeared ? 1.0 : 0.2)
                                .opacity(dotsAppeared ? 1.0 : 0.0)
                                .animation(
                                    reduceMotion
                                        ? nil
                                        : .spring(response: 0.4, dampingFraction: 0.65)
                                            .delay(Double(index) * 0.015),
                                    value: dotsAppeared
                                )
                        }
                    }
                    .onAppear {
                        DispatchQueue.main.async { dotsAppeared = true }
                    }
                }
            }
        }
    }
}

// MARK: - 6 · 本月 vs 上月 (Autohop This/Last bar)

/// This month vs last month, real accumulated minutes from the local day
/// record, with spring-animated bar widths and a delta pill.
struct OptionMonthCompareView: View {
    let thisMonthSeconds: TimeInterval
    let lastMonthSeconds: TimeInterval

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var barsAppeared = false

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
                    monthRow(label: "本月", seconds: thisMonthSeconds, filled: true, delay: 0)
                    monthRow(label: "上月", seconds: lastMonthSeconds, filled: false, delay: 0.1)
                    if let deltaText {
                        Text(deltaText)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                }
                .onAppear {
                    DispatchQueue.main.async { barsAppeared = true }
                }
            }
        }
    }

    private func monthRow(label: String, seconds: TimeInterval, filled: Bool, delay: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(minutes(seconds))
                    .font(.system(size: 17, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
            }
            GeometryReader { proxy in
                let targetWidth = max(8, proxy.size.width * CGFloat(seconds / maxSeconds))
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Theme.accent.opacity(filled ? 1 : 0.35))
                    .frame(width: barsAppeared ? targetWidth : 8, height: 10)
                    .animation(
                        reduceMotion
                            ? nil
                            : .spring(response: 0.7, dampingFraction: 0.8).delay(delay),
                        value: barsAppeared
                    )
            }
            .frame(height: 10)
        }
    }
}

// MARK: - 7 · 本周最爱 · 黑胶 (Interactive Vinyl Turntable)

/// Interactive vinyl turntable: glossy groove disc, animated tonearm that
/// swings onto the record while spinning, tap to pause/resume spin with
/// haptic feedback, and gentle floating music notes.
struct OptionVinylTopSongView: View {
    let record: PlayRecordItem
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false
    @State private var isPaused = false
    @State private var tapTrigger = 0

    private var isActiveSpinning: Bool {
        spinning && !isPaused && !reduceMotion
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionHeader(number: 7, title: "本周最爱 · 黑胶", caption: "本周听得最多的那首 · 点击唱片暂停/转动")
            OptionCard {
                VStack(spacing: 14) {
                    ZStack {
                        // Subtle floating notes when spinning
                        if isActiveSpinning {
                            floatingNotes
                        }
                        // Vinyl disc
                        ZStack {
                            Circle()
                                .fill(
                                    AngularGradient(
                                        colors: [
                                            Color(white: 0.08),
                                            Color(white: 0.18),
                                            Color(white: 0.06),
                                            Color(white: 0.16),
                                            Color(white: 0.08),
                                        ],
                                        center: .center
                                    )
                                )
                                .frame(width: 220, height: 220)
                                .shadow(color: .black.opacity(0.28), radius: 14, x: 0, y: 8)
                            ForEach([196, 174, 152, 130, 108], id: \.self) { diameter in
                                Circle()
                                    .stroke(Color.white.opacity(0.10), lineWidth: 0.8)
                                    .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                            }
                            Circle()
                                .stroke(Theme.accent.opacity(0.45), lineWidth: 2)
                                .frame(width: 90, height: 90)
                            CachedAsyncImage(url: record.song.album.picUrl?.resizedImageURL(176), animated: false)
                                .frame(width: 84, height: 84)
                                .clipShape(Circle())
                            Circle()
                                .fill(Color.white)
                                .frame(width: 10, height: 10)
                                .shadow(color: .black.opacity(0.4), radius: 2)
                        }
                        .rotationEffect(.degrees(isActiveSpinning ? 360 : 0))
                        .animation(
                            isActiveSpinning
                                ? .linear(duration: 14).repeatForever(autoreverses: false)
                                : .easeOut(duration: 0.45),
                            value: isActiveSpinning
                        )

                        // Tonearm (top-right pivot)
                        tonearm
                            .offset(x: 84, y: -76)
                            .rotationEffect(.degrees(isActiveSpinning ? 22 : -4), anchor: .topTrailing)
                            .animation(
                                reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.72),
                                value: isActiveSpinning
                            )
                    }
                    .frame(width: 240, height: 228)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        tapTrigger += 1
                        isPaused.toggle()
                    }
                    .sensoryFeedback(.impact(weight: .light), trigger: tapTrigger)
                    .onAppear {
                        guard !reduceMotion else { return }
                        DispatchQueue.main.async { spinning = true }
                    }

                    VStack(spacing: 3) {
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

    private var tonearm: some View {
        ZStack(alignment: .topTrailing) {
            // Pivot base
            Circle()
                .fill(Color(white: 0.75))
                .frame(width: 18, height: 18)
                .overlay(Circle().stroke(Color.black.opacity(0.2), lineWidth: 1))
            // Arm rod + headshell
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.85), Color(white: 0.55)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 4, height: 82)
                .offset(x: -7, y: 8)
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Theme.accent)
                .frame(width: 8, height: 14)
                .offset(x: -5, y: 82)
        }
        .shadow(color: .black.opacity(0.25), radius: 3, x: 0, y: 2)
        .allowsHitTesting(false)
    }

    private var floatingNotes: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { idx in
                Image(systemName: idx % 2 == 0 ? "music.note" : "music.quarternote.3")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent.opacity(0.7))
                    .phaseAnimator([false, true]) { content, risen in
                        content
                            .offset(
                                x: CGFloat([-86, 92, -72][idx]) + (risen ? CGFloat(idx - 1) * 8 : 0),
                                y: risen ? -96 : -30
                            )
                            .opacity(risen ? 0 : 0.75)
                            .scaleEffect(risen ? 1.15 : 0.7)
                    } animation: { _ in
                        .easeOut(duration: 2.6 + Double(idx) * 0.6)
                    }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 8 · 本周回顾卡 (Spotify Wrapped / Apple Music Replay card)

/// A Wrapped-style share card with a drifting dual-orb accent background
/// (Ema red / deep red only) and a diagonal shimmer sweep.
struct OptionWrappedReportView: View {
    let weekDurationText: String
    /// Formatted all-time estimate, or nil when there is nothing to estimate.
    let totalDurationText: String?
    let topSongName: String
    let topArtistName: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionHeader(number: 8, title: "本周回顾卡", caption: "一张能发出去的卡 · 不是报表")
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("本周听歌报告")
                        .font(.system(size: 13, weight: .bold))
                        .tracking(2)
                        .foregroundStyle(.white.opacity(0.88))
                    Spacer()
                    Image(systemName: "waveform")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !reduceMotion)
                }
                Text(weekDurationText)
                    .font(.system(size: 44, weight: .black))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("本周实际收听 · 自本次更新起累计")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.82))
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
                ZStack {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(Theme.accentGradient)
                    if !reduceMotion {
                        wrappedAuraOrbs
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
            .shimmerSweep(duration: 4.0)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: Theme.accent.opacity(0.25), radius: 14, x: 0, y: 8)
        }
    }

    private var wrappedAuraOrbs: some View {
        PhaseAnimator([false, true]) { drifted in
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.18))
                    .frame(width: 180, height: 180)
                    .blur(radius: 36)
                    .offset(x: drifted ? 110 : -80, y: drifted ? -60 : 50)
                Circle()
                    .fill(Theme.accentDeep.opacity(0.55))
                    .frame(width: 200, height: 200)
                    .blur(radius: 42)
                    .offset(x: drifted ? -90 : 90, y: drifted ? 70 : -40)
            }
        } animation: { _ in
            .easeInOut(duration: 5.5)
        }
        .allowsHitTesting(false)
    }
}
