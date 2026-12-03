import SwiftUI

/// Design tokens: color, radius, spacing, layout metrics.
enum Theme {
    /// Ema red: iOS 26-era Apple Music accent. (Upstream Coda used NetEase
    /// red #EC4949; Phase 0 used violet #7C5CFF, removed in Phase 1.)
    static let accent = Color(red: 0.980, green: 0.176, blue: 0.282) // #FA2D48
    static let accentDeep = Color(red: 0.655, green: 0.122, blue: 0.235) // #A71F3C

    /// Shared translucent surface for the iPad navigation and playback bars.
    static let barMaterial: Material = .regular

    enum LikedMusic {
        static func background(_ scheme: ColorScheme) -> Color {
            #if os(iOS)
            return Color(uiColor: .systemBackground)
            #else
            return groupedBackground(scheme)
            #endif
        }
        static func groupedBackground(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(white: 0.063) : Color(red: 0.95, green: 0.95, blue: 0.965)
        }
        static func surface(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(red: 0.106, green: 0.106, blue: 0.118) : .white
        }
        static func selection(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(red: 0.22, green: 0.11, blue: 0.13) : Color(red: 1.0, green: 0.94, blue: 0.95)
        }
        static func accent(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(red: 1.0, green: 0.47, blue: 0.55) : Color(red: 0.85, green: 0.16, blue: 0.25)
        }
        static let cover = Color(red: 0.43, green: 0.43, blue: 0.45)
    }

