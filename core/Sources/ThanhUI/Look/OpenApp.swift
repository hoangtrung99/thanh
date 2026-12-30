import SwiftUI
import ThanhModel

/// Below the line of one app: its conditions as sentences, what macOS has to allow, and the repair.
struct OpenApp: View {
    let store: Store, app: AppInfo, rule: AppRule
    let remove: (String, () -> Void) -> Void
    @Environment(\.accessibilityReduceMotion) private var still

    private var say: Words { store.say }
    private var place: Place { store.place }
    private var isTerminal: Bool { terminals.contains(app.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if rule.mode == .conditional {
                conditions
                access
            }
            repair.padding(.top, rule.mode == .conditional ? 12 : 4)
        }
    }

    // MARK: - Conditions, from top to bottom

    /// As saved, but the one that is being written as it is written.
    private var shown: [Condition] {
        guard let draft = place.draft?.condition else { return rule.conditions }
        return isNew(draft) ? [draft] + rule.conditions : rule.conditions.map { $0.id == draft.id ? draft : $0 }
    }

    private func isNew(_ condition: Condition) -> Bool { !rule.conditions.contains { $0.id == condition.id } }

    @ViewBuilder private var conditions: some View {
        let writing = place.draft?.condition.id
        let lines = ForEach(shown) { condition in
            ConditionLine(store: store, condition: condition, kinds: kinds(for: condition), isTrue: condition.id == deciding && condition.id != writing, isEditing: condition.id == writing,
                          change: change, edit: { withAnimation(Motion.note) { store.write(condition, in: app) } }, remove: { take(away: condition) }, move: { move(condition, by: $0) })
        }
        if #available(macOS 27, *) {
            VStack(alignment: .leading, spacing: 0) { lines.reorderable() }
                .reorderContainer(for: Condition.self) { difference in
                    store.change(app) { rule in
                        let moved = rule.conditions.filter { difference.sources.contains($0.id) }
                        rule.conditions.removeAll { difference.sources.contains($0.id) }
                        let target = if case .before(let id) = difference.destination.position { rule.conditions.firstIndex { $0.id == id } } else { Int?.none }
                        rule.conditions.insert(contentsOf: moved, at: target ?? rule.conditions.endIndex)
                    }
                }
        } else {
            VStack(alignment: .leading, spacing: 0) { lines }
        }
        HStack(spacing: 8) {
            MenuValue(say("Mọi lúc khác", "At all other times"), rule.otherwise, of: [.on, .off, .remember], title: say.effect) { mode in store.change(app) { $0.otherwise = mode } }
            .frame(minWidth: 40, alignment: .leading)
            Text(say("mọi lúc khác", "at all other times")).fontWeight(deciding == "" ? .medium : .regular)
            if deciding == "" { Hint(say("đang đúng", "true now")) }
            Spacer(minLength: 0)
            if isTerminal {
                MenuValue(say("Thêm điều kiện", "Add a condition"), say("Thêm điều kiện", "Add a condition"), isFilled: true, kinds().map { kind in
                    .init(title: say.offer(kind)) { add(kind) }
                })
            } else {
                PlateButton(say("Thêm điều kiện", "Add a condition")) { add(.title) }
            }
        }
        .frame(height: 32)
        if !isTerminal, shown.contains(where: { $0.kind == .title }) {
            Hint(say("So với tên hiện trên cửa sổ hoặc tab, không so với địa chỉ web.", "Compared with the name on the window or tab, not with the web address.")).padding(.top, 2)
        }
        if shown.count > 1 {
            let move = if #available(macOS 27, *) { say("Kéo hoặc nhấn ⌥↑ ⌥↓ để đổi thứ tự.", "Drag a line, or press ⌥↑ ⌥↓, to move it.") } else { say("Nhấn ⌥↑ ⌥↓ để đổi thứ tự.", "Press ⌥↑ ⌥↓ to move a line.") }
            Hint(say("Dòng đúng đầu tiên quyết định.", "The first line that is true decides.") + " " + move).padding(.top, 2)
        }
    }

    /// An app that is no terminal has a window title and nothing else. One line about agents is enough.
    private func kinds(for condition: Condition? = nil) -> [Condition.Kind] {
        isTerminal ? [.program, .title, .agent].filter { kind in kind != .agent || !rule.conditions.contains { $0.kind == .agent && $0.id != condition?.id } } : [.title]
    }

    /// The condition that is true right now, "" for none of them, nil when this app was not used last.
    private var deciding: String? {
        let last = store.last
        guard last.app?.id == app.id else { return nil }
        return switch last.reason {
        case .agent: rule.conditions.first { $0.kind == .agent }?.id
        case .program: rule.conditions.first { $0.kind == .program && $0.text == last.detail }?.id
        case .title: rule.conditions.first { $0.kind == .title && $0.text == last.detail }?.id
        case .nothing, .shell, .hidden: ""
        default: nil
        }
    }

    private func take(away condition: Condition) {
        if isNew(condition) { return place.draft = nil }
        // What is being written of another one is kept.
        if place.draft?.condition.id == condition.id { place.draft = nil } else { place.endWriting() }
        let what = say.effect(condition.on).lowercased() + " " + say.sentence(condition)
        remove(say("Đã xoá: \(what)", "Removed: \(what)")) { store.change(app) { $0.conditions.removeAll { $0.id == condition.id } } }
    }

    private func change(_ condition: Condition) {
        store.change(app) { rule in if let index = rule.conditions.firstIndex(where: { $0.id == condition.id }) { rule.conditions[index] = condition } }
    }

    private func add(_ kind: Condition.Kind) { withAnimation(Motion.opens(still)) { store.begin(app, kind) } }

    private func move(_ condition: Condition, by step: Int) {
        guard let index = rule.conditions.firstIndex(where: { $0.id == condition.id }), rule.conditions.indices.contains(index + step) else { return }
        withAnimation(Motion.opens(still)) { store.change(app) { $0.conditions.swapAt(index, index + step) } }
    }

    // MARK: - What macOS has to allow

    /// nil: this terminal needs no permission, or the core has not answered yet.
    @ViewBuilder private var access: some View {
        if isTerminal, shown.contains(where: \.kind.looksIntoPane) {
            switch store.access[app.id] {
            case .notAsked: ask(say("Thanh chưa được phép nhìn vào \(app.name), nên chưa biết ô nào đang chạy gì.", "Thanh may not look into \(app.name) yet, so it cannot tell what runs in a pane."), say("Cho phép…", "Allow…")) { store.allow(app.id) }
            case .refused:
                let page = Words.system("Tự động hóa", "Automation")
                ask(say("macOS đang chặn Thanh nhìn vào \(app.name). Bật lại ở trang **\(page)**, mục **Thanh**.", "macOS keeps Thanh out of \(app.name). Turn it on again under **Thanh** on the page **\(page)**."), say("Cấp quyền…", "Permissions…")) { store.openAutomationPage() }
            case .unknown: Hint(say("macOS chỉ hỏi được quyền khi \(app.name) đang chạy. Mở nó rồi quay lại đây.", "macOS can only ask while \(app.name) is running. Open it, then come back.")).padding(.top, 8)
            case .allowed: Hint(say("Thanh được phép nhìn vào \(app.name) để biết ô nào đang chạy gì.", "Thanh may look into \(app.name) to tell what runs in a pane.")).padding(.top, 8)
            case nil: EmptyView()
            }
        }
    }

    private func ask(_ text: String, _ button: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) { Text(.init(text)).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0); PlateButton(button, action: action) }.padding(.top, 8)
    }

    // MARK: - Doubled or lost letters

    @ViewBuilder private var repair: some View {
        if let repair = place.repair {
            let count = Store.ways(for: app).count
            VStack(alignment: .leading, spacing: 8) {
                if repair.step < count {
                    Text(say("Gõ “tiếng Việt” vài lần trong \(app.name).", "Type “tiếng Việt” a few times in \(app.name).")).fontWeight(.medium)
                    HStack(spacing: 8) {
                        Text(say("Cách cũ \(repair.step + 1) trong \(count): \(say.oldWay(rule))", "Old way \(repair.step + 1) of \(count): \(say.oldWay(rule))"))
                        Spacer(minLength: 0)
                        PlateButton(say("Còn lỗi", "Still wrong")) { withAnimation(Motion.opens(still)) { store.tryWay(repair.step + 1, of: app, repair.before) } }
                        PlateButton(say("Hết rồi", "Fixed"), isMain: true) { place.repair = nil }
                    }
                    Hint(say("Cách cũ chậm hơn hoặc hay nháy, chỉ để dùng tạm khi tự động gõ sai ở app này.", "The old ways are slower or flicker. They are a stopgap for an app where the automatic one goes wrong."))
                } else {
                    Text(say("Không cách nào hết lỗi, nên \(app.name) về như cũ. Ở trang Trục trặc, bật “Ghi lại mọi lần gõ”, gõ lại một lần, bấm “Vừa gõ sai” trên thanh menu, rồi bấm “Gói lỗi để gửi”.", "No way helped, so \(app.name) is as it was. On the page Trouble turn on “Record all typing”, type once more, press “Just went wrong” in the menu bar, then “Pack the faults”.")).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        PlateButton(say("Mở trang Trục trặc", "Open the page Trouble")) { place.show(.trouble) }
                        PlateButton(say("Đóng", "Close")) { place.giveUp() }
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if rule.delivery != .automatic || rule.forceAccessibility {
                    HStack(spacing: 8) {
                        Text(say("Đang gửi chữ kiểu cũ: \(say.oldWay(rule))", "Sends text the old way: \(say.oldWay(rule))"))
                        PlateButton(say("Về tự động", "Back to automatic"), isMain: true) { store.change(app) { ($0.delivery, $0.forceAccessibility) = (.automatic, false) } }
                    }
                }
                HStack(spacing: 8) {
                    PlateButton(say("Chữ bị lặp hoặc mất dấu?", "Letters doubled or lost?")) { withAnimation(Motion.opens(still)) { store.startRepair(app) } }
                    if store.settings.apps.contains(where: { $0.id == app.id }) {
                        PlateButton(say("Về mặc định", "Reset")) {
                            remove(say("\(app.name) đã về mặc định", "\(app.name) is back to default")) { store.forget(app); place.app = nil }
                        }
                    }
                }
            }
        }
    }
}

