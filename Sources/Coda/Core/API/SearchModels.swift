import Foundation

/// Shared search / playlist / artist response models.
///
/// These were nested inside `NeteaseAPI` (the former default provider);
/// they are provider-neutral, so they moved here when the NetEase, QQ and
/// Bodian platforms were removed from Ema.

enum SearchType: Int {
    case songs = 1
    case albums = 10
    case artists = 100
    case playlists = 1000
}

struct SearchResult: Decodable {
    let songs: [Track]?
    let albums: [AlbumSummary]?
    let artists: [ArtistSummary]?
    let playlists: [PlaylistSummary]?
    let songCount: Int?
    let albumCount: Int?
    let artistCount: Int?
    let playlistCount: Int?
}

struct ArtistResponse: Decodable {
    let artist: ArtistSummary
    let hotSongs: [Track]
}

struct ArtistAlbumsResponse: Decodable {
    let hotAlbums: [AlbumSummary]
    let more: Bool?
}

struct PlaylistDetailResponse: Decodable {
    let playlist: PlaylistDetail
    let privileges: [TrackPrivilege]?
}

struct AccountResponse: Decodable {
    let code: Int
    let profile: UserProfile?
}

struct SongDetailResponse: Decodable {
    let songs: [Track]
    let privileges: [TrackPrivilege]?
}

struct CloudResponse: Decodable {
    let data: [CloudSongItem]?
    let hasMore: Bool?
    /// Bytes; served as a number or a numeric string depending on account age.
    let size: Int64?
    let maxSize: Int64?

    private enum CodingKeys: String, CodingKey {
        case data, hasMore, size, maxSize
    }

    init(data: [CloudSongItem], hasMore: Bool, size: Int64?, maxSize: Int64?) {
        self.data = data; self.hasMore = hasMore; self.size = size; self.maxSize = maxSize
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        data = try? c.decode([CloudSongItem].self, forKey: .data)
        hasMore = try? c.decode(Bool.self, forKey: .hasMore)
        size = (try? c.decode(Int64.self, forKey: .size))
            ?? (try? c.decode(String.self, forKey: .size)).flatMap(Int64.init)
        maxSize = (try? c.decode(Int64.self, forKey: .maxSize))
            ?? (try? c.decode(String.self, forKey: .maxSize)).flatMap(Int64.init)
    }
}

/// Shared API error (was `MusicAPIError`; renamed when NetEase was removed).
enum MusicAPIError: LocalizedError {
    case http(Int)
    case business(code: Int, message: String?)
    case needLogin
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .http(let status): return String(localized: "网络错误 (\(status))")
        case .business(let code, let message): return message ?? String(localized: "接口错误 (\(code))")
        case .needLogin: return String(localized: "需要登录")
        case .decoding: return String(localized: "数据加载失败，请稍后重试")
        }
    }
}
