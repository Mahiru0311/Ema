#if os(iOS)
import SwiftUI

/// The Mine tab: Sherry-style profile page (style/layout only, no Sherry code).
///
/// - Immersive black header from the screen top: no "我的" big title, no nav
///   bar, no settings gear. Top padding 116pt, centered 88pt circular avatar,
///   20pt bold nickname + VIP badge (9pt capsule, only when VIP data exists).
/// - Opaque white card overlapping the header by -24pt, only the top two
///   corners rounded 28pt, 16pt side margins, 20pt top/bottom padding.
///   The card itself is NOT glass; glass stays on popups/buttons/Tab Bar.
/// - Inside the card: a 4-cell stats row (number 17pt semibold + label 12pt,
///   all local stats), the collections area, and shortcut rows (FM, downloads,
///   cloud, settings, logout).
///
/// Avatar/nickname come from the platform login-time userinfo. For Kugou the
/// page reads `KugouMusicAuth.shared` directly — NOT the AccountStore
/// snapshot, which only syncs at bootstrap and goes stale when login happens
/// afterwards. Qishui reads the AccountStore profile, which bootstrap refreshes
/// through Qishui's real `refreshProfile` API. There is NO Kugou
/// profile-refresh API (only Qishui has one); login-time data is the source.
/// There is no avatar picker: the avatar is whatever the login returned.
struct MineView: View {
    @Binding var showLogin: Bool
    @EnvironmentObject private var account: AccountStore
    @ObservedObject private var kugouAuth = KugouMusicAuth.shared
    @ObservedObject private var recents = SidebarResources.recents
    @Environment(\.openDestination) private var openDestination
    @Environment(\.colorScheme) private var colorScheme

    @State private var pull: CGFloat = 0
    @State private var contentTopMinY: CGFloat = 0
    @State private var showSettings = false
    @AppStorage("ema.mine.collectionSegment") private var segmentRaw = MineCollectionSegment.playlists.rawValue
    @State private var segmentFilters: [MineCollectionSegment: String] = [:]
    @State private var totalPlays: Int?
    @State private var totalPlaysKey: String?

    /// At-top gate for the pull gesture, sampled once per drag (see
    /// PullToZoom.swift). The fixed header slides up by the same amount the
    /// content has scrolled, so it stays glued behind the header content.
    private var isAtTop: Bool { contentTopMinY >= -20 }
    private var scrollUp: CGFloat { max(0, -contentTopMinY) }

    private var isAtTopBinding: Binding<Bool> {
        Binding(get: { isAtTop }, set: { _ in })
    }

    private var segment: MineCollectionSegment {
        MineCollectionSegment(rawValue: segmentRaw) ?? .playlists
    }

    private var segmentBinding: Binding<MineCollectionSegment> {
        Binding(
            get: { segment },
            set: { newValue in
                withAnimation(AppAnimation.pageSpring) { segmentRaw = newValue.rawValue }
            }
        )
    }

