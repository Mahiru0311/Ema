import SwiftUI

#if os(iOS)
private struct NowPlayingTransitionNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    var nowPlayingTransitionNamespace: Namespace.ID? {
        get { self[NowPlayingTransitionNamespaceKey.self] }
        set { self[NowPlayingTransitionNamespaceKey.self] = newValue }
    }
}

private struct NativeIPadRoot: View {
    @Binding var path: [Destination]

    var body: some View {
        MainWindow(path: $path)
    }
}

struct IPadSplitStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationSplitViewStyle(.balanced)
    }
}

/// Before iOS 18 SwiftUI inherits UIKit's rotation animation and interpolates
/// the whole player's layout from the old size to the new one, so lyrics and
/// controls are drawn at in-between sizes and clipped while the screen turns.
/// While this flag is set the cover drops that inherited animation: the player
/// takes its final layout at once and turns with the window, like UIKit views.
@MainActor
enum CoverRotation {
    static let didEnd = Notification.Name("CoverRotationDidEnd")
    /// Counted, so a turn that starts before the previous one finishes keeps
    /// the flag set until both have ended.
    private static var active = 0
    static var isActive: Bool { active > 0 }

    static func begin() { active += 1 }

    static func end() {
        guard active > 0 else { return }
        active -= 1
        if active == 0 { NotificationCenter.default.post(name: didEnd, object: nil) }
    }
}

