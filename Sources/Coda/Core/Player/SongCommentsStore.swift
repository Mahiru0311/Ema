import Combine
import Foundation

/// Song comments, read-only: neither Kugou nor Qishui exposes a comment
/// like/send/delete endpoint in this codebase, so the NetEase mutations
/// were removed with the platform.
@MainActor
final class SongCommentsStore: ObservableObject {
    typealias Loader = @MainActor (Int, SongCommentSort, Int) async throws -> SongCommentsPage

    let trackID: Int
    @Published private(set) var sort: SongCommentSort = .hot
    @Published private(set) var comments: [SongComment] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var hasMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var refreshError: String?
    @Published private(set) var loadMoreError: String?

    private let loader: Loader
    private var generation = UUID()
    private var offset = 0
    private var hasAccountContext = false
    private var accountContext: Int?

    init(trackID: Int, loader: @escaping Loader = {
        try await SongCommentsAPI.songComments(id: $0, sort: $1, offset: $2)
    }) {
        self.trackID = trackID
        self.loader = loader
    }

    func select(_ sort: SongCommentSort) async {
        guard self.sort != sort else { return }
        self.sort = sort
        resetList()
        await reload()
    }

    func open(accountID: Int?) async {
        if !hasAccountContext || accountContext != accountID {
            resetList()
            accountContext = accountID
            hasAccountContext = true
        }
        await reload()
    }

    func reload() async {
        let request = UUID()
        generation = request
        errorMessage = nil
        refreshError = nil
        loadMoreError = nil
        isLoadingMore = false
        isLoading = true
        defer { if generation == request { isLoading = false } }
        do {
            let page = try await loader(trackID, sort, 0)
            guard !Task.isCancelled, generation == request else { return }
            // Replace only after success. Clearing the mounted ScrollView's
            // data first can destroy its refresh task and leave an empty list.
            resetList()
            append(page)
        } catch {
            guard !Task.isCancelled, generation == request else { return }
            if comments.isEmpty { errorMessage = error.localizedDescription }
            else { refreshError = error.localizedDescription }
        }
    }

    private func resetList() {
        comments = []
        offset = 0
        hasMore = false
    }

    func loadMore() async {
        guard hasMore, !isLoading, !isLoadingMore else { return }
        let request = generation
        isLoadingMore = true
        loadMoreError = nil
        defer { if generation == request { isLoadingMore = false } }
        do {
            let page = try await loader(trackID, sort, offset)
            guard !Task.isCancelled, generation == request else { return }
            append(page)
        } catch {
            guard !Task.isCancelled, generation == request else { return }
            loadMoreError = error.localizedDescription
        }
    }

    private func append(_ page: SongCommentsPage) {
        let incoming = page.items(for: sort)
        var seen = Set(comments.map(\.id))
        let unique = incoming.filter { seen.insert($0.id).inserted }
        comments.append(contentsOf: unique)
        offset += incoming.count
        hasMore = !unique.isEmpty && (page.more ?? page.hasMore ?? (incoming.count >= 20))
    }
}
