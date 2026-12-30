import Foundation
import Testing
@testable import ThanhCore

/// Every string of a folder made by another engine goes through `Typist`. Each edit, and the screen after each
/// key, must be the ones in its files.
struct ReplayTests {
    nonisolated static let lab = URL(filePath: ProcessInfo.processInfo.environment["THANH_REPLAY_DATA"] ?? "/nowhere")

    /// name, method, code table, new tone style, quick consonants, Z F W J
    nonisolated static let sets = ["main\t2\t0\t0\t0\t0"] +
        ((try? String(contentsOf: lab.appending(path: "cfg/configs.tsv"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)

    /// Strings that the engine changed on purpose after the files were made.
    nonisolated static let newer = ["main": 47, "telex": 29, "simple2": 22, "vni": 12, "both": 17, "modern": 32, "spaced": 1]

    /// Decided against the files: tét is typed tets, and test is test. A letter that is deleted leaves nothing behind.
    nonisolated static let decided: Set<Substring> = ["test ", "term ", "referred ", "ubar⌫wxu", "exzb⌫s", "i]woa⌫wv]", "xfufaj⌫w", "ofa⌫gaots", "ssgajoc⌫o", "b]dc⌫do0",
                                                  "nin4⌫x⌫", "]su⌫n⌫oos",
                                                  // names of code come back in front of [ as in front of (
                                                  "tar[", "asv⌫[w", "os[eucta]", "os[fos", "e]of[⌫wrt", "[[of[js",
                                                  // typed as English far more often than to take a mark back
                                                  "pass ", "Pass ", "PASS ", "less ", "Less ", "LESS ", "miss ", "Miss ", "MISS ", "boss ", "Boss ", "BOSS ",
                                                  "guess ", "Guess ", "GUESS ",
                                                  // w behind a digit is the letter w: 65W, 2w
                                                  "2w74mlz", "⌫5wh445", "81we63cez", "35wse7a", "7w[fj", "8wwrg2xnh", "0w5⌫", "4wwg⌫", "19wo39o", "2wr2⌫", "2wxmp]",
                                                  "6w", "7wiccifxo", "2w[eeluu", "1534wfshj", "3wex", "16⌫0wfzfi", "72wc", "45w", "0we", "6wni", "2w3w82sb", "45we",
                                                  "0w2ta", "2wn8xc]", "8wc6k", "628w]", "oxa]24ww", "7wsox", "3wfoef", "6wf42ook", "67w[r3[", "7wg2e4⌫", "19wm91h8",
                                                  "0w4a[j", "9wijct4mp", "09w", "8wr", "09w2cw", "6wva⌫", "3w", "6w]a4", "6wsh", "3w2mdpx", "9whh5", "93w]]0", "7wo",
                                                  "5wxxkw", "35wxf", "2ww9zxz", "⌫2wim⌫ru", "6wm", "0wo7", "xd]3w[re⌫", "9w5ea6g", "9w", "5w00au0jw", "8wdc8", "1w⌫",
                                                  "⌫9w", "7wis88", "4wct", "2wo", "1w60", "33wws[f", "021w⌫z", "465484wfa", "0wg6", "7w1df1io", "5wu⌫x", "6w5n553",
                                                  "4wwtsmun", "9wafcv8", "⌫3wrxj", "99wg797", "s7a[0w", "0wtuf", "2wol", "7wj]5xnj", "29u⌫9wjng", "3wh",
                                                  // kW and vw are units
                                                  "kw[hjtnss", "vw[f",
                                                  // the right tone key after a wrong one: chaart, then s, is chất
                                                  "at631wd", "1ucw35tr", "chaarts ", "keexts ", "paarts ", "soorts ", "teexts ", "uwxcjdifv", "ortwjmhs", "ootfsbr",
                                                  "atfwsbe", "gh[wtrsv[",
                                                  // the rhymes of híc, ờng, ngoặp, ngoém and loẻng, and Dzũng
                                                  "oejm", "poems", "hongf ⌫w", "phongf ⌫w", "hoets⌫ng", "nhownr⌫ng", "hownf⌫ng", "ngongf ⌫w", "longj ⌫w", "foreground ",
                                                  "foregoing ", "downgrade ", "downgraded ", "downgrades ", "⌫dzixdfru", "poems ", "oem]xosw", "c⌫oejm", "oem17",
                                                  "00og⌫em3",
                                                  // a vowel that is drawn out takes its tone: choiiii, then f
                                                  "uuujo", "uuuv⌫xan", "ooo110",
                                                  // ươ alone keeps both horns
                                                  "w[]", "o]w]⌫[]"]

    @Test(.enabled(if: FileManager.default.fileExists(atPath: lab.path), "no folder in THANH_REPLAY_DATA"), arguments: sets)
    func replay(_ set: String) throws {
        let columns = set.split(separator: "\t"), name = columns[0], numbers = columns.dropFirst().compactMap { Int($0) }
        var settings = Settings()
        settings.method = Method.allCases[numbers[0]]
        settings.table = Table.allCases[numbers[1]]
        settings.modernTones = numbers[2] == 1
        (settings.quickStart, settings.quickEnd) = (numbers[3] == 1, numbers[3] == 1)
        settings.extraConsonants = numbers[4] == 1 ? "ZFWJ" : ""
        settings.escRestores = true
        settings.filling = .off     // the files are older

        func lines(_ file: String) throws -> [Substring] {
            try String(contentsOf: Self.lab.appending(path: file), encoding: .utf8).split(separator: "\n")
        }
        let cases = try lines(name == "main" ? "cases.tsv" : "cfg/\(name).cases")
        let expected = try lines(name == "main" ? "new.tsv" : "cfg/\(name).new")
        #expect(!cases.isEmpty && cases.count == expected.count)

        var screen = Screen(settings), keys = 0, newer = 0, righted = 0, still = 0, wrong: [String] = []
        func end(_ line: String) -> Substring? { line.split(separator: "\t").last?.split(separator: " ", maxSplits: 3).last }
        let engine = Engine(settings)
        func line(_ typed: Substring, _ edit: (Press) -> Engine.Edit) -> String {
            screen.clear()
            return typed.unicodeScalars.map { key in
                let press = Press(key), edit = edit(press)
                screen.show(edit, press)
                return "\(edit.pass ? 0 : 1) \(edit.delete) \(edit.text.utf16.count) \(screen.text)"
            }.joined(separator: "\t")
        }
        for (row, want) in zip(cases, expected) {
            let typed = row.split(separator: "\t", omittingEmptySubsequences: false)[2].replacing("\\b", with: "⌫").replacing("\\e", with: "⎋")
            let got = line(typed, screen.typist.handle)
            keys += typed.unicodeScalars.count
            // As bytes: two ways to write one letter are equal as strings.
            if got.utf8.elementsEqual(want.utf8) || Self.decided.contains(typed[...]) { continue }
            // English that came out spoiled when the files were made: post, root, array.
            let known = row.split(separator: "\t", omittingEmptySubsequences: false)[1]
            if !known.isEmpty, end(got) == known, end(String(want)) != known { righted += 1; continue }
            // Decided later: what stands there stays when more follows a finished word. "dài" and n were "daìn".
            let ends = got.split(separator: "\t").suffix(2).map { $0.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: false).last! }
            if typed.contains(" ⌫"), ends[1] == ends[0] + String(typed.last!) { still += 1; continue }
            // As the engine alone has it since it forgets a single q or y, which an app may take as a command.
            engine.reset()
            let alone = line(typed) { $0.code == 0x33 ? engine.backspace() : $0.code == 0x35 ? engine.undo() : engine.key($0.characters!.utf8.first!) }
            if typed.contains(where: { "qyQY".contains($0) }), got == alone { newer += 1 } else { wrong.append("\(typed): \(got) instead of \(want)") }
        }
        print("\(name): \(cases.count) strings, \(keys) keys, \(wrong.count) different, \(newer) as the newer engine has them, \(righted) right now, \(still) where the word before stays")
        #expect(newer <= Self.newer[String(name), default: 0] && still <= 50)
        #expect(wrong.isEmpty, "\(wrong.count) different: \(wrong.prefix(3))")
    }
}
