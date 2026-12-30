import SwiftUI
import ThanhModel

/// What lies behind a window in the pictures. Drawn here: nothing of this Mac's desktop gets in.
struct Backdrop: View {
    enum Kind: String, CaseIterable { case terminal, page, paint }
    let kind: Kind
    /// Shown by the item in the menu bar, from which the window hangs.
    var status: Status?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // The lines are longer than the picture. The clock may not go out of it with them.
        Color.clear.overlay(alignment: .topLeading) { ground }.overlay(alignment: .top) { if let status { menuBar(status) } }.clipped()
    }

    private func menuBar(_ status: Status) -> some View {
        HStack(spacing: 0) {
            MenuBarItem(letter: status.problem != nil ? "E!" : status.on ? "V" : "E").frame(width: 32, height: 24).background(.primary.opacity(0.18), in: .capsule).padding(.leading, PanelWindow.margin)
            Spacer()
            Text("Thứ Ba 29 thg 12  01:48").font(.system(size: 13, weight: .medium)).fixedSize().padding(.trailing, 16)
        }
        .foregroundStyle(.primary.opacity(0.85)).frame(height: 30).background(.ultraThinMaterial)
    }

    private var ground: some View {
        ZStack(alignment: .topLeading) {
            switch kind {
            case .terminal:
                Color(white: 0.07)
                Text(Self.lines).font(.system(size: 12, design: .monospaced)).foregroundStyle(Color(white: 0.86)).lineSpacing(3).fixedSize().padding(.top, 34).padding(.leading, 10)
            case .page:
                Color.white
                Text(Self.prose).font(.system(size: 15, design: .serif)).foregroundStyle(Color(white: 0.1)).lineSpacing(6).padding(.top, 48).padding(.horizontal, 28)
            case .paint: paint
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
    }

    private var paint: some View {
        let dark = scheme == .dark
        let base = dark ? [0x101C46, 0x31204F] : [0x9FCBF2, 0xF6CDB6], glows = dark ? [0x2B6CB8, 0x8A3F7C, 0x1D8A8A] : [0x6FB0F0, 0xF7A6A0, 0xFFE2A8]
        return GeometryReader { room in
            LinearGradient(colors: base.map { Color(hex: $0) }, startPoint: UnitPoint(x: 0.37, y: 0), endPoint: UnitPoint(x: 0.63, y: 1))
            ForEach(Array(zip(glows, [(0.15, 0.25, 260.0), (0.9, 0.55, 240.0), (0.2, 0.95, 220.0)])), id: \.0) { color, spot in
                Circle().fill(Color(hex: color)).frame(width: spot.2, height: spot.2).blur(radius: spot.2 / 2).position(x: spot.0 * room.size.width, y: spot.1 * room.size.height)
            }
        }
    }

    private static let lines = Array(repeating: """
    $ swift build -c release
    [142/142] Linking Thanh
    Build complete! (11.42s)
    $ git log --oneline -4
    9f31c02 fix(tap): khoi dong lai khi he thong tat
    51be770 feat(policy): dieu kien dau tien dung thi quyet dinh
    e02a4c9 test: go thu trong terminal, Spotlight, Safari
    77d0a18 perf(engine): 40 ns moi phim
    $ claude
    > Sửa giúp mình lỗi mất dấu khi gõ nhanh rồi bấm Return
      Mình đọc Injector.swift và thấy hai sự kiện đi lệch thứ tự.
    """, count: 4).joined(separator: "\n")

    private static let prose = Array(repeating: "Trăm năm trong cõi người ta, chữ tài chữ mệnh khéo là ghét nhau. Trải qua một cuộc bể dâu, những điều trông thấy mà đau đớn lòng.", count: 9).joined(separator: "\n\n")
}