extension Store {
    /// The old ways of sending text, for an app where the automatic one goes wrong: from the quickest that helps to the one that touches the clipboard.
    /// A terminal takes ⇧← for text, so there is nothing to select with.
    static func ways(for app: AppInfo) -> [(delivery: Delivery, force: Bool)] {
        [(.slow, false), (.select, false), (.paste, false), (.automatic, true)].filter { $0.0 != .select || !terminals.contains(app.id) }
    }

    /// Somebody says that something is wrong: the first way is tried at once, or the one after that in use.
    func startRepair(_ app: AppInfo) {
        let before = rule(app), used = Self.ways(for: app).firstIndex { $0.delivery == before.delivery && $0.force == before.forceAccessibility }
        tryWay(used.map { $0 + 1 } ?? 0, of: app, before)
    }

    /// After the last one the app is as it was.
    func tryWay(_ step: Int, of app: AppInfo, _ before: AppRule) {
        func send(_ way: (Delivery, Bool)) { change(app) { ($0.delivery, $0.forceAccessibility) = way } }
        let old = (before.delivery, before.forceAccessibility), hadRule = place.repair?.hadRule ?? settings.apps.contains { $0.id == app.id }, ways = Self.ways(for: app)
        send(step < ways.count ? ways[step] : old)
        place.repair = Place.Repair(step: step, before: before, hadRule: hadRule) { [unowned self] in
            send(old)
            if !hadRule, rule(app) == before { forget(app) }
        }
    }
}

