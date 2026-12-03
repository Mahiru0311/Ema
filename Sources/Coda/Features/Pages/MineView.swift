#if os(iOS)
import SwiftUI

/// The Mine tab: a clean, minimalist Apple Music-style profile page with
/// fluid, high-craft animations and zero clutter:
/// 1. Parallax pull-to-stretch avatar with audio-reactive breathing halo &
///    a Liquid Glass live-playing status pill.
/// 2. 4-cell quick stats card (我喜欢 / 歌单 / 历史 / 常听).
/// 3. Single centerpiece "本周听歌" hero card (goal ring + interactive 7-day bars).
/// 4. Clean, grouped action cards (发现 & 常用功能).
struct MineView: View {
    @Binding var showLogin: Bool
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var kugouAuth = KugouMusicAuth.shared
    @ObservedObject private var recents = SidebarResources.recents
    @Environment(\.openDestination) private var openDestination
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showSettings = false
    @State private var loginProvider: MusicProvider?
    @State private var totalPlays: Int?
    @State private var totalPlaysKey: String?
    @State private var allTimeRecords: [PlayRecordItem] = []
    @State private var listeningDays: [String: TimeInterval] = [:]

    /// Animated hero values.
    @State private var displayedWeekSeconds: Double = 0
    @State private var displayedTotalSeconds: Double = 0
    @State private var displayedRingProgress: Double = 0

    /// Top safe-area inset measured without participating in layout.
    @State private var topSafeArea: CGFloat = 0
    @State private var playerPillTapTrigger = 0
    @State private var showStickyHeader = false
    @State private var rowTapTriggers: [String: Int] = [:]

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

    // MARK: - Logged out

    private var loggedOutBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                loginCard
                    .padding(.top, 32)
                    .staggerAppear(index: 0)
                groupedCard {
                    shortcutsSection
                }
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

    // MARK: - Logged in (minimalist, fluid animations)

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
                .staggerAppear(index: 0)
                .scrollCardReveal()

                ListeningHeroCard(
                    weekDurationText: Self.formatListeningDuration(displayedWeekSeconds),
                    totalDurationText: estimatedAllTimeSeconds == nil ? nil : Self.formatListeningDuration(displayedTotalSeconds),
                    ringProgress: displayedRingProgress,
                    streakDays: streakDays,
                    last7DayCounts: last7DayCounts
                )
                .padding(.horizontal, 16)
                .staggerAppear(index: 1)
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

                groupedCard {
                    discoverSection
                }
                .padding(.horizontal, 16)
                .staggerAppear(index: 2)
                .scrollCardReveal()

                groupedCard {
                    shortcutsSection
                }
                .padding(.horizontal, 16)
                .staggerAppear(index: 3)
                .scrollCardReveal()

                todayFooter
                    .padding(.horizontal, 20)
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
        .onScrollGeometryChange(for: Bool.self) { geo in
            geo.contentOffset.y > 125
        } action: { _, collapsed in
            guard showStickyHeader != collapsed else { return }
            withAnimation(reduceMotion ? .linear(duration: 0.14) : AppAnimation.spring) {
                showStickyHeader = collapsed
            }
        }
        .overlay(alignment: .top) {
            if showStickyHeader {
                stickyCompactHeader
                    .padding(.top, (topSafeArea > 0 ? topSafeArea : 47) + 4)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.92))
                    )
            }
        }
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var stickyCompactHeader: some View {
        HStack(spacing: 8) {
            avatarCircle(size: 26)
            Text(displayNickname)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            if player.isPlaying {
                MiniEqualizerBars(isPlaying: true, reduceMotion: reduceMotion)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .compatGlass(in: Capsule())
        .shadow(color: .black.opacity(0.08), radius: 10, x: 0, y: 4)
        .onTapGesture {
            if player.hasCurrentTrack {
                playerPillTapTrigger += 1
                player.showNowPlaying = true
            }
        }
    }

    private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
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
        avatarCircle(size: 88)
    }

    private func avatarCircle(size: CGFloat) -> some View {
        Group {
            if let url = avatarURL {
                CachedAsyncImage(url: url, animated: false) {
                    avatarPlaceholder(size: size)
                }
            } else {
                avatarPlaceholder(size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private func avatarPlaceholder(size: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color.primary.opacity(0.16))
            Image(systemName: "person.fill")
                .font(.system(size: size * 0.45))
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

    private var vipBadge: String? {
        guard account.hasAuthCookie, isKugou else { return nil }
        return kugouAuth.vipBadge
    }

    // MARK: - Stats & Data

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

    // MARK: - Listening metrics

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

    static func formatListeningDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total) 秒" }
        let minutes = total / 60
        if minutes < 60 { return "\(minutes) 分钟" }
        return "\(minutes / 60) 小时 \(minutes % 60) 分钟"
    }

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
    }

    // MARK: - Discover & Shortcuts

    private var discoverSection: some View {
        VStack(spacing: 0) {
            shortcutRow(title: "每日推荐", icon: "calendar") {
                requireLogin { openDestination(.daily) }
            }
            if account.provider.supports(.playRanking) {
                Divider()
                shortcutRow(title: "播放排行", icon: "chart.bar.xaxis") {
                    requireLogin { openDestination(.playRanking) }
                }
            }
            Divider()
            shortcutRow(title: "我的收藏", icon: "star") {
                requireLogin { openDestination(.collections) }
            }
        }
    }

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
        let trigger = rowTapTriggers[title, default: 0]
        return Button {
            rowTapTriggers[title, default: 0] += 1
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 28)
                    .symbolEffect(.bounce, value: trigger)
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
        .sensoryFeedback(.selection, trigger: trigger)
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
