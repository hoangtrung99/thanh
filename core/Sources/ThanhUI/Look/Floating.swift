import SwiftUI
import ThanhModel

/// The panel in its window. The window stays as it is; the panel grows inside it.
struct PanelWindow: View {
    /// Room for the shadow, and for a panel that gets taller.
    static let margin: CGFloat = 40
    static let size = CGSize(width: PanelView.width + 2 * margin, height: 520 + 2 * margin)

    let store: Store, stage: Stage
    let openSettings: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        PanelView(store: store, stage: stage, openSettings: openSettings)
            .scaleEffect(stage.isGrown || reducesMotion ? 1 : 0.96, anchor: UnitPoint(x: stage.item / PanelView.width, y: 0))
            .opacity(stage.isOpen ? 1 : 0)
            .padding(Self.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct NoteWindow: View {
    static let size = CGSize(width: 420 + 2 * PanelWindow.margin, height: 36 + 2 * PanelWindow.margin)

    let store: Store, stage: Stage, note: ToUI.Note

    var body: some View {
        HStack(spacing: 0) {
            // Under the item, or as near to it as the edge of the screen allows.
            Color.clear.frame(maxWidth: max(0, stage.item - 16), maxHeight: 0)
            Text(store.say.note(note, store.status)).lineLimit(1).truncationMode(.middle).font(.body).foregroundStyle(.ink(.full))
                .padding(.horizontal, 14).frame(height: 36).sheet(18).layoutPriority(1)
        }
            .opacity(stage.isOpen ? 1 : 0)
            .padding(PanelWindow.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