    static let accentGradient = LinearGradient(
        colors: [Color(red: 1.0, green: 0.36, blue: 0.43), accentDeep],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    enum Radius {
        static let badge: CGFloat = 4
        static let small: CGFloat = 6
        static let standard: CGFloat = 8
        static let large: CGFloat = 12
        /// Playlist and album covers, matching the home radar cards.
        /// iOS 26-era Apple Music uses 12pt cover corners.
        static let cover: CGFloat = 12
        static let panel: CGFloat = 20
    }

    /// Shared spacing rhythm. Safe-area clearance and optical corrections live
    /// with their owning component rather than being rounded to this scale.
    enum Spacing {
        static let micro: CGFloat = 2
        static let tight: CGFloat = 4
        static let small: CGFloat = 8
        static let control: CGFloat = 12
        static let component: CGFloat = 16
        /// Space within a composed component, independent of page section rhythm.
        static let group: CGFloat = 24
        static let phonePage: CGFloat = 20
        static let page: CGFloat = 24
        static let section: CGFloat = 20
        static let largeSection: CGFloat = 24
        static let discoverySection: CGFloat = 32
    }

    /// iOS follows Dynamic Type; desktop keeps a denser reading rhythm.
    /// Symbol sizes and lyric typography are intentionally separate roles.
    enum Typography {
        #if os(iOS)
        static let pageTitle: Font = .largeTitle.bold()
        static let sectionTitle: Font = .title2.weight(.semibold)
        static let detailTitle: Font = .title2.bold()
        static let cardTitle: Font = .headline
        static let body: Font = .body
        static let trackTitle: Font = .body.weight(.medium)
        static let secondary: Font = .subheadline
        static let caption: Font = .footnote
        static let badge: Font = .caption2.weight(.medium)
        #else
        static let pageTitle: Font = .system(size: 28, weight: .bold)
        static let sectionTitle: Font = .system(size: 22, weight: .semibold)
        static let detailTitle: Font = .system(size: 22, weight: .bold)
        static let cardTitle: Font = .system(size: 15, weight: .semibold)
        static let body: Font = .system(size: 13)
        static let trackTitle: Font = .system(size: 13, weight: .medium)
        static let secondary: Font = .system(size: 12)
        static let caption: Font = .system(size: 11)
        static let badge: Font = .system(size: 10, weight: .medium)
        #endif
    }

    enum Layout {
        static var contentInset: CGFloat {
            #if os(iOS)
            UIDevice.current.userInterfaceIdiom == .phone ? Spacing.phonePage : Spacing.page
            #else
            Spacing.page
            #endif
        }
        static let dividedColumnSpacing: CGFloat = 32
        static let emptyStateInset: CGFloat = 40
        static let controlHeight: CGFloat = 44
        static let detailActionHeight: CGFloat = 56
        static let trackRowHeight: CGFloat = 64
        static let trackArtworkSize: CGFloat = 48
        static let trackRowHorizontalInset = Spacing.control
        /// Align row content, including its internal inset, to the page edge.
        static var trackListInset: CGFloat { contentInset - trackRowHorizontalInset }
        /// Home song shelves use one column width on Mac, iPad and iPhone:
        /// the width of a 393pt-wide iPhone's column (393 − 2×8 − 20pt peek).
        static let homeSongColumnWidth: CGFloat = 357
        /// Cover cards everywhere match the home radar cards.
        static let cardSize: CGFloat = 178
        static func fittedShelfCardSize(availableWidth: CGFloat, leadingInset: CGFloat, spacing: CGFloat = 16) -> CGFloat {
            let usableWidth = availableWidth - leadingInset - spacing
            // A zero-width proposal while the split view is resizing still needs one 1pt card.
            let visibleCount = max(1, Int(ceil((usableWidth + spacing) / (cardSize + spacing))))
            return max(1, (usableWidth - CGFloat(visibleCount - 1) * spacing) / CGFloat(visibleCount))
        }
        /// Row height for a shelf of cover cards: artwork, then up to three
        /// lines of title and one of subtitle (fix3: two lines truncated
        /// long playlist titles mid-phrase).
        static let coverShelfHeight: CGFloat = cardSize + 118
        static let sidebarWidth: CGFloat = 332
        static let playerBarHeight: CGFloat = 64
        static let playerBarHorizontalMargin: CGFloat = 16
        static let playerBarProgressMinimumWidth: CGFloat = 720
        /// Gap between the floating player bar and the window's bottom edge.
        /// Must match the bar's own `.padding(.bottom,)` in PlayerBar.
        static let playerBarBottomMargin: CGFloat = 10
        /// Bottom inset pages need so scrolled content clears the floating bar.
        static var playerChromeClearance: CGFloat { playerBarHeight + playerBarBottomMargin }
        /// iOS bottom clearance for scrollable pages: mini player (64) + its
        /// bottom margin (10) + the glass tab bar incl. bottom safe area
        /// (~68) + breathing margin (8) = 150pt. The 0.3.2 screenshots
        /// proved tabViewBottomAccessory does NOT expand the content safe
        /// area, so the old 8pt spacer let the floating chrome cover the
        /// last rows; this is explicit instead (fix3).
        static let iOSBottomChromeClearance: CGFloat = playerChromeClearance + 68 + scrollBreathingMargin
        /// Extra breathing margin for scrollable content clearing chrome.
        static let scrollBreathingMargin: CGFloat = 8

        #if os(iOS)
        /// Shared dimensions for the floating iPad playback surface.
        static let iPadPlayerBarHeight = playerBarHeight
        static let iPadPlayerBarHorizontalMargin = playerBarHorizontalMargin
        static let iPadPlayerBarBottomMargin = playerBarBottomMargin
        static let iPadChromeCornerRadius: CGFloat = 26
        static var iPadPlayerChromeClearance: CGFloat {
            iPadPlayerBarHeight + iPadPlayerBarBottomMargin
        }

        #endif

        enum FloatingChrome {
            /// Total height of GlassTabBar: 56pt content + 2 * 4pt inset.
            static let tabBarHeight: CGFloat = 64
            /// Total height of legacy mini player bar: 44pt button + 2 * 4pt vertical padding.
            static let miniPlayerHeight: CGFloat = 52
            static let horizontalMargin: CGFloat = 12
            /// Spacing between mini player and tab bar in the floating chrome.
            static let barSpacing: CGFloat = 8
            /// Bottom padding under the tab bar.
            static let bottomMargin: CGFloat = 6
            /// Breathing margin ensuring content clears above the floating bars.
            static let extraPadding: CGFloat = 12

            /// Clearance needed when only the tab bar is visible.
            static var tabBarClearance: CGFloat {
                tabBarHeight + bottomMargin + extraPadding
            }

            /// Clearance needed when both mini player and tab bar are visible.
            static var fullChromeClearance: CGFloat {
                miniPlayerHeight + barSpacing + tabBarHeight + bottomMargin + extraPadding
            }
        }
        static let minWindowHeight: CGFloat = 640
        static let defaultWindowWidth: CGFloat = 1200
        static let defaultWindowHeight: CGFloat = 780
    }
}

/// Motion tokens (mirrors kaset's `AppAnimation`).
enum AppAnimation {
    static let quick = Animation.easeOut(duration: 0.15)
    static let standard = Animation.easeInOut(duration: 0.25)
    static let smooth = Animation.easeInOut(duration: 0.35)
    static let spring = Animation.spring(response: 0.35, dampingFraction: 0.7)
    static let bouncy = Animation.spring(response: 0.4, dampingFraction: 0.6)
    static let snappy = Animation.spring(response: 0.25, dampingFraction: 0.8)

    /// MeloX's iOS 26.6 page spring, recovered from the iOS 26 Music
    /// presentation animator (mass 1 / stiffness 350 / damping 40; the
    /// damping is just past critical, so the physical spring is used
    /// instead of the response-based one, which cannot express it).
    static let pageSpring = Animation.interpolatingSpring(mass: 1, stiffness: 350, damping: 40)
    /// Page selection step from the same animator.
    static let pageSelect = Animation.easeOut(duration: 0.30)
    /// Lyrics opacity step (0.18s) from the same animator. Token only: the
    /// lyric engine's own opacity values are untouched (see PLAN.md §4).
    static let lyricsOpacity = Animation.easeOut(duration: 0.18)
    /// Page exit step from the same animator.
    static let pageExit = Animation.easeOut(duration: 0.24)
    /// Page enter step from the same animator: 0.22s with a 0.07s delay.
    static let pageEnter = Animation.smooth(duration: 0.22).delay(0.07)
    /// Cover-size change step from the same animator (0.48s smooth).
    static let artworkResize = Animation.smooth(duration: 0.48)
    /// Queue opacity step from the same animator: 0.30s, 0.10s delay.
    static let queueOpacity = Animation.timingCurve(0.42, 0, 0.58, 1, duration: 0.30).delay(0.10)
    /// Direct (track-change style) switch step from the same animator.
    static let directAlternate = Animation.smooth(duration: 0.44)

