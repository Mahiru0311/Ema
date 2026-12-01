import SwiftUI

/// Pull-to-zoom for collection/profile headers.
///
/// Parameters verified on Sherry's real device (Beans/ProfileView.swift,
/// Beans/CoUnifiedDetail.swift) and adopted as-is:
/// - hard pull cap 120pt; scale `1 + pull/600` (cap ~1.2x, center anchor);
/// - frame height follows half the pull (cap +60pt);
/// - release spring `.spring(response: 0.9, dampingFraction: 1.0)`;
/// - the scroll view needs `.scrollBounceBehavior(.always)`.
///
/// The drag gesture's finger displacement drives the zoom directly. Layout
/// read-back (GeometryReader + PreferenceKey) is used ONLY for the boolean
/// at-top gate sampled once when a drag starts — never to drive the zoom
/// value itself, which is what lagged on spring-back in Sherry's earlier
/// PreferenceKey attempts.
enum PullZoomMetrics {
    /// Hard pull cap: the header is ~300pt tall, so 120pt is ~40% of it.
    static let maxPull: CGFloat = 120
    static let maxScale: CGFloat = 1.2
    static let releaseSpring = Animation.spring(response: 0.9, dampingFraction: 1.0)

    static func scale(for pull: CGFloat) -> CGFloat {
        min(1 + pull / 600, maxScale)
    }

    /// Frame height follows half the pull (cap +60pt).
    static func heightGain(for pull: CGFloat) -> CGFloat {
        pull / 2
    }
}

/// Reports the scroll content's top edge in the enclosing scroll view's
/// coordinate space: 0 at rest, negative while scrolled up, positive while
/// bounced down past the top. Callers derive the at-top gate and the
/// scrolled-up distance from this one value.
private struct ScrollTopOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct ScrollTopProbe: View {
    @Binding var minY: CGFloat

    var body: some View {
        GeometryReader { geometry in
            Color.clear.preference(key: ScrollTopOffsetKey.self,
                                   value: geometry.frame(in: .scrollView).minY)
        }
        .frame(height: 0)
        .onPreferenceChange(ScrollTopOffsetKey.self) { minY = $0 }
    }
}

struct PullZoomModifier: ViewModifier {
    @Binding var pull: CGFloat
    @Binding var isAtTop: Bool

    @State private var dragActive = false
    @State private var dragStartedAtTop = false

    func body(content: Content) -> some View {
        content
            .scrollBounceBehavior(.always)
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        if !dragActive {
                            dragActive = true
                            dragStartedAtTop = isAtTop
                        }
                        guard dragStartedAtTop else { return }
                        pull = min(max(0, value.translation.height), PullZoomMetrics.maxPull)
                    }
                    .onEnded { _ in
                        dragActive = false
                        dragStartedAtTop = false
                        if pull > 0 {
                            withAnimation(PullZoomMetrics.releaseSpring) { pull = 0 }
                        }
                    }
            )
    }
}

extension View {
    /// Attach a Sherry-style pull-to-zoom drag to a scroll view. `pull` is
    /// driven directly by the finger; `isAtTop` is sampled once per drag.
    func pullToZoom(pull: Binding<CGFloat>, isAtTop: Binding<Bool>) -> some View {
        modifier(PullZoomModifier(pull: pull, isAtTop: isAtTop))
    }
}
