import Foundation

/// Song comments, read-only: neither Kugou nor Qishui exposes a comment
/// like/send/delete endpoint in this codebase, so the NetEase mutations
/// were removed with the platform. Reading goes through PlatformMusicAPI.
enum SongCommentsAPI {
    static func songComments(id: Int, sort: SongCommentSort, offset: Int = 0,
                             limit: Int = 20) async throws -> SongCommentsPage {
        try await PlatformMusicAPI.shared.comments(id: id, sort: sort, offset: offset, limit: limit)
    }
}
