import AppKit
import SwiftUI

/// "ế" in ink, its two marks in son, on paper.
struct AppIcon: View {
    /// Of the whole canvas; the paper leaves a tenth around it, as macOS wants it.
    let side: CGFloat

    var body: some View {
        let paper = side * 0.805, shape = RoundedRectangle(cornerRadius: paper * 0.225, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [.white, Color(white: 0.945)], startPoint: .top, endPoint: .bottom))
                .overlay { shape.strokeBorder(.black.opacity(0.1), lineWidth: max(0.5, side / 512)) }
                .shadow(color: .black.opacity(0.28), radius: side * 0.012, y: side * 0.01)
                .frame(width: paper, height: paper)
            if side <= 64 { small } else { letter }
        }
        .frame(width: side, height: side).accessibilityHidden(true)
    }

    private static let ink = Color(white: 0.13), son = Color(hex: 0xD9352B)

    private var letter: some View {
        let outline = Outline("ế", .systemFont(ofSize: side * 0.644, weight: .bold))
        // The letter with both marks in the middle, not the line of text.
        let box = outline.letters.boundingRect.union(outline.above.boundingRect)
        return ZStack(alignment: .topLeading) { outline.letters.fill(Self.ink); outline.above.fill(Self.son) }
            .offset(x: -box.minX, y: -box.minY).frame(width: box.width, height: box.height, alignment: .topLeading)
    }

    /// Heavier, and drawn on the pixels of a canvas of 64 with two clear ones between the parts: they are there
    /// still at half the size, where the marks would melt into the letter.
    private var small: some View {
        let outline = Outline("ế", .systemFont(ofSize: 100, weight: .heavy))
        let marks = outline.above.cgPath.componentsSeparated(using: .winding).sorted { $0.boundingBoxOfPath.midX < $1.boundingBoxOfPath.midX }.map { Path($0) }
        func fit(_ path: Path, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Path {
            let box = path.boundingRect, unit = side / 64
            return path.applying(CGAffineTransform(a: width * unit / box.width, b: 0, c: 0, d: height * unit / box.height, tx: 0, ty: 0)
                .concatenating(CGAffineTransform(translationX: x * unit - box.minX * width * unit / box.width, y: y * unit - box.minY * height * unit / box.height)))
        }
        return ZStack(alignment: .topLeading) {
            fit(outline.letters, 20, 30, 23, 23).fill(Self.ink)
            fit(marks[0], 21, 20, 21, 8).fill(Self.son)
            fit(marks[1], 36, 11, 13, 8).fill(Self.son)
        }
    }

    /// The pictures of packaging/AppIcon.icns. To make it anew, from the root of the repository:
    /// core/.build/release/thanh-ui --shots build/AppIcon.iconset iconset && iconutil -c icns -o packaging/AppIcon.icns build/AppIcon.iconset
    /// None is smaller than 64 pixels: macOS 27 puts such a picture on a grey tile, but makes good ones out of this.
    static func write(to folder: String) {
        for (name, pixels) in [("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
            let picture = NSBitmapImageRep(cgImage: ImageRenderer(content: AppIcon(side: CGFloat(pixels))).cgImage!)
            try! picture.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/icon_\(name).png"))
        }
    }
}
