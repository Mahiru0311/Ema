import Foundation

/// Semantic operations used by the shared music UI. An unavailable operation
/// is hidden or rejected, never silently sent to a different platform.
enum MusicServiceFeature: String, CaseIterable {
    case login, profile, profileStatistics, playRanking, accountSync
    case recommendedPlaylists, recommendedSongs, personalizedSuggestions, regionalSongs, radarPlaylists
    case dailySongs, recommendationFeedback, personalFM, fmFeedback, intelligenceList, newAlbums, topArtists
    case toplists, toplistSongs, highQualityPlaylists, playlistDetail, songDetails
    case userPlaylists, likedSongs, favoriteChanges, collectionAlbums, collectionArtists
    case searchSongs, searchArtists, searchAlbums, searchPlaylists, searchSuggestions
    case albumDetail, artistDetail, artistAlbums, similarArtists
    case playback, playbackReporting, audioQualities, lyrics, comments, commentChanges
    case playlistCreation, playlistDeletion, playlistTrackAddition, playlistChanges, playlistSubscriptions, recentPlays, cloud, cloudChanges, downloads
}

struct MusicServiceMapping {
    var kugou: String? = nil
    var qishui: String? = nil
    /// Describes a semantic limitation, rather than presenting an approximation
    /// as the platform's original personalized/realtime/full-library endpoint.
    var kugouNote = ""

    func endpoint(for provider: MusicProvider) -> String? {
        switch provider { case .kugou: return kugou; case .qishui: return qishui }
    }
}

