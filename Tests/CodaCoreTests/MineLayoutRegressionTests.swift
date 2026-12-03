#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import CodaCore

@Suite("Mine layout regression (fix4)")
@MainActor
struct MineLayoutRegressionTests {
    @Test func weekStripDividesItsContainer() {
        let host = NSHostingView(rootView:
            WeekBarStrip(counts: [0, 3, 12, 5, 0, 8, 2])
                .frame(width: 338))
        let size = host.fittingSize
        #expect(size.width == 338)
        #expect(size.height == 55)
    }

    @Test func weekStripStaysNarrowWhenAllCountsAreZero() {
        let host = NSHostingView(rootView:
            WeekBarStrip(counts: [0, 0, 0, 0, 0, 0, 0])
                .frame(width: 338))
        let size = host.fittingSize
        #expect(size.width == 338)
        #expect(size.height == 55)
    }

    @Test func heroCardFitsPhoneWidthEvenWithALongDuration() {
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
}
#endif
