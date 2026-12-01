import Foundation
import Combine
import os

/// Homepage resource contracts. Keep the resource type: editorial shelves may contain playlists or songs.
enum HomeDiscoveryContent: Codable, Equatable {
    case playlists([PlaylistSummary])
    case songs([Track])

    var isEmpty: Bool {
        switch self {
        case .playlists(let values): return values.isEmpty
        case .songs(let values): return values.isEmpty
        }
    }
}

enum HomeDiscoverySlot: String, CaseIterable, Codable {
    case playlists, trending, newSongs, regional, radios
    /// 酷狗推荐卡片：专属好歌、小众宝藏。
    case forYou, hiddenGems

    var title: String {
        switch self {
        case .playlists: return String(localized: "推荐歌单")
        case .trending: return String(localized: "近期热播")
        case .newSongs: return String(localized: "新歌速递")
        case .regional: return String(localized: "分地区热门")
        case .radios: return String(localized: "电台")
        case .forYou: return String(localized: "专属好歌")
        case .hiddenGems: return String(localized: "小众宝藏")
        }
    }

    var showsSongRows: Bool { ![.playlists, .radios].contains(self) }

    /// No surviving platform gates a discovery slot behind login.
    func requiresLogin(on provider: MusicProvider) -> Bool { false }
}

/// Last successful home shelves, painted on cold start while the network
/// refresh runs in the background (PLAN.md §9 "首页快照优先"). A snapshot is
/// only reused for the same account scope and within 6 hours; anything older
/// or from another account is ignored, never shown as current.
struct HomeDiscoverySnapshot: Codable, Equatable {
    static let maxAge: TimeInterval = 6 * 3600
    var scope: String
    var fetchedAt: Date
    var contents: [HomeDiscoverySlot: HomeDiscoveryContent]
}

/// File-backed snapshot store. A nil directory disables persistence (tests).
struct HomeDiscoverySnapshotStore {
    static let shared = HomeDiscoverySnapshotStore(directory: CodaPaths.applicationSupport)
    let directory: URL?

    private var fileURL: URL? {
        directory?.appendingPathComponent("home-discovery.json")
    }

    func load() -> HomeDiscoverySnapshot? {
        guard let fileURL,
              let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(HomeDiscoverySnapshot.self, from: data) else { return nil }
        return snapshot
    }

    func save(_ snapshot: HomeDiscoverySnapshot) {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: fileURL, options: .atomic)
        } catch {
            // A snapshot is a paint-first cache, never load-bearing; a failed
            // write must not surface to the user.
        }
    }
}

@MainActor
final class HomeDiscoveryModel: ObservableObject {
    static let shared = HomeDiscoveryModel()
    typealias Content = HomeDiscoveryContent
    typealias Slot = HomeDiscoverySlot

    private static let log = Logger(subsystem: "com.ema.music", category: "home-discovery")

    @Published private(set) var contents: [Slot: Content] = [:]
    @Published private(set) var failedSlots: Set<Slot> = []
    /// Last error per slot, for diagnostics only (never shown verbatim; the
    /// UI shows a generic retry row). A slot with no source keeps no entry.
    @Published private(set) var lastErrors: [Slot: String] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var loadingSlots = Set(Slot.allCases)
    private var authentication: String?
    private var request: UUID?
    private var fetchedAt: Date?
    private let fetchHome: (Bool) async throws -> [Slot: Content]
    private let fetchPlaylists: (Bool) async throws -> [PlaylistSummary]
    private let availableSlots: () -> [Slot]
    private let fetchSlot: (Slot) async throws -> Content?
    private let snapshotStore: HomeDiscoverySnapshotStore

    init(fetchHome: @escaping (Bool) async throws -> [Slot: Content] = { _ in try await PlatformMusicAPI.shared.homeDiscovery() },
         fetchPlaylists: @escaping (Bool) async throws -> [PlaylistSummary] = { _ in
             try await PlatformMusicAPI.shared.recommendedPlaylists(limit: 30)
         },
         fetchSlot: @escaping (Slot) async throws -> Content? = { slot in
             try await PlatformMusicAPI.shared.homeDiscoverySlot(slot)
         },
         availableSlots: @escaping () -> [Slot] = { MusicProviderContext.shared.current.homeDiscoverySlots },
         snapshotStore: HomeDiscoverySnapshotStore = .shared) {
        self.fetchHome = fetchHome
        self.fetchPlaylists = fetchPlaylists
        self.fetchSlot = fetchSlot
        self.availableSlots = availableSlots
        self.snapshotStore = snapshotStore
    }