enum MusicServiceCatalog {
    static let mappings: [MusicServiceFeature: MusicServiceMapping] = [
        .login: .init(kugou: "qrKey / pollQR", qishui: "passport/web/get_qrcode / check_qrconnect"),
        .profile: .init(kugou: "KugouMusicAuth session profile", qishui: "luna/pc/me"),
        .profileStatistics: .init(kugou: nil),
        .playRanking: .init(kugou: "listeningRanking / v2/get_list"),
        .accountSync: .init(kugou: nil),
        .recommendedPlaylists: .init(kugou: "recommendPlaylists", qishui: "luna/discover/mix"),
        .recommendedSongs: .init(kugou: "everydayRecommend"),
        .personalizedSuggestions: .init(kugou: nil),
        .regionalSongs: .init(kugou: nil),
        .radarPlaylists: .init(kugou: nil),
        .dailySongs: .init(kugou: "everydayRecommend"),
        .recommendationFeedback: .init(kugou: nil),
        .fmFeedback: .init(kugou: nil),
        .highQualityPlaylists: .init(kugou: nil),
        .similarArtists: .init(kugou: nil),
        .personalFM: .init(kugou: "personalFM"),
        .intelligenceList: .init(kugou: nil),
        .newAlbums: .init(kugou: "newAlbums / mobile_newalbum_sp", kugouNote: "每个地区仅返回少量新碟，不支持翻页"),
        .topArtists: .init(kugou: "hotSingers / ocean/v6/singer/list"),
        .toplists: .init(kugou: "topLists", qishui: "luna/pc/discover"),
        .toplistSongs: .init(kugou: "rankSongs", qishui: "luna/pc/charts/{id}"),
        .playlistDetail: .init(kugou: "playlistSongs", qishui: "luna/playlist/detail"),
        .songDetails: .init(kugou: "catalog / embedded platformSong", qishui: "embedded qishui track", kugouNote: "从已返回的歌曲元数据恢复"),
        .userPlaylists: .init(kugou: "userPlaylists", qishui: "luna/pc/me/playlist", kugouNote: "区分创建与收藏的账号歌单"),
        .likedSongs: .init(kugou: "userPlaylists → playlistSongs", qishui: "luna/pc/me/playlist (type 1) → playlist/detail"),
        .favoriteChanges: .init(kugou: "我喜欢 list: v6/add_song / v4/delete_songs", qishui: "luna/pc/me/collection/media[/delete]"),
        .collectionAlbums: .init(kugou: nil, qishui: "luna/me/collection/mixed / luna/pc/me/collection/album"),
        .collectionArtists: .init(kugou: "v4/follow_list / followservice/v3/(un)follow_singer", qishui: "luna/me/collection/artist / luna/pc/me/collection/artist"),
        .searchSongs: .init(kugou: "searchSongs", qishui: "luna/search/track"),
        .searchArtists: .init(kugou: "searchArtists", qishui: "luna/search/artist"),
        .searchAlbums: .init(kugou: "searchAlbums", qishui: "luna/search/album"),
        .searchPlaylists: .init(kugou: "searchPlaylists / v1/search/special", qishui: "luna/search/playlist"),
        .searchSuggestions: .init(kugou: "hotWords / v2/getSearchTip", qishui: "luna/suggest-words / luna/pc/sug"),
        .albumDetail: .init(kugou: "albumSongs / v1/album_audio/lite", qishui: "luna/pc/albums/{id}", kugouNote: "缺少 album_id 时才按名称匹配唯一专辑"),
        .artistDetail: .init(kugou: "artistSongs", qishui: "luna/pc/artists/{id}"),
        .artistAlbums: .init(kugou: "searchAlbums → artist-name match", qishui: "luna/pc/artists/{id}/albums", kugouNote: "搜索匹配，非完整唱片目录"),
        .playback: .init(kugou: "songURL (hash / album_audio_id)", qishui: "luna/pc/track_v2 / luna/h5/seo_track"),
        .playbackReporting: .init(kugou: "KugouPlaybackReporter / CSCC / upload_songs", qishui: "POST luna/pc/me/recently-played-media", kugouNote: "按真实引擎进度上报；历史回读与排行入账分别确认"),
        .audioQualities: .init(kugou: "songAudioQualities / songURL(quality:)", qishui: "luna/pc/track_v2 full streams", kugouNote: "提供标准、极高、无损与 Hi-Res 请求，实际可用音质由歌曲及账号决定"),
        .lyrics: .init(kugou: "lyric(hash:duration:)", qishui: "luna/h5/seo_track"),
        .comments: .init(kugou: "comments(mixSongID:hash:)", qishui: "luna/pc/comments"),
        .commentChanges: .init(kugou: nil),
        .playlistCreation: .init(kugou: "createPlaylist / v5/add_list", qishui: "POST luna/pc/me/playlist"),
        .playlistDeletion: .init(kugou: "deleteKugouPlaylist / v2/delete_list", qishui: "POST luna/pc/me/playlist/delete"),
        .playlistTrackAddition: .init(kugou: "addSongs / v6/add_song", qishui: "POST luna/pc/me/playlist/media/append"),
        .playlistChanges: .init(kugou: "v4/delete_songs / v1/modify_list", qishui: "luna/pc/me/playlist/media/delete / playlist/update"),
        .playlistSubscriptions: .init(kugou: "createPlaylist(type: 1) / unsubscribePlaylist", qishui: "luna/me/collection/mixed / luna/pc/me/collection/playlist"),
        .recentPlays: .init(kugou: "recentSongPlays / playhistory/v1/get_songs", qishui: "GET luna/pc/me/recently-played-media"),
        .cloud: .init(kugou: "cloudLibrary / userCloudURL", kugouNote: "列表、容量与播放"),
        .cloudChanges: .init(kugou: "uploadCloudFile / deleteCloudSongs (add_files / del_files)"),
        .downloads: .init(kugou: "downloadResource / v5/url", kugouNote: "仅完整且可校验的曲库音频；不提供云盘下载"),
    ]
}

extension MusicProvider {
    func supports(_ feature: MusicServiceFeature) -> Bool {
        MusicServiceCatalog.mappings[feature]?.endpoint(for: self) != nil
    }
    var homeDiscoverySlots: [HomeDiscoverySlot] {
        if self == .qishui { return [.radios] }
        if self == .kugou { return [.playlists, .trending, .forYou, .newSongs, .hiddenGems] }
        return [.playlists, .trending]
    }
    var dailySongsTitle: String { String(localized: "每日推荐") }
    var playlistSectionTitle: String { String(localized: "我的歌单") }
}
