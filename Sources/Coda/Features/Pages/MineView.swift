#if os(iOS)
import SwiftUI

/// The Mine tab: Sherry-style profile page (style/layout only, no Sherry code).
///
/// Logged in: ONE background for the whole page — the avatar-tinted layer
/// (blurred avatar + average color, MeloX model), with the content laid
/// directly on it. There is no white card layer and no fixed 322pt header:
/// the identity sits on the tinted background, the stats live in one small
/// `ultraThinMaterial` card (MeloX, maxWidth 340, 30pt dividers, unknown
/// "—"), then the collections, the "发现" menu group, and the shortcuts.
/// No nav bar, no settings gear. Top padding is safe area + 16pt, centered
/// 88pt circular avatar, 20pt bold nickname + VIP badge (9pt capsule, only
/// when VIP data exists). The background is a real image, so pull-to-zoom is
/// visible on it. The status bar follows the palette via
/// `.toolbarColorScheme`; with no avatar yet the page falls back to the
/// plain system background and the scheme is left alone.
///
/// Logged out: Apple Music-style light page — system large "我的" title,
/// a centered `ContentUnavailableView` login card (Kugou primary, Qishui
/// secondary), then the shortcuts. No fake avatar, no fake 0/0/0/– stats,
/// no fake playlists; the stats row only renders when logged in, and an
/// unknown "常听" shows "—", never 0.
/// - Inside the page: a 4-cell stats card, the collections area, the "发现"
///   menu group (daily / play ranking / collections), and shortcut rows
///   (FM, downloads, cloud, settings, logout). Glass stays on
///   popups/buttons/Tab Bar, not on list rows or cards (except the small
///   stats card's material and the circular search button).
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
    /// Top safe-area inset, read without wrapping the page in a
    /// GeometryReader (fix3: that wrapper is what pushed the 0.3.2 header
    /// ~170pt right). 0 until the reader reports; the fallback below
    /// covers a reader that never fires.
    @State private var topSafeArea: CGFloat = 0
    /// Slow flowing-light phase (MeloX "流动光影背景"); static under
    /// Reduce Motion.
    @State private var flowPhase = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// At-top gate for the pull gesture, sampled once per drag (see
    /// PullToZoom.swift).
    private var isAtTop: Bool { contentTopMinY >= -20 }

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

    // MARK: - Logged in (single avatar-tinted background, MeloX model)

    private var loggedInBody: some View {
        // fix3: plain ZStack, first child an opaque Color that pins the
        // stack to the proposed (screen) size — exactly the 0.3.1 structure
        // that rendered centered. The fix2 GeometryReader wrapper plus the
        // unbounded maxWidth/maxHeight background as first child let the
        // content lay out ~740pt wide, shifting every centered element
        // ~170pt right and clipping the avatar and stats card.
        ZStack(alignment: .top) {
            Color(.systemBackground)
            // The page's ONE background: the avatar-tinted layer fills the
            // whole page and stays fixed while the content scrolls over it.
            headerBackground
            ScrollView {
                VStack(spacing: 20) {
                    ScrollTopProbe(minY: $contentTopMinY)
                    headerContent(topPadding: (topSafeArea > 0 ? topSafeArea : 47) + 16)
                    statsRow
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.horizontal, 16)
                    collectionsSection
                        .padding(.horizontal, 16)
                    discoverSection
                        .padding(.horizontal, 16)
                    shortcutsSection
                        .padding(.horizontal, 16)
                    PlayerClearanceSpacer()
                }
            }
            .pullToZoom(pull: $pull, isAtTop: isAtTopBinding)
            .scrollEdgeEffectStyle(.soft, for: .top)
            // Read-only safe-area probe: a GeometryReader in .background
            // measures without participating in layout, so it cannot widen
            // the page the way the fix2 wrapper did.
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { topSafeArea = proxy.safeAreaInsets.top }
                        .onChange(of: proxy.safeAreaInsets.top) { topSafeArea = $0 }
                }
            }
        }
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
        .modifier(MineToolbarScheme(scheme: headerAssets.map { $0.isDark ? .dark : .light }))
        .task(id: avatarURL) {
            guard let url = avatarURL else { headerAssets = nil; return }
            let provider = DetailArtworkProvider.shared
            if let cached = await provider.cachedAssets(for: url, vivid: true) {
                headerAssets = cached
            } else {
                headerAssets = await provider.assets(for: url, vivid: true)
            }
        }
    }

    /// Full-page avatar-tinted background that pull-to-zoom can actually
    /// scale: a real image, not solid black (on which the 1.2x zoom was
    /// invisible). No fixed height: it is the page background, not a header.
    private var headerBackground: some View {
        Group {
            if let assets = headerAssets {
                ZStack {
                    assets.background
                    if let blurred = assets.blurredImage {
                        Image(decorative: blurred, scale: 1)
                            .resizable()
                            .scaledToFill()
                            // fix3: 0.22 washed the avatar out; 0.42 lets its
                            // color actually reach the page.
                            .opacity(0.42)
                    }
                    // fix3: one very slow flowing light (MeloX "流动光影背景"):
                    // a soft white bloom drifting side to side, 7s cycle,
                    // opacity 0.05-0.12, frozen under Reduce Motion. No new color.
                    if !reduceMotion {
                        Circle()
                            .fill(.white.opacity(0.08))
                            .frame(width: 280, height: 280)
                            .blur(radius: 70)
                            .offset(x: flowPhase ? 110 : -110, y: -60)
                            .onAppear {
                                withAnimation(.linear(duration: 7).repeatForever(autoreverses: true)) {
                                    flowPhase = true
                                }
                            }
                    }
                    LinearGradient(colors: assets.isDark
                        ? [.black.opacity(0.08), .black.opacity(0.24), .black.opacity(0.40)]
                        // fix3: the white wash ended at 0.30 — together with
                        // the 30%-color palette it made the muddy lavender.
                        // Now it only reaches 0.12, so the tinted color stays.
                        : [.white.opacity(0.02), .white.opacity(0.06), .white.opacity(0.12)],
                        startPoint: .top, endPoint: .bottom)
                }
            } else {
                Color(.systemBackground)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scaleEffect(PullZoomMetrics.scale(for: pull), anchor: .top)
        .clipped()
    }

    /// Nickname/avatar foreground follows the palette: white on a dark
    /// avatar tint, primary on a light one (or on the plain fallback).
    private var headerForeground: Color { (headerAssets?.isDark ?? false) ? .white : .primary }

    // MARK: - Header

    private func headerContent(topPadding: CGFloat) -> some View {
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
        .padding(.top, topPadding)
        // fix3: explicit horizontal bound so the centered header can never
        // drift with its container again.
        .padding(.horizontal, 16)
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

    // MARK: - Stats card (MeloX model: one small material card, not a page layer)

    private var likedCount: Int { account.likedTrackIDs.count }
    private var playlistCount: Int { account.userPlaylists.count }
    private var historyCount: Int { recents.value.count }

    private var statsRow: some View {
        HStack(spacing: 0) {
            statCell(title: "我喜欢", value: "\(likedCount)", action: openLiked)
            Divider().frame(height: 30)
            statCell(title: "歌单", value: "\(playlistCount)", action: openCreatedPlaylists)
            Divider().frame(height: 30)
            statCell(title: "历史", value: "\(historyCount)", action: openRecents)
            Divider().frame(height: 30)
            statCell(title: "常听", value: totalPlays.map(String.init) ?? "—", action: openRanking)
        }
        .padding(.vertical, 14)
        .frame(maxWidth: 340)
        // fix3: ultraThinMaterial on the washed-out lavender background was
        // only ~10 shades brighter than the page — the card edge vanished.
        // Opaque secondary background + hairline stroke, same as the
        // "发现" card, so the card reads against any avatar tint.
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func statCell(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(value)
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(title)
                    .font(.caption)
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
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    playlistRow(item)
                        .staggerAppear(index: index)
                }
            }
        case .subscribed:
            let items = account.subscribedPlaylists.filter { matches($0.name) }
            if items.isEmpty {
                segmentEmptyNote(account.subscribedPlaylists.isEmpty ? "暂无收藏歌单" : "没有匹配的歌单")
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    playlistRow(item)
                        .staggerAppear(index: index)
                }
            }
        case .albums:
            let items = account.likedAlbums.filter { matches($0.name) }
            if items.isEmpty {
                segmentEmptyNote(account.likedAlbums.isEmpty ? "还没有收藏专辑" : "没有匹配的专辑")
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    albumRow(item)
                        .staggerAppear(index: index)
                }
            }
        case .artists:
            let items = account.likedArtists.filter { matches($0.name) }
            if items.isEmpty {
                segmentEmptyNote(account.likedArtists.isEmpty ? "还没有收藏歌手" : "没有匹配的歌手")
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    artistRow(item)
                        .staggerAppear(index: index)
                }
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
        .cardTransitionSource(for: .playlist(playlist.id))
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
        .cardTransitionSource(for: .album(album.id))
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
        .cardTransitionSource(for: .artist(artist.id))
    }

    // MARK: - Discover menu (MeloX SettingsHomeSectionCard model)

    /// One new group after the playlists, before the shortcuts. Only rows
    /// whose SF Symbol is already used somewhere in Ema: `calendar` (daily),
    /// `chart.bar.xaxis` (play ranking), `star.fill` (collections). No icon
    /// for 排行榜 could be verified in the codebase, so that row is left out
    /// rather than invented.
    private var discoverSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("发现")
                .font(.headline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
            VStack(spacing: 0) {
                discoverRow(title: "每日推荐", subtitle: "每日为你推荐", icon: "calendar") {
                    requireLogin { openDestination(.daily) }
                }
                Divider().padding(.leading, 58)
                if account.provider.supports(.playRanking) {
                    discoverRow(title: "播放排行", subtitle: "本周 / 总榜", icon: "chart.bar.xaxis") {
                        requireLogin { openDestination(.playRanking) }
                    }
                    Divider().padding(.leading, 58)
                }
                discoverRow(title: "我的收藏", subtitle: "歌单 / 专辑 / 歌手汇总", icon: "star.fill") {
                    requireLogin { openDestination(.collections) }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )
        }
    }

    private func discoverRow(title: String, subtitle: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .frame(minHeight: 68)
            .contentShape(Rectangle())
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
            // navigationBar only: forcing a scheme on .tabBar drops the
            // inherited .tint(Theme.accent), so the Mine tab never showed
            // the red selected state (fix3).
            content.toolbarColorScheme(scheme, for: .navigationBar)
        } else {
            content
        }
    }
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