    /// Stable per-account scope for the snapshot. The provider ticket rotates
    /// on every activation, so it must never be part of the scope.
    private var snapshotScope: String {
        AccountStore.shared.offlineScope ?? "\(MusicProviderContext.shared.current.rawValue):guest"
    }

    func load(loggedIn: Bool, force: Bool = false, now: Date = Date()) async {
        let binding = MusicProviderContext.shared.authenticationKey
        if binding != authentication {
            authentication = binding
            contents = [:]; failedSlots = []; lastErrors = [:]; fetchedAt = nil; request = nil
        }
        // Snapshot first: paint last time's shelves on cold start, then let
        // the network refresh below replace them. Stale or foreign snapshots
        // are ignored; the refresh still runs.
        if contents.isEmpty, let snapshot = snapshotStore.load(),
           snapshot.scope == snapshotScope,
           now.timeIntervalSince(snapshot.fetchedAt) >= 0,
           now.timeIntervalSince(snapshot.fetchedAt) < HomeDiscoverySnapshot.maxAge {
            contents = snapshot.contents
        }
        if !force {
            guard request == nil else { return }
            if failedSlots.isEmpty, let fetchedAt, now.timeIntervalSince(fetchedAt) >= 0,
               now.timeIntervalSince(fetchedAt) < 900 { return }
        }
        let token = UUID()
        request = token
        isLoading = true
        loadingSlots = Set(availableSlots())
        failedSlots = []
        lastErrors = [:]
        defer {
            if request == token { request = nil; isLoading = false; loadingSlots = [] }
        }
        let slots = availableSlots()
        let server: [Slot: Content]
        do {
            server = try await fetchHome(force)
        } catch {
            Self.log.error("homeDiscovery failed: \(error.localizedDescription, privacy: .public)")
            server = [:]
        }
        guard !Task.isCancelled, request == token, binding == MusicProviderContext.shared.authenticationKey else { return }
        // Make server modules visible before any slower fallback completes.
        var gotContent = false
        for slot in slots {
            if let fresh = server[slot] {
                contents[slot] = fresh
                if !fresh.isEmpty { gotContent = true }
                loadingSlots.remove(slot)
            }
        }
        await withTaskGroup(of: (Slot, Content?, String?).self) { group in
            for slot in slots where server[slot] == nil {
                group.addTask {
                    switch slot {
                    case .playlists:
                        do {
                            let playlists = try await self.fetchPlaylists(loggedIn)
                            return (slot, Content.playlists(playlists), nil as String?)
                        } catch {
                            return (slot, nil, error.localizedDescription)
                        }
                    case .trending, .forYou, .hiddenGems, .newSongs:
                        // Real per-slot retry of the same Kugou source the
                        // combined home call just missed (transient failure),
                        // not an instant nil. `.regional` / `.radios` have no
                        // such source and stay failed with no error recorded.
                        do {
                            guard let fresh = try await self.fetchSlot(slot) else { return (slot, nil, nil) }
                            return (slot, fresh, nil)
                        } catch {
                            return (slot, nil, error.localizedDescription)
                        }
                    case .regional, .radios:
                        return (slot, nil, nil)
                    }
                }
            }
            var failures = Set<Slot>()
            var errors: [Slot: String] = [:]
            for await (slot, fresh, error) in group {
                guard !Task.isCancelled, request == token,
                      binding == MusicProviderContext.shared.authenticationKey else { continue }
                if let fresh, !fresh.isEmpty {
                    contents[slot] = fresh
                    gotContent = true
                } else {
                    failures.insert(slot); failedSlots.insert(slot)
                    if let error {
                        errors[slot] = error
                        Self.log.error("home slot \(slot.rawValue, privacy: .public) failed: \(error, privacy: .public)")
                    }
                }
                loadingSlots.remove(slot)
            }
            guard !Task.isCancelled, request == token,
                  binding == MusicProviderContext.shared.authenticationKey else { return }
            failedSlots = failures
            lastErrors = errors
        }
        guard !Task.isCancelled, request == token, binding == MusicProviderContext.shared.authenticationKey else { return }
        // Only a load that actually delivered content counts as fetched: a
        // total failure (or all-empty shelves) must not suppress the next
        // non-forced retry for 900 seconds.
        if gotContent {
            fetchedAt = now
            snapshotStore.save(HomeDiscoverySnapshot(scope: snapshotScope, fetchedAt: now,
                                                     contents: contents.filter { !$0.value.isEmpty }))
        }
    }

    /// Interleave regions so a full first page represents every available region.
    static func mergeSongs(_ groups: [[Track]], limit: Int) -> [Track] {
        HomeSongSuggestionSelection.select(groups, excluding: [], limit: limit)
    }
}