// MARK: - One condition

/// "Tắt khi ô đang chạy “vim”". A press on the sentence turns its parts into controls, in place.
private struct ConditionLine: View {
    let store: Store, condition: Condition, kinds: [Condition.Kind], isTrue: Bool, isEditing: Bool
    let change: (Condition) -> Void, edit: () -> Void, remove: () -> Void, move: (Int) -> Void
    @FocusState private var isWriting: Bool
    /// The keyboard goes back to the sentence then.
    @State private var hasWritten = false
    private var say: Words { store.say }
    /// Never true, and nothing else would say why.
    private var isBroken: Bool { condition.kind == .title && condition.match == .regex && (try? NSRegularExpression(pattern: condition.text)) == nil }

    var body: some View {
        HStack(spacing: 8) {
            MenuValue(say("Tiếng Việt", "Vietnamese"), condition.on, of: [true, false], title: say.effect) { on in with { $0.on = on } }
            .frame(minWidth: 40, alignment: .leading)
            if isEditing { editor } else {
                Button(action: edit) {
                    Text(say.sentence(condition)).fontWeight(isTrue ? .medium : .regular).lineLimit(1).truncationMode(.middle).padding(.horizontal, 6).frame(height: 24)
                }
                .buttonStyle(Plate(radius: 6)).reachable(6, startsFocused: hasWritten && store.place.draft == nil, edit).padding(.horizontal, -6).help(say("Bấm để sửa", "Press to change"))
                if isTrue { Hint(say("đang đúng", "true now")) } else if isBroken { Hint(say("mẫu viết chưa đúng", "not a valid pattern")) }
                Spacer(minLength: 0)
            }
            SmallButton(.remove, say("Xoá điều kiện", "Remove the condition"), action: remove).padding(.trailing, -6)
        }
        .frame(height: 32)
        .overlay(alignment: .leading) { Sign(.grip).frame(width: 24, height: 32).contentShape(.rect).offset(x: -36).help(say("Kéo để đổi thứ tự. Phím: ⌥↑ ⌥↓", "Drag to change the order. Keys: ⌥↑ ⌥↓")) }
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            guard press.modifiers.contains(.option) else { return .ignored }
            move(press.key == .upArrow ? -1 : 1)
            return .handled
        }
        .contextMenu {
            if !isEditing { Button(say("Sửa", "Change"), action: edit) }
            Button(say("Đưa lên", "Move up")) { move(-1) }
            Button(say("Đưa xuống", "Move down")) { move(1) }
            Button(say("Xoá", "Remove"), action: remove)
        }
        .accessibilityElement(children: .contain).accessibilityLabel(say.effect(condition.on) + " " + say.sentence(condition))
        .accessibilityAction(named: say("Đưa lên", "Move up")) { move(-1) }
        .accessibilityAction(named: say("Đưa xuống", "Move down")) { move(1) }
        .onChange(of: isEditing, initial: true) {
            isWriting = isEditing
            if isEditing { hasWritten = true }
        }
    }

    @ViewBuilder private var editor: some View {
        Text(say("khi", "while")).padding(.trailing, -4)
        if kinds.count == 1 { Text(say.subject(condition.kind)) } else {
            MenuValue(say("Điều kiện về", "Condition about"), condition.kind, of: kinds, title: say.subject) { kind in
                with { $0.kind = kind }
                if kind == .agent { finish() }   // nothing to write
            }
        }
        if condition.kind == .title {
            MenuValue(say("Cách so", "How it is compared"), condition.match, of: TitleMatch.allCases, title: say.match) { match in with { $0.match = match } }
        }
        TextField(text: Binding { condition.text } set: { text in with { $0.text = text } }, prompt: Text(say("ví dụ ", "e.g. ") + (condition.kind == .program ? "vim" : "GitHub")).foregroundStyle(.ink(.quiet))) { Text(say("Chữ cần có", "Text to look for")) }
            .textFieldStyle(.plain).focused($isWriting).tries(isWriting && condition.kind == .title, store).shown(isWriting).onSubmit(finish).accessibilityLabel(say("Chữ cần có", "Text to look for"))
            .padding(.horizontal, 7).frame(minWidth: 80, maxWidth: .infinity).frame(height: 24).background(.ink(.hover), in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.ink(.edge), lineWidth: 1) }
        SmallButton(.chosen, say("Xong", "Done"), action: finish).disabled(condition.text.isEmpty).padding(.trailing, -4)
    }

    private func finish() { withAnimation(Motion.note) { store.place.endWriting() } }

    private func with(_ edit: (inout Condition) -> Void) {
        var new = condition
        edit(&new)
        if isEditing { store.place.draft?.condition = new } else { change(new) }
    }
}

