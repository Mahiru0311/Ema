import Combine
import SwiftUI

extension Notification.Name {
    static let showDownloadedMusic = Notification.Name("Coda.showDownloadedMusic")
    static let showSettings = Notification.Name("Coda.showSettings")
}

private struct OpenLoginKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

private struct PopDestinationKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

private struct OpenDestinationKey: EnvironmentKey {
    static let defaultValue: (Destination) -> Void = { _ in }
}

extension EnvironmentValues {
    var popDestination: (() -> Void)? {
        get { self[PopDestinationKey.self] }
        set { self[PopDestinationKey.self] = newValue }
    }

    var openLogin: () -> Void {
        get { self[OpenLoginKey.self] }
        set { self[OpenLoginKey.self] = newValue }
    }

    var openDestination: (Destination) -> Void {
        get { self[OpenDestinationKey.self] }
        set { self[OpenDestinationKey.self] = newValue }
    }
}

struct PlayerChromeModifier: ViewModifier {
    @Environment(\.compactWindowLayout) private var compactWindowLayout
    @EnvironmentObject private var player: PlayerService
    let geometry: MainColumnGeometry

    func body(content: Content) -> some View {
        content
            #if os(macOS)
            .overlay(alignment: .bottomTrailing) {
                if !compactWindowLayout { MainColumnPlayerBar(geometry: geometry) }
            }
            #endif
            .overlay(alignment: .trailing) {
                rightPanel
            }
            .animation(AppAnimation.standard, value: player.activePanel)
    }

    @ViewBuilder
    private var rightPanel: some View {
        if let panel = player.activePanel {
            Group {
                switch panel {
                case .lyrics:
                    LyricsPanel()
                case .queue:
                    QueuePanel()
                }
            }
            .padding(.top, 12)
            .padding(.bottom, Theme.Layout.playerChromeClearance + 10)
            .padding(.trailing, 16)
            .transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }
}

#if os(macOS)
private struct MainColumnPlayerBar: View {
    @ObservedObject var geometry: MainColumnGeometry

    var body: some View {
        if geometry.layout.width > 0 {
            PlayerBar().frame(width: geometry.layout.width)
        }
    }
}

#endif

enum SidebarItem: Hashable {
    case downloaded
    case home
    case fm
    case search
    case account
    case settings
    case likedSongs
    case daily
    case recents
    case collections
    case cloud
    case playlist(Int)
}

enum Destination: Hashable {
    case sidebar(SidebarItem)
    case downloaded, downloadTasks
    case openSourceLicenses
    #if os(macOS)
    case shortcuts
    #endif
    case playlist(Int)
    case album(Int)
    case artist(Int)
    case artistSection(Int, ArtistSection)
    case daily
    case toplists
    case newAlbums
    case recommendedArtists
    case homeRecommendation(HomeRecommendationPage)
    case recents
    case playRanking
    case fm
    case collections
    case librarySection(LibrarySection)
    case cloud
    case search(String)
    case exploreCategory(String)
}

extension Destination {
    /// Only an explicit sidebar route replaces the selected root. Page links
    /// keep their own history, even when the sidebar has an equivalent entry.
    var sidebarRoot: SidebarItem? {
        guard case .sidebar(let item) = self else { return nil }
        return item
    }

    /// Card-expansion routes only (MeloX model): a tapped card zooms into
    /// its detail page. Other routes keep the plain push.
    var cardTransitionID: String? {
        switch self {
        case .playlist(let id): return "playlist-\(id)"
        case .album(let id): return "album-\(id)"
        case .artist(let id): return "artist-\(id)"
        default: return nil
        }
    }
}

/// Namespace for card zoom transitions, held by the iOS root view and passed
/// down through the environment (MeloX `musicNavigationNamespace` model).
/// Nil on macOS / iPad split view: those paths keep the plain push.
private struct CardTransitionNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    var cardTransitionNamespace: Namespace.ID? {
        get { self[CardTransitionNamespaceKey.self] }
        set { self[CardTransitionNamespaceKey.self] = newValue }
    }
}

private struct CardTransitionSourceModifier: ViewModifier {
    let destination: Destination
    @Environment(\.cardTransitionNamespace) private var namespace

    func body(content: Content) -> some View {
        if let id = destination.cardTransitionID, let namespace {
            content.matchedTransitionSource(id: id, in: namespace)
        } else {
            content
        }
    }
}

private struct CardZoomTransitionModifier: ViewModifier {
    let destination: Destination
    @Environment(\.cardTransitionNamespace) private var namespace

    func body(content: Content) -> some View {
        #if os(iOS)
        // `.zoom` is iOS-only: the same transition is unavailable on macOS,
        // where the destination keeps the plain push.
        if let id = destination.cardTransitionID, let namespace {
            content.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            content
        }
        #else
        content
        #endif
    }
}

