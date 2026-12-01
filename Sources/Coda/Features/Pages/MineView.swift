#if os(iOS)
import SwiftUI

/// The Mine tab: Sherry-style profile page (style/layout only, no Sherry code).
///
/// Logged in: immersive avatar-tinted header from the screen top (blurred
/// avatar + average color, MeloX model): no nav bar, no settings gear. Top
/// padding 116pt, centered 88pt circular avatar, 20pt bold nickname + VIP
/// badge (9pt capsule, only when VIP data exists). The header background is
/// a real image, so pull-to-zoom is visible on it (it was invisible on the
/// old solid black). The status bar follows the palette via
/// `.toolbarColorScheme`; with no avatar yet the header falls back to the
/// plain system background and the scheme is left alone.
///
/// Logged out: Apple Music-style light page — system large "我的" title,
/// a centered `ContentUnavailableView` login card (Kugou primary, Qishui
/// secondary), then the shortcuts. No fake avatar, no fake 0/0/0/– stats,
/// no fake playlists; the stats row only renders when logged in, and an
/// unknown "常听" shows "—", never 0.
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
    /// Which provider the login card asks for. The card names its provider
    /// explicitly (Kugou primary, Qishui secondary) instead of going through
    /// the current-provider `showLogin` sheet.
    @State private var loginProvider: MusicProvider?
    /// Avatar palette for the logged-in header (MeloX model): blurred avatar
    /// + average color, driving the header background and the status bar.
    @State private var headerAssets: DetailArtworkAssets?
    @AppStorage("ema.mine.collectionSegment") private var segmentRaw = MineCollectionSegment.playlists.rawValue
    @State private var segmentFilters: [MineCollectionSegment: String] = [:]
    /// Local-search filter box state (Kumone CloudView model): hidden until
    /// the circular glass button opens it; the filter itself stays local.
    @State private var showSegmentSearch = false
    @FocusState private var segmentFilterFocused: Bool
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
        Group {
            if account.hasAuthCookie {
                loggedInBody
            } else {
                loggedOutBody
            }
        }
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
        .sheet(item: $loginProvider) { provider in
            PlatformLoginSheet(provider: provider)
                .environmentObject(account)
        }
    }

    // MARK: - Logged out (Apple Music-style light page, no black header)

    /// No fake avatar, no fake stats, no fake playlists: a centered login
    /// card (MeloX's `ContentUnavailableView` login state) + the shortcuts
    /// that work without an account. The large "我的" title is the system
    /// one, so the status bar follows the system background for free.
    private var loggedOutBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                loginCard
                    .padding(.top, 32)
                VStack(spacing: 0) {
                    shortcutsSection
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )
                .padding(.horizontal, 16)
                .padding(.top, 24)
                .padding(.bottom, 16)
                PlayerClearanceSpacer()
            }
        }
        .appRootNavigationTitle(String(localized: "我的"))
    }

    private var loginCard: some View {
        ContentUnavailableView {
            Label("登录后同步你的音乐", systemImage: "person.crop.circle.badge.exclamationmark")
        } description: {
            Text("登录酷狗音乐，同步云端歌单、我喜欢和听歌排行；登录汽水音乐，同步抖音收藏的音乐。")
                .frame(maxWidth: 300)
        } actions: {
            Button("登录酷狗音乐") { loginProvider = .kugou }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: 328, minHeight: 50)
            Button("登录汽水音乐") { loginProvider = .qishui }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Logged in (Sherry-style header, palette background)

    private var loggedInBody: some View {
        ZStack(alignment: .top) {
            Color(.systemBackground)
            // Avatar-tinted header background (blurred avatar + average
            // color + readability gradient, same recipe as
            // DetailArtworkBackground). No avatar yet: plain system
            // background, not a black slab.
            headerBackground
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
        .modifier(MineToolbarScheme(scheme: headerAssets.map { $0.isDark ? .dark : .light }))
        .task(id: avatarURL) {
            guard let url = avatarURL else { headerAssets = nil; return }
            let provider = DetailArtworkProvider.shared
            if let cached = await provider.cachedAssets(for: url) {
                headerAssets = cached
            } else {
                headerAssets = await provider.assets(for: url)
            }
        }
    }

    /// Header background that pull-to-zoom can actually scale: a real image,
    /// not solid black (on which the 1.2x zoom was invisible).
    private var headerBackground: some View {
        Group {
            if let assets = headerAssets {
                ZStack {
                    assets.background
                    if let blurred = assets.blurredImage {
                        Image(decorative: blurred, scale: 1)
                            .resizable()
                            .scaledToFill()
                            .opacity(0.22)
                    }
                    LinearGradient(colors: assets.isDark
                        ? [.black.opacity(0.08), .black.opacity(0.24), .black.opacity(0.40)]
                        : [.white.opacity(0.06), .white.opacity(0.16), .white.opacity(0.30)],
                        startPoint: .top, endPoint: .bottom)
                }
            } else {
                Color(.systemBackground)
            }
        }
        .frame(height: MineMetrics.headerHeight + PullZoomMetrics.heightGain(for: pull))
        .scaleEffect(PullZoomMetrics.scale(for: pull), anchor: .top)
        .offset(y: -scrollUp)
        .clipped()
    }

    /// Nickname/avatar foreground follows the palette: white on a dark
    /// avatar tint, primary on a light one (or on the plain fallback).
    private var headerForeground: Color { (headerAssets?.isDark ?? false) ? .white : .primary }

    // MARK: - Header

    private var headerContent: some View {
        VStack(spacing: 8) {
            avatarView
            HStack(spacing: 6) {
                Text(displayNickname)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(headerForeground)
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
            Circle().fill(headerForeground.opacity(0.16))
            Image(systemName: "person.fill")
                .font(.system(size: 40))
                .foregroundStyle(headerForeground.opacity(0.7))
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
            collectionsSection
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
            statCell(title: "常听", value: totalPlays.map(String.init) ?? "—", action: openRanking)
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
            HStack {
                Text(segment.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
                if !segmentSourceIsEmpty {
                    Button {
                        withAnimation(AppAnimation.standard) {
                            showSegmentSearch.toggle()
                            segmentFilterFocused = showSegmentSearch
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.glass)
                    .clipShape(Circle())
                    .accessibilityLabel("搜索\(segment.title)")
                }
            }
            Picker("收藏", selection: segmentBinding) {
                ForEach(MineCollectionSegment.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            if showSegmentSearch, !segmentSourceIsEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("搜索\(segment.title)", text: segmentFilterBinding)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($segmentFilterFocused)
                    Button {
                        withAnimation(AppAnimation.standard) {
                            segmentFilters[segment] = ""
                            showSegmentSearch = false
                            segmentFilterFocused = false
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除并收起搜索")
                }
                .font(Theme.Typography.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.primary.opacity(0.06), in: Capsule())
                .transition(.opacity)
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
                    .padding(.vertical, 12)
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
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Status-bar scheme follows the avatar palette (MeloX's
/// `.toolbarColorScheme(palette, for: .navigationBar, .tabBar)`). No palette
/// yet (no avatar): leave the scheme alone instead of forcing one.
private struct MineToolbarScheme: ViewModifier {
    let scheme: ColorScheme?
    func body(content: Content) -> some View {
        if let scheme {
            content.toolbarColorScheme(scheme, for: .navigationBar, .tabBar)
        } else {
            content
        }
    }
}

private enum MineMetrics {
    static let headerTopPadding: CGFloat = 116
    static let headerBottomPadding: CGFloat = 73
    /// Fixed header height (~Sherry's 322pt total); the background is now
    /// the avatar palette, not solid black.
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