public struct IOSMainWindow: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var player = PlayerService.shared
    @StateObject private var account = AccountStore.shared
    @StateObject private var settings = SettingsManager.shared
    @StateObject private var toasts = ToastCenter.shared
    @StateObject private var updater = IOSUpdater.shared
    @StateObject private var artworkStore = NowPlayingArtworkStore()
    @State private var pendingPlayerDestination: (() -> Void)?
    @Namespace private var nowPlayingTransition
    @Namespace private var cardTransition
    @Environment(\.colorScheme) private var systemColorScheme

    /// The app's intended scheme, read on this ancestor so the search-active
    /// tab environment can't invert it (#31).
    private var resolvedColorScheme: ColorScheme {
        settings.appearance.colorScheme ?? systemColorScheme
    }

    @State private var selectedTab: IOSTab = .home
    /// Set when the search tab must take keyboard focus: sidebar entry, or
    /// tapping the search tab while already on it (ShoutKit reactivation).
    @State private var searchFocusRequested = false
    @State private var searchReselectToken = 0
    /// fix6: the search tab IS the unified search + Explore page (one
    /// page, not the fix5 cover + Explore two layers). Selecting the
    /// island — or re-tapping it — bumps this token: the page slides up
    /// from the bottom with the page spring and the field takes focus
    /// (iPhone only). The cover is gone entirely.
    @State private var searchActivationToken = 0

    @State private var showLogin = false
    @State private var homePath: [Destination] = []
    @State private var searchPath: [Destination] = []
    @State private var libraryPath: [Destination] = []
    @State private var profilePath: [Destination] = []
    @State private var iPadPath: [Destination] = []

    public init() {}

    public var body: some View {
        presentationRoot
            .environment(\.nowPlayingTransitionNamespace, nowPlayingTransition)
            .environment(\.cardTransitionNamespace, cardTransition)
            .modifier(OfflinePlaybackAlert(player: player, onDownloads: { openDestination(.downloaded) }, enabled: !player.showNowPlaying))
            .modifier(MeteredDownloadAlert(enabled: !player.showNowPlaying))
            .environmentObject(player)
            .environmentObject(account)
        .onChange(of: account.sessionRevision) { _ in
            homePath = []; searchPath = []; libraryPath = []; profilePath = []; iPadPath = []
        }
            .environmentObject(settings)
            .environmentObject(toasts)
            .environmentObject(artworkStore)
            .tint(Theme.accent)
            .preferredColorScheme(settings.appearance.colorScheme)
            .environment(\.openLogin, { showLogin = true })
            .environment(\.openDestination, openDestination)
            .modifier(PlaybackLifecycle())
            .modifier(ScreenAwake(enabled: settings.keepNowPlayingAwake && player.showNowPlaying))
            .task {
                // Prepare independently of authentication/download setup and page transitions.
                _ = await ArtworkFlowRenderer.prepared()
            }
            .task {
                if settings.autoClearCacheOnLaunch {
                    await StorageSpaceModel.clearAllCachesOnLaunch()
                }
                await DownloadManager.shared.start()
                await account.bootstrap()
                if settings.autoCheckUpdates {
                    IOSUpdater.shared.check(interactive: false)
                }
            }
            .task(id: needsSharedArtwork) {
                artworkStore.setArtworkNeeded(needsSharedArtwork)
            }
            .sheet(isPresented: $updater.showSheet) {
                IOSUpdaterSheet()
            }
            .sheet(isPresented: $showLogin) {
                LoginSheet()
                    .environmentObject(account)
                    .environmentObject(toasts)
            }
            .modifier(FirstLaunchOnboarding())
            .overlay(alignment: .top) {
                VStack(spacing: 8) {
                    if !player.showNowPlaying, let toast = toasts.current {
                        ToastView(toast: toast)
                            .frame(maxWidth: 460)
                            .padding(.horizontal, 16)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if !player.hasCurrentTrack {
                        PlaybackHandoffBanner()
                    }
                }
                .padding(.top, 8)
            }
            .animation(.spring(duration: 0.3), value: toasts.current)
            .animation(.spring(duration: 0.35), value: player.hasCurrentTrack)
    }

    /// The player loads its own artwork; the shared copy serves the ambient background.
    private var needsSharedArtwork: Bool {
        settings.showMainWindowAmbientBackground
    }

    /// The player is a full-screen cover with the system zoom transition
    /// out of the mini player (iOS 18+; floor is 26.0).
    private var presentationRoot: some View {
        appContent
            .fullScreenCover(isPresented: $player.showNowPlaying, onDismiss: finishPlayerDismissal) {
                systemNowPlayingPresentation
                    .navigationTransition(
                        .zoom(
                            sourceID: NowPlayingTransitionID.surface,
                            in: nowPlayingTransition
                        )
                    )
            }
    }

    private var systemNowPlayingPresentation: some View {
        nowPlayingPresentation()
            .presentationBackground(.clear)
    }

    private func openPlayerDestination(_ destination: Destination) {
        guard player.showNowPlaying else {
            openDestination(destination)
            return
        }
        pendingPlayerDestination = { openDestination(destination) }
        player.showNowPlaying = false
    }

    private func finishPlayerDismissal() {
        let destination = pendingPlayerDestination
        pendingPlayerDestination = nil
        destination?()
    }

    @ViewBuilder
    private var appContent: some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            // iOS floor is 26.0: the native iPad chrome is the only path.
            NativeIPadRoot(path: $iPadPath)
        } else {
            tabInterface
                .overlay {
                    if settings.showMainWindowAmbientBackground {
                        MainWindowAmbientBackground(
                            colors: artworkStore.colors,
                            intensity: settings.mainWindowAmbientBackgroundIntensity
                        )
                        .ignoresSafeArea()
                    }
                }
        }
    }

    private func nowPlayingPresentation(
        showsDismissIndicator: Bool = true
    ) -> some View {
        IOSNowPlayingPresentation(
            isPresented: $player.showNowPlaying,
            showsDismissIndicator: showsDismissIndicator,
            deferDismissCompletion: { pendingPlayerDestination = $0 }
        ) {
            NowPlayingView(onOpenDestination: openPlayerDestination, backgroundColorScheme: resolvedColorScheme)
                .environmentObject(player)
                .environmentObject(account)
                .environmentObject(settings)
        }
        .modifier(NowPlayingLoginPresenter())
        // The cover sits above the root overlay, so it shows toasts itself.
        .modifier(ToastOverlay())
    }

    /// System TabView with the mini player in `tabViewBottomAccessory`
    /// (iOS floor is 26.0; the pre-26 custom tab interface is deleted).
    private var tabInterface: some View {
        iOS26TabView
            .tabBarMinimizeBehavior(.onScrollDown)
            .onChange(of: selectedTab) { _ in
                // fix6: tapping the circular search island selects the
                // unified search + Explore page — the page itself slides
                // up from the bottom (token below) and the field takes
                // focus. No cover anymore.
                if selectedTab == .search {
                    searchActivationToken += 1
                    searchFocusRequested = true
                }
            }
            .onChange(of: searchReselectToken) { _ in
                searchFocusRequested = true
                // Re-tapping the island while already on the search tab
                // does not change selection, so the token is the signal.
                searchActivationToken += 1
            }
            .modifier(MiniPlayerAccessoryModifier(
                transitionNamespace: nowPlayingTransition,
                colorScheme: resolvedColorScheme
            ))
    }

    /// Tab selection that also reports re-taps: tapping the already-selected
    /// search tab does not change `selectedTab`, so `onChange` would never
    /// fire; the reselect token is the re-focus signal instead.
    private var tabSelection: Binding<IOSTab> {
        Binding(
            get: { selectedTab },
            set: { newValue in
                if newValue == selectedTab, newValue == .search {
                    searchReselectToken += 1
                }
                selectedTab = newValue
            }
        )
    }

    private var iOS26TabView: some View {
        TabView(selection: tabSelection) {
            Tab("推荐", systemImage: "house", value: .home) {
                tabStack(.home) { HomeView() }
            }
            // iOS 26 search tab: a standalone circular Liquid Glass island
            // at the right of the bar (Kumone/ShoutKit model). fix6: the
            // island is the entry to ONE unified page — search field +
            // hot search + Explore shelves + results, all on the tab
            // itself (Sherry's search page model: field at the top, hot
            // section when empty, type tabs + results when typing). The
            // fix5 full-screen cover is deleted; the page slides up from
            // the bottom on selection/re-tap instead (activation token).
            Tab(value: .search, role: .search) {
                tabStack(.search) { SearchView(query: "", focusRequested: $searchFocusRequested, activationToken: searchActivationToken).id(account.sessionRevision) }
            } label: {
                Label("探索", systemImage: "magnifyingglass")
            }
            Tab("资料库", systemImage: "music.note.list", value: .library) {
                tabStack(.library) { LibraryView(showLogin: $showLogin) }
            }
            Tab("我的", systemImage: "person.crop.circle", value: .profile) {
                tabStack(.profile) { MineView(showLogin: $showLogin) }
            }
        }
    }

    private func openDestination(_ destination: Destination) {
        player.showNowPlaying = false
        if UIDevice.current.userInterfaceIdiom == .pad {
            iPadPath.appendIfNotCurrent(destination)
            return
        }

        let path = binding(for: selectedTab)
        var destinations = path.wrappedValue
        destinations.appendIfNotCurrent(destination)
        path.wrappedValue = destinations
    }

    @ViewBuilder
    private func tabStack<Content: View>(
        _ tab: IOSTab,
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        NavigationStack(path: binding(for: tab)) {
            content().appDestinations()
        }
    }

    private func binding(for tab: IOSTab) -> Binding<[Destination]> {
        switch tab {
        case .home: return $homePath
        case .search: return $searchPath
        case .library: return $libraryPath
        case .profile: return $profilePath
        }
    }
}