extension View {
    /// Zoom-transition source for a card link (no-op without a namespace).
    func cardTransitionSource(for destination: Destination) -> some View {
        modifier(CardTransitionSourceModifier(destination: destination))
    }

    /// Zoom-transition target for a pushed card-expansion destination.
    func cardZoomTransition(for destination: Destination) -> some View {
        modifier(CardZoomTransitionModifier(destination: destination))
    }
}

extension Array where Element == Destination {
    mutating func appendIfNotCurrent(_ destination: Destination) {
        guard last != destination else { return }
        append(destination)
    }
}

/// Registers all shared navigation destinations on a stack.
struct DestinationsModifier: ViewModifier {
    @Environment(\.compactWindowLayout) private var compactWindowLayout
    @EnvironmentObject private var account: AccountStore
    #if os(iOS)
    @Environment(\.sceneScrollPage) private var scrollPage
    @Environment(\.mainColumnGeometry) private var mainColumnGeometry
    #endif

    func body(content: Content) -> some View {
        content.navigationDestination(for: Destination.self) { destination in
            sizedDestinationView(for: destination)
                .id(destination)
                .cardZoomTransition(for: destination)
                #if os(iOS)
                .environment(\.sceneScrollPage, .init(section: scrollPage?.section ?? .home,
                                                    path: [destination]))
                #endif
                .playerContentInset()
                .appNavigationBarBackground()
        }
    }

    @ViewBuilder
    private func sizedDestinationView(for destination: Destination) -> some View {
        if compactWindowLayout {
            destinationView(for: destination)
                .navigationBarBackButtonHidden(false)
        } else {
        #if os(iOS)
        if let mainColumnGeometry {
            // Pushed pages need their own subscription: NavigationStack can
            // retain the environment captured when the destination was pushed.
            IPadDetailColumnContent(geometry: mainColumnGeometry) {
                destinationView(for: destination)
                    .iPadDestinationBackButton()
            }
        } else {
            destinationView(for: destination)
                .iPadDestinationBackButton()
        }
        #else
        destinationView(for: destination)
            .navigationBarBackButtonHidden(true)
            .safeAreaInset(edge: .top, alignment: .leading, spacing: 12) {
                DesktopDestinationBackButton()
                    .padding(.leading, 20)
            }
            .desktopContentClearance()
        #endif
        }
    }

    @ViewBuilder
    private func destinationView(for destination: Destination) -> some View {
        switch destination {
        case .sidebar(let item):
            SidebarDestinationView(item: item)
        case .downloaded:
            DownloadedMusicView()
        case .downloadTasks:
            DownloadTasksView()
        case .openSourceLicenses:
            OpenSourceLicensesView()
        #if os(macOS)
        case .shortcuts:
            ShortcutSettingsView()
        #endif
        case .playlist(let id):
            PlaylistDetailView(playlistID: id, isLikedList: id == account.likedSongsPlaylist?.id)
        case .album(let id):
            AlbumDetailView(albumID: id)
        case .artist(let id):
            ArtistDetailView(artistID: id)
        case .artistSection(let id, let section):
            ArtistSectionView(artistID: id, section: section)
        case .daily:
            DailySongsView()
        case .toplists:
            ToplistsView()
        case .newAlbums:
            HomeBrowseView(kind: .albums)
        case .recommendedArtists:
            HomeBrowseView(kind: .artists)
        case .homeRecommendation(let page):
            HomeRecommendationPageView(page: page)
        case .recents:
            RecentsView()
        case .playRanking:
            AccountDetailsView(rankingOnly: true)
        case .fm:
            FMView()
        case .collections:
            CollectionsView()
        case .librarySection(let section):
            LibrarySectionView(section: section)
        case .cloud:
            CloudView()
        case .search(let query):
            SearchView(query: query)
        case .exploreCategory(let category):
            ExploreCategoryView(category: category)
        }
    }
}

extension View {
    func desktopContentClearance() -> some View {
        #if os(macOS)
        modifier(DesktopContentClearance())
        #else
        self
        #endif
    }

    /// Legacy iPad's canvas owns the shared top edge beside the sidebar.
    func pageHeaderTopPadding(_ defaultPadding: CGFloat) -> some View {
        #if os(iOS)
        modifier(PageHeaderTopPadding(defaultPadding: defaultPadding))
        #else
        // Desktop's shared column owns the first content edge.
        self
        #endif
    }

