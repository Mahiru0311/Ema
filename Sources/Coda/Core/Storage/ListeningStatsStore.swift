// SPDX-License-Identifier: AGPL-3.0-or-later
// Ema (fork of Coda). See LICENSE/COPYING.
import Foundation

/// Local daily listening record (fix3, iKoda/Melodius model).
///
/// Kugou has no total/weekly/today listening-time endpoint, and the
/// `PlaybackListeningAccumulator` only lived inside one playback session
/// (its seconds went to Kugou's `end` report and were then discarded).
/// This store is the honest replacement: every finished session adds its
/// real listened seconds (pause deducted, seeks reset — the Melodius
/// "actual milliseconds played" definition, never `count × duration`)
/// to the day the session started on. It starts from v0.3.3; history
/// cannot be backfilled, and the Mine page says so in its copy.
///
/// Storage is one small JSON file (`listening-stats.json`, day key ->
/// seconds), the same file-backed pattern as `HomeDiscoverySnapshotStore`.
/// A nil directory disables persistence (tests). A failed write never
/// surfaces to the user: the record is a showcase, never load-bearing.
struct ListeningStatsStore {
    static let shared = ListeningStatsStore(directory: CodaPaths.applicationSupport)

    /// One day counts toward a streak once it holds this much real
    /// listening. 60s keeps a single skipped-through song from starting
    /// a streak while still counting a real listen.
    static let streakDayThreshold: TimeInterval = 60

    let directory: URL?

    private var fileURL: URL? {
        directory?.appendingPathComponent("listening-stats.json")
    }

    init(directory: URL?) {
        self.directory = directory
    }

    /// `yyyy-MM-dd` in the current calendar (local days, not UTC).
    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func load() -> [String: TimeInterval] {
        guard let fileURL,
              let data = try? Data(contentsOf: fileURL),
              let days = try? JSONDecoder().decode([String: TimeInterval].self, from: data) else { return [:] }
        return days
    }

    /// Add real listened seconds to the day `date` falls on. Non-positive
    /// values are ignored (a session that never reached the 0.25s report
    /// threshold has nothing worth recording).
    func record(seconds: TimeInterval, on date: Date, calendar: Calendar = .current) {
        guard seconds > 0, let fileURL else { return }
        var days = load()
        let key = Self.dayKey(for: date, calendar: calendar)
        days[key, default: 0] += seconds
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(days).write(to: fileURL, options: .atomic)
        } catch {
            // Showcase-only record; a failed write stays silent.
        }
    }

    // MARK: - Pure derivations over a loaded day map (unit-testable)

    static func seconds(in days: [String: TimeInterval], on date: Date,
                        calendar: Calendar = .current) -> TimeInterval {
        days[dayKey(for: date, calendar: calendar)] ?? 0
    }

    /// Sum of the last `count` days ending today (inclusive).
    static func seconds(inLastDays count: Int, of days: [String: TimeInterval],
                        ending today: Date = Date(), calendar: Calendar = .current) -> TimeInterval {
        guard count > 0 else { return 0 }
        return (0..<count).reduce(0) { total, offset in
            let date = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            return total + seconds(in: days, on: date, calendar: calendar)
        }
    }

    static func totalSeconds(of days: [String: TimeInterval]) -> TimeInterval {
        days.values.reduce(0, +)
    }

    /// Consecutive days with at least `streakDayThreshold` of listening,
    /// ending today — or yesterday, if today has not reached the threshold
    /// yet (the streak is still alive until the day ends).
    static func streakDays(in days: [String: TimeInterval], asOf today: Date = Date(),
                           calendar: Calendar = .current) -> Int {
        var streak = 0
        var cursor = today
        if seconds(in: days, on: cursor, calendar: calendar) < streakDayThreshold {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return 0 }
            cursor = yesterday
        }
        while seconds(in: days, on: cursor, calendar: calendar) >= streakDayThreshold {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return streak
    }
}
