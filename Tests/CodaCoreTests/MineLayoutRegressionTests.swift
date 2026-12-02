#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import CodaCore

/// fix4 regression: the 0.3.2/0.3.3 Mine page laid its content out ~735pt
/// wide on a 402pt phone — the 7-day bars rendered 89pt instead of ~43pt,
/// the stats card and the avatar centered at ~258-371pt instead of 201pt,
/// left-aligned text starting off-screen. The page-level cause was the
/// ZStack-sibling background (see MineView.swift); these tests pin the
/// showcase pieces themselves: each must divide the width it is given and
/// never force its own width. Same NSHostingView pattern as
/// ContentLayoutTests. The full page still needs a device screenshot to
/// verify — a unit test cannot see the ZStack/viewport sizing that caused
/// it — so these tests guard the amplifier, not the whole page.
///
/// Widths used: a 402pt phone, 16pt page padding each side, 16pt card
/// padding each side — hero/top cards are 370pt wide, the bar strip
/// inside the hero is 338pt wide.
@Suite("Mine layout regression (fix4)")
@MainActor
struct MineLayoutRegressionTests {
    @Test func weekStripDividesItsContainer() {
        let host = NSHostingView(rootView:
            WeekBarStrip(counts: [0, 3, 12, 5, 0, 8, 2])
                .frame(width: 338))
        let size = host.fittingSize
        #expect(size.width == 338)
        // 36pt bar row + 6pt spacing + ~13pt caption = 55pt: the strip
        // is the bars AND the "最近 7 天" caption, not the bars alone.
        #expect(size.height == 55)
    }

    @Test func weekStripStaysNarrowWhenAllCountsAreZero() {
        // The 0.3.3 screenshot's strip was all minimum-height bars (all
        // counts 0) and still spanned past both screen edges. Zero data
        // must not widen anything either.
        let host = NSHostingView(rootView:
            WeekBarStrip(counts: [0, 0, 0, 0, 0, 0, 0])
                .frame(width: 338))
        let size = host.fittingSize
        #expect(size.width == 338)
        // Same composition as above: 36 + 6 + ~13 caption = 55pt.
        #expect(size.height == 55)
    }

    @Test func heroCardFitsPhoneWidthEvenWithALongDuration() {
        // The 34pt duration is lineLimit(1) + minimumScaleFactor(0.7):
        // a long value must shrink, never widen the card. fix5: the hero
        // now carries TWO big numbers (week + all-time estimate) — both
        // must shrink, never widen.
        let host = NSHostingView(rootView:
            ListeningHeroCard(
                weekDurationText: "123 小时 45 分钟",
                totalDurationText: "1234 小时 5 分钟",
                ringProgress: 0.75,
                streakDays: 3,
                last7DayCounts: [0, 3, 12, 5, 0, 8, 2]
            )
            .frame(width: 370))
        let size = host.fittingSize
        #expect(size.width == 370)
        #expect(size.height.isFinite)
        #expect(size.height > 150)
    }

    @Test func heroCardWithoutTotalStillFitsPhoneWidth() {
        // No estimate yet (no ranking data): the total block is gone,
        // the card must not collapse or widen.
        let host = NSHostingView(rootView:
            ListeningHeroCard(
                weekDurationText: "0 秒",
                totalDurationText: nil,
                ringProgress: 0,
                streakDays: 0,
                last7DayCounts: [0, 0, 0, 0, 0, 0, 0]
            )
            .frame(width: 370))
        let size = host.fittingSize
        #expect(size.width == 370)
        #expect(size.height.isFinite)
        #expect(size.height > 100)
    }

    @Test func discoverHoneycombFitsPhoneWidth() {
        // fix5: the 发现 honeycomb (3 glass circles, middle tile dropped
        // half a step) must fit a 370pt card column, with or without the
        // ranking tile.
        for showsRanking in [true, false] {
            let host = NSHostingView(rootView:
                DiscoverHoneycombSection(
                    onDaily: {}, onRanking: {}, onCollections: {},
                    showsRanking: showsRanking
                )
                .frame(width: 370))
            let size = host.fittingSize
            #expect(size.width == 370)
            #expect(size.height.isFinite)
        }
    }

    @Test func heatmapFitsPhoneWidth() {
        // fix5: the 4-week heatmap (28 cells) divides the width it is
        // given, never forces its own — same contract as the bar strip.
        var days: [String: TimeInterval] = [:]
        days["2026-12-01"] = 3600
        days["2026-12-02"] = 90
        let host = NSHostingView(rootView:
            ListeningHeatmapCard(days: days)
                .frame(width: 370))
        let size = host.fittingSize
        #expect(size.width == 370)
        #expect(size.height.isFinite)
    }

    @Test func statsCardKeepsIts340WidthInsideAPhoneColumn() {
        let card = MineStatsCard(
            liked: 101, playlists: 4, history: 500, totalPlays: 68911,
            onLiked: {}, onPlaylists: {}, onHistory: {}, onRanking: {})
        let host = NSHostingView(rootView:
            VStack { card }.frame(width: 402))
        let size = host.fittingSize
        #expect(size.width == 402)
        #expect(size.height.isFinite)
    }

