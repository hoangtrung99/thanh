import SwiftUI
import ThanhModel

/// Every choice is shown as what it types, with a field at the top to try it.
struct TypingPage: View {
    let store: Store
    @State private var text = ""
    private var say: Words { store.say }

    var body: some View {
        @Bindable var store = store
        let settings = store.settings
        VStack(alignment: .leading, spacing: 16) {
            TryField(store: store, text: $text, prompt: say("Gõ thử ở đây", "Try it here"))
            Line(say("Kiểu", "Style")) {
                VStack(spacing: 0) {
                    ForEach(ThanhModel.Method.allCases, id: \.self) { method in
                        Choice(title: say.method(method), width: 170, isChosen: method == settings.method) { store.settings.method = method } sample: { sample(method) }
                    }
                }
            }
            Line(say("Đặt dấu", "Tone marks"), height: 44) {
                HStack(spacing: 8) {
                    Specimen(outline: .old, name: "hòa, thúy", isChosen: !settings.modernTones) { store.settings.modernTones = false }
                    Specimen(outline: .new, name: "hoà, thuý", isChosen: settings.modernTones) { store.settings.modernTones = true }
                }
                .padding(.leading, -10)
            }
            Line(say("Phím dấu", "Tone key")) {
                VStack(spacing: 0) {
                    ForEach(Filling.allCases, id: \.self) { filling in
                        Choice(title: say.filling(filling), width: 126, isChosen: filling == settings.filling) { store.settings.fill(filling) } sample: { sample(filling) }
                    }
                }
                .disabled(settings.method == .vni)
            } rest: {
                Hint(settings.method == .vni ? say("Cần kiểu có Telex: VNI đặt dấu bằng phím số.", "Needs a style with Telex: VNI puts the tones on with digits.")
                     : say("Gõ đủ như trước giờ thì chữ vẫn ra như cũ.", "Words that are typed in full come out as before."))
            }
            Line(say("Gõ tắt", "Shorthand")) {
                Check(isOn: Binding { settings.isQuick(\.quickStart) } set: { store.settings.quicken(\.quickStart, $0) }) { Pairs(title: say("Đầu từ", "At the start"), pairs: [("f", "ph"), ("j", "gi")] + (settings.keepsW ? [("w", "qu")] : [])) }
            } rest: {
                Check(isOn: Binding { settings.isQuick(\.quickEnd) } set: { store.settings.quicken(\.quickEnd, $0) }) { Pairs(title: say("Cuối từ", "At the end"), pairs: [("g", "ng"), ("h", "nh"), ("k", "ch")]) }
                if settings.filling == .words, settings.method != .vni {
                    Hint(say("Phím dấu đang lo phần này. Bật ở đây thì nó thôi gõ nốt cả chữ.", "The tone key does this now. Turn one on and it stops filling in letters."))
                }
            }
            Line(say("Phím Esc", "Esc key")) {
                Check(isOn: $store.settings.escRestores) { HStack(spacing: 12) { Text(say("Trả lại phím đã gõ", "Gives back what was typed")); Types(from: "tiếng", to: "tieengs") } }
            }
            Line(say("Phụ âm thêm", "More letters")) {
                HStack(spacing: 6) {
                    ForEach(["Z", "F", "W", "J"].filter { $0 != "W" || settings.keepsW }, id: \.self) { letter in
                        KeyToggle(letter, isOn: settings.extraConsonants.contains(letter)) {
                            store.settings.extraConsonants = ["Z", "F", "W", "J"].filter { ($0 == letter) != store.settings.extraConsonants.contains($0) }.joined()
                        }
                    }
                    Hint(say("cho các từ như zô, fải", "for words such as zô, fải")).padding(.leading, 6)
                }
            }
            Line(say("Bảng mã", "Encoding")) {
                MenuValue(say("Bảng mã", "Encoding"), settings.table, of: ThanhModel.Table.allCases, title: Self.name) { store.settings.table = $0 }
            }
        }
    }

    @ViewBuilder private func sample(_ filling: Filling) -> some View {
        switch filling {
        case .off: Types(from: "tiengs", to: "tiéng")
        case .marks: Types(from: "tiengs", to: "tiếng")
        case .words: HStack(spacing: 12) { Types(from: "nhx", to: "những"); Types(from: "khg", to: "không") }
        }
    }

    @ViewBuilder private func sample(_ method: ThanhModel.Method) -> some View {
        switch method {
        case .telex: Types(from: "tieengs", to: "tiếng")
        case .vni: Types(from: "tie6ng1", to: "tiếng")
        case .simpleTelex1, .simpleTelex2, .both: Text(say.sample(method))
        }
    }

