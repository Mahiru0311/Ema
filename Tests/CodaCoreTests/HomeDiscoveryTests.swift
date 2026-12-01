import Foundation
import Testing
@testable import CodaCore

@Suite("Homepage discovery shelves")
@MainActor
struct HomeDiscoveryTests {
    private func track(_ id: Int) throws -> Track {
        try JSONDecoder().decode(Track.self, from: Data("{\"id\":\(id),\"name\":\"Song \(id)\"}".utf8))
    }

    /// A store that never touches the real snapshot file.
    private func isolatedStore() -> HomeDiscoverySnapshotStore {
        HomeDiscoverySnapshotStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("ema-home-test-\(UUID().uuidString)"))
    }

    private var disabledStore: HomeDiscoverySnapshotStore {
        HomeDiscoverySnapshotStore(directory: nil)
    }

    @Test func regionalAggregationInterleavesAndDeduplicates() throws {
        let groups = try [[1, 2], [3, 1], [4, 5], [6, 7]].map { try $0.map(track) }
        #expect(HomeDiscoveryModel.mergeSongs(groups, limit: 7).map(\.id) == [1, 3, 4, 6, 2, 5, 7])
    }

    @Test func missingModulesFallbackIndependentlyAndFailuresPreserveSnapshot() async throws {
        var fail = false
        var calls: [HomeDiscoverySlot] = []
        let song = try track(8)
        let model = HomeDiscoveryModel(fetchHome: { _ in [.playlists: .playlists([])] },
                                       fetchPlaylists: { _ in Issue.record("Server module should win"); return [] },
                                       fetchSlot: { slot in
            calls.append(slot)
            if fail { throw URLError(.notConnectedToInternet) }
            return .songs([song])
        },
                                       availableSlots: { [.playlists, .trending, .regional] },
                                       snapshotStore: disabledStore)
        let now = Date()
        await model.load(loggedIn: false, now: now)
        // The regional slot has no fallback source anymore (its NetEase area
        // fetch went away with the platform strip), so only the trending
        // fallback calls fetchSlot, and the regional slot stays failed.
        #expect(Set(calls) == Set([.trending]))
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
            fetchSlot: { _ in .songs([song]) },
            snapshotStore: disabledStore)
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
        }, fetchPlaylists: { _ in [] }, fetchSlot: { _ in .songs([newerSong]) },
           snapshotStore: disabledStore)
        let older = Task { await model.load(loggedIn: false) }
        while first == nil { await Task.yield() }
        await model.load(loggedIn: false, force: true)
        first?.resume(returning: [.trending: .songs([olderSong])])
        await older.value
        if case .songs(let songs) = model.contents[.trending] { #expect(songs.map(\.id) == [2]) }
        else { Issue.record("Expected newest response") }
        #expect(!model.isLoading)
    }

    @Test func emptyShelvesDoNotSuppressRetry() async throws {
        var calls = 0
        let model = HomeDiscoveryModel(fetchHome: { _ in
            calls += 1
            return [.playlists: .playlists([])]
        },
        fetchPlaylists: { _ in Issue.record("Server module should win"); return [] },
        fetchSlot: { _ in Issue.record("No slot fallback expected"); return nil },
        availableSlots: { [.playlists] },
        snapshotStore: disabledStore)
        let now = Date()
        await model.load(loggedIn: false, now: now)
        #expect(calls == 1)
        #expect(model.contents[.playlists]?.isEmpty == true)
        #expect(model.failedSlots.isEmpty)
        // Empty shelves are not content: the next non-forced load must retry
        // instead of treating the empty result as fresh for 900 seconds.
        await model.load(loggedIn: false, now: now.addingTimeInterval(30))
        #expect(calls == 2)
    }

    @Test func slotErrorsAreRecordedForDiagnostics() async throws {
        var succeed = false
        let song = try track(9)
        let expected = URLError(.notConnectedToInternet).localizedDescription
        let model = HomeDiscoveryModel(fetchHome: { _ in
            if succeed { return [.trending: .songs([song])] }
            throw URLError(.notConnectedToInternet)
        },
        fetchPlaylists: { _ in [] },
        fetchSlot: { slot in
            if slot == .trending { throw URLError(.notConnectedToInternet) }
            return nil
        },
        availableSlots: { [.trending, .regional] },
        snapshotStore: disabledStore)
        await model.load(loggedIn: false, force: true)
        #expect(model.failedSlots == Set([.trending, .regional]))
        #expect(model.lastErrors[.trending] == expected)
        // The regional slot has no source at all: a failure, but no error.
        #expect(model.lastErrors[.regional] == nil)
        succeed = true
        await model.load(loggedIn: false, force: true)
        #expect(model.failedSlots == [.regional])
        #expect(model.lastErrors.isEmpty)
    }

    @Test func snapshotPaintsColdStartAndRefreshesInBackground() async throws {
        let store = isolatedStore()
        let oldSong = try track(21)
        let newSong = try track(22)
        let now = Date()
        store.save(HomeDiscoverySnapshot(scope: "kugou:guest", fetchedAt: now,
                                         contents: [.trending: .songs([oldSong])]))
        var pending: CheckedContinuation<[HomeDiscoverySlot: HomeDiscoveryContent], Error>?
        let model = HomeDiscoveryModel(
            fetchHome: { _ in try await withCheckedThrowingContinuation { pending = $0 } },
            fetchPlaylists: { _ in [] },
            fetchSlot: { _ in .songs([newSong]) },
            availableSlots: { [.trending] },
            snapshotStore: store)
        let loading = Task { await model.load(loggedIn: false, now: now) }
        while pending == nil { await Task.yield() }
        // The snapshot is already painted while the network is still pending.
        if case .songs(let tracks) = model.contents[.trending] {
            #expect(tracks.map(\.id) == [21])
        } else { Issue.record("Snapshot did not paint before the network") }
        #expect(model.isLoading)
        pending?.resume(returning: [.trending: .songs([newSong])])
        await loading.value
        if case .songs(let tracks) = model.contents[.trending] {
            #expect(tracks.map(\.id) == [22])
        } else { Issue.record("Fresh shelves did not replace the snapshot") }
        // A successful load persists the fresh shelves for the next cold start.
        if case .songs(let tracks) = store.load()?.contents[.trending] {
            #expect(tracks.map(\.id) == [22])
        } else { Issue.record("Snapshot was not saved after a successful load") }
    }

    @Test func staleOrForeignSnapshotIsIgnored() async throws {
        let song = try track(23)
        let now = Date()
        // Stale: 7 hours old, past the 6-hour snapshot window.
        let staleStore = isolatedStore()
        staleStore.save(HomeDiscoverySnapshot(scope: "kugou:guest",
                                             fetchedAt: now.addingTimeInterval(-7 * 3600),
                                             contents: [.trending: .songs([song])]))
        // Foreign: fresh, but another account's scope.
        let foreignStore = isolatedStore()
        foreignStore.save(HomeDiscoverySnapshot(scope: "qishui:guest", fetchedAt: now,
                                               contents: [.trending: .songs([song])]))
        for store in [staleStore, foreignStore] {
            var pending: CheckedContinuation<[HomeDiscoverySlot: HomeDiscoveryContent], Error>?
            let model = HomeDiscoveryModel(
                fetchHome: { _ in try await withCheckedThrowingContinuation { pending = $0 } },
                fetchPlaylists: { _ in [] },
                fetchSlot: { _ in nil },
                availableSlots: { [.trending] },
                snapshotStore: store)
            let loading = Task { await model.load(loggedIn: false, now: now) }
            while pending == nil { await Task.yield() }
            #expect(model.contents[.trending] == nil)
            pending?.resume(returning: [:])
            await loading.value
        }
    }
}
