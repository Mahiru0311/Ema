import Foundation

/// Basic tiers every platform understands; platform-specific effect tiers map to Hi-Res.
private func basicQuality(_ quality: AudioQuality) -> AudioQuality {
    switch quality {
    case .standard, .higher, .exhigh, .lossless, .hires: return quality
    case .jyeffect, .sky, .jymaster: return .hires
    }
}

private func providerQuality(_ quality: AudioQuality) -> ProviderAudioQuality {
    ProviderAudioQuality(rawValue: basicQuality(quality).rawValue) ?? .hires
}

private func candidates(_ songs: [ProviderSong]) -> [UnblockCandidate<ProviderSong>] {
    songs.map {
        UnblockCandidate(title: $0.name, artist: $0.artists, album: $0.album,
                         durationMS: Int($0.duration * 1000), payload: $0)
    }
}

/// Asks a source for each tier and keeps the distinct tiers it actually serves.
private func probeTiers(_ source: any UnblockSource, _ query: UnblockQuery,
                        _ tiers: [AudioQuality]) async -> [AudioQualityOption] {
    var options: [AudioQualityOption] = []
    for tier in tiers {
        guard let stream = try? await source.resolve(query, quality: tier), let served = stream.quality,
              !options.contains(where: { $0.quality == served }) else { continue }
        options.append(.init(quality: served, title: stream.title ?? AudioQualityOption.unifiedTitle(quality: served)))
    }
    return options
}

/// The matched song per source, so playback, tier switches and the quality
/// menu search each platform once.
actor UnblockMatchCache {
    static let shared = UnblockMatchCache()
    private static let lifetime: TimeInterval = 10 * 60

    private struct Key: Hashable {
        let source: AudioSourceID
        let query: UnblockQuery
    }

    private var entries: [Key: (expiry: Date, song: ProviderSong?)] = [:]

    func song(_ source: AudioSourceID, _ query: UnblockQuery,
              search: @Sendable () async throws -> [ProviderSong]) async throws -> ProviderSong? {
        let key = Key(source: source, query: query)
        let now = Date()
        if let entry = entries[key], entry.expiry > now { return entry.song }
        let song = AudioSourceTrackMatcher.best(query, in: candidates(try await search()))
        if entries.count > 300 { entries = entries.filter { $0.value.expiry > now } }
        entries[key] = (now.addingTimeInterval(Self.lifetime), song)
        return song
    }
}

// MARK: - KuGou

struct KugouUnblockSource: UnblockSource {
    let id = AudioSourceID.kugou

    func isAvailable() async -> Bool { true }
    func isSignedIn() async -> Bool { await UnblockSessionPool.shared.hasAccount(.kugou) }

    func resolve(_ query: UnblockQuery, quality: AudioQuality) async throws -> UnblockStream? {
        let api = await UnblockSessionPool.shared.kugouAPI()
        guard let song = try await Self.match(query, api: api) else { return nil }
        let answer = try await api.playback(song: song, quality: providerQuality(quality))
        guard let result = answer.result else {
            if let refusal = answer.refusal, !(refusal is KugouPlaybackError) { throw refusal }
            throw UnblockMiss.noStream(PlaybackFailure.describe(answer.refusal ?? KugouPlaybackError.refused(0)))
        }
        // KuGou signs some CDN URLs over HTTP; keep the scheme it gave.
        guard let url = URL(string: result.url) else { return nil }
        let served = result.quality.flatMap { AudioQuality(rawValue: $0.rawValue) }
        return UnblockStream(url: url, quality: served,
                             title: result.title ?? served.map { AudioQualityOption.unifiedTitle(quality: $0) })
    }

    /// KuGou's own quality menu, unchanged.
    func qualityOptions(_ query: UnblockQuery) async throws -> [AudioQualityOption] {
        let api = await UnblockSessionPool.shared.kugouAPI()
        guard let song = try await Self.match(query, api: api) else { return [] }
        return try await api.qualityOptions(song: song)
    }

    private static func match(_ query: UnblockQuery, api: KugouMusicAPI) async throws -> ProviderSong? {
        try await UnblockMatchCache.shared.song(.kugou, query) {
            try await api.searchSongs(keyword: query.keyword, limit: 10)
        }
    }
}

// MARK: - Qishui

/// Qishui downloads and decrypts the whole file before it can play, so it is
/// the slowest source and always tried last.
struct QishuiUnblockSource: UnblockSource {
    let id = AudioSourceID.qishui

    func isAvailable() async -> Bool { await UnblockSessionPool.shared.hasAccount(.qishui) }
    func isSignedIn() async -> Bool { await isAvailable() }

    func resolve(_ query: UnblockQuery, quality: AudioQuality) async throws -> UnblockStream? {
        try await Self.resolve(query, quality: quality)
    }

    @MainActor
    private static func resolve(_ query: UnblockQuery, quality: AudioQuality) async throws -> UnblockStream? {
        guard let api = UnblockSessionPool.shared.qishuiAPI(),
              let trackID = try await match(query, api: api)?.qishui?.trackID
        else { return nil }
        let resource: QishuiMusicAPI.PlaybackResource
        do {
            resource = try await api.playback(trackID: trackID, quality: basicQuality(quality))
        } catch let error as QishuiError where error.invitesUnblock {
            throw UnblockMiss.noStream(PlaybackFailure.describe(error))
        }
        guard let url = URL(string: resource.url) else { return nil }
        let title = AudioQualityOption.unifiedTitle(
            quality: resource.level, reportedBitrate: resource.bitrate.map(Double.init),
            byteCount: Double(resource.size), durationSeconds: Double(resource.durationMS) / 1000)
        return UnblockStream(url: url, quality: resource.level, bitrate: resource.bitrate, title: title)
    }

    /// Qishui's stream list, titled like the other platforms.
    func qualityOptions(_ query: UnblockQuery) async throws -> [AudioQualityOption] {
        try await Self.qualityOptions(query)
    }

    @MainActor
    private static func qualityOptions(_ query: UnblockQuery) async throws -> [AudioQualityOption] {
        guard let api = UnblockSessionPool.shared.qishuiAPI(),
              let trackID = try await match(query, api: api)?.qishui?.trackID
        else { return [] }
        return try await api.playbackQualityOptions(trackID: trackID, unifiedNames: true)
    }

    @MainActor
    private static func match(_ query: UnblockQuery, api: QishuiMusicAPI) async throws -> ProviderSong? {
        try await UnblockMatchCache.shared.song(.qishui, query) {
            try await api.search(keyword: query.keyword, type: .songs, limit: 10, offset: 0).songs
        }
    }
}