// MARK: - Words

extension Words {
    func effect(_ on: Bool) -> String { on ? self("Bật", "On") : self("Tắt", "Off") }
    func effect(_ mode: AppMode) -> String { mode == .remember ? self("Nhớ lần trước", "As last time") : effect(mode == .on) }

    /// "khi ô đang chạy “vim”", to stand after "Tắt".
    func sentence(_ condition: Condition) -> String {
        let whole = self.condition(condition)
        return whole.prefix(1).lowercased() + whole.dropFirst()
    }

    /// In the menu that adds one.
    func offer(_ kind: Condition.Kind) -> String {
        switch kind {
        case .agent: self("Có AI agent trong ô", "An AI agent is in the pane")
        case .program: self("Ô đang chạy…", "The pane runs…")
        case .title: self("Tiêu đề cửa sổ có…", "The window title contains…")
        }
    }

    func subject(_ kind: Condition.Kind) -> String {
        switch kind {
        case .agent: self("có AI agent trong ô", "an AI agent is in the pane")
        case .program: self("ô đang chạy", "the pane runs")
        case .title: self("tiêu đề cửa sổ", "the window title")
        }
    }

    func match(_ match: TitleMatch) -> String {
        switch match {
        case .contains: self("có", "contains")
        case .exact: self("là", "is")
        case .prefix: self("mở đầu bằng", "starts with")
        case .suffix: self("kết thúc bằng", "ends with")
        case .regex: self("khớp mẫu", "matches")
        }
    }

    /// Of an app that does not send text by itself.
    func oldWay(_ rule: AppRule) -> String {
        switch rule.delivery {
        case .automatic: self("tìm ô chữ mà app giấu", "looks for hidden text fields")
        case .fast: self("nhanh", "fast")
        case .slow: self("chậm", "slow")
        case .select: self("bôi đen rồi gõ đè", "selects, types over")
        case .paste: self("dán", "pastes")
        }
    }
}
