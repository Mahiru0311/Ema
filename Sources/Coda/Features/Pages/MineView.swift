#if os(iOS)
import SwiftUI

/// The Mine tab: Sherry-style profile page (style/layout only, no Sherry code).
///
/// Logged in (fix4): a plain `ScrollView` on the system background —
/// Apple Music account-page model: one neutral background, a centered
/// identity header, grouped cards (stats, listening showcase, "发现",
/// shortcuts). The avatar is a normal 88pt circle and never drives the
/// page color; there is no avatar tint, no cover tint, no blue or purple
/// anywhere. fix2/fix3 proved the tinted full-page background (a ZStack
/// sibling with `.frame(maxWidth: .infinity, maxHeight: .infinity)`) lets
/// the page lay out ~735pt wide on a 402pt phone, so the ZStack is gone
/// entirely — the ScrollView is the root, exactly like Home/Library.
/// Top padding is safe area + 16pt, centered 88pt circular avatar, 20pt
/// bold nickname + VIP badge (9pt capsule, only when VIP data exists).
/// The status bar follows the system background (no `.toolbarColorScheme`
/// at all — forcing one on `.tabBar` killed the red selected tab, fix3).
/// The stats live in one small opaque card (MeloX, maxWidth 340, 30pt
/// dividers, unknown "—"). No nav bar, no settings gear, no pull-to-zoom
/// (its only target, the tinted background, is gone).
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
///   Library now, so Mine shows no playlist list; fix5: the hero shows
///   BOTH the weekly real time and the all-time estimate as two big
///   numbers, plus a 4-week heatmap), the "发现" honeycomb cluster
///   (daily / play ranking / collections — its own prominent place, not
///   settings-style rows), and shortcut rows (FM, downloads, cloud,
///   settings, logout). Glass stays on popups/buttons/Tab Bar, not
///   on list rows or cards (except the circular search button).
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

    @State private var showSettings = false
    /// Which provider the login card asks for. The card names its provider
    /// explicitly (Kugou primary, Qishui secondary) instead of going through
    /// the current-provider `showLogin` sheet.
    @State private var loginProvider: MusicProvider?
    @State private var totalPlays: Int?
    @State private var totalPlaysKey: String?
    /// fix3 showcase data (all real, nothing invented): this week's Kugou
    /// ranking, and the local daily listening record (true seconds,
    /// accumulated from v0.3.3 on — see ListeningStatsStore).
    @State private var weekRecords: [PlayRecordItem] = []
    @State private var weekRecordsKey: String?
    @State private var listeningDays: [String: TimeInterval] = [:]
    /// Animated hero values (counters animate from Double, never from a
    /// String; ring trims 0 -> progress over 1.2s easeInOut).
    @State private var displayedWeekSeconds: Double = 0
    @State private var displayedTotalSeconds: Double = 0
    @State private var displayedRingProgress: Double = 0
    /// Top safe-area inset, read from a GeometryReader in `.background`
    /// (a read-only probe: it measures without participating in layout).
    /// 0 until the reader reports; the fallback below covers a reader
    /// that never fires.
    @State private var topSafeArea: CGFloat = 0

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

    // MARK: - Logged in (neutral system background, Apple Music account-page model)

    private var loggedInBody: some View {
        // fix4: the ScrollView IS the root — no ZStack, no full-page
        // background sibling. 0.3.2/0.3.3 proved the tinted background (a
        // ZStack sibling with .frame(maxWidth: .infinity, maxHeight:
        // .infinity), added by fix2's d9ff267) lets the page lay out ~735pt
        // wide on a 402pt phone: centered content at ~258-371pt instead of
        // 201pt, bars 89pt instead of ~43pt, left-aligned text starting
        // off-screen. fix3 removed the GeometryReader wrapper and the width
        // did not change (~740 -> ~722-735pt), so the wrapper was not the
        // cause. Home and Library are plain ScrollViews too; Mine now is.
        ScrollView {
            VStack(spacing: 20) {
                headerContent(topPadding: (topSafeArea > 0 ? topSafeArea : 47) + 16)
                MineStatsCard(
                    liked: likedCount,
                    playlists: playlistCount,
                    history: historyCount,
                    totalPlays: totalPlays,
                    onLiked: { openLiked() },
                    onPlaylists: { openCreatedPlaylists() },
                    onHistory: { openRecents() },
                    onRanking: { openRanking() }
                )
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.horizontal, 16)
                listeningShowcase
                    .padding(.horizontal, 16)
                // fix5: 发现 has its own prominent place — a honeycomb
                // cluster, not settings-style rows (the user asked why
                // it lived inside Settings).
                DiscoverHoneycombSection(
                    onDaily: { requireLogin { openDestination(.daily) } },
                    onRanking: { requireLogin { openDestination(.playRanking) } },
                    onCollections: { requireLogin { openDestination(.collections) } },
                    showsRanking: account.provider.supports(.playRanking)
                )
                .padding(.horizontal, 16)
                // fix6 展示合集（自选）: the user said the Mine page is
                // too cluttered/messy and not good-looking enough — and
                // told us to put ALL the better-looking pages and
                // animations in, so she can keep a few / delete a few and
                // arrange the layout later. So this is a buffet, not a
                // choice: eight distinct, clearly-numbered options
                // (MineShowcaseOptions.swift), each a separate view with
                // its own data. Nothing here is the "chosen" design —
                // the choice is hers next round.
                optionsShowcase
                    .padding(.horizontal, 16)
                todayFooter
                    .padding(.horizontal, 16)
                shortcutsSection
                    .padding(.horizontal, 16)
                PlayerClearanceSpacer()
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        // Read-only safe-area probe: a GeometryReader in .background
        // measures without participating in layout.
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { topSafeArea = proxy.safeAreaInsets.top }
                    .onChange(of: proxy.safeAreaInsets.top) { topSafeArea = $0 }
            }
        }
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: - Header

    private func headerContent(topPadding: CGFloat) -> some View {
        VStack(spacing: 8) {
            avatarView
            HStack(spacing: 6) {
                Text(displayNickname)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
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
            Circle().fill(Color.primary.opacity(0.16))
            Image(systemName: "person.fill")
                .font(.system(size: 40))
                .foregroundStyle(Color.primary.opacity(0.7))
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

    // MARK: - Stats counts (the card itself lives in MineShowcaseViews.swift)

    private var likedCount: Int { account.likedTrackIDs.count }
    private var playlistCount: Int { account.userPlaylists.count }
    private var historyCount: Int { recents.value.count }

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
            ListeningHeroCard(
                weekDurationText: Self.formatListeningDuration(displayedWeekSeconds),
                totalDurationText: estimatedAllTimeSeconds == nil ? nil : Self.formatListeningDuration(displayedTotalSeconds),
                ringProgress: displayedRingProgress,
                streakDays: streakDays,
                last7DayCounts: last7DayCounts
            )
            .onAppear {
                withAnimation(.easeInOut(duration: 1.2)) {
                    displayedWeekSeconds = weekSeconds
                    displayedRingProgress = min(weekSeconds / Self.weeklyGoalSeconds, 1)
                    displayedTotalSeconds = estimatedAllTimeSeconds ?? 0
                }
            }
            .onChange(of: weekSeconds) { newValue in
                withAnimation(.easeInOut(duration: 1.2)) {
                    displayedWeekSeconds = newValue
                    displayedRingProgress = min(newValue / Self.weeklyGoalSeconds, 1)
                }
            }
            .onChange(of: estimatedAllTimeSeconds) { newValue in
                withAnimation(.easeInOut(duration: 1.2)) {
                    displayedTotalSeconds = newValue ?? 0
                }
            }
            if !weekRecords.isEmpty {
                WeekTopSongsCard(records: Array(weekRecords.prefix(3))) { openRanking() }
            }
            if !topArtistsByPlays.isEmpty {
                TopArtistsCard(entries: topArtistsByPlays)
            }
            // fix5: 4-week heatmap from the real local day record — only
            // once there is at least one day of data.
            if !listeningDays.isEmpty {
                ListeningHeatmapCard(days: listeningDays)
            }
        }
    }

    // MARK: - fix6 展示合集（自选）

    /// fix6: the buffet. Each option is gated on its own data (ShoutKit
    /// rule: only render groups with content) — an option with no data
    /// simply doesn't appear, which is also how she'll see which ones
    /// need more listening history before they mean anything.
    private var optionsShowcase: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text("更多展示 · 自选")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                Text("喜欢哪个就留哪个，不喜欢的告诉我删掉，之后再排版")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
            if !recents.value.isEmpty {
                OptionListeningClockView(hourCounts: hourCounts24, peakHour: peakHour)
                OptionWeekdayHourHeatmapView(counts: weekdayHourCounts)
            }
            if !listeningDays.isEmpty {
                OptionYearHeatmapView(days: listeningDays)
                OptionStreakCalendarView(days: listeningDays, streakDays: streakDays)
                OptionMonthCompareView(thisMonthSeconds: monthSeconds.this, lastMonthSeconds: monthSeconds.last)
            }
            if !weekRecords.isEmpty {
                OptionTopSongsCarouselView(records: Array(weekRecords.prefix(5))) { openRanking() }
                if let topRecord = weekRecords.first {
                    OptionVinylTopSongView(record: topRecord)
                }
                OptionWrappedReportView(
                    weekDurationText: Self.formatListeningDuration(weekSeconds),
                    totalDurationText: estimatedAllTimeSeconds == nil ? nil : Self.formatListeningDuration(estimatedAllTimeSeconds ?? 0),
                    topSongName: weekRecords.first?.song.name ?? "",
                    topArtistName: topArtistsByPlays.first?.name ?? ""
                )
            }
        }
    }

    /// Recent-500 plays bucketed by hour of day (0..23). Drives option 1.
    private var hourCounts24: [Int] {
        var counts = [Int](repeating: 0, count: 24)
        let calendar = Calendar.current
        for item in recents.value {
            counts[calendar.component(.hour, from: item.playedAt)] += 1
        }
        return counts
    }

    /// The hour with the most recent-500 plays (0..23). Drives option 1.
    private var peakHour: Int {
        hourCounts24.enumerated().max(by: { $0.element < $1.element })?.offset ?? 0
    }

    /// Recent-500 plays bucketed by weekday × hour: 7 rows (row 0 = Monday)
    /// × 24 columns. Drives option 2.
    private var weekdayHourCounts: [[Int]] {
        var grid = [[Int]](repeating: [Int](repeating: 0, count: 24), count: 7)
        let calendar = Calendar.current
        for item in recents.value {
            let weekday = calendar.component(.weekday, from: item.playedAt) // 1 = Sunday
            let row = (weekday + 5) % 7 // Monday = 0
            let hour = calendar.component(.hour, from: item.playedAt)
            grid[row][hour] += 1
        }
        return grid
    }

    /// This month vs last month, real accumulated seconds from the local
    /// day record. Drives option 6.
    private var monthSeconds: (this: TimeInterval, last: TimeInterval) {
        let calendar = Calendar.current
        let now = Date()
        let thisMonth = calendar.dateComponents([.year, .month], from: now)
        let lastMonthDate = calendar.date(byAdding: .month, value: -1, to: now) ?? now
        let lastMonth = calendar.dateComponents([.year, .month], from: lastMonthDate)
        var thisSeconds: TimeInterval = 0
        var lastSeconds: TimeInterval = 0
        for (key, seconds) in listeningDays {
            let parts = key.split(separator: "-")
            guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]) else { continue }
            if year == thisMonth.year && month == thisMonth.month {
                thisSeconds += seconds
            } else if year == lastMonth.year && month == lastMonth.month {
                lastSeconds += seconds
            }
        }
        return (thisSeconds, lastSeconds)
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
        } catch {
            weekRecords = []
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

#endif
