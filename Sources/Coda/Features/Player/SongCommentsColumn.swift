import SwiftUI

/// Song comments, read-only: neither Kugou nor Qishui exposes a comment
/// like/send/delete endpoint in this codebase, so only the list, the sort
/// switch and load-more remain.
struct SongCommentsColumn: View {
    let track: Track
    @ObservedObject private var model: SongCommentsStore
    @EnvironmentObject private var account: AccountStore
    @Environment(\.openLogin) private var openLogin
    @Environment(\.nowPlayingFlushPanelEdges) private var flushPanelEdges

    init(track: Track, model: SongCommentsStore) {
        self.track = track
        self.model = model
    }

    var body: some View {
        column
            .task(id: account.authenticatedAccountID) {
                await model.open(accountID: account.authenticatedAccountID)
            }
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.component) {
            HStack(alignment: .center, spacing: Theme.Spacing.component) {
                Text("歌曲评论")
                    .font(Theme.Typography.sectionTitle.weight(.bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                Picker("评论排序", selection: Binding(
                    get: { model.sort },
                    set: { sort in Task { await model.select(sort) } }
                )) {
                    Text("热门").tag(SongCommentSort.hot)
                    Text("最新").tag(SongCommentSort.latest)
                }
                .pickerStyle(.segmented)
                .frame(width: 164)
            }

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, flushPanelEdges ? 0 : Theme.Layout.contentInset)
        .padding(.top, flushPanelEdges ? 0 : Theme.Spacing.component)
        .padding(.bottom, flushPanelEdges ? 0 : Theme.Spacing.small)
    }

    private var content: some View {
        // Keep this ScrollView mounted throughout loading and refreshing. Its
        // refreshable task belongs to the scroll view's lifetime.
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.section) {
                if model.comments.isEmpty {
                    if model.isLoading {
                        ProgressView().tint(.white)
                            .frame(maxWidth: .infinity, minHeight: 140)
                    } else if let error = model.errorMessage {
                        VStack(spacing: Theme.Spacing.component) {
                            Text(error).foregroundStyle(.white.opacity(0.65))
                            Button("重新加载") { Task { await model.reload() } }
                                .buttonStyle(.bordered)
                            if account.authenticatedAccountID == nil {
                                Button("登录\(account.provider.name)", action: openLogin)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 140)
                    } else {
                        Text("还没有评论")
                            .font(Theme.Typography.body)
                            .foregroundStyle(.white.opacity(0.6))
                            .frame(maxWidth: .infinity, minHeight: 140)
                    }
                }
                if let error = model.refreshError {
                    VStack(spacing: Theme.Spacing.small) {
                        Text(error).font(Theme.Typography.caption).foregroundStyle(.white.opacity(0.6))
                        Button("重新刷新") { Task { await model.reload() } }
                    }
                    .frame(maxWidth: .infinity)
                }
                ForEach(model.comments) { comment in
                    commentRow(comment)
                }
                if model.hasMore {
                    VStack(spacing: Theme.Spacing.small) {
                        if let error = model.loadMoreError {
                            Text(error).font(Theme.Typography.caption).foregroundStyle(.white.opacity(0.6))
                        }
                        Button {
                            Task { await model.loadMore() }
                        } label: {
                            if model.isLoadingMore { ProgressView().tint(.white) }
                            else { Text(model.loadMoreError == nil ? "加载更多" : "重试") }
                        }
                        .disabled(model.isLoading || model.isLoadingMore)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
            .padding(.vertical, Theme.Spacing.control)
        }
        .refreshable { await model.reload() }
    }

    private func commentRow(_ comment: SongComment) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.control) {
            CachedAsyncImage(url: comment.user.avatarUrl?.resizedImageURL(96), animated: false)
                .frame(width: 34, height: 34)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: Theme.Spacing.small) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                        Text(comment.user.nickname)
                            .font(Theme.Typography.secondary.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.7))
                        Text(comment.date, style: .date)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.white.opacity(0.4))
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: Theme.Spacing.tight) {
                        Text(comment.likedCount.formatted()).font(Theme.Typography.caption)
                        Image(systemName: "hand.thumbsup")
                            .font(.system(size: 14))
                    }
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(minWidth: 44, minHeight: 34)
                }
                Text(comment.content)
                    .font(Theme.Typography.body)
                    .foregroundStyle(.white.opacity(0.9))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(comment.beReplied.enumerated()), id: \.offset) { _, reply in
                    Text((reply.user.map { "@\($0.nickname)：" } ?? "")
                         + (reply.content ?? String(localized: "原评论已删除")))
                        .font(Theme.Typography.secondary)
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(Theme.Spacing.control)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }
}
