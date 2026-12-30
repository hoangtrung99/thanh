import AppKit
import SwiftUI

// Ink, paper and one stroke of son.

extension EnvironmentValues {
    /// For pictures: the switch of the panel as if the pointer were on it, or pressed it; or the ring of the keyboard.
    @Entry var pose: Pose?
}

enum Pose { case hovered, pressed, focused }

/// The colour of the text at a few strengths. Solid with Increase Contrast.
struct Ink: ShapeStyle {
    enum Strength { case full, quiet, sign, edge, hover, chosen, press }
    let strength: Strength

    func resolve(in environment: EnvironmentValues) -> Color {
        let dark = environment.colorScheme == .dark, loud = environment.colorSchemeContrast == .increased
        let part = switch strength {
        case .full: loud ? 1 : 0.85
        case .quiet: loud ? 1 : 0.7
        case .sign: loud ? 1 : 0.55
        case .edge: loud ? 0.5 : dark ? 0.18 : 0.12
        case .hover: 0.05
        case .chosen: 0.08
        case .press: 0.12
        }
        return (dark ? Color.white : .black).opacity(part)
    }
}

/// The red of the marks that Thanh puts on, and of the word that says whether it does.
struct Son: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        let loud = environment.colorSchemeContrast == .increased
        return Color(hex: environment.colorScheme == .dark ? loud ? 0xFF8F85 : 0xFF6B5E : loud ? 0xB3261E : 0xD9352B)
    }
}

extension ShapeStyle where Self == Ink {
    static func ink(_ strength: Ink.Strength) -> Ink { Ink(strength: strength) }
}
extension ShapeStyle where Self == Son { static var son: Son { Son() } }
extension Color {
    static let paper = Color(nsColor: .windowBackgroundColor)
    nonisolated init(hex: Int, opacity: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: opacity)
    }
}

/// Springs and fades of the whole app. Nothing overshoots, and a change of mind turns round on the way.
enum Motion {
    static let open = Animation.spring(response: 0.25, dampingFraction: 1)
    static let close = Animation.easeOut(duration: 0.12)
    static let note = Animation.easeOut(duration: 0.15)
    static let on = Animation.spring(response: 0.28, dampingFraction: 1), off = Animation.spring(response: 0.2, dampingFraction: 1)
    /// Something opens in place. With Reduce Motion nothing moves, the new part only fades in.
    static func opens(_ still: Bool) -> Animation? { still ? nil : open }
    /// The first time that marks can be typed at all.
    static let first = Animation.spring(response: 0.5, dampingFraction: 1)
}

/// The one sheet of a floating window: glass under a layer of paper, so that text stays readable over anything.
private struct Sheet<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var solid

    func body(content: Content) -> some View {
        content
            .background { if solid { shape.fill(Color.paper).shadow(color: .black.opacity(0.3), radius: 14, y: 6) } else { shape.fill(Color.paper.opacity(0.7)) } }
            .glassEffect(solid ? .identity : .regular, in: shape)
            .overlay { shape.strokeBorder(.ink(.edge), lineWidth: 1) }
    }
}

extension View {
    func sheet(_ radius: CGFloat) -> some View { modifier(Sheet(shape: RoundedRectangle(cornerRadius: radius, style: .continuous))) }
}
