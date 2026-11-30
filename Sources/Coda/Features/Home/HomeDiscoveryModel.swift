import Foundation
import Combine

/// Homepage resource contracts. Keep the resource type: editorial shelves may contain playlists or songs.
enum HomeDiscoveryContent {
    case playlists([PlaylistSummary])
    case songs([Track])

    var isEmpty: Bool {
        switch self {
        case .playlists(let values): return values.isEmpty
        case .songs(let values): return values.isEmpty
        }
    }
}

enum HomeDiscoverySlot: String, CaseIterable {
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

@MainActor
final class HomeDiscoveryModel: ObservableObject {
    static let shared = HomeDiscoveryModel()
    typealias Content = HomeDiscoveryContent
    typealias Slot = HomeDiscoverySlot

    @Published private(set) var contents: [Slot: Content] = [:]
    @Published private(set) var failedSlots: Set<Slot> = []
    @Published private(set) var isLoading = false
    @Published private(set) var loadingSlots = Set(Slot.allCases)
    private var authentication: String?
    private var request: UUID?
    private var fetchedAt: Date?
    private let fetchHome: (Bool) async throws -> [Slot: Content]
    private let fetchPlaylists: (Bool) async throws -> [PlaylistSummary]
    private let availableSlots: () -> [Slot]
    private let fetchSongs: (Int) async throws -> [Track]

    init(fetchHome: @escaping (Bool) async throws -> [Slot: Content] = { _ in try await PlatformMusicAPI.shared.homeDiscovery() },
         fetchPlaylists: @escaping (Bool) async throws -> [PlaylistSummary] = { _ in
             try await PlatformMusicAPI.shared.recommendedPlaylists(limit: 30)
         },
         fetchSongs: @escaping (Int) async throws -> [Track] = { _ in throw MusicProviderError.unsupported },
         availableSlots: @escaping () -> [Slot] = { MusicProviderContext.shared.current.homeDiscoverySlots }) {
        self.fetchHome = fetchHome
        self.fetchPlaylists = fetchPlaylists
        self.fetchSongs = fetchSongs
        self.availableSlots = availableSlots
    }

    func load(loggedIn: Bool, force: Bool = false, now: Date = Date()) async {
        let binding = MusicProviderContext.shared.authenticationKey
        if binding != authentication {
            authentication = binding
            contents = [:]; failedSlots = []; fetchedAt = nil; request = nil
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
        defer {
            if request == token { request = nil; isLoading = false; loadingSlots = [] }
        }
        let slots = availableSlots()
        let server = (try? await fetchHome(force)) ?? [:]
        guard !Task.isCancelled, request == token, binding == MusicProviderContext.shared.authenticationKey else { return }
        // Make server modules visible before any slower fallback completes.
        for slot in slots {
            if let fresh = server[slot] {
                contents[slot] = fresh
                loadingSlots.remove(slot)
            }
        }
        await withTaskGroup(of: (Slot, Content?).self) { group in
            for slot in slots where server[slot] == nil {
                group.addTask {
                    let content: Content?
                    switch slot {
                    case .playlists: content = await self.fallbackPlaylists(needed: true, loggedIn: loggedIn)
                    case .trending: content = await self.fallbackSongs(needed: true)
                    case .regional, .newSongs, .radios, .forYou, .hiddenGems: content = nil
                    }
                    return (slot, content)
                }
            }
            var failures = Set<Slot>()
            for await (slot, fresh) in group {
                guard !Task.isCancelled, request == token,
                      binding == MusicProviderContext.shared.authenticationKey else { continue }
                if let fresh { contents[slot] = fresh }
                else { failures.insert(slot); failedSlots.insert(slot) }
                loadingSlots.remove(slot)
            }
            guard !Task.isCancelled, request == token,
                  binding == MusicProviderContext.shared.authenticationKey else { return }
            failedSlots = failures
        }
        guard !Task.isCancelled, request == token, binding == MusicProviderContext.shared.authenticationKey else { return }
        fetchedAt = now
    }

    private func fallbackPlaylists(needed: Bool, loggedIn: Bool) async -> Content? {
        guard needed else { return nil }
        guard let playlists = try? await fetchPlaylists(loggedIn) else { return nil }
        return .playlists(playlists)
    }

    private func fallbackSongs(needed: Bool) async -> Content? {
        guard needed else { return nil }
        guard let songs = try? await fetchSongs(0) else { return nil }
        return .songs(Self.mergeSongs([songs], limit: 100))
    }

    /// Interleave regions so a full first page represents every available region.
    static func mergeSongs(_ groups: [[Track]], limit: Int) -> [Track] {
        HomeSongSuggestionSelection.select(groups, excluding: [], limit: limit)
    }
}
