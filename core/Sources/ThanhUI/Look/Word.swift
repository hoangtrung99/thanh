import AppKit
import CoreText
import SwiftUI

/// A word as outlines, its marks apart from its letters. "Tiếng Việt" and "Tieng Viet" are of one
/// width, and the letters come from the bare word alone: whatever the marks do, no letter moves.
struct Outline {
    /// From the start of the baseline, y down.
    private(set) var letters = Path(), above = Path(), below = Path()
    let width: CGFloat, size: CGFloat
    /// From the top of the view that shows it.
    var baseline: CGFloat { size * 0.95 }

    init(_ text: String, _ font: NSFont) {
        size = font.pointSize
        let bare = text.map { letter in String(letter).decomposedStringWithCanonicalMapping.unicodeScalars.first.map(String.init) ?? "" }.joined()
        let marked = Self.glyphs(text, font), plain = Self.glyphs(bare, font)
        width = marked.width
        for (glyph, letter) in zip(marked.all, plain.all) {
            letters.addPath(Path(letter.path))
            let own: [CGRect] = letter.path.componentsSeparated(using: .winding).map { $0.boundingBoxOfPath }
            for part in glyph.path.componentsSeparated(using: .winding) {
                let box = part.boundingBoxOfPath
                if own.contains(where: { Self.isSame($0, box) }) { continue }
                if box.midY < 0 { above.addPath(Path(part)) } else { below.addPath(Path(part)) }
            }
        }
    }

    /// The letter in "ế" is the bare "e" again, to a tenth of a point.
    private static func isSame(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.midX - b.midX) < 1 && abs(a.midY - b.midY) < 1 && abs(a.height - b.height) < 1 }

    private static func glyphs(_ text: String, _ font: NSFont) -> (all: [(path: CGPath, x: CGFloat)], width: CGFloat) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        var all: [(CGPath, CGFloat)] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run), font = (CTRunGetAttributes(run) as! [CFString: Any])[kCTFontAttributeName] as! CTFont
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &places)
            for (glyph, place) in zip(glyphs, places) {
                var turn = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: place.x, ty: 0)
                all.append((CTFontCreatePathForGlyph(font, glyph, &turn) ?? CGMutablePath(), place.x))
            }
        }
        return (all, CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// The state, in the panel and in the first window.
    static let state = Outline("Tiếng Việt", .systemFont(ofSize: 40, weight: .semibold))
}

/// How far the marks are from their letters, and how much of them there is.
struct Marks: Equatable {
    var above: CGFloat = 0, below: CGFloat = 0, alpha = 1.0

    static let seated = Marks()
    /// They fall 14 from above, and the dot grows 6 from below: from above it would cross the letter.
    static let gone = Marks(above: 14, below: 6, alpha: 0)
    /// The pointer is on the switch: a little of what a press will do.
    static let leaving = Marks(above: 2, below: 2), coming = Marks(above: 4, below: 4, alpha: 0.35)

    static func between(_ progress: Double) -> Marks { Marks(above: 14 * (1 - progress), below: 6 * (1 - progress), alpha: progress) }
}

/// The word with its marks in son. Marks on their way may leave the view, which is a line of text high.
struct Word: View {
    var outline = Outline.state
    var marks = Marks.seated
    /// Of the letters: less while Vietnamese is off.
    var strength = 1.0
    static let faint = 0.65

    var body: some View {
        ZStack(alignment: .topLeading) {
            outline.letters.fill(.ink(.full)).opacity(strength)
            outline.above.fill(.son).offset(y: -marks.above).opacity(marks.alpha)
            outline.below.fill(.son).offset(y: marks.below).opacity(marks.alpha)
        }
        .offset(y: outline.baseline).frame(width: outline.width, height: outline.size * 1.2, alignment: .topLeading)
        .alignmentGuide(.firstTextBaseline) { [baseline = outline.baseline] _ in baseline }
    }
}

/// V, E or E! as `StatusItem.image` of the core draws it in the menu bar.
struct MenuBarItem: View {
    let letter: String

    var body: some View {
        ZStack {
            if letter == "V" {
                RoundedRectangle(cornerRadius: 4).frame(width: 16, height: 16)
                Text(letter).font(.system(size: 11.5, weight: .bold)).foregroundStyle(.black).blendMode(.destinationOut)
            } else { Text(letter).font(.system(size: 13, weight: .semibold)) }
        }
        .compositingGroup().frame(width: letter == "V" ? 18 : nil, height: 18)
    }

    /// To stand in a sentence.
    var inText: Text {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 2
        guard let image = renderer.nsImage else { return Text(letter) }
        image.isTemplate = true
        return Text(Image(nsImage: image)).baselineOffset(-4)
    }
}