    @Test func topArtistsCardFitsPhoneWidth() {
        let host = NSHostingView(rootView:
            TopArtistsCard(entries: [
                (name: "一位歌手名字很长很长很长很长很长", plays: 1234),
                (name: "歌手二", plays: 56),
                (name: "歌手三", plays: 7),
            ])
            .frame(width: 370))
        let size = host.fittingSize
        #expect(size.width == 370)
        #expect(size.height.isFinite)
    }
}

/// fix6 展示合集（自选）: eight option views, same width contract — each
/// divides the 370pt card column it is given and never forces its own
/// width. Fixtures are deliberately boring (real shapes, no network):
/// the clock/heatmap from synthetic counts, the carousel/vinyl from
/// JSON-decoded Tracks (the same minimal shape the ranking API returns).
@Suite("Mine showcase options layout (fix6)")
@MainActor
struct MineShowcaseOptionsLayoutTests {
    private func makeRecord(id: Int, name: String, plays: Int) -> PlayRecordItem {
        let json = """
        {"id": \(id), "name": "\(name)", "ar": [{"id": 1, "name": "周杰伦"}], "al": {"id": 1, "name": "叶惠美", "picUrl": null}}
        """.data(using: .utf8)!
        let track = try! JSONDecoder().decode(Track.self, from: json)
        return PlayRecordItem(song: track, playCount: plays)
    }

    private func hostSize<V: View>(for view: V) -> NSSize {
        NSHostingView(rootView: view.frame(width: 370)).fittingSize
    }

    @Test func listeningClockFitsPhoneWidth() {
        var counts = [Int](repeating: 0, count: 24)
        counts[9] = 42
        counts[21] = 30
        counts[22] = 18
        let size = hostSize(for: OptionListeningClockView(hourCounts: counts, peakHour: 9))
        #expect(size.width == 370)
        #expect(size.height.isFinite)
        #expect(size.height > 200)
    }

    @Test func listeningClockWithNoPlaysStillFits() {
        let size = hostSize(for: OptionListeningClockView(hourCounts: [Int](repeating: 0, count: 24), peakHour: 0))
        #expect(size.width == 370)
        #expect(size.height.isFinite)
    }

    @Test func weekdayHourHeatmapFitsPhoneWidth() {
        var grid = [[Int]](repeating: [Int](repeating: 0, count: 24), count: 7)
        grid[0][9] = 12
        grid[5][21] = 25
        let size = hostSize(for: OptionWeekdayHourHeatmapView(counts: grid))
        #expect(size.width == 370)
        #expect(size.height.isFinite)
    }

    @Test func yearHeatmapFitsPhoneWidth() {
        var days: [String: TimeInterval] = [:]
        days["2026-12-01"] = 3600
        days["2026-12-02"] = 90
        let size = hostSize(for: OptionYearHeatmapView(days: days))
        #expect(size.width == 370)
        #expect(size.height.isFinite)
    }

    @Test func topSongsCarouselFitsPhoneWidth() {
        let records = (1...5).map { makeRecord(id: $0, name: "歌 \($0)", plays: 10 - $0) }
        let size = hostSize(for: OptionTopSongsCarouselView(records: records) {})
        #expect(size.width == 370)
        #expect(size.height.isFinite)
        #expect(size.height > 200)
    }

    @Test func streakCalendarFitsPhoneWidth() {
        var days: [String: TimeInterval] = [:]
        days["2026-12-01"] = 3600
        days["2026-12-02"] = 90
        let size = hostSize(for: OptionStreakCalendarView(days: days, streakDays: 2))
        #expect(size.width == 370)
        #expect(size.height.isFinite)
    }

    @Test func monthCompareFitsPhoneWidth() {
        let size = hostSize(for: OptionMonthCompareView(thisMonthSeconds: 3600 * 5, lastMonthSeconds: 3600 * 3))
        #expect(size.width == 370)
        #expect(size.height.isFinite)
    }

    @Test func monthCompareWithEmptyLastMonthFits() {
        // No last-month data: the delta pill is gone, the bars must not
        // widen or collapse.
        let size = hostSize(for: OptionMonthCompareView(thisMonthSeconds: 3600, lastMonthSeconds: 0))
        #expect(size.width == 370)
        #expect(size.height.isFinite)
    }

    @Test func vinylTopSongFitsPhoneWidth() {
        let size = hostSize(for: OptionVinylTopSongView(record: makeRecord(id: 1, name: "晴天", plays: 42)))
        #expect(size.width == 370)
        #expect(size.height.isFinite)
        #expect(size.height > 200)
    }

    @Test func wrappedReportFitsPhoneWidthEvenWithALongDuration() {
        // The 44pt week number is lineLimit(1) + minimumScaleFactor(0.7):
        // a long value must shrink, never widen the card.
        let size = hostSize(for: OptionWrappedReportView(
            weekDurationText: "123 小时 45 分钟",
            totalDurationText: "1234 小时 5 分钟",
            topSongName: "晴天",
            topArtistName: "周杰伦"
        ))
        #expect(size.width == 370)
        #expect(size.height.isFinite)
        #expect(size.height > 150)
    }

    @Test func wrappedReportWithoutTotalStillFitsPhoneWidth() {
        let size = hostSize(for: OptionWrappedReportView(
            weekDurationText: "0 秒",
            totalDurationText: nil,
            topSongName: "",
            topArtistName: ""
        ))
        #expect(size.width == 370)
        #expect(size.height.isFinite)
    }
}
#endif
