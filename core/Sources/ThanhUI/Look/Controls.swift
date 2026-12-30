import AppKit
import SwiftUI

// The few controls this app has. Whatever can be changed shows it without the pointer: ⌄ opens in
// place, ⇅ is a menu of macOS.

/// Tab stops here even when "Keyboard navigation" is off in System Settings, arrows walk on, Space and
/// Return press. The ring is for somebody who came with the keyboard, not for a click.
private struct Reachable: ViewModifier {
    let radius: CGFloat, startsFocused: Bool, action: (() -> Void)?
    @FocusState private var focused: Bool
    @State private var ringed = false
    @Environment(\.pose) private var pose
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .focusable(false)   // the button by itself, or Tab would stop twice
            .focusable(isEnabled).focusEffectDisabled().focused($focused)
            .onChange(of: startsFocused, initial: true) { if startsFocused { focused = true } }
            .onChange(of: focused) { ringed = focused && (NSApp.currentEvent?.type == .keyDown || pose == .focused) }
            .shown(ringed)
            .onKeyPress(keys: [.upArrow, .leftArrow, .downArrow, .rightArrow]) { press in
                guard !press.modifiers.contains(.option), let window = NSApp.keyWindow else { return .ignored }   // ⌥ moves a condition
                // A Tab for this window. `selectNextKeyView` does not know the lines of a list that came into view a moment ago, and jumps out of it.
                let back = press.key == .upArrow || press.key == .leftArrow, key = back ? "\u{19}" : "\t"
                NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: back ? .shift : [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                 characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 48).map(window.sendEvent)
                return .handled
            }
            .onKeyPress(keys: [.space, .return]) { _ in
                guard let action, isEnabled else { return .ignored }
                action()
                return .handled
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius + 2, style: .continuous).inset(by: -2)
                    .stroke(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3).opacity(ringed ? 1 : 0).allowsHitTesting(false)
            }
    }
}

/// Lies behind what the keyboard has come to and scrolls there. SwiftUI leaves it out of sight.
private struct Shown: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        // Later, when it has its place. More than the ring, because lines fade at both ends of a page.
        DispatchQueue.main.async { view.scrollToVisible(view.bounds.insetBy(dx: 0, dy: -32)) }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

extension View {
    func shown(_ isNeeded: Bool) -> some View { background { if isNeeded { Shown() } } }
    func reachable(_ radius: CGFloat = 8, startsFocused: Bool = false, _ action: (() -> Void)? = nil) -> some View { modifier(Reachable(radius: radius, startsFocused: startsFocused, action: action)) }
}

/// Answers in the frame of the press, acts on release, and forgets when the pointer slides off.
struct Plate: ButtonStyle {
    var radius: CGFloat = 8
    /// Always there, for a button that stands alone.
    var isFilled = false
    var isMain = false

    func makeBody(configuration: Configuration) -> some View { Face(plate: self, configuration: configuration) }

    private struct Face: View {
        let plate: Plate, configuration: Configuration
        @State private var hovered = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: plate.radius, style: .continuous), pressed = configuration.isPressed
            configuration.label
                .foregroundStyle(plate.isMain ? AnyShapeStyle(Color.paper) : AnyShapeStyle(.ink(.full)))
                .opacity(isEnabled ? 1 : 0.55)
                .contentShape(shape)
                .background {
                    if plate.isMain { shape.fill(.ink(.full)).opacity(pressed ? 0.75 : hovered ? 0.9 : 1) }
                    else {
                        if plate.isFilled { shape.fill(.ink(.chosen)) }
                        shape.fill(.ink(pressed ? .press : .hover)).opacity(isEnabled && (pressed || hovered) ? 1 : 0)
                    }
                }
                .animation(pressed || hovered ? nil : Motion.close, value: hovered)
                .animation(pressed ? nil : Motion.close, value: pressed)
                .onHover { hovered = $0 }
        }
    }
}

/// A line of the panel, or of a list.
struct RowButton<Label: View>: View {
    let height: CGFloat, startsFocused: Bool, action: () -> Void
    @ViewBuilder let label: Label

    init(height: CGFloat = 32, startsFocused: Bool = false, action: @escaping () -> Void, @ViewBuilder label: () -> Label) { (self.height, self.startsFocused, self.action, self.label) = (height, startsFocused, action, label()) }

    var body: some View {
        Button(action: action) { label.padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading) }
            .buttonStyle(Plate()).reachable(8, startsFocused: startsFocused, action)
    }
}

/// A word on a plate, 24 high, or as high as the field that it stands beside. One of them in a window may be the main one.
struct PlateButton: View {
    let title: String, sign: Sign.Kind?, isMain: Bool, isHigh: Bool, action: () -> Void

