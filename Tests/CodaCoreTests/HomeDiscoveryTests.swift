import Foundation
import Testing
@testable import CodaCore

@Suite("Homepage discovery shelves")
@MainActor
struct HomeDiscoveryTests {
    private func track(_ id: Int) throws -> Track {
        try JSONDecoder().decode(Track.self, from: Data("{\"id\":\(id),\"name\":\"Song \(id)\"}".utf8))
    }

    @Test func regionalAggregationInterleavesAndDeduplicates() throws {
        let groups = try [[1, 2], [3, 1], [4, 5], [6, 7]].map { try $0.map(track) }
        #expect(HomeDiscoveryModel.mergeSongs(groups, limit: 7).map(\.id) == [1, 3, 4, 6, 2, 5, 7])
    }

    @Test func missingModulesFallbackIndependentlyAndFailuresPreserveSnapshot() async throws {
        var fail = false
        var calls: [Int] = []
        let song = try track(8)
        let model = HomeDiscoveryModel(fetchHome: { _ in [.playlists: .playlists([])] },
                                       fetchPlaylists: { _ in Issue.record("Server module should win"); return [] },
                                       fetchSongs: { area in
            calls.append(area)
            if fail { throw URLError(.notConnectedToInternet) }
            return [song]
        },
                                       availableSlots: { [.playlists, .trending, .regional] })
        let now = Date()
        await model.load(loggedIn: false, now: now)
        // The regional slot has no fallback source anymore (its NetEase area
        // fetch went away with the platform strip), so only the trending
        // fallback calls fetchSongs, and the regional slot stays failed.
        #expect(Set(calls) == Set([0]))
        #expect(model.failedSlots == [.regional])
        if case .songs(let tracks) = model.contents[.trending] { #expect(tracks.map(\.id) == [8]) }
        else { Issue.record("Trending fallback lost") }
        let count = calls.count
        // A failed slot forces a fresh attempt on the next load.
        await model.load(loggedIn: false, now: now.addingTimeInterval(30))
        #expect(calls.count == count + 1)
        #expect(model.failedSlots == [.regional])
        fail = true
        await model.load(loggedIn: false, force: true)
        #expect(model.failedSlots == Set([.trending, .regional]))
        if case .songs(let tracks) = model.contents[.trending] { #expect(tracks.map(\.id) == [8]) }
        else { Issue.record("Refresh failure erased previous songs") }
        fail = false
        await model.load(loggedIn: false)
        #expect(model.failedSlots == [.regional])
    }

    @Test func serverShelvesAppearBeforeSlowFallbackFinishes() async throws {
        var pending: CheckedContinuation<[PlaylistSummary], Error>?
        let song = try track(12)
        let model = HomeDiscoveryModel(
            fetchHome: { _ in [.trending: .songs([song])] },
            fetchPlaylists: { _ in try await withCheckedThrowingContinuation { pending = $0 } },
            fetchSongs: { _ in [song] })
        let loading = Task { await model.load(loggedIn: false) }
        while pending == nil { await Task.yield() }
        if case .songs(let tracks) = model.contents[.trending] {
            #expect(tracks.map(\.id) == [12])
        } else { Issue.record("A slow fallback hid a completed server shelf") }
        #expect(model.isLoading)
        #expect(!model.loadingSlots.contains(.trending))
        #expect(model.loadingSlots.contains(.playlists))
        pending?.resume(returning: [])
        await loading.value
        #expect(!model.isLoading)
    }

    @Test func forcedRefreshRejectsLateEarlierResponse() async throws {
        var first: CheckedContinuation<[HomeDiscoverySlot: HomeDiscoveryContent], Error>?
        var count = 0
        let olderSong = try track(1)
        let newerSong = try track(2)
        let model = HomeDiscoveryModel(fetchHome: { _ in
            count += 1
            if count == 1 { return try await withCheckedThrowingContinuation { first = $0 } }
            return Dictionary(uniqueKeysWithValues: HomeDiscoverySlot.allCases.map { ($0, .songs([newerSong])) })
        }, fetchPlaylists: { _ in [] }, fetchSongs: { _ in [] })
        let older = Task { await model.load(loggedIn: false) }
        while first == nil { await Task.yield() }
        await model.load(loggedIn: false, force: true)
        first?.resume(returning: [.trending: .songs([olderSong])])
        await older.value
        if case .songs(let songs) = model.contents[.trending] { #expect(songs.map(\.id) == [2]) }
        else { Issue.record("Expected newest response") }
        #expect(!model.isLoading)
    }
}
