import SwiftUI
import ThanhModel

/// Four words at the top, one column below them. No sidebar, no boxes: paper.
struct SettingsView: View {
    /// As tall as it gets. The list of apps needs all of it, the other pages what is on them.
    static let size = CGSize(width: 560, height: 600), side: CGFloat = 40
    /// Down to where every page begins. Nothing on a page has room of its own above it.
    private static let head: CGFloat = 96
    let store: Store
    @State private var heights: [Place.Page: CGFloat] = [:]
    private var place: Place { store.place }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 20) {
                ForEach(Array(Place.Page.allCases.enumerated()), id: \.element) { index, page in
                    PageWord(title: title(page), isOpen: place.page == page) { place.show(page) }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                }
            }
            .padding(.horizontal, Self.side).padding(.top, 46).frame(height: Self.head, alignment: .top)
            // In one place: for a moment there are two pages.
            ZStack(alignment: .topLeading) {
                switch place.page {
                case .apps: AppsPage(store: store)
                case .typing: column(.typing) { TypingPage(store: store) }
                case .general: column(.general) { GeneralPage(store: store) }
                case .trouble: column(.trouble) { TroublePage(store: store) }
                }
            }
            .animation(NSApp.currentEvent?.type == .keyDown ? nil : Motion.note, value: place.page)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .font(.body).foregroundStyle(.ink(.full)).background(Color.paper)
        .background { WindowHeight(height: min(Self.size.height, heights[place.page].map { Self.head + $0 } ?? Self.size.height)) }
    }

    /// It scrolls once it is taller than the window may be.
    private func column(_ page: Place.Page, @ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            content().padding(.horizontal, Self.side).padding(.bottom, Faded.end + 4).frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[page] = $0 }
        }
        .scrollIndicators(.never).modifier(Faded())
    }

    private func title(_ page: Place.Page) -> String {
        switch page {
        case .apps: store.say("Ứng dụng", "Apps")
        case .typing: store.say("Kiểu gõ", "Typing")
        case .general: store.say("Chung", "General")
        case .trouble: store.say("Trục trặc", "Trouble")
        }
    }
}

/// Lines fade away where there are more of them, not at an edge. At the bottom a sign says so as well, and a press on it goes there.
struct Faded: ViewModifier {
    /// What scrolls leaves this much free at its end.
    static let end: CGFloat = 24
    /// Of a list that scrolls by itself as well.
    var position: Binding<ScrollPosition>?
    private struct Hidden: Equatable { var above = false, below = false }
    @State private var hidden = Hidden()
    @State private var ownPosition = ScrollPosition()
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content
            .scrollPosition(position ?? $ownPosition)
            .onScrollGeometryChange(for: Hidden.self) { Hidden(above: $0.contentOffset.y > 1, below: $0.contentSize.height - $0.visibleRect.maxY > Self.end) } action: { hidden = $1 }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: hidden.above ? 16 : 0)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: hidden.below ? 40 : Self.end)
                    if hidden.below { Color.clear.frame(height: 40) }   // the sign stands on plain paper
                }
            }
            .overlay(alignment: .bottom) {
                Button { withAnimation(still ? nil : Motion.open) { (position ?? $ownPosition).wrappedValue.scrollTo(edge: .bottom) } } label: {
                    Sign(.opens).frame(width: 40, height: 24).contentShape(.rect)
                }
                .buttonStyle(Plate(radius: 12, isFilled: true)).padding(.bottom, 10)
                .opacity(hidden.below ? 1 : 0).allowsHitTesting(hidden.below).animation(Motion.close, value: hidden.below).accessibilityHidden(true)   // VoiceOver scrolls by itself
            }
    }
}

/// Gives the window its height. The top edge stays where it is.
private struct WindowHeight: NSViewRepresentable {
    let height: CGFloat
    func makeNSView(context: Context) -> Holder { Holder() }
    func updateNSView(_ view: Holder, context: Context) { view.height = height }

    final class Holder: NSView {
        var height: CGFloat = 0 { didSet { if height != oldValue { DispatchQueue.main.async { self.fit() } } } }   // not in the middle of an update
        override func viewDidMoveToWindow() { fit() }

        private func fit() {
            guard let window, height > 0, abs(window.frame.height - height) > 0.5 else { return }
            window.setFrame(CGRect(x: window.frame.minX, y: window.frame.maxY - height, width: window.frame.width, height: height), display: true)
        }
    }
}

/// Darker and underlined where it is open: two signs at once.
private struct PageWord: View {
    let title: String, isOpen: Bool, action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.title).fontWeight(.semibold).foregroundStyle(.ink(isOpen || hovered ? .full : .quiet))
                .overlay(alignment: .bottom) { Capsule().fill(.ink(.full)).frame(height: 2).offset(y: 5).opacity(isOpen ? 1 : 0) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hovered = $0 }.reachable(6, action)
        .accessibilityAddTraits(isOpen ? [.isSelected, .isHeader] : .isHeader)
    }
}

/// A name and what belongs to it, near each other. Of the three pages that are not a list.
struct Line<First: View, Rest: View>: View {
    let name: String, height: CGFloat
    @ViewBuilder let first: First
    @ViewBuilder let rest: Rest

    /// `rest` goes below what stands beside the name.
    init(_ name: String, height: CGFloat = 28, @ViewBuilder first: () -> First, @ViewBuilder rest: () -> Rest = { EmptyView() }) {
        (self.name, self.height, self.first, self.rest) = (name, height, first(), rest())
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(name).fontWeight(.medium).frame(width: 128, height: height, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                first.frame(minHeight: height)
                rest
            }
        }
    }
}

/// One short sentence under what it is about.
struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.subheadline).foregroundStyle(.ink(.quiet)) }
}
