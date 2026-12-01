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
/// - Inside the page: a 4-cell stats card, the listening showcase (fix3:
///   weekly true listening time from the local daily record, this week's
///   top songs/artists from the Kugou ranking, a 7-day bar strip from the
///   recent 500 plays, and a "today" closing row — playlists live in
///   Library now, so Mine shows no playlist list), the "发现" menu group
///   (daily / play ranking / collections), and shortcut rows (FM, downloads,
///   cloud, settings, logout). Glass stays on popups/buttons/Tab Bar, not
///   on list rows or cards (except the small stats card's material and the
///   circular search button).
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
    @State private var totalPlays: Int?
    @State private var totalPlaysKey: String?
    /// fix3 showcase data (all real, nothing invented): this week's Kugou
    /// ranking, and the local daily listening record (true seconds,
    /// accumulated from v0.3.3 on — see ListeningStatsStore).
    @State private var weekRecords: [PlayRecordItem] = []
    @State private var weekRecordsKey: String?
    @State private var listeningDays: [String: TimeInterval] = [:]
    /// Palette of this week's most-played cover, for the hero card tint.
    @State private var topCoverAssets: DetailArtworkAssets?
    /// Animated hero values (counters animate from Double, never from a
    /// String; ring trims 0 -> progress over 1.2s easeInOut).
    @State private var displayedWeekSeconds: Double = 0
    @State private var displayedRingProgress: Double = 0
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
            await loadWeekRanking()
            listeningDays = ListeningStatsStore.shared.load()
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
                    listeningShowcase
                        .padding(.horizontal, 16)
                    discoverSection
                        .padding(.horizontal, 16)
                    todayFooter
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
            allTimeRecords = records
            totalPlays = records.reduce(0) { $0 + $1.playCount }
            totalPlaysKey = key
        } catch {
            allTimeRecords = []
            totalPlays = nil
        }
    }

    // MARK: - Listening showcase (fix3)

    /// Weekly goal for the hero ring (MeloX model: a visible target beats a
    /// bare number). 7 hours a week.
    private static let weeklyGoalSeconds: TimeInterval = 7 * 3600

    /// True listened seconds this week (local daily record, from v0.3.3 on).
    private var weekSeconds: TimeInterval {
        ListeningStatsStore.seconds(inLastDays: 7, of: listeningDays)
    }

    private var streakDays: Int {
        ListeningStatsStore.streakDays(in: listeningDays)
    }

    /// Estimated all-time listening: sum of ranking playCount x song
    /// duration. Melodius is explicit that real listening time is actual
    /// milliseconds played, not duration sums — this is shown ONLY with the
    /// "估算" label and a footnote saying skips inflate it.
    private var estimatedAllTimeSeconds: TimeInterval? {
        guard let totalPlays, totalPlays > 0 else { return nil }
        // Reuse the all-time records loaded for totalPlays when available;
        // totalPlays itself is the sum of those same records' playCounts.
        return allTimeRecords.reduce(0) { $0 + TimeInterval($1.playCount) * $1.song.duration }
    }

    @State private var allTimeRecords: [PlayRecordItem] = []

    /// Today, from the recent-500 plays (true count; minutes estimated
    /// from durations unless the local record already has real seconds).
    private var todayPlayCount: Int {
        recents.value.filter { Calendar.current.isDateInToday($0.playedAt) }.count
    }

    private var todaySecondsText: String {
        let real = ListeningStatsStore.seconds(in: listeningDays, on: Date())
        if real > 0 { return Self.formatListeningDuration(real) }
        let estimated = recents.value
            .filter { Calendar.current.isDateInToday($0.playedAt) }
            .reduce(0) { $0 + $1.song.duration }
        guard estimated > 0 else { return "" }
        return Self.formatListeningDuration(estimated) + "（估算）"
    }

    /// Plays per day for the last 7 days, from the recent-500 `playedAt`
    /// stamps. Only valid inside that 500-play window — the caption says so.
    private var last7DayCounts: [Int] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<7).map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            return recents.value.filter { calendar.isDate($0.playedAt, inSameDayAs: day) }.count
        }.reversed()
    }

    private var topArtistsByPlays: [(name: String, plays: Int)] {
        var totals: [String: Int] = [:]
        for record in weekRecords {
            let name = record.song.artists.first?.name ?? record.song.artistNames
            guard !name.isEmpty else { continue }
            totals[name, default: 0] += record.playCount
        }
        return totals.sorted { $0.value > $1.value }.prefix(3).map { ($0.key, $0.value) }
    }

    static func formatListeningDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total) 秒" }
        let minutes = total / 60
        if minutes < 60 { return "\(minutes) 分钟" }
        return "\(minutes / 60) 小时 \(minutes % 60) 分钟"
    }

    /// Hero + top songs + top artists. Only groups that have content render
    /// (ShoutKit rule); the hero itself always renders because the weekly
    /// goal ring is meaningful even at 0 — with copy that says the count
    /// starts with this update.
    private var listeningShowcase: some View {
        VStack(alignment: .leading, spacing: 16) {
            listeningHero
            if !weekRecords.isEmpty {
                weekTopSongs
            }
            if !topArtistsByPlays.isEmpty {
                topArtists
            }
        }
    }

    private var listeningHero: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("本周听歌")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(Self.formatListeningDuration(displayedWeekSeconds))
                        .font(.system(size: 34, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("实际收听时长 · 自本次更新起累计")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(spacing: 6) {
                    ZStack {
                        Circle()
                            .stroke(Theme.accent.opacity(0.15), lineWidth: 7)
                        Circle()
                            .trim(from: 0, to: displayedRingProgress)
                            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeInOut(duration: 1.2), value: displayedRingProgress)
                        Text("\(Int((displayedRingProgress * 100).rounded()))%")
                            .font(.system(size: 13, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(.primary)
                    }
                    .frame(width: 64, height: 64)
                    Text("目标 7 小时/周")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if streakDays >= 1 {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(Theme.accent)
                    Text("连续听歌 \(streakDays) 天")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("每天听满 1 分钟即打卡")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .staggerAppear(index: 1)
            }
            // 7-day strip (iKoda "today + week" model, Melodius intensity
            // buckets): counts per day, accent opacity by intensity.
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(Array(last7DayCounts.enumerated()), id: \.offset) { index, count in
                        let maxCount = max(last7DayCounts.max() ?? 0, 1)
                        let fraction = Double(count) / Double(maxCount)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Theme.accent.opacity(count == 0 ? 0.12 : 0.35 + 0.65 * fraction))
                            .frame(maxWidth: .infinity)
                            .frame(height: max(6, 36 * fraction))
                            .staggerAppear(index: index)
                    }
                }
                .frame(height: 36)
                Text("最近 7 天播放 · 基于最近 500 条记录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let estimated = estimatedAllTimeSeconds, estimated > 0 {
                Text("全部播放约 \(Self.formatListeningDuration(estimated))（估算）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("按播放次数 × 歌曲时长估算，切歌、跳过会高估，仅供参考。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(.secondarySystemBackground))
                .overlay {
                    // Folia "background color comes from the content":
                    // this week's Top-1 cover tint, accent gradient fallback.
                    // (Color and LinearGradient are different ShapeStyles,
                    // so the two branches are spelled out instead of `??`.)
                    if let tint = topCoverAssets?.background {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(tint.opacity(0.22))
                    } else {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(Theme.accentGradient.opacity(0.22))
                    }
                }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2)) {
                displayedWeekSeconds = weekSeconds
                displayedRingProgress = min(weekSeconds / Self.weeklyGoalSeconds, 1)
            }
        }
        .onChange(of: weekSeconds) { newValue in
            withAnimation(.easeInOut(duration: 1.2)) {
                displayedWeekSeconds = newValue
                displayedRingProgress = min(newValue / Self.weeklyGoalSeconds, 1)
            }
        }
    }

    private var weekTopSongs: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { openRanking() } label: {
                HStack {
                    Text("本周常听")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            ForEach(Array(weekRecords.prefix(3).enumerated()), id: \.element.song.id) { index, record in
                Button { openRanking() } label: {
                    HStack(spacing: 12) {
                        CachedAsyncImage(url: record.song.album.picUrl?.resizedImageURL(88), animated: false)
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.song.name)
                                .font(Theme.Typography.cardTitle)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(record.song.artistNames)
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text("\(record.playCount) 次")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .staggerAppear(index: index)
            }
        }
    }

    private var topArtists: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("常听歌手")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
            ForEach(Array(topArtistsByPlays.enumerated()), id: \.offset) { index, entry in
                HStack(spacing: 12) {
                    Text("\(index + 1)")
                        .font(.system(size: 15, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.accent)
                        .frame(width: 24)
                    Text(entry.name)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(entry.plays) 次")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .staggerAppear(index: index)
            }
            Text("按播放次数聚合")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// iKoda closing row: today at the foot of the page.
    private var todayFooter: some View {
        HStack(spacing: 6) {
            Image(systemName: "calendar")
                .foregroundStyle(Theme.accent)
            if todayPlayCount > 0 {
                Text("今天听了 \(todayPlayCount) 首")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if !todaySecondsText.isEmpty {
                    Text("· \(todaySecondsText)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("今天还没听歌")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 4)
    }

    private func loadWeekRanking() async {
        guard account.provider.supports(.playRanking), account.isLoggedIn else {
            weekRecords = []
            weekRecordsKey = nil
            return
        }
        let key = account.offlineScope ?? "guest"
        guard weekRecordsKey != key else { return }
        do {
            let records = try await PlatformMusicAPI.shared.playRecords(week: true)
            weekRecords = records
            weekRecordsKey = key
            if let cover = records.first?.song.album.picUrl?.resizedImageURL(320) {
                topCoverAssets = await DetailArtworkProvider.shared.assets(for: cover)
            }
        } catch {
            weekRecords = []
        }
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

#endif
