#if os(iOS)
import SwiftUI

/// Filter categories for the Mine showcase buffet so the user can browse
/// all cards or narrow down by theme with a sliding glass pill.
private enum ShowcaseFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case rhythm = "节律"
    case heatmap = "热力"
    case ranking = "排行"

    var id: String { rawValue }
}

/// The Mine tab: Apple Music account-page model on the neutral system
/// background, elevated with scroll-driven card reveals, an audio-reactive
/// breathing avatar halo, interactive charts, and Liquid Glass controls.
struct MineView: View {
    @Binding var showLogin: Bool
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var kugouAuth = KugouMusicAuth.shared
    @ObservedObject private var recents = SidebarResources.recents
    @Environment(\.openDestination) private var openDestination
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
    @State private var topSafeArea: CGFloat = 0

    @State private var selectedFilter: ShowcaseFilter = .all
    @Namespace private var filterNamespace
    @State private var playerPillTapTrigger = 0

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

    private var loggedOutBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                loginCard
                    .padding(.top, 32)
                    .staggerAppear(index: 0)
                VStack(spacing: 0) {
                    shortcutsSection
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(mineCardFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )
                .padding(.horizontal, 16)
                .padding(.top, 24)
                .padding(.bottom, 16)
                .staggerAppear(index: 1)
                PlayerClearanceSpacer()
            }
        }
        .appRootNavigationTitle(String(localized: "我的"))
    }

    private var loginCard: some View {
        ContentUnavailableView {
            Label("登录后同步你的音乐", systemImage: "person.crop.circle.badge.exclamationmark")
                .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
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
                .scrollCardReveal()

                listeningShowcase
                    .padding(.horizontal, 16)

                DiscoverHoneycombSection(
                    onDaily: { requireLogin { openDestination(.daily) } },
                    onRanking: { requireLogin { openDestination(.playRanking) } },
                    onCollections: { requireLogin { openDestination(.collections) } },
                    showsRanking: account.provider.supports(.playRanking)
                )
                .padding(.horizontal, 16)
                .scrollCardReveal()

                optionsShowcase
                    .padding(.horizontal, 16)

                todayFooter
                    .padding(.horizontal, 16)
                    .scrollCardReveal()

                VStack(spacing: 0) {
                    shortcutsSection
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(mineCardFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.primary.opacity(0.06), lineWidth: 1)
                )
                .padding(.horizontal, 16)
                .scrollCardReveal()

                PlayerClearanceSpacer()
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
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

    // MARK: - Header (Parallax Pull-to-Stretch + Audio-Reactive Breathing Halo)

    private func headerContent(topPadding: CGFloat) -> some View {
        VStack(spacing: 10) {
            ZStack {
                if !reduceMotion {
                    avatarBreathingHalo
                }
                avatarView
                    .overlay {
                        Circle()
                            .stroke(Theme.accent.opacity(player.isPlaying ? 0.55 : 0.18), lineWidth: 2)
                    }
                    .shadow(color: Theme.accent.opacity(player.isPlaying ? 0.24 : 0.08), radius: 14, x: 0, y: 6)
            }
            .visualEffect { content, proxy in
                let minY = proxy.frame(in: .scrollView).minY
                let pull = max(0, minY)
                let scale = reduceMotion ? 1.0 : 1.0 + min(pull / 320, 0.18)
                return content
                    .scaleEffect(scale, anchor: .bottom)
                    .offset(y: reduceMotion ? 0 : -pull * 0.15)
            }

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
                        .shimmerSweep(duration: 3.5)
                        .clipShape(Capsule())
                }
            }

            liveStatusPill
        }
        .frame(maxWidth: .infinity)
        .padding(.top, topPadding)
        .padding(.horizontal, 16)
    }

    private var avatarBreathingHalo: some View {
        PhaseAnimator([false, true]) { expanded in
            ZStack {
                Circle()
                    .stroke(
                        Theme.accent.opacity(expanded ? (player.isPlaying ? 0.04 : 0.02) : (player.isPlaying ? 0.34 : 0.16)),
                        lineWidth: player.isPlaying ? 2.5 : 1.5
                    )
                    .frame(width: 96, height: 96)
                    .scaleEffect(expanded ? (player.isPlaying ? 1.30 : 1.16) : 0.98)
                Circle()
                    .fill(Theme.accent.opacity(expanded ? 0.02 : (player.isPlaying ? 0.12 : 0.05)))
                    .frame(width: 92, height: 92)
                    .scaleEffect(expanded ? 1.18 : 0.96)
            }
        } animation: { _ in
            .easeInOut(duration: player.isPlaying ? 1.5 : 2.8)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var liveStatusPill: some View {
        if let track = player.currentTrack {
            Button {
                playerPillTapTrigger += 1
                player.showNowPlaying = true
            } label: {
                HStack(spacing: 7) {
                    MiniEqualizerBars(isPlaying: player.isPlaying, reduceMotion: reduceMotion)
                    Text(track.name)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .compatGlass(interactive: true, in: Capsule())
            }
            .buttonStyle(.pressable)
            .sensoryFeedback(.impact(weight: .light), trigger: playerPillTapTrigger)
            .transition(.scale(scale: 0.9).combined(with: .opacity))
        } else {
            Text(account.provider.name)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.05), in: Capsule())
        }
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

    private static let weeklyGoalSeconds: TimeInterval = 7 * 3600

    private var weekSeconds: TimeInterval {
        ListeningStatsStore.seconds(inLastDays: 7, of: listeningDays)
    }

    private var streakDays: Int {
        ListeningStatsStore.streakDays(in: listeningDays)
    }

    private var estimatedAllTimeSeconds: TimeInterval? {
        guard let totalPlays, totalPlays > 0 else { return nil }
        return allTimeRecords.reduce(0) { $0 + TimeInterval($1.playCount) * $1.song.duration }
    }

    @State private var allTimeRecords: [PlayRecordItem] = []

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

    private var listeningShowcase: some View {
        VStack(alignment: .leading, spacing: 16) {
            ListeningHeroCard(
                weekDurationText: Self.formatListeningDuration(displayedWeekSeconds),
                totalDurationText: estimatedAllTimeSeconds == nil ? nil : Self.formatListeningDuration(displayedTotalSeconds),
                ringProgress: displayedRingProgress,
                streakDays: streakDays,
                last7DayCounts: last7DayCounts
            )
            .scrollCardReveal()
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
                    .scrollCardReveal()
            }
            if !topArtistsByPlays.isEmpty {
                TopArtistsCard(entries: topArtistsByPlays)
                    .scrollCardReveal()
            }
            if !listeningDays.isEmpty {
                ListeningHeatmapCard(days: listeningDays)
                    .scrollCardReveal()
            }
        }
    }

    // MARK: - fix6 展示合集（自选）

    private var optionsShowcase: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text("更多展示 · 自选")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                Text("喜欢哪个就留哪个，不喜欢的告诉我删掉，之后再排版")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)

            showcaseFilterBar

            Group {
                if !recents.value.isEmpty && (selectedFilter == .all || selectedFilter == .rhythm) {
                    OptionListeningClockView(hourCounts: hourCounts24, peakHour: peakHour)
                        .scrollCardReveal()
                }
                if !recents.value.isEmpty && (selectedFilter == .all || selectedFilter == .heatmap) {
                    OptionWeekdayHourHeatmapView(counts: weekdayHourCounts)
                        .scrollCardReveal()
                }
                if !listeningDays.isEmpty && (selectedFilter == .all || selectedFilter == .heatmap) {
                    OptionYearHeatmapView(days: listeningDays)
                        .scrollCardReveal()
                }
                if !listeningDays.isEmpty && (selectedFilter == .all || selectedFilter == .rhythm) {
                    OptionStreakCalendarView(days: listeningDays, streakDays: streakDays)
                        .scrollCardReveal()
                    OptionMonthCompareView(thisMonthSeconds: monthSeconds.this, lastMonthSeconds: monthSeconds.last)
                        .scrollCardReveal()
                }
                if !weekRecords.isEmpty && (selectedFilter == .all || selectedFilter == .ranking) {
                    OptionTopSongsCarouselView(records: Array(weekRecords.prefix(5))) { openRanking() }
                        .scrollCardReveal()
                    if let topRecord = weekRecords.first {
                        OptionVinylTopSongView(record: topRecord)
                            .scrollCardReveal()
                    }
                    OptionWrappedReportView(
                        weekDurationText: Self.formatListeningDuration(weekSeconds),
                        totalDurationText: estimatedAllTimeSeconds == nil ? nil : Self.formatListeningDuration(estimatedAllTimeSeconds ?? 0),
                        topSongName: weekRecords.first?.song.name ?? "",
                        topArtistName: topArtistsByPlays.first?.name ?? ""
                    )
                    .scrollCardReveal()
                }
            }
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.96)),
                removal: .opacity
            ))
        }
    }

    private var showcaseFilterBar: some View {
        HStack(spacing: 6) {
            ForEach(ShowcaseFilter.allCases) { filter in
                let isSelected = selectedFilter == filter
                Button {
                    withAnimation(AppAnimation.spring) {
                        selectedFilter = filter
                    }
                } label: {
                    Text(filter.rawValue)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .white : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Theme.accent)
                                    .matchedGeometryEffect(id: "showcase-filter-pill", in: filterNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(mineCardFill, in: Capsule())
        .overlay(
            Capsule().stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .sensoryFeedback(.selection, trigger: selectedFilter)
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
        HStack(spacing: 8) {
            Circle()
                .fill(todayPlayCount > 0 ? Theme.accent : Color.secondary.opacity(0.4))
                .frame(width: 7, height: 7)
            Image(systemName: "calendar")
                .foregroundStyle(Theme.accent)
            if todayPlayCount > 0 {
                Text("今天听了 \(todayPlayCount) 首")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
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
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(InteractiveRowStyle(cornerRadius: 12))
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
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(InteractiveRowStyle(cornerRadius: 12))
    }
}

/// Three-bar animated equalizer for the Mine live status pill.
private struct MiniEqualizerBars: View {
    let isPlaying: Bool
    let reduceMotion: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { index in
                equalizerBar(index: index)
            }
        }
        .frame(width: 12, height: 12)
    }

    @ViewBuilder
    private func equalizerBar(index: Int) -> some View {
        if isPlaying && !reduceMotion {
            PhaseAnimator([false, true]) { tall in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Theme.accent)
                    .frame(width: 2.5, height: tall ? [11, 8, 12][index] : [4, 11, 5][index])
            } animation: { _ in
                .easeInOut(duration: 0.36 + Double(index) * 0.11)
            }
        } else {
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(Theme.accent)
                .frame(width: 2.5, height: [5, 9, 6][index])
        }
    }
}

#endif
