import Foundation

/// Round-robin keeps several liked-song seeds represented, rather than taking
/// every recommendation from whichever network request finished first.
enum HomeSongSuggestionSelection {
    /// Prefer unused seeds; only reuse the previous batch for small libraries.
    static func seeds(from candidates: [Int], avoiding previous: Set<Int>, limit: Int = 3) -> [Int] {
        guard limit > 0 else { return [] }
        var seen = Set<Int>()
        let unique = candidates.filter { seen.insert($0).inserted }
        return Array((unique.filter { !previous.contains($0) } + unique.filter { previous.contains($0) }).prefix(limit))
    }

    static func select(_ groups: [[Track]], excluding excluded: Set<Int>, limit: Int = 36) -> [Track] {
        guard limit > 0 else { return [] }
        var seen = excluded
        var result: [Track] = []
        for index in 0..<(groups.map(\.count).max() ?? 0) {
            for group in groups where group.indices.contains(index) {
                let track = group[index]
                if seen.insert(track.id).inserted { result.append(track) }
                if result.count == limit { return result }
            }
        }
        return result
    }
}