    private static func name(_ table: ThanhModel.Table) -> String {
        switch table {
        case .unicode: "Unicode"
        case .tcvn3: "TCVN3 (ABC)"
        case .vniWindows: "VNI Windows"
        }
    }
}

/// One of a few, each with what it types.
private struct Choice<Sample: View>: View {
    let title: String, width: CGFloat, isChosen: Bool, action: () -> Void
    @ViewBuilder let sample: Sample

    var body: some View {
        RowButton(height: 28, action: action) {
            HStack(spacing: 8) {
                Sign(.chosen).opacity(isChosen ? 1 : 0).frame(width: 16)
                Text(title).fontWeight(isChosen ? .medium : .regular).frame(width: width, alignment: .leading)
                sample
            }
        }
        .accessibilityAddTraits(isChosen ? .isSelected : []).padding(.horizontal, -12)
    }
}

extension ThanhModel.Settings {
    /// The core leaves the quick consonants alone while the tone key fills in letters: only one of them is on.
    mutating func fill(_ filling: Filling) {
        self.filling = filling
        if filling == .words { (quickStart, quickEnd) = (false, false) }
    }

    func isQuick(_ part: KeyPath<Self, Bool>) -> Bool { self[keyPath: part] && filling != .words }

    mutating func quicken(_ part: WritableKeyPath<Self, Bool>, _ on: Bool) {
        if filling == .words {
            (quickStart, quickEnd) = (false, false)
            if on { filling = .marks }
        }
        self[keyPath: part] = on
    }
}

extension Words {
    /// After "Phím dấu".
    func filling(_ filling: Filling) -> String {
        switch filling {
        case .off: self("Chỉ đặt dấu", "Tone only")
        case .marks: self("Gõ nốt mũ, móc", "Fills in marks")
        case .words: self("Gõ nốt cả chữ", "Fills in letters")
        }
    }
}

/// Typed for real: the keys go through the core as in any other app.
struct TryField: View {
    let store: Store
    @Binding var text: String
    let prompt: String
    @FocusState private var focused: Bool

    var body: some View {
        TextField(text: $text, prompt: Text(prompt).foregroundStyle(.ink(.quiet))) { Text(prompt) }
            .textFieldStyle(.plain).focused($focused).tries(focused, store).shown(focused).accessibilityLabel(prompt).font(.title).padding(.horizontal, 14).frame(height: 44)
            .background(.ink(.hover), in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.ink(.edge), lineWidth: 1) }
    }
}

extension View {
    /// Tells the core that keys make Vietnamese here, as long as this field has the focus.
    func tries(_ isFocused: Bool, _ store: Store) -> some View {
        onChange(of: isFocused) { store.tries(isFocused) }.onDisappear { if isFocused { store.tries(false) } }
    }
}

/// Keys, and the letters that come out.
private struct Types: View {
    let from: String, to: String
    var body: some View {
        HStack(spacing: 5) {
            Text(from).font(.system(size: 12, design: .monospaced))
            Image(systemName: "arrow.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.ink(.quiet))
            Text(to).fontWeight(.medium)
        }
        .foregroundStyle(.ink(.full)).accessibilityElement().accessibilityLabel("\(from), \(to)")
    }
}

private struct Pairs: View {
    let title: String, pairs: [(String, String)]
    var body: some View {
        HStack(spacing: 16) { Text(title).frame(width: 118, alignment: .leading); ForEach(pairs, id: \.0) { Types(from: $0.0, to: $0.1) } }
    }
}

extension Outline {
    /// The two places a tone mark may stand, in the size of a sample.
    static let old = Outline("hòa, thúy", .systemFont(ofSize: 22)), new = Outline("hoà, thuý", .systemFont(ofSize: 22))
}

/// A choice drawn as its result: what differs is the red mark.
private struct Specimen: View {
    let outline: Outline, name: String, isChosen: Bool, action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) { Sign(.chosen).opacity(isChosen ? 1 : 0).frame(width: 16); Word(outline: outline) }
                .padding(.leading, 10).padding(.trailing, 12).frame(height: 44)
                .background { if isChosen { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.ink(.chosen)) } }
        }
        .buttonStyle(Plate()).reachable(8, action).accessibilityLabel(name).accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// One of a few that are on together. Full of ink when on, as a box with a tick.
struct KeyToggle: View {
    let title: String, isOn: Bool, action: () -> Void
    init(_ title: String, isOn: Bool, action: @escaping () -> Void) { (self.title, self.isOn, self.action) = (title, isOn, action) }
    var body: some View {
        Button(action: action) { Text(title).fontWeight(.medium).padding(.horizontal, 9).frame(minWidth: 28, minHeight: 28) }
            .buttonStyle(Plate(radius: 6, isFilled: !isOn, isMain: isOn)).fixedSize().reachable(6, action)
            .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
    }
}