/// Holds off auto-lock while `enabled`. Reapplied on activation so nothing
/// that touched the app-wide flag in between can leave it out of step.
private struct ScreenAwake: ViewModifier {
    let enabled: Bool
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onAppear { apply(enabled) }
            .onDisappear { apply(false) }
            .onChange(of: enabled) { apply($0) }
            .onChange(of: scenePhase) { phase in
                if phase == .active { apply(enabled) }
            }
    }

    private func apply(_ awake: Bool) {
        UIApplication.shared.isIdleTimerDisabled = awake
    }
}

private enum NowPlayingTransitionID {
    static let surface = "now-playing-surface"
}

/// Login requested from the player must be presented by the player itself:
/// the main window is already presenting its full-screen cover on iOS 18+.
/// Keeping this state here also makes cancellation return to the same player.
private struct NowPlayingLoginPresenter: ViewModifier {
    @EnvironmentObject private var account: AccountStore
    @State private var showLogin = false

    func body(content: Content) -> some View {
        content
            .environment(\.openLogin, { showLogin = true })
            .sheet(isPresented: $showLogin) {
                LoginSheet()
                    .environmentObject(account)
            }
    }
}

// MARK: - Mini player bar for iOS

private struct MiniPlayerAccessoryModifier: ViewModifier {
    let transitionNamespace: Namespace.ID
    let colorScheme: ColorScheme

    /// Always attached so the TabView keeps its identity: adding the
    /// accessory later would rebuild every tab on first playback.
    func body(content: Content) -> some View {
        content.tabViewBottomAccessory {
            IOSMiniPlayerAccessory(transitionNamespace: transitionNamespace)
                .environment(\.colorScheme, colorScheme)
        }
    }
}

private struct IOSMiniPlayerAccessory: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    let transitionNamespace: Namespace.ID

    var body: some View {
        IOSMiniPlayerBar(presentation: presentation)
            .nowPlayingTransitionSource(in: transitionNamespace)
    }

    private var presentation: IOSMiniPlayerBar.Presentation {
        let placementIsInline = placement.map { $0 == .inline }
        return NowPlayingPresentationMetrics.shouldUseInlineMiniPlayerLayout(
            placementIsInline: placementIsInline
        ) ? .inlineAccessory : .bottomAccessory
    }
}

extension View {
    /// Zoom-transition source for the Now Playing cover (iOS 18+;
    /// floor is 26.0). The namespace is always set by the root view.
    @ViewBuilder
    func nowPlayingTransitionSource(in namespace: Namespace.ID?) -> some View {
        if let namespace {
            matchedTransitionSource(
                id: NowPlayingTransitionID.surface,
                in: namespace
            )
        } else {
            self
        }
    }
}

#endif