    init(_ title: String, sign: Sign.Kind? = nil, isMain: Bool = false, isHigh: Bool = false, action: @escaping () -> Void) { (self.title, self.sign, self.isMain, self.isHigh, self.action) = (title, sign, isMain, isHigh, action) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if sign == .add { Sign(.add) }
                Text(title).fontWeight(isMain ? .medium : .regular)
                if let sign, sign != .add { Sign(sign) }
            }
            .padding(.horizontal, 12).frame(height: isHigh ? 28 : 24)
        }
            .buttonStyle(Plate(radius: isHigh ? 8 : 6, isFilled: true, isMain: isMain)).fixedSize().reachable(isHigh ? 8 : 6, action)
    }
}

/// A key as it is on the keyboard.
struct KeyCap: View {
    let label: String
    var isLarge = false

    var body: some View {
        Text(label).font(isLarge ? .body : .subheadline).fontWeight(.medium).foregroundStyle(.ink(.full))
            .padding(.horizontal, isLarge ? 10 : 6).frame(minWidth: isLarge ? 28 : 18, minHeight: isLarge ? 28 : 18)
            .background(.ink(.chosen), in: .rect(cornerRadius: isLarge ? 7 : 5))
    }
}

/// Small signs behind a value. Only the plus stands before its words.
struct Sign: View {
    enum Kind: String { case add = "plus", opens = "chevron.down", menu = "chevron.up.chevron.down", chosen = "checkmark", remove = "xmark", grip = "line.3.horizontal" }
    let kind: Kind

    init(_ kind: Kind) { self.kind = kind }

    var body: some View { Image(systemName: kind.rawValue).font(.system(size: kind == .chosen ? 11 : 9, weight: .semibold)).foregroundStyle(.ink(kind == .chosen ? .full : .sign)).accessibilityHidden(true) }
}

/// A value that a menu of macOS changes. The menu is popped up by hand: the one of SwiftUI does not
/// answer to Space when "Keyboard navigation" is off.
struct MenuValue: View {
    struct Item { var title: String, isChosen = false, action: () -> Void }
    let name: String, value: String, isFilled: Bool, startsFocused: Bool, items: [Item]
    @State private var place = NSView()

    /// `isFilled`: it does something, as the buttons with a plate, instead of saying what is.
    init(_ name: String, _ value: String, isFilled: Bool = false, startsFocused: Bool = false, _ items: [Item]) { (self.name, self.value, self.isFilled, self.startsFocused, self.items) = (name, value, isFilled, startsFocused, items) }

    /// One out of `all`, the chosen one with a tick.
    init<Value: Equatable>(_ name: String, _ chosen: Value, of all: [Value], startsFocused: Bool = false, title: (Value) -> String, choose: @escaping (Value) -> Void) {
        self.init(name, title(chosen), startsFocused: startsFocused, all.map { value in Item(title: title(value), isChosen: value == chosen) { choose(value) } })
    }

    var body: some View {
        Button(action: open) { HStack(spacing: 5) { Text(value); Sign(.menu) }.padding(.horizontal, isFilled ? 12 : 6).frame(height: 24).background(Anchor(view: place)) }
            .buttonStyle(Plate(radius: 6, isFilled: isFilled)).fixedSize().reachable(6, startsFocused: startsFocused, open)
            .accessibilityLabel(name).accessibilityValue(value).accessibilityHint(items.map(\.title).joined(separator: ", ")).padding(.horizontal, isFilled ? 0 : -6)
    }

    private func open() {
        let menu = NSMenu()
        for item in items {
            let line = menu.addItem(withTitle: item.title, action: #selector(Chosen.run), keyEquivalent: ""), chosen = Chosen(item.action)
            (line.target, line.representedObject, line.state) = (chosen, chosen, item.isChosen ? .on : .off)
        }
        // The chosen line lies over the value, as in every pop-up button.
        menu.popUp(positioning: menu.items.first { $0.state == .on }, at: NSPoint(x: -17, y: place.bounds.maxY - 1), in: place)
    }

    private final class Chosen: NSObject {
        let action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
        @objc func run() { action() }
    }

    private struct Anchor: NSViewRepresentable {
        let view: NSView
        func makeNSView(context: Context) -> NSView { view }
        func updateNSView(_ view: NSView, context: Context) {}
    }
}

/// A box with a tick, in ink. The words beside it can be pressed too.
struct Check<Label: View>: View {
    @Binding var isOn: Bool
    @ViewBuilder let label: Label

    init(isOn: Binding<Bool>, @ViewBuilder label: () -> Label) { (_isOn, self.label) = (isOn, label()) }

    var body: some View {
        Toggle(isOn: $isOn) { label }.toggleStyle(Box()).reachable(6) { isOn.toggle() }
    }

    private struct Box: ToggleStyle {
        func makeBody(configuration: Configuration) -> some View {
            Button { configuration.isOn.toggle() } label: {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.ink(.full)).opacity(configuration.isOn ? 1 : 0)
                        RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.ink(.quiet), lineWidth: 1).opacity(configuration.isOn ? 0 : 1)
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.paper).opacity(configuration.isOn ? 1 : 0)
                    }
                    .frame(width: 16, height: 16)
                    configuration.label
                }
                .padding(.horizontal, 6).frame(minHeight: 28)
            }
            .buttonStyle(Plate(radius: 6)).padding(.horizontal, -6)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
        }
    }
}
