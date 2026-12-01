import SwiftUI

/// Card fill for the Mine showcase cards: opaque secondary system
/// background on iOS, where these views actually render (it reads against
/// the system-background page). `Color(.secondarySystemBackground)` does
/// not resolve under the macOS Swift build (see 4537f07), so macOS — where
/// these views only exist for layout tests — uses the same cross-platform
/// equivalent that fix already established.
private var mineCardFill: Color {
    #if os(iOS)
    Color(uiColor: .secondarySystemBackground)
    #else
    Color.primary.opacity(0.04)
    #endif
}

/// The Mine page's showcase pieces as pure views (fix4).
///
/// Why extracted: the 0.3.2/0.3.3 Mine page laid its content out ~735pt wide
/// on a 402pt phone — bars 89pt instead of ~43pt, the stats card and the
/// avatar centered at ~258-371pt instead of 201pt, left-aligned text
/// starting off-screen. The page-level cause was the ZStack-sibling
/// background (see MineView.swift); the amplifier was this showcase, whose
/// seven flexible bars divide whatever width they are proposed. These views
/// take plain values only (no stores, no network, no palette), so the layout
/// contract — "divide the width you are given, never force your own" — is
/// testable on macOS with NSHostingView
/// (Tests/CodaCoreTests/MineLayoutRegressionTests.swift).
///
/// Neutral by design: plain `secondarySystemBackground` cards on the system
/// background. No avatar/cover tint anywhere on this page (the Top-1 cover
/// tint could be any color, including blue — the user asked why the page
/// was blue, so the tint is gone, not re-tuned). The only color is the app
/// accent #FA2D48 (ring, bars, flame), never blue or purple.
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
    }

    private func statCell(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(value)
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

/// Seven daily bars (iKoda "today + week" model, Melodius intensity
/// buckets): counts per day, accent opacity by intensity. The bars are
/// flexible (`maxWidth: .infinity`) on purpose — they must divide the card
/// width they are given. They must never receive an unbounded proposal:
/// on the 0.3.3 screenshot they divided ~671pt and rendered 89pt each.
struct WeekBarStrip: View {
    /// Exactly 7 counts, oldest first.
    let counts: [Int]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(counts.enumerated()), id: \.offset) { index, count in
                    let maxCount = max(counts.max() ?? 0, 1)
                    let fraction = Double(count) / Double(maxCount)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Theme.accent.opacity(count == 0 ? 0.12 : 0.35 + 0.65 * fraction))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(6, 36 * fraction))
                        .staggerAppear(index: index)
                }
            }
            .frame(height: 36)
            Text("最近 7 天播放 · 基于最近 500 条记录")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// The listening hero card: this week's true listening time + goal ring,
/// streak, the 7-day strip, and the estimated all-time total.
///
/// All numbers arrive pre-computed (MineView owns the stores and the
/// animation state); the card only lays them out. `weekDurationText` is the
/// already-formatted true week time; `estimatedAllTimeText` is the formatted
/// all-time estimate or nil — it is shown ONLY with the "估算" label and the
/// footnote saying skips inflate it (Melodius rule: real listening time is
/// actual milliseconds played, never a duration sum presented as truth).
struct ListeningHeroCard: View {
    let weekDurationText: String
    /// 0...1 against the 7-hour weekly goal.
    let ringProgress: Double
    let streakDays: Int
    let last7DayCounts: [Int]
    /// Formatted all-time estimate, or nil when there is nothing to estimate.
    let estimatedAllTimeText: String?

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
                            .stroke(Theme.accent.opacity(0.15), lineWidth: 7)
                        Circle()
                            .trim(from: 0, to: ringProgress)
                            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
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
            if streakDays >= 1 {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(Theme.accent)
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
            if let estimatedAllTimeText {
                Text("全部播放约 \(estimatedAllTimeText)（估算）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("按播放次数 × 歌曲时长估算，切歌、跳过会高估，仅供参考。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(mineCardFill)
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
                        CachedAsyncImage(url: record.song.album.picUrl?.resizedImageURL(88), animated: false)
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .staggerAppear(index: index)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(mineCardFill)
        }
    }
}

/// Top artists by play count this week (aggregated from the ranking).
/// The caption says the aggregation basis; counts and durations are never
/// mixed (Melodius rule).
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
                        .font(.system(size: 15, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.accent)
                        .frame(width: 24)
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
    }
}
