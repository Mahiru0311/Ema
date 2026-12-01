// SPDX-License-Identifier: AGPL-3.0-or-later
// Ema (fork of Coda). See LICENSE/COPYING.
import Foundation
import XCTest
@testable import CodaCore

/// fix3: the local daily listening record — pure derivations plus the
/// file round-trip. No playback, no network, no invented history.
final class ListeningStatsStoreTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(_ string: String) -> Date {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.date(from: string)!
    }

    func testDayKeyUsesLocalCalendarDays() {
        XCTAssertEqual(ListeningStatsStore.dayKey(for: date("2026-12-01 23:30"), calendar: calendar),
                       "2026-12-01")
        XCTAssertEqual(ListeningStatsStore.dayKey(for: date("2026-12-02 00:30"), calendar: calendar),
                       "2026-12-02")
    }

    func testRecordAccumulatesPerDayAndIgnoresNonPositive() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = ListeningStatsStore(directory: directory)
        store.record(seconds: 120, on: date("2026-12-01 10:00"), calendar: calendar)
        store.record(seconds: 30, on: date("2026-12-01 22:00"), calendar: calendar)
        store.record(seconds: 90, on: date("2026-12-02 09:00"), calendar: calendar)
        store.record(seconds: 0, on: date("2026-12-02 10:00"), calendar: calendar)
        store.record(seconds: -5, on: date("2026-12-02 10:00"), calendar: calendar)
        let days = ListeningStatsStore(directory: directory).load()
        XCTAssertEqual(days["2026-12-01"], 150)
        XCTAssertEqual(days["2026-12-02"], 90)
        XCTAssertEqual(ListeningStatsStore.totalSeconds(of: days), 240)
        XCTAssertEqual(ListeningStatsStore.seconds(inLastDays: 7, of: days,
                                                  ending: date("2026-12-02 12:00"), calendar: calendar), 240)
        XCTAssertEqual(ListeningStatsStore.seconds(inLastDays: 1, of: days,
                                                  ending: date("2026-12-02 12:00"), calendar: calendar), 90)
        try FileManager.default.removeItem(at: directory)
    }

    func testStreakCountsConsecutiveDaysAndToleratesToday() {
        let days: [String: TimeInterval] = [
            "2026-11-29": 300, "2026-11-30": 120, "2026-12-01": 61, "2026-12-02": 10,
        ]
        // Today (Dec 2) is below the 60s threshold, so the streak runs
        // from yesterday back: Dec 1, Nov 30, Nov 29 = 3 days.
        XCTAssertEqual(ListeningStatsStore.streakDays(in: days, asOf: date("2026-12-02 12:00"),
                                                     calendar: calendar), 3)
        // A gap breaks it: Dec 1 missing entirely.
        let gapped: [String: TimeInterval] = ["2026-11-30": 120, "2026-12-02": 300]
        XCTAssertEqual(ListeningStatsStore.streakDays(in: gapped, asOf: date("2026-12-02 12:00"),
                                                     calendar: calendar), 1)
        // Nothing recorded at all: no streak, and it must not be shown as 0.
        XCTAssertEqual(ListeningStatsStore.streakDays(in: [:], asOf: date("2026-12-02 12:00"),
                                                     calendar: calendar), 0)
    }

    func testNilDirectoryDisablesPersistence() {
        let store = ListeningStatsStore(directory: nil)
        store.record(seconds: 120, on: date("2026-12-01 10:00"), calendar: calendar)
        XCTAssertTrue(store.load().isEmpty)
    }
}