    @ViewBuilder
    fileprivate func iPadDestinationBackButton() -> some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            safeAreaInset(edge: .top, alignment: .leading, spacing: 12) {
                IPadDestinationBackButton()
                    .padding(.leading, 20)
            }
        } else {
            self
        }
        #else
        self
        #endif
    }

    func playerChrome(geometry: MainColumnGeometry) -> some View {
        modifier(PlayerChromeModifier(geometry: geometry))
    }

    /// Reserve the dock inside each destination; a split-view-level inset can
    /// be lost on pushes on iPadOS 16. Keep the scroll viewport full-height so
    /// the translucent dock can blur the content passing behind it.
    @ViewBuilder
    func playerContentInset() -> some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            modifier(IPadPlayerContentInset())
        } else {
            self
        }
        #else
        // The macOS floating bar and legacy iPhone chrome use explicit trailing
        // PlayerClearanceSpacer content instead.
        self
        #endif
    }

    func appDestinations() -> some View {
        appNavigationBarBackground()
            .modifier(DestinationsModifier())
    }
}

#if os(iOS)
private struct PageHeaderTopPadding: ViewModifier {
    let defaultPadding: CGFloat

    func body(content: Content) -> some View {
        content.padding(.top, defaultPadding)
    }
}

private struct IPadPlayerContentInset: ViewModifier {
    @Environment(\.compactWindowLayout) private var compactWindowLayout

    @ViewBuilder
    func body(content: Content) -> some View {
        if compactWindowLayout {
            content
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: Theme.Layout.iPadPlayerChromeClearance)
            }
        }
    }
}

/// A compact floating control shares the sidebar and player surface on pushed pages.
private struct IPadDestinationBackButton: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.popDestination) private var popDestination

    var body: some View {
        Button {
            if let popDestination { popDestination() }
            else { dismiss() }
        } label: {
            Image(systemName: "chevron.backward")
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
        .modifier(IPadFloatingSurface())
        .accessibilityLabel("返回")
        .accessibilityIdentifier("iPad.destination.back")
    }
}

#endif

/// The two playback facts page chrome depends on. Observing PlayerService
/// itself would rebuild every page's spacer and toolbar on each progress tick.
@MainActor
final class PlayerChromeState: ObservableObject {
    static let shared = PlayerChromeState()
    @Published private(set) var hasCurrentTrack: Bool
    @Published private(set) var showNowPlaying: Bool

    private init() {
        let player = PlayerService.shared
        hasCurrentTrack = player.hasCurrentTrack
        showNowPlaying = player.showNowPlaying
        player.$currentTrack.map { $0 != nil }.removeDuplicates()
            .assign(to: &$hasCurrentTrack)
        player.$showNowPlaying.removeDuplicates()
            .assign(to: &$showNowPlaying)
    }
}

/// Trailing spacer for scrollable pages so the last row clears the
/// floating player bar.
struct PlayerClearanceSpacer: View {
    @Environment(\.compactWindowLayout) private var compactWindowLayout

    var body: some View {
        if compactWindowLayout {
            Color.clear.frame(height: Theme.Layout.scrollBreathingMargin)
        } else {
        #if os(iOS)
        // fix3: the native TabView bottom accessory does NOT expand the
        // content safe area (0.3.2 screenshots: the mini player and the
        // glass tab bar covered the last rows). Leave the full floating
        // chrome height explicitly instead of only the 8pt breathing margin.
        Color.clear.frame(height: Theme.Layout.iOSBottomChromeClearance)
        #else
        Color.clear.frame(
            height: Theme.Layout.playerChromeClearance + Theme.Layout.scrollBreathingMargin
        )
        #endif
        }
    }
}

#if os(macOS)
enum DesktopChromeLayout {
    // Wide content extends under the transparent titlebar. Reserve its native
    // window-button row plus the floating surfaces' usual outer margin so the
    // sidebar and page begin together below the traffic lights.
    static let topInset: CGFloat = 30 + SidebarLayout.outerInset
}

private struct DesktopContentClearance: ViewModifier {
    @Environment(\.compactWindowLayout) private var compactWindowLayout
    @Environment(\.mainColumnGeometry) private var geometry

    func body(content: Content) -> some View {
        if compactWindowLayout {
            content
        } else if let geometry {
            DesktopColumnContent(geometry: geometry) { content }
        } else {
            content
        }
    }
}

private struct DesktopColumnContent<Content: View>: View {
    @ObservedObject var geometry: MainColumnGeometry
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .environment(\.musicLibraryContentWidth, geometry.layout.width)
            .contentMargins(.top, 0, for: .scrollContent)
            .padding(.leading, geometry.layout.leadingInset)
            .padding(.top, DesktopChromeLayout.topInset)
    }
}

struct DesktopFloatingSurface: ViewModifier {
    func body(content: Content) -> some View {
        content.modifier(FloatingGlassSurface(
            shape: RoundedRectangle(cornerRadius: 26, style: .continuous)))
    }
}

private struct DesktopDestinationBackButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button { dismiss() } label: {
            Image(systemName: "chevron.backward")
                .font(.body.weight(.semibold))
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
        .modifier(DesktopFloatingSurface())
        .accessibilityLabel("返回")
    }
}
#endif
