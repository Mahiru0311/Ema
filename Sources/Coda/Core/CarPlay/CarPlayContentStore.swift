// CarPlayContentStore.swift — CarPlay data loading layer.
// Pure data logic with no CarPlay framework dependencies, so it can be unit tested standalone.

#if os(iOS)
import Foundation

/// Backs the CarPlay templates with playlist / toplist / track data.
/// Track lists and discovery data have a short TTL; local playback remains shared with the phone.
@MainActor
final class CarPlayContentStore {

    // MARK: - Cached data

    private(set) var recommendPlaylists: [PlaylistSummary] = []
    private(set) var toplists: [ToplistItem] = []
    private(set) var dailyTracks: [Track] = []
    private(set) var recentsTracks: [Track] = []
    private(set) var newAlbums: [AlbumSummary] = []
    private(set) var topArtists: [ArtistSummary] = []

    // MARK: - TTL management

    /// Cache lifetime in seconds.
    private let ttl: TimeInterval

    private var recommendFetchedAt: Date = .distantPast
    private var toplistsFetchedAt: Date = .distantPast
    private var albumsFetchedAt: Date = .distantPast
    private var artistsFetchedAt: Date = .distantPast
    private var dailyFetchedAt: Date = .distantPast
    private var recentsFetchedAt: Date = .distantPast
    private let resolveTracks: (PlayContext) async throws -> [Track]
    private let isOnline: @MainActor () -> Bool

    /// Custom TTL constructor (defaults to 5 minutes; tests can pass a shorter value).
    init(ttl: TimeInterval = 300,
         resolveTracks: @escaping (PlayContext) async throws -> [Track] = { try await PlayerService.shared.resolve($0)?.tracks ?? [] },
         isOnline: @escaping @MainActor () -> Bool = { DownloadManager.shared.network.connected }) {
        self.ttl = ttl
        self.resolveTracks = resolveTracks
        self.isOnline = isOnline
    }

    /// A reload works on its own snapshot, retaining TTLs across network changes.
    func copyForReload() -> CarPlayContentStore {
        let copy = CarPlayContentStore(ttl: ttl, resolveTracks: resolveTracks, isOnline: isOnline)
        copy.recommendPlaylists = recommendPlaylists
        copy.toplists = toplists
        copy.dailyTracks = dailyTracks
        copy.recentsTracks = recentsTracks
        copy.newAlbums = newAlbums
        copy.topArtists = topArtists
        copy.recommendFetchedAt = recommendFetchedAt
        copy.toplistsFetchedAt = toplistsFetchedAt
        copy.albumsFetchedAt = albumsFetchedAt
        copy.artistsFetchedAt = artistsFetchedAt
        copy.dailyFetchedAt = dailyFetchedAt
        copy.recentsFetchedAt = recentsFetchedAt
        return copy
    }

    // MARK: - Recommend

    /// Loads the Recommend tab's playlists from the current provider.
    /// `loggedIn` is kept for the caller's login-aware contract; the unified
    /// API serves the same recommended shelf either way.
    func fetchRecommendPlaylists(loggedIn: Bool, force: Bool = false) async {
        // TTL check
        if !force, Date().timeIntervalSince(recommendFetchedAt) < ttl, !recommendPlaylists.isEmpty { return }

        _ = loggedIn
        recommendPlaylists = (try? await PlatformMusicAPI.shared.recommendedPlaylists(limit: 30)) ?? []
        recommendFetchedAt = Date()
    }

    // MARK: - Toplists

    /// Loads the toplist (chart) list from the current provider.
    func fetchToplists(force: Bool = false) async {
        if !force, Date().timeIntervalSince(toplistsFetchedAt) < ttl, !toplists.isEmpty { return }

        toplists = (try? await PlatformMusicAPI.shared.topLists()) ?? []
        toplistsFetchedAt = Date()
    }

    // MARK: - Daily recommend

    /// Loads the daily-recommend tracks. Login-only — logged-out callers get an
    /// empty array right away so we don't waste a request on a guaranteed 401.
    func fetchDailyTracks(loggedIn: Bool, force: Bool = false) async {
        guard loggedIn else { dailyTracks = []; dailyFetchedAt = .distantPast; return }
        if !force, Date().timeIntervalSince(dailyFetchedAt) < ttl { return }
        let online = isOnline()
        if let tracks = try? await resolveTracks(.daily), !Task.isCancelled {
            dailyTracks = tracks
            if online && isOnline() { dailyFetchedAt = Date() }
        }
    }

    // MARK: - Recently played

    /// Loads the all-time recently-played tracks. We unwrap `.song` on each
    /// `PlayRecordItem` so callers get a plain `[Track]`.
    func fetchRecentsTracks(loggedIn: Bool, force: Bool = false) async {
        guard loggedIn else { recentsTracks = []; recentsFetchedAt = .distantPast; return }
        if !force, Date().timeIntervalSince(recentsFetchedAt) < ttl { return }
        let online = isOnline()
        if let tracks = try? await resolveTracks(.recents), !Task.isCancelled {
            recentsTracks = tracks
            if online && isOnline() { recentsFetchedAt = Date() }
        }
    }

    // MARK: - New albums

    /// Loads the latest albums (first 20). Only the providers that expose
    /// new albums report any; the rest leave the shelf empty.
    func fetchNewAlbums(force: Bool = false) async {
        if !force, Date().timeIntervalSince(albumsFetchedAt) < ttl, !newAlbums.isEmpty { return }
        guard MusicProviderContext.shared.current.supports(.newAlbums) else {
            newAlbums = []
            albumsFetchedAt = Date()
            return
        }
        newAlbums = (try? await PlatformMusicAPI.shared.kugouNewAlbums(limit: 20, offset: 0)) ?? []
        albumsFetchedAt = Date()
    }

    // MARK: - Top artists

    /// Loads the trending artists and picks 6 at random. We shuffle so the
    /// lineup changes between sessions, matching the App's HomeView which does
    /// the same — otherwise the same faces show up every time the user opens CarPlay.
    func fetchTopArtists(force: Bool = false) async {
        if !force, Date().timeIntervalSince(artistsFetchedAt) < ttl, !topArtists.isEmpty { return }
        guard MusicProviderContext.shared.current.supports(.topArtists) else {
            topArtists = []
            artistsFetchedAt = Date()
            return
        }
        let artists = (try? await PlatformMusicAPI.shared.kugouSingers(limit: 20)) ?? []
        topArtists = Array(artists.shuffled().prefix(6))
        artistsFetchedAt = Date()
    }

    // MARK: - Playlist detail

    /// Fetches the full track list for a playlist (with pagination baked into
    /// `PlayerService.resolve`, so we just hand off to it).
    func fetchPlaylistTracks(id: Int, name: String) async -> [Track] {
        guard let resolved = try? await PlayerService.shared.resolve(
            .playlist(id: id, name: name)
        ) else { return [] }
        return resolved.tracks
    }
}
#endif