    static let staggerDelay = 0.04
    static let maxStaggerDelay = 0.4

    static func stagger(for index: Int) -> Double {
        min(Double(index) * staggerDelay, maxStaggerDelay)
    }

    /// Staggered list appearance (Folia model): with Reduce Motion on, the
    /// stagger and movement degrade to a plain in-place fade (0.14s linear).
    static func listAppear(for index: Int, reducedMotion: Bool) -> Animation {
        reducedMotion ? .linear(duration: 0.14) : snappy.delay(stagger(for: index))
    }
}

extension View {
    /// Fade/slide/scale a list row or card in with the shared stagger; with
    /// Reduce Motion on it is a plain in-place fade (see AppAnimation.listAppear).
    func staggerAppear(index: Int) -> some View {
        modifier(StaggerAppearModifier(index: index))
    }

    /// Scroll-driven fluid reveal: cards gently scale, lift, and fade into
    /// focus as they enter the scroll viewport (120Hz native scrollTransition).
    func scrollCardReveal() -> some View {
        modifier(ScrollCardRevealModifier())
    }

    /// Subtle diagonal sheen sweep for highlight badges and share cards.
    func shimmerSweep(active: Bool = true, duration: Double = 3.2) -> some View {
        modifier(ShimmerSweepModifier(active: active, duration: duration))
    }

    /// `scrollClipDisabled` is iOS 17 / macOS 14; both floors are above it.
    func compatScrollClipDisabled() -> some View {
        scrollClipDisabled()
    }

    /// Hides the toolbar background; `toolbarBackgroundVisibility` is
    /// macOS 15+/iOS 18+, both floors are above it.
    func compatHiddenToolbarBackground() -> some View {
        toolbarBackgroundVisibility(.hidden, for: .automatic)
    }

    /// Native Liquid Glass. iOS floor is 26.0, so iOS always takes the
    /// native path; macOS (floor 15.0) keeps the hand-built fallback below 26.
    func compatGlass(interactive: Bool = false, in shape: some Shape) -> some View {
        modifier(CompatibleGlassSurface(shape: shape, interactive: interactive))
    }
}

private struct StaggerAppearModifier: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: reduceMotion ? 0 : (appeared ? 0 : 12))
            .scaleEffect(reduceMotion ? 1 : (appeared ? 1 : 0.97))
            .animation(AppAnimation.listAppear(for: index, reducedMotion: reduceMotion), value: appeared)
            .onAppear { appeared = true }
    }
}

private struct ScrollCardRevealModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.scrollTransition(.animated(.spring(response: 0.48, dampingFraction: 0.84)).threshold(.visible(0.12))) { view, phase in
                view
                    .opacity(phase.isIdentity ? 1 : 0.42)
                    .scaleEffect(phase.isIdentity ? 1 : 0.94, anchor: .center)
                    .offset(y: phase.isIdentity ? 0 : (phase == .bottomTrailing ? 22 : -10))
            }
        }
    }
}

private struct ShimmerSweepModifier: ViewModifier {
    let active: Bool
    let duration: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweeping = false

    func body(content: Content) -> some View {
        if active && !reduceMotion {
            content
                .overlay {
                    GeometryReader { proxy in
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.22), .clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .frame(width: max(proxy.size.width * 0.45, 60))
                        .rotationEffect(.degrees(18))
                        .offset(x: sweeping ? proxy.size.width * 1.4 : -proxy.size.width * 0.8)
                        .animation(.easeInOut(duration: duration).repeatForever(autoreverses: false), value: sweeping)
                    }
                    .allowsHitTesting(false)
                }
                .onAppear {
                    DispatchQueue.main.async { sweeping = true }
                }
        } else {
            content
        }
    }
}

private struct CompatibleGlassSurface<S: Shape>: ViewModifier {
    let shape: S
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Platform.windowBackgroundColor, in: shape)
        } else {
            nativeOrLegacy(content)
        }
    }

    @ViewBuilder
    private func nativeOrLegacy(_ content: Content) -> some View {
        #if os(macOS)
        if #available(macOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            content.modifier(LegacyGlassSurface(shape: shape, interactive: interactive))
        }
        #else
        // iOS floor is 26.0: native Liquid Glass, no legacy fallback.
        content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        #endif
    }
}