    private var segmentFilterBinding: Binding<String> {
        Binding(
            get: { segmentFilters[segment] ?? "" },
            set: { segmentFilters[segment] = $0 }
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemBackground)
            // Fixed black header background, pinned to the screen top. It
            // grows with the pull and slides up as the card scrolls over it.
            // The scale is invisible on solid black; it is here so the shared
            // pull metrics apply in one place if a wallpaper is ever added.
            Color.black
                .frame(height: MineMetrics.headerHeight + PullZoomMetrics.heightGain(for: pull))
                .scaleEffect(PullZoomMetrics.scale(for: pull), anchor: .top)
                .offset(y: -scrollUp)
            ScrollView {
                VStack(spacing: 0) {
                    ScrollTopProbe(minY: $contentTopMinY)
                    headerContent
                    mainCard
                    PlayerClearanceSpacer()
                }
            }
            .pullToZoom(pull: $pull, isAtTop: isAtTopBinding)
        }
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
        .panelRefresh(key: "ios-mine:\(account.sessionRevision):\(account.libraryRevision)") { force in
            await account.refreshLibrary(force: force)
            if account.provider.supports(.collectionArtists) { await account.refreshSublists(force: force) }
        }
        .task(id: account.sessionRevision) {
            await loadRecents()
            await loadTotalPlays()
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .navigationTitle("设置")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showSettings = false }
                        }
                    }
            }
            .environment(\.openDestination, { destination in
                showSettings = false
                openDestination(destination)
            })
        }
    }

    // MARK: - Header

    private var headerContent: some View {
        VStack(spacing: 8) {
            avatarView
            HStack(spacing: 6) {
                Text(displayNickname)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let badge = vipBadge {
                    Text(badge)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.accent, in: Capsule())
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, MineMetrics.headerTopPadding)
        .padding(.bottom, MineMetrics.headerBottomPadding)
    }

    private var avatarView: some View {
        Group {
            if let url = avatarURL {
                CachedAsyncImage(url: url, animated: false) {
                    avatarPlaceholder
                }
            } else {
                avatarPlaceholder
            }
        }
        .frame(width: 88, height: 88)
        .clipShape(Circle())
    }

    private var avatarPlaceholder: some View {
        ZStack {
            Circle().fill(Color.white.opacity(0.16))
            Image(systemName: "person.fill")
                .font(.system(size: 40))
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    private var isKugou: Bool { account.provider == .kugou }

    private var displayNickname: String {
        guard account.hasAuthCookie else { return String(localized: "未登录") }
        if isKugou {
            return kugouAuth.nickname.isEmpty ? String(localized: "酷狗音乐") : kugouAuth.nickname
        }
        return account.profile?.nickname ?? QishuiMusicAPI.shared.nickname
    }

    private var avatarURL: URL? {
        guard account.hasAuthCookie else { return nil }
        if isKugou {
            return kugouAuth.avatarURL?.absoluteString.resizedImageURL(176)
        }
        return account.profile?.avatarUrl?.resizedImageURL(176)
    }

    /// Kugou only: "VIP" while vipType > 0 (KugouMusicAuth.vipBadge).
    /// Qishui exposes no VIP flag, so no badge.
    private var vipBadge: String? {
        guard account.hasAuthCookie, isKugou else { return nil }
        return kugouAuth.vipBadge
    }

    // MARK: - White card

    private var cardBackground: Color {
        colorScheme == .dark ? Color(uiColor: .secondarySystemBackground) : .white
    }

    private var mainCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            statsRow
            if account.hasAuthCookie {
                collectionsSection
            } else {
                loginPlaceholder
            }
            shortcutsSection
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 28, bottomLeadingRadius: 0,
                                  bottomTrailingRadius: 0, topTrailingRadius: 28,
                                  style: .continuous)
                .fill(cardBackground)
        )
        .padding(.horizontal, 16)
        .padding(.top, -24)
    }

    // MARK: - Stats row (all local stats, no profile API)

    private var likedCount: Int { account.likedTrackIDs.count }
    private var playlistCount: Int { account.userPlaylists.count }
    private var historyCount: Int { recents.value.count }

    private var statsRow: some View {
        HStack(spacing: 0) {
            statCell(title: "我喜欢", value: "\(likedCount)", action: openLiked)
            statCell(title: "歌单", value: "\(playlistCount)", action: openCreatedPlaylists)
            statCell(title: "历史", value: "\(historyCount)", action: openRecents)
            statCell(title: "常听", value: totalPlays.map(String.init) ?? "–", action: openRanking)
        }
    }

    private func statCell(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(value)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func requireLogin(_ open: @escaping () -> Void) {
        if account.hasAuthCookie { open() } else { showLogin = true }
    }

    private func openLiked() {
        requireLogin {
            if let liked = account.likedSongsPlaylist {
                openDestination(.playlist(liked.id))
            } else {
                openDestination(.librarySection(.createdPlaylists))
            }
        }
    }

    private func openCreatedPlaylists() {
        requireLogin { openDestination(.librarySection(.createdPlaylists)) }
    }

    private func openRecents() {
        requireLogin { openDestination(.recents) }
    }

    private func openRanking() {
        requireLogin {
            guard account.provider.supports(.playRanking) else { return }
            openDestination(.playRanking)
        }
    }

    private func loadRecents() async {
        await SidebarResources.recents.load(lifetime: 60, force: false) {
            guard account.isLoggedIn else { throw MusicAPIError.needLogin }
            return try await PlatformMusicAPI.shared.recentSongs(limit: 500)
        }
    }

    /// "常听" is the sum of the all-time ranking's play counts. There is no
    /// local per-song play-count store and no Kugou total-plays endpoint;
    /// the ranking list is the only play-count source.
    private func loadTotalPlays() async {
        guard account.provider.supports(.playRanking), account.isLoggedIn else {
            totalPlays = nil
            totalPlaysKey = nil
            return
        }
        let key = account.offlineScope ?? "guest"
        guard totalPlaysKey != key else { return }
        do {
            let records = try await PlatformMusicAPI.shared.playRecords(week: false)
            totalPlays = records.reduce(0) { $0 + $1.playCount }
            totalPlaysKey = key
        } catch {
            totalPlays = nil
        }
    }

    // MARK: - Collections (segmented, per-segment search, remembers last)

    private var myPlaylists: [PlaylistSummary] {
        guard let liked = account.likedSongsPlaylist else { return account.createdPlaylists }
        return [liked] + account.createdPlaylists.filter { $0.id != liked.id }
    }

    private var segmentSourceIsEmpty: Bool {
        switch segment {
        case .playlists: return myPlaylists.isEmpty
        case .subscribed: return account.subscribedPlaylists.isEmpty
        case .albums: return account.likedAlbums.isEmpty
        case .artists: return account.likedArtists.isEmpty
        }
    }

    private func matches(_ name: String) -> Bool {
        let query = (segmentFilters[segment] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return name.localizedStandardContains(query)
    }

    private var collectionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(segment.title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
            Picker("收藏", selection: segmentBinding) {
                ForEach(MineCollectionSegment.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            if !segmentSourceIsEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("搜索\(segment.title)", text: segmentFilterBinding)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .font(Theme.Typography.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.primary.opacity(0.06), in: Capsule())
            }
            segmentRows
        }
    }

    @ViewBuilder
    private var segmentRows: some View {
        switch segment {
        case .playlists:
            let items = myPlaylists.filter { matches($0.name) }
            if items.isEmpty {
                segmentEmptyNote(myPlaylists.isEmpty ? "暂无歌单" : "没有匹配的歌单")
            } else {
                ForEach(items) { playlistRow($0) }
            }
        case .subscribed:
            let items = account.subscribedPlaylists.filter { matches($0.name) }
            if items.isEmpty {
                segmentEmptyNote(account.subscribedPlaylists.isEmpty ? "暂无收藏歌单" : "没有匹配的歌单")
            } else {
                ForEach(items) { playlistRow($0) }
            }
        case .albums:
            let items = account.likedAlbums.filter { matches($0.name) }
            if items.isEmpty {
                segmentEmptyNote(account.likedAlbums.isEmpty ? "还没有收藏专辑" : "没有匹配的专辑")
            } else {
                ForEach(items) { albumRow($0) }
            }
        case .artists:
            let items = account.likedArtists.filter { matches($0.name) }
            if items.isEmpty {
                segmentEmptyNote(account.likedArtists.isEmpty ? "还没有收藏歌手" : "没有匹配的歌手")
            } else {
                ForEach(items) { artistRow($0) }
            }
        }
    }

    private func segmentEmptyNote(_ text: String) -> some View {
        Text(text)
            .font(Theme.Typography.secondary)
            .foregroundStyle(.secondary)
            .padding(.vertical, Theme.Spacing.control)
    }

    /// Each collection is an independent card: 16pt corners, 1pt primary-0.08
    /// border, no dividers. 52pt cover.
    private func playlistRow(_ playlist: PlaylistSummary) -> some View {
        NavigationLink(value: Destination.playlist(playlist.id)) {
            HStack(spacing: 12) {
                CachedAsyncImage(url: playlist.coverURL?.resizedImageURL(104), animated: false)
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(playlist.name)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("\(playlist.trackCount) 首")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func albumRow(_ album: AlbumSummary) -> some View {
        NavigationLink(value: Destination.album(album.id)) {
            HStack(spacing: 12) {
                CachedAsyncImage(url: album.picUrl?.resizedImageURL(104), animated: false)
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(album.name)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(album.artistName)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func artistRow(_ artist: ArtistSummary) -> some View {
        NavigationLink(value: Destination.artist(artist.id)) {
            HStack(spacing: 12) {
                CachedAsyncImage(url: artist.picUrl?.resizedImageURL(104), animated: false)
                    .frame(width: 52, height: 52)
                    .clipShape(Circle())
                Text(artist.name)
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var loginPlaceholder: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("我的歌单")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
            Button { showLogin = true } label: {
                Text("登录\(account.provider.name)后可同步云端歌单")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Shortcuts (FM / downloads / cloud / settings / logout)

    private var shortcutsSection: some View {
        VStack(spacing: 0) {
            shortcutRow(title: "私人漫游", icon: "wave.3.right.circle") {
                requireLogin { openDestination(.fm) }
            }
            Divider()
            shortcutRow(title: "我的下载", icon: "arrow.down.circle") {
                openDestination(.downloaded)
            }
            Divider()
            shortcutRow(title: "音乐云盘", icon: "icloud") {
                requireLogin { openDestination(.cloud) }
            }
            Divider()
            shortcutRow(title: "设置", icon: "gearshape") {
                showSettings = true
            }
            if account.hasAuthCookie {
                Divider()
                Button(role: .destructive) {
                    Task {
                        do { try await account.logout() }
                        catch { ToastCenter.shared.show(error.localizedDescription) }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 20))
                            .frame(width: 28)
                        Text("退出登录")
                            .font(Theme.Typography.body)
                        Spacer()
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func shortcutRow(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 28)
                Text(title)
                    .font(Theme.Typography.body)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private enum MineMetrics {
    static let headerTopPadding: CGFloat = 116
    static let headerBottomPadding: CGFloat = 73
    /// Fixed black header height (~Sherry's 322pt total).
    static let headerHeight: CGFloat = 322
}

private enum MineCollectionSegment: String, CaseIterable {
    case playlists = "歌单"
    case subscribed = "收藏"
    case albums = "专辑"
    case artists = "歌手"

    var title: String {
        switch self {
        case .playlists: return String(localized: "我的歌单")
        case .subscribed: return String(localized: "收藏的歌单")
        case .albums: return String(localized: "收藏的专辑")
        case .artists: return String(localized: "收藏的歌手")
        }
    }
}

#endif
