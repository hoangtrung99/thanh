//! Vietnamese typing engine: Telex, VNI, both tone styles, Unicode and two old code tables.
//! NOTICE.md names the sources of the rules; the word model and the tables are new.
//!
//! Each key changes the word, the word is drawn again, and only what differs from the screen
//! is sent. All state is in fixed arrays: no allocation, no clock, no system call.

pub mod ffi;
mod glyph;
mod english;
mod fill;
mod syllable;

pub use glyph::Table;
use syllable::{final_of, is_stop, vowel, BAD, K, NONE, TABLE};

/// Common English words with a doubled Telex key. Sources: NOTICE.md.
const DOUBLED: &str = include_str!("doubled.txt");
/// Names in english.rs that are everyday words here: bên, cả, cá, chải, chè, có, cơ, đi, gì, hải, ít, mã, môn, ơn, quên, sẻ, sẽ, sĩ, sóng, tả, vẻ.
const EVERYDAY: [&[u8]; 21] = [
    b"been", b"car", b"cas", b"chair", b"chef", b"cos", b"cow", b"did", b"gif", b"hair", b"its", b"max", b"moon", b"own", b"queen", b"ser", b"sex", b"six",
    b"songs", b"tar", b"ver",
];

/// Longest word kept, in letters and in keys. Longer words pass through untouched.
const MAX: usize = 32;
/// Finished words that backspace can walk back into.
const PAST: usize = 8;

const HAT: u8 = 1; // â ê ô, and đ
const HORN: u8 = 2; // ă ơ ư
/// Set in `owner` for a key that an undo took back: "ass" shows "as".
const CANCELLED: u8 = 0x80;

/// What to do with a key: delete `del` characters, type `text()[..len]`, then let the key
/// itself through if `pass` is set. Return, Tab and space always pass.
#[repr(C)]
#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Edit {
    pub pass: bool,
    pub del: u8,
    pub len: u8,
}
const PASS: Edit = Edit { pass: true, del: 0, len: 0 };

#[derive(Clone, Copy)]
pub struct Config {
    pub telex: bool,
    pub vni: bool,
    /// Telex: w alone is ư.
    pub bare_w: bool,
    /// Telex: [ is ơ and ] is ư.
    pub brackets: bool,
    /// hoà, thuý instead of hòa, thúy.
    pub modern: bool,
    /// At the end of a word: f, j, w at the start become ph, gi, qu.
    pub quick_start: bool,
    /// At the end of a word: g, h, k after the vowels become ng, nh, ch.
    pub quick_end: bool,
    /// Extra first letters that a Vietnamese word may have, bit 0 for a: f, j, w, z.
    pub first: u32,
    pub table: Table,
    pub fill: Fill,
}

/// The tone key fills in what is missing.
#[derive(Clone, Copy, PartialEq)]
pub enum Fill {
    Off,
    /// Only marks that the spelling forces: tiengs is tiếng.
    Marks,
    /// Also letters of common words: tiegs and tgs are tiếng, nhx is những.
    Words,
}

impl Default for Config {
    /// Simple Telex 1.
    fn default() -> Self {
        Config {
            telex: true, vni: false, bare_w: false, brackets: false, modern: false,
            quick_start: false, quick_end: false, first: 0, table: Table::Unicode, fill: Fill::Off,
        }
    }
}

#[derive(Clone, Copy, PartialEq)]
enum Mode {
    Vietnamese,
    /// Can no longer be Vietnamese: the screen shows the keys as typed.
    Raw,
    /// The writer took a mark back, so the rest is typed as is.
    Undone,
}

#[derive(PartialEq)]
enum Did {
    Nothing,
    Marked,
    Undone,
}

/// What stands in front of a word.
#[derive(Clone, Copy, PartialEq)]
enum Front {
    /// A space, a new line, or nothing that is known.
    Start,
    /// A colon at such a place: :beer, :wq. A slash: /cost.
    Code,
    Command,
    /// Another colon, then :/ and ://
    Colon,
    Slash,
    Address,
    /// The w of 65W and the ] of a[0] are only what they are.
    Digit,
    Other,
}

#[derive(Clone, Copy)]
struct Word {
    n: usize,          // letters
    keys: usize,       // keys that made them
    tone: u8,          // 0 none, 1 sắc, 2 huyền, 3 hỏi, 4 ngã, 5 nặng
    mode: Mode,
    fresh: bool,       // the last key turned a composed word raw
    edited: bool,      // backspace left a tone that the writer may still change
    bare: bool,        // backspace left it as typed on the screen: an English word stays one
    kept: bool,        // finished with its marks, or no longer sure to be on the screen: never turns raw by itself. Raw: for good
    gap: u8,           // break characters typed after the word
    front: Front,
    pinned: u8,        // the letter with the tone, from 1: more was typed behind a finished word. 0: where it belongs
    base: [u8; MAX],   // lowercase letter
    mark: [u8; MAX],   // 0, HAT or HORN
    caps: [bool; MAX],
    key: [u8; MAX],    // as typed
    owner: [u8; MAX],  // letter that each key belongs to
}

const EMPTY: Word = Word {
    n: 0, keys: 0, tone: 0, mode: Mode::Vietnamese, fresh: false, edited: false, bare: false, kept: false, gap: 0, front: Front::Start, pinned: 0,
    base: [0; MAX], mark: [0; MAX], caps: [false; MAX], key: [0; MAX], owner: [0; MAX],
};

/// Parts of a word: consonants ..onset, vowels start..end, final end..len.
struct Shape {
    onset: usize,
    start: usize,
    end: usize,
    /// Without drawn-out letters: "đâyyy" counts as "đây".
    len: usize,
    /// Other vowels come before `start`: balô.
    many: bool,
}

fn is_vowel(c: u8) -> bool {
    matches!(c, b'a' | b'e' | b'i' | b'o' | b'u' | b'y')
}

impl Word {
    /// No letters. The place stays.
    fn clear(&mut self) {
        self.n = 0;
        self.keys = 0;
        self.tone = 0;
        self.mode = Mode::Vietnamese;
        self.fresh = false;
        self.edited = false;
        self.bare = false;
        self.kept = false;
        self.pinned = 0;
    }

    fn put(&mut self, key: u8, base: u8, mark: u8) {
        self.base[self.n] = base;
        self.mark[self.n] = mark;
        self.caps[self.n] = key.is_ascii_uppercase();
        self.note(key, self.n);
        self.n += 1;
    }

    fn push(&mut self, key: u8) {
        self.put(key, key.to_ascii_lowercase(), 0);
    }

    /// Remember a key and the letter it worked on.
    fn note(&mut self, key: u8, owner: usize) {
        self.key[self.keys] = key;
        self.owner[self.keys] = owner as u8;
        self.keys += 1;
    }

    fn marks(&self, from: usize, to: usize) -> bool {
        self.mark[from..to].iter().any(|&m| m != 0)
    }

    fn is_marked(&self) -> bool {
        self.tone != 0 || self.marks(0, self.n)
    }

    fn is_behind_digit(&self) -> bool {
        self.n == 0 && self.front == Front::Digit
    }

    fn shape(&self) -> Shape {
        let b = &self.base;
        let mut len = self.n;
        if len > 1 && b[len - 1] == b[len - 2] && self.is_marked() {
            while len > 1 && b[len - 1] == b[len - 2] && self.mark[len - 1] == self.mark[len - 2] {
                len -= 1;
            }
        }
        let mut onset = 0;
        while onset < len && !is_vowel(b[onset]) {
            onset += 1;
        }
        let mut start = onset;
        // in "qu" and "gi" + vowel, the u and the i belong to the consonant
        if onset == 1 && len > 1 && ((b[0] == b'q' && b[1] == b'u') || (b[0] == b'g' && b[1] == b'i' && len > 2 && is_vowel(b[2]))) {
            start = 2;
        }
        let mut at = start;
        while at < len && is_vowel(b[at]) {
            at += 1;
        }
        let (mut end, mut many) = (at, false);
        while at < len {
            if is_vowel(b[at]) {
                many = true;
                start = at;
                while at < len && is_vowel(b[at]) {
                    at += 1;
                }
                end = at;
            } else {
                at += 1;
            }
        }
        Shape { onset, start, end, len, many }
    }

    /// Index of the vowels in `TABLE`; 0 (never a rhyme) when there are none or too many.
    fn rhyme(&self, w: &Shape) -> usize {
        // quý, quýt, quỳnh, quyên rhyme with uy, uyt, uynh, uyên
        let from = if w.start == 2 && w.onset == 1 && self.base[0] == b'q' && self.base[2] == b'y' { 1 } else { w.start };
        if w.start == w.end || w.end - from > 3 {
            return 0;
        }
        (from..w.end).fold(0, |code, i| code * 16 + vowel(self.base[i], self.mark[i]))
    }

    fn ending(&self, w: &Shape, cfg: &Config) -> u32 {
        let f = &self.base[w.end..w.len];
        match *f {
            [] => NONE,
            [b'g'] if cfg.quick_end => final_of(b'n', b'g'),
            [b'h'] if cfg.quick_end => final_of(b'n', b'h'),
            [b'k'] if cfg.quick_end && self.mark[w.end - 1] != HORN => final_of(b'c', b'h'),
            [a] => final_of(a, 0),
            [a, b] => final_of(a, b),
            _ => BAD,
        }
    }

    /// The consonants before the first vowel can start a Vietnamese word.
    fn onset_lives(&self, k: usize, cfg: &Config) -> bool {
        let b = &self.base;
        let front = matches!(b[k], b'e' | b'i' | b'y');
        match b[..k] {
            [] => true,
            [b'c'] => !front,
            [b'g'] => b[1] != b'e',
            [b'q'] => b[1] == b'u',
            [b'b' | b'd' | b'h' | b'k' | b'l' | b'm' | b'n' | b'p' | b'r' | b's' | b't' | b'v' | b'x'] => true,
            [c @ b'a'..=b'z'] => cfg.first >> (c - b'a') & 1 == 1 || (cfg.quick_start && c != b'z'),
            [b'g', b'h'] | [b'n', b'g', b'h'] => front,
            [b'n', b'g'] => !front,
            [b'c' | b'k' | b'n' | b'p' | b't', b'h'] | [b'k' | b't', b'r'] => true,
            [b'd', b'r'] => self.mark[0] == HAT, // M'Đrắk
            [b'd', b'z'] => true, // Dzũng
            _ => false,
        }
    }

    /// More keys can still make this a Vietnamese word.
    fn lives(&self, cfg: &Config) -> bool {
        self.allows(cfg, true)
    }

    /// `lives`, where `loan` lets l and k start another syllable: hêlô, ôkê, balô.
    /// `finish` decides about tool and book. No mark may reach back over them: palăng.
    fn allows(&self, cfg: &Config, loan: bool) -> bool {
        let w = self.shape();
        if w.onset == w.len {
            return true; // no vowel: đc, VNĐ
        }
        if w.many {
            if self.tone != 0 {
                return false;
            }
        } else if !self.onset_lives(w.onset, cfg) {
            return false;
        }
        if w.start == w.end {
            return w.end == w.len; // "qu"
        }
        let f = match self.base[w.end..w.len] {
            [b'l' | b'k'] if loan && self.tone == 0 => NONE,
            _ => self.ending(&w, cfg),
        };
        TABLE.open[self.rhyme(&w)] >> f & 1 == 1
            && (self.edited || !(is_stop(f) && matches!(self.tone, 2..=4)))
            // Đắk and Búk, but not task
            && !(f == K && self.tone != 0 && vowel(self.base[w.end - 1], self.mark[w.end - 1]) == 1)
    }

    /// "mêtin": a marked syllable, then a closed one without marks. English: meeting.
    fn trails_off(&self) -> bool {
        let w = self.shape();
        w.many && w.end < w.len && !self.marks(w.start, w.end)
            && (0..w.start).any(|i| self.mark[i] != 0 && is_vowel(self.base[i]))
    }

    /// Letter that carries the tone.
    fn tone_at(&self, cfg: &Config) -> usize {
        if self.pinned > 0 {
            return self.pinned as usize - 1;
        }
        let w = self.shape();
        let (s, e) = (w.start, w.end);
        if e < s + 2 {
            return s;
        }
        if let Some(i) = (s..e).find(|&i| matches!((self.base[i], self.mark[i]), (b'e', HAT) | (b'o', HORN))) {
            return i;
        }
        if self.mark[e - 1] != 0 {
            return e - 1;
        }
        let on_second = e - s == 3
            || e < w.len
            || (cfg.modern && matches!((self.base[s], self.base[s + 1]), (b'o', b'a' | b'e') | (b'u', b'y')));
        s + on_second as usize
    }

    /// From here on the screen shows the keys as typed.
    fn give_up(&mut self) {
        if self.kept {
            self.mode = Mode::Undone;
            return;
        }
        let old = *self;
        self.clear();
        for i in 0..old.keys {
            if old.owner[i] & CANCELLED == 0 {
                self.push(old.key[i]);
            } else {
                self.note(old.key[i], old.owner[i] as usize);
            }
        }
        self.mode = Mode::Raw;
        self.fresh = old.is_marked();
    }

    /// Every key counts again, also the ones that an undo took back.
    fn as_typed(&mut self) {
        for o in &mut self.owner[..self.keys] {
            *o &= !CANCELLED;
        }
        self.kept = false;
        self.give_up();
        self.fresh = false;
    }

    /// The same mark key twice in a row takes the mark back.
    fn take_back(&mut self, key: u8) -> Did {
        self.owner[self.keys - 1] |= CANCELLED;
        self.push(key);
        self.mode = Mode::Undone;
        Did::Undone
    }

    fn tone_key(&mut self, key: u8, tone: u8, again: bool, cfg: &Config) -> Did {
        let w = self.shape();
        if self.tone == tone && !again && self.edited {
            // "thoáng" is "thó" after three backspaces, and who types "angs" then means the same tone
            self.edited = false;
            self.note(key, self.tone_at(cfg));
            return Did::Marked;
        }
        if w.many || w.start == w.end || (self.tone == tone && !again) {
            return Did::Nothing;
        }
        if self.tone == tone {
            self.tone = 0;
            return self.take_back(key);
        }
        let old = self.tone;
        self.tone = tone;
        if !self.lives(cfg) {
            self.tone = old;
            return Did::Nothing;
        }
        self.note(key, self.tone_at(cfg));
        Did::Marked
    }

    /// aa ee oo, or 6 for any of them.
    fn hat_key(&mut self, key: u8, again: bool, cfg: &Config) -> Did {
        let (w, c) = (self.shape(), key.to_ascii_lowercase());
        let wanted = |b: u8| if c == b'6' { matches!(b, b'a' | b'e' | b'o') } else { b == c };
        let Some(i) = (w.start..w.end).rev().find(|&i| wanted(self.base[i])) else {
            return Did::Nothing;
        };
        if self.mark[i] == HAT {
            if !again {
                return Did::Nothing;
            }
            self.mark[i] = 0;
            self.take_back(key);
            if c == b'o' {
                self.mode = Mode::Vietnamese; // xoong
            }
            return Did::Undone;
        }
        let before = self.mark;
        if self.mark[i] == HORN {
            self.mark[w.start..w.end].fill(0); // ươi, o: uôi
        }
        self.mark[i] = HAT;
        if !self.allows(cfg, false) {
            self.mark = before;
            return Did::Nothing;
        }
        self.note(key, i);
        Did::Marked
    }

    /// aw ow uw. In VNI 7 bends o and u, 8 bends a.
    fn horn_key(&mut self, key: u8, again: bool, cfg: &Config) -> Did {
        let w = self.shape();
        if cfg.bare_w && !key.is_ascii_digit() && !self.is_behind_digit() && (w.onset == w.len || self.base[..self.n] == *b"gi") {
            return self.own_letter(key, b'u', cfg);
        }
        let (first, second) = match self.base[w.start..w.end] {
            [b'a' | b'o' | b'u'] | [b'u', b'a' | b'i' | b'u'] | [b'o', b'i'] => (true, false),
            // thuở, but thương
            [b'u', b'o'] => (w.end < w.len || self.base[..w.onset] != *b"th", true),
            [b'u', b'o', _] => (true, true),
            [b'o', b'a'] => (false, true),
            _ => return Did::Nothing,
        };
        let bent = self.base[w.start + !first as usize];
        if (key == b'7' && bent == b'a') || (key == b'8' && bent != b'a') {
            return Did::Nothing;
        }
        let before = self.mark;
        for m in &mut self.mark[w.start..w.end] {
            if *m == HAT {
                *m = 0;
            }
        }
        if first {
            self.mark[w.start] = HORN;
        }
        if second {
            self.mark[w.start + 1] = HORN;
        }
        if self.mark == before {
            if !again {
                // the second w of "tuwowng", when "tuwop" has brought its horn already and p is gone again
                let o = self.owner[..self.keys].iter().position(|&o| o as usize == w.start + 1).unwrap_or(0);
                if !second || w.end != w.start + 2 || w.end < w.len || self.key[o..self.keys].iter().any(|k| matches!(k, b'w' | b'W' | b'7' | b'[')) {
                    return Did::Nothing;
                }
                self.note(key, w.start + 1);
                return Did::Marked;
            }
            let i = self.owner[self.keys - 1] as usize;
            if self.owner[..self.keys - 1].iter().any(|&o| o as usize == i) {
                self.mark[w.start..w.end].fill(0);
            } else {
                self.n -= 1; // ư came from w alone, and becomes w again
            }
            return self.take_back(key);
        }
        if !self.allows(cfg, false) {
            self.mark = before;
            return Did::Nothing;
        }
        let changed = (w.start..w.end).find(|&i| self.mark[i] != before[i]).unwrap_or(w.start);
        self.note(key, changed);
        Did::Marked
    }

    /// A key that is a letter by itself: w and ] for ư, [ for ơ.
    fn own_letter(&mut self, key: u8, base: u8, cfg: &Config) -> Did {
        self.put(key, base, HORN);
        if self.lives(cfg) {
            return Did::Marked;
        }
        self.n -= 1;
        self.keys -= 1;
        Did::Nothing
    }

    /// dd, also at the end of the word: did is đi.
    fn stroke_key(&mut self, key: u8, again: bool, cfg: &Config) -> Did {
        let w = self.shape();
        let i = if w.onset == w.len { self.n.wrapping_sub(1) } else { 0 }; // VNĐ, or đi
        if w.many || i >= self.n || self.base[i] != b'd' || (self.mark[i] == HAT && !again) {
            return Did::Nothing;
        }
        if self.mark[i] == HAT {
            self.mark[i] = 0;
            return self.take_back(key);
        }
        self.mark[i] = HAT;
        if !self.lives(cfg) {
            self.mark[i] = 0;
            return Did::Nothing;
        }
        self.note(key, i);
        Did::Marked
    }

    /// "uơ" and "ưo" are "ươ" as soon as something follows: thuở, thưởng.
    fn pair_horns(&mut self) {
        let w = self.shape();
        let (s, e) = (w.start, w.end);
        if e >= s + 2 && self.base[s] == b'u' && self.base[s + 1] == b'o' && (e > s + 2 || e < w.len)
            && (self.mark[s] == HORN) != (self.mark[s + 1] == HORN) {
            self.mark[s] = HORN;
            self.mark[s + 1] = HORN;
        }
    }

    /// Dduoxwc is raw, because ngã cannot stand before c. The right tone key takes the place of the wrong one, which stays
    /// among the keys. Not behind a vowel and the wrong key: motors is not mốt.
    fn other_tone(&mut self, key: u8, cfg: &Config) -> bool {
        let right = |k: u8| cfg.telex && matches!(k | 32, b's' | b'j') || cfg.vni && matches!(k, b'1' | b'5');
        let wrong = |k: u8| cfg.telex && matches!(k | 32, b'f' | b'r' | b'x') || cfg.vni && matches!(k, b'2'..=b'4');
        if self.kept || !right(key) || self.keys == MAX || self.owner[..self.keys].iter().any(|o| o & CANCELLED != 0) {
            return false;
        }
        let keys = &self.key[..self.keys];
        let Some(at) = keys.iter().rposition(|&k| right(k) || wrong(k)).filter(|&at| at > 0 && wrong(keys[at])) else { return false };
        if keys[at..].iter().any(|k| is_vowel(k | 32)) || at + 1 == self.keys && is_vowel(keys[at - 1] | 32) {
            return false;
        }
        let mut word = Word { front: self.front, ..EMPTY };
        for (i, &k) in keys.iter().chain([&key]).enumerate() {
            if word.mode != Mode::Vietnamese {
                return false;
            }
            if i == at { word.note(k, word.n - 1) } else { word.step(k, cfg) }
        }
        let fits = word.mode == Mode::Vietnamese && word.is_sure(cfg);
        if fits {
            *self = word;
        }
        fits
    }

    /// One letter, digit or bracket, without drawing.
    fn step(&mut self, key: u8, cfg: &Config) {
        (self.fresh, self.bare) = (false, false);
        if matches!(key, b'[' | b']') && self.mode == Mode::Vietnamese {
            self.own_letter(key, if key == b'[' { b'o' } else { b'u' }, cfg);
            return self.pair_horns();
        }
        if self.mode == Mode::Raw && self.other_tone(key, cfg) {
            return;
        }
        if self.mode != Mode::Vietnamese {
            self.push(key);
            if self.mode == Mode::Undone && self.is_marked() && !self.lives(cfg) {
                self.give_up(); // boosst: boost, not bôst
                self.fresh = false;
            }
            return;
        }
        let c = key.to_ascii_lowercase();
        // a capital behind the small letter is another one: isSet
        let again = self.keys > 0 && [key, key.to_ascii_uppercase()].contains(&self.key[self.keys - 1]);
        let special = (cfg.telex && matches!(c, b's' | b'f' | b'r' | b'x' | b'j' | b'a' | b'e' | b'o' | b'w' | b'd' | b'z'))
            || (cfg.vni && c.is_ascii_digit());
        let drawn = matches!(self.base[..self.n], [.., a, b, c] if a == b && b == c && is_vowel(c)); // choiiii
        if special && !drawn && !self.lives(cfg) {
            self.push(key);
            return self.give_up();
        }
        let did = match c {
            _ if !special => Did::Nothing,
            b's' => self.tone_key(key, 1, again, cfg),
            b'f' => self.tone_key(key, 2, again, cfg),
            b'r' => self.tone_key(key, 3, again, cfg),
            b'x' => self.tone_key(key, 4, again, cfg),
            b'j' => self.tone_key(key, 5, again, cfg),
            b'1'..=b'5' => self.tone_key(key, c - b'0', again, cfg),
            b'a' | b'e' | b'o' | b'6' => self.hat_key(key, again, cfg),
            b'w' | b'7' | b'8' => self.horn_key(key, again, cfg),
            b'd' | b'9' => self.stroke_key(key, again, cfg),
            _ if self.tone != 0 => {
                self.tone = 0; // z or 0
                self.note(key, self.n - 1);
                Did::Marked
            }
            _ => Did::Nothing,
        };
        if did == Did::Undone {
            return;
        }
        if did == Did::Nothing {
            self.push(key);
        }
        self.pair_horns();
        // A vowel group may pass through odd forms while it grows, so a vowel ends the word
        // only when it starts a second syllable after a tone: "rép" + o, response.
        let lost = if did == Did::Marked {
            false
        } else if is_vowel(c) {
            self.tone != 0 && self.shape().many
        } else {
            !self.lives(cfg) || self.trails_off()
        };
        if lost {
            self.give_up();
        }
    }

    /// The keys in small letters, and a _ behind them.
    fn typed(&self) -> [u8; MAX + 1] {
        let mut typed = [b'_'; MAX + 1];
        for (to, key) in typed.iter_mut().zip(&self.key[..self.keys]) {
            *to = key.to_ascii_lowercase();
        }
        typed
    }

    /// Post, root, array: no Vietnamese word is typed like it. `names`: nor list, max, test, in front of _ ( or [ and in /cost.
    fn is_english(&self, names: bool) -> bool {
        if self.kept || self.keys < 2 || !(self.is_marked() || self.keys > self.n) {
            return false;
        }
        let typed = self.typed();
        english::has(&typed[..self.keys]) || names && english::has(&typed[..self.keys + 1])
    }

    /// Coffee, useEffect: a key that took a mark back is a letter again when that part of the name is written with it.
    fn letters_come_back(&mut self) -> bool {
        if self.kept || self.owner[..self.keys].iter().all(|o| o & CANCELLED == 0) {
            return false;
        }
        let (typed, mut from, mut found) = (self.typed(), 0, false);
        for part in self.key[..self.keys].chunk_by(|a, b| a.is_ascii_uppercase() || b.is_ascii_lowercase()) {
            let at = from..from + part.len();
            from = at.end;
            let (part, owners) = (&typed[at.clone()], &mut self.owner[at]);
            if owners.iter().any(|o| o & CANCELLED != 0) && (english::has(part) || DOUBLED.lines().any(|w| w.as_bytes() == part)) {
                owners.iter_mut().for_each(|o| *o &= !CANCELLED);
                found = true;
            }
        }
        if found {
            self.give_up();
            self.fresh = false;
        }
        found
    }

    fn is_whole(&self, w: &Shape, cfg: &Config) -> bool {
        TABLE.whole[self.rhyme(w)] >> self.ending(w, cfg) & 1 == 1 && self.tone_fits(w, cfg)
    }

    /// Before c, ch, p and t only sắc and nặng: "tẽt" is "text".
    fn tone_fits(&self, w: &Shape, cfg: &Config) -> bool {
        !(is_stop(self.ending(w, cfg)) && matches!(self.tone, 2..=4))
    }

    /// A Vietnamese word with a mark and a tone, which no English word looks like.
    fn is_sure(&self, cfg: &Config) -> bool {
        self.tone != 0 && self.marks(0, self.n) && self.is_whole(&self.shape(), cfg)
    }

    /// The last letter goes with the keys that made it, and with the tone if it carries that.
    fn cut(&mut self, cfg: &Config) {
        let (last, old) = (self.n - 1, *self);
        if self.tone != 0 && self.tone_at(cfg) == last {
            self.tone = 0;
        }
        self.n = last;
        let mut stays = [false; MAX + 1];
        for i in (0..old.keys).rev() {
            let owner = old.owner[i] & !CANCELLED;
            // the first key of a letter is the letter itself
            let is_tone = old.tone != 0 && matches!(old.key[i] | 32, b's' | b'f' | b'r' | b'x' | b'j' | b'z' | b'0'..=b'5')
                && old.owner[..i].iter().any(|o| o & !CANCELLED == owner);
            stays[i] = if old.owner[i] != owner { stays[i + 1] } else if is_tone { self.tone != 0 } else { (owner as usize) < last };
        }
        self.keys = 0;
        for i in (0..old.keys).filter(|&i| stays[i]) {
            // the letter that carried the tone may be gone, and another one carries it now
            self.note(old.key[i], (old.owner[i] as usize).min(last - 1 | (old.owner[i] & CANCELLED) as usize));
        }
        self.edited = self.tone != 0;
        if self.tone == 0 || self.lives(cfg) {
            self.pinned = 0;
        }
        self.pair_horns();
    }

    /// The word is finished: apply quick consonants, and give up a word that cannot end here.
    fn finish(&mut self, cfg: &Config) {
        // one letter: ă, and ậ in "ậ ừ", but ắ is aws
        if self.kept || self.mode != Mode::Vietnamese || self.n < 2 && (self.tone == 0 || self.mark[0] == HAT) {
            return;
        }
        let w = self.shape();
        if w.start == w.end {
            return;
        }
        // pooor: with the hat taken back before the tone, oo is not a drawn-out o. khosoo is khóo
        let back = self.owner[..self.keys].iter().position(|o| o & CANCELLED != 0);
        if w.len < self.n && self.base[self.n - 1] == b'o' && back.is_some_and(|i| self.key[i..self.keys].iter().any(|k| k | 32 != b'o')) {
            return self.give_up();
        }
        if (cfg.quick_start || cfg.quick_end) && self.lengthen(&w, cfg) {
            return;
        }
        if !self.is_marked() {
            return;
        }
        if self.is_whole(&w, cfg) {
            return;
        }
        let code = self.rhyme(&w);
        if w.end == w.len && w.end == w.start + 2 && self.base[w.start] == b'u' && self.mark[w.start + 1] == HORN {
            if self.n == 2 && self.tone == 0 && !self.key[..2].eq_ignore_ascii_case(b"uo") {
                return;
            }
            self.mark[w.start] = 0; // "ươ" at the end of a word is "uơ": huơ
            for i in 0..self.keys {
                if matches!(self.key[i] | 32, b'w' | b'7') && self.owner[i] as usize == w.start {
                    self.owner[i] += 1;
                }
            }
            return;
        }
        // "nguyẽn" only misses a hat, and is easier to read than "nguyenx". But "úe" is "use".
        let long = (w.end < w.len || w.end - w.start > 2) && self.tone_fits(&w, cfg);
        if !(long && TABLE.near[code] >> self.ending(&w, cfg) & 1 == 1) {
            self.give_up();
        } else if cfg.fill != Fill::Off {
            self.fill_late(cfg);
        }
    }

    /// Vietj is việt at once. In viejt the tone came before the last letter, so only the end of the word shows what is missing.
    fn fill_late(&mut self, cfg: &Config) {
        let (mut code, n) = (self.typed(), self.keys);
        let Some(at) = code[..n].iter().rposition(|&k| k == b" sfrxj"[self.tone as usize]) else { return };
        code[at..n].rotate_left(1);
        let Some(full) = fill::find(&code[..n]).filter(|full| fill::adds_only_marks(&code[..n], full)) else { return };
        let mut word = Word { front: self.front, ..EMPTY };
        for &key in full {
            word.step(key, cfg);
        }
        word.caps = self.caps;
        *self = word;
    }

    /// Quick consonants: f-, j-, w- and -g, -h, -k. Only when the result is a real rhyme.
    fn lengthen(&mut self, w: &Shape, cfg: &Config) -> bool {
        let start: &[u8] = match self.base[0] {
            _ if !cfg.quick_start || w.many || w.onset != 1 => b"",
            b'f' => b"ph",
            b'j' if self.base[1] == b'i' => b"g",
            b'j' => b"gi",
            b'w' if self.base[1] == b'u' => b"q",
            b'w' => b"qu",
            _ => b"",
        };
        let end: &[u8] = match self.base[w.end..w.len] {
            _ if !cfg.quick_end || w.many => b"",
            [b'g'] => b"ng",
            [b'h'] => b"nh",
            [b'k'] => b"ch",
            _ => b"",
        };
        if (start.is_empty() && end.is_empty()) || self.keys + 2 > MAX {
            return false;
        }
        let (old, last) = (*self, self.n as u8 - 1);
        self.clear();
        let mut first = true;
        for i in 0..old.keys {
            let (key, plain) = (old.key[i], old.key[i].to_ascii_lowercase());
            let swap = if first && !start.is_empty() {
                start
            } else if !end.is_empty() && old.owner[i] == last && plain == old.base[last as usize] {
                end
            } else {
                std::slice::from_ref(&key)
            };
            first = false;
            for &c in swap {
                self.step(if key.is_ascii_uppercase() { c.to_ascii_uppercase() } else { c }, cfg);
            }
        }
        if self.mode == Mode::Vietnamese && self.is_whole(&self.shape(), cfg) {
            return true;
        }
        *self = old;
        false
    }

    fn units(&self, i: usize, tone_at: usize, table: Table) -> [u16; 2] {
        let (b, upper) = (self.base[i], self.caps[i]);
        match vowel(b, self.mark[i]) {
            0 if b == b'd' && self.mark[i] == HAT => [glyph::stroked_d(table, upper), 0],
            0 => [(if upper { b.to_ascii_uppercase() } else { b }) as u16, 0],
            v => glyph::vowel(table, v, if i == tone_at { self.tone as usize } else { 0 }, upper),
        }
    }
}

enum Event {
    Key(u8),
    Backspace,
    Other,
}

pub struct Engine {
    cfg: Config,
    word: Word,
    /// The word without the key that took a mark back, while `twin_keys` is not 0. When it
    /// turns out not to be Vietnamese, that key was a doubled letter: session, password.
    twin: Word,
    twin_keys: usize,
    /// The word by the plain rules, while the screen shows a filled-in one. The next letter goes on from it.
    plain: Word,
    filled: bool,
    over: u32, // letters on the screen behind the word that are not part of it: typed past MAX, or by a key held down
    /// It stands before this one if no app took its q or y as a command.
    before: Word,
    shown: [u16; 2 * MAX],
    shown_n: usize,
    text: [u16; 2 * MAX],
    past: [Word; PAST],
    past_at: usize,
    past_n: usize,
}

impl Engine {
    pub fn new(cfg: Config) -> Engine {
        Engine {
            cfg, word: EMPTY, twin: EMPTY, twin_keys: 0, plain: EMPTY, filled: false, before: EMPTY, over: 0, shown: [0; 2 * MAX], shown_n: 0, text: [0; 2 * MAX],
            past: [EMPTY; PAST], past_at: 0, past_n: 0,
        }
    }

    pub fn text(&self) -> &[u16] {
        &self.text
    }

    /// For tests: the word that the engine believes in is what the screen ends with.
    pub fn check(&self, screen: &[u16]) {
        if self.over == 0 {
            assert!(screen.ends_with(&self.shown[..self.shown_n]), "{}", String::from_utf16_lossy(screen));
        }
    }

    /// The caret moved or the focus changed: nothing typed before is known any more.
    pub fn reset(&mut self) {
        self.word.clear();
        self.word.front = Front::Start;
        self.filled = false;
        self.twin_keys = 0;
        self.over = 0;
        self.before.n = 0;
        self.shown_n = 0;
        self.past_n = 0;
    }

    /// The focus moved while a word was being typed, perhaps to a list of suggestions, so the
    /// screen may not end with the word any more. It goes on, but is not rewritten when it ends.
    pub fn focus_changed(&mut self) {
        self.word.kept = self.word.n > 0;
        self.twin_keys = 0;
        self.filled = false;
    }

    /// A printable ASCII character, Return (\r) or Tab. \n is Return after the caret was put into
    /// the text: the word may be only a part of the one on the screen.
    pub fn key(&mut self, ch: u8) -> Edit {
        if match self.word.front {
            Front::Code => ch.is_ascii_alphanumeric() || b"_-+".contains(&ch), // the app looks for :new_moon: while it is typed
            Front::Address => !ch.is_ascii_whitespace(),
            _ => false,
        } {
            if self.word.keys == MAX || self.over > 0 {
                self.over += 1;
                return PASS;
            }
            self.word.push(ch);
            (self.word.mode, self.word.kept) = (Mode::Raw, true);
            return self.draw(Event::Key(ch));
        }
        match ch {
            // 2người: digits in front are not part of the word
            b'0'..=b'9' if self.word.n == 0 && self.over == 0 => self.end_word(ch),
            b'a'..=b'z' | b'A'..=b'Z' | b'0'..=b'9' => {
                if self.word.n == MAX || self.word.keys == MAX || self.over > 0 {
                    self.over += 1;
                    return PASS;
                }
                // An app may take q, or y alone, as a command (j j q). It is not on the screen then,
                // and no word goes on like this. Except qo: QoS is typed often.
                if self.word.keys > 0 && ch.is_ascii_alphabetic() {
                    let next = ch.to_ascii_lowercase();
                    if match self.word.key[self.word.keys - 1].to_ascii_lowercase() {
                        b'q' => !matches!(next, b'u' | b'o'),
                        b'y' => self.word.keys == 1 && !b"aeiouysfrxjzw".contains(&next),
                        _ => false,
                    } {
                        // Ddq is on the screen, not đq: a Backspace left it, or Vietnamese was off
                        if (self.word.is_marked() || self.word.keys > self.word.n) && self.shows_keys(&self.word) {
                            self.word.as_typed();
                        }
                        let word = self.word;
                        let is_there = self.draw(Event::Other).pass;
                        self.reset();
                        self.word.front = word.front;
                        if is_there {
                            self.before = word;
                        }
                    }
                }
                self.add(ch);
                self.draw(Event::Key(ch))
            }
            b'[' | b']' if self.cfg.brackets && !self.word.is_behind_digit() && self.bracket(ch) => self.draw(Event::Other),
            _ => self.end_word(ch),
        }
    }

    /// A digit of the number pad is only a number: in VNI it ends the word, where the digits above the letters are marks.
    pub fn number(&mut self, digit: u8) -> Edit {
        if !self.cfg.vni || matches!(self.word.front, Front::Code | Front::Address) {
            return self.key(digit);
        }
        self.end_word(digit)
    }

    /// One key more in the word, without drawing.
    fn add(&mut self, ch: u8) {
        if std::mem::take(&mut self.filled) {
            self.word = self.plain;
        }
        let before = self.word;
        self.word.step(ch, &self.cfg);
        if self.word.mode == Mode::Undone {
            if before.mode == Mode::Vietnamese {
                self.twin = before;
                self.twin_keys = self.word.keys;
                if before.kept && before.tone != 0 {
                    self.word.pinned = before.tone_at(&self.cfg) as u8 + 1; // "Việt" and "Nam": ViệtNam
                }
            } else if self.twin_keys > 0 {
                self.twin.step(ch, &self.cfg);
                self.settle_twin(false);
            }
        }
        self.fill(ch);
    }

    /// A tone key after letters that are not a syllable with it: the table knows the usual word.
    fn fill(&mut self, ch: u8) {
        let n = self.word.keys;
        if self.cfg.fill == Fill::Off || !self.cfg.telex || !matches!(ch | 32, b's' | b'f' | b'r' | b'x' | b'j' | b'g') || !(2..=fill::LONGEST).contains(&n) {
            return;
        }
        let key = self.word.key;
        let mut code = [0; fill::LONGEST];
        for i in 0..n {
            code[i] = key[i].to_ascii_lowercase();
        }
        let Some(full) = fill::find(&code[..n]) else { return };
        if self.cfg.fill == Fill::Marks && !fill::adds_only_marks(&code[..n], full) {
            return;
        }
        let letters = &key[..n - 1];
        let caps = n > 2 && letters.iter().all(u8::is_ascii_uppercase);
        if caps && !letters.iter().any(|&c| is_vowel(c | 32)) {
            return; // DNS, KMS
        }
        self.plain = self.word;
        self.filled = true;
        self.twin_keys = 0;
        self.word.clear();
        for (i, &c) in full.iter().enumerate() {
            self.word.step(if caps || (i == 0 && key[0].is_ascii_uppercase()) { c.to_ascii_uppercase() } else { c }, &self.cfg);
        }
    }

    /// With its mark the word is impossible, so the doubled key was a doubled letter (session),
    /// or it took the mark back on purpose (usser, for user). The list decides.
    fn settle_twin(&mut self, ended: bool) {
        if self.twin.mode != Mode::Raw {
            return;
        }
        self.twin_keys = 0;
        let keys = &self.word.key[..self.word.keys];
        let known = |w: &str| {
            let w = w.as_bytes();
            w.len() >= keys.len() && w[..keys.len()].eq_ignore_ascii_case(keys) && !(ended && w.len() > keys.len())
        };
        if DOUBLED.lines().any(known) {
            self.word.as_typed();
        } else {
            self.word.give_up();
            self.word.fresh = false;
        }
    }

    /// `false` when the bracket is only a bracket.
    fn bracket(&mut self, ch: u8) -> bool {
        let w = &mut self.word;
        if self.filled || self.over > 0 || w.mode != Mode::Vietnamese || w.keys == MAX {
            return false;
        }
        if w.keys > 0 && w.key[w.keys - 1] == ch {
            w.n -= 1; // twice: the letter becomes a bracket again
            w.keys -= 1;
            return false;
        }
        let before = w.keys;
        w.step(ch, &self.cfg);
        w.keys > before
    }

    /// The last letter came once more because its key is held down. It is not part of the word, but once it is deleted
    /// the word goes on. False: there is no word.
    pub fn repeated(&mut self) -> bool {
        let is_word = self.word.n > 0 || self.over > 0;
        if is_word { self.over += 1 } else { self.reset() }
        is_word
    }

    /// These letters are on the screen as they were typed, while Vietnamese was off. The next edit writes the word that they make.
    pub fn as_on_screen(&mut self, letters: &[u8]) {
        self.reset();
        for (i, &letter) in letters.iter().enumerate() {
            self.key(letter);
            if self.over == 0 {
                self.shown_n = if self.filled { self.plain.keys } else { self.word.keys };
                for (shown, &key) in self.shown.iter_mut().zip(&letters[i + 1 - self.shown_n..=i]) {
                    *shown = key as u16;
                }
            }
        }
        self.past_n = 0; // the engine would believe in tôi[ where tooi[ stands
    }

    fn shows_keys(&self, w: &Word) -> bool {
        self.shown_n == w.keys && self.shown.iter().zip(&w.key[..w.keys]).all(|(&unit, &key)| unit == key as u16)
    }

    /// The word is what the keys that are left would have made without the deleted ones.
    pub fn backspace(&mut self) -> Edit {
        if self.over > 0 {
            self.over -= 1;
            return PASS;
        }
        if self.word.n == 0 {
            self.word.front = match self.word.front {
                Front::Address => Front::Slash,
                Front::Slash => Front::Colon,
                _ => Front::Start, // as far as it is known
            };
            if self.past_n > 0 {
                let last = (self.past_at + PAST - 1) % PAST;
                self.past[last].gap -= 1;
                if self.past[last].gap == 0 {
                    self.word = self.past[last];
                    self.word.kept |= self.word.is_marked();
                    if self.word.mode == Mode::Undone {
                        self.word.mode = Mode::Vietnamese;
                    }
                    self.past_at = last;
                    self.past_n -= 1;
                    self.draw(Event::Other);
                    // "vieej " is no word, but the space may have come too early: t makes "việt" of it
                    let old = self.word;
                    if old.mode == Mode::Raw && !old.kept && self.shows_keys(&old) {
                        self.again(&old.key[..old.keys], false);
                        self.stays(true);
                    }
                }
            }
            return PASS;
        }
        let old = if self.filled && self.shows_keys(&self.plain) { self.plain } else { self.word };
        let as_typed = self.shows_keys(&old);
        self.filled = false;
        self.twin_keys = 0;
        let for_good = old.kept && old.mode == Mode::Raw;
        self.word = old;
        self.word.cut(&self.cfg);
        let (key, keys) = if as_typed { (old.key, old.keys - 1) } else { (self.word.key, self.word.keys) };
        if keys == 0 {
            self.word.clear();
            let edit = self.draw(Event::Backspace);
            if self.before.n > 0 {
                self.word = std::mem::replace(&mut self.before, EMPTY);
                self.draw(Event::Other);
            }
            return edit;
        }
        let is_raw = as_typed || old.mode == Mode::Raw;
        if for_good || !is_raw && old.mode == Mode::Vietnamese {
            return self.draw(Event::Backspace);
        }
        // Typed anew without them, because the letters that are gone may have decided what the word is.
        self.again(&key[..keys], old.kept);
        // the last key had turned "một" into "mootja", or no English word looks like this one
        if !is_raw || old.fresh || self.word.is_sure(&self.cfg) {
            return self.draw(Event::Backspace);
        }
        // English words get shorter like this too, so only one letter goes.
        self.shown_n -= 1;
        self.stays(as_typed);
        PASS
    }

    /// The word of these keys.
    fn again(&mut self, keys: &[u8], kept: bool) {
        self.word.clear();
        self.word.kept = kept;
        for &key in keys {
            self.add(key);
        }
        (self.word.fresh, self.plain.fresh) = (false, false);
    }

    /// The screen stays as it is, and the next key brings it up to date.
    fn stays(&mut self, as_typed: bool) {
        if as_typed && self.word.mode == Mode::Undone {
            self.word.as_typed();
            self.twin_keys = 0;
        }
        self.word.bare = true;
    }

    /// Back to the keys as typed. With `cancelled`, also when no mark is left: "trafic" is
    /// "traffic" again. Passes when there is nothing to take back.
    pub fn undo(&mut self, cancelled: bool) -> Edit {
        if std::mem::take(&mut self.filled) {
            self.word = self.plain;
            self.word.as_typed();
            self.word.kept = true;
            return self.draw(Event::Other);
        }
        let w = &mut self.word;
        let had = w.owner[..w.keys].iter().any(|o| o & CANCELLED != 0);
        if self.over > 0 || !(w.is_marked() || (cancelled && had)) {
            return PASS;
        }
        w.as_typed();
        w.kept = true;
        self.twin_keys = 0;
        self.draw(Event::Other)
    }

    /// Space, punctuation, Return, Tab, or a digit in front of a word.
    fn end_word(&mut self, ch: u8) -> Edit {
        self.filled = false;
        let front = match (ch, if self.word.n == 0 && self.over == 0 { self.word.front } else { Front::Other }) {
            (b' ' | b'\r' | b'\n' | b'\t', _) => Front::Start,
            (b':', Front::Start) => Front::Code,
            (b':', _) => Front::Colon,
            (b'/', Front::Start) => Front::Command,
            (b'/', Front::Code | Front::Colon) => Front::Slash,
            (b'/', Front::Slash) => Front::Address,
            (b'0'..=b'9', _) => Front::Digit,
            _ => Front::Other,
        };
        if self.over > 0 {
            self.reset();
            self.word.front = front;
            return PASS;
        }
        if ch == b'\n' {
            let w = self.word.shape();
            if w.end == w.len && TABLE.whole[self.word.rhyme(&w)] != 0 {
                self.word.kept = true;
                self.twin_keys = 0;
            }
        }
        let w = &mut self.word;
        let names = matches!(ch, b'_' | b'(' | b'[') || w.front == Front::Command || w.bare && !EVERYDAY.contains(&&w.typed()[..w.keys]);
        let is_wifi = ch == b'-' && w.typed()[..w.keys] == *b"wi"; // Wi-Fi
        // logs is lóng then, but test is still test
        let quick = (self.cfg.quick_start || self.cfg.quick_end) && w.mode == Mode::Vietnamese && { let mut long = *w; long.lengthen(&w.shape(), &self.cfg) };
        if is_wifi || (names || !quick) && w.is_english(names) {
            w.as_typed();
        } else if w.letters_come_back() {
            // it is as the writer typed it
        } else if self.twin_keys > 0 && w.keys > self.twin_keys {
            self.twin.finish(&self.cfg);
            self.settle_twin(true);
        } else {
            w.finish(&self.cfg);
        }
        let mut edit = self.draw(Event::Other);
        edit.pass = true;
        if self.word.n > 0 {
            self.word.gap = 1;
            self.word.fresh = false;
            self.past[self.past_at] = self.word;
            self.past_at = (self.past_at + 1) % PAST;
            self.past_n = (self.past_n + 1).min(PAST);
        } else if self.past_n > 0 {
            let last = &mut self.past[(self.past_at + PAST - 1) % PAST];
            if last.gap == 255 {
                self.past_n = 0;
            } else {
                last.gap += 1;
            }
        }
        self.word.clear();
        self.word.front = front;
        self.before.n = 0;
        self.twin_keys = 0;
        self.shown_n = 0;
        if matches!(ch, b'\n' | b'\r' | b'\t') {
            self.past_n = 0;
        }
        edit
    }

    /// Compare the word with the screen, and let the key through when that gives the same.
    fn draw(&mut self, event: Event) -> Edit {
        let w = &self.word;
        let tone_at = if w.tone != 0 { w.tone_at(&self.cfg) } else { MAX };
        let old = self.shown_n;
        let (mut kept, mut len, mut total) = (0, 0, 0);
        for i in 0..w.n {
            for unit in w.units(i, tone_at, self.cfg.table) {
                if unit == 0 {
                    break;
                }
                if len == 0 && total < old && self.shown[total] == unit {
                    kept += 1;
                } else {
                    self.text[len] = unit;
                    len += 1;
                }
                self.shown[total] = unit;
                total += 1;
            }
        }
        self.shown_n = total;
        let del = old - kept;
        let pass = match event {
            Event::Key(ch) => del == 0 && len == 1 && self.text[0] == ch as u16,
            Event::Backspace => del == 1 && len == 0,
            Event::Other => del == 0 && len == 0,
        };
        if pass {
            return PASS;
        }
        Edit { pass: false, del: del as u8, len: len as u8 }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The screen after the keys. `<` is backspace, `^` is Esc, `|` moves the focus, `#1` is 1 on the number pad.
    fn typed(cfg: Config, keys: &str) -> String {
        let mut e = Engine::new(cfg);
        let mut screen: Vec<u16> = vec![];
        let mut on_pad = false;
        for ch in keys.bytes() {
            let r = match ch {
                b'|' => { e.focus_changed(); continue }
                b'#' => { on_pad = true; continue }
                _ if std::mem::take(&mut on_pad) => e.number(ch),
                b'<' => e.backspace(),
                b'^' => e.undo(true),
                _ => e.key(ch),
            };
            screen.truncate(screen.len() - r.del as usize);
            screen.extend(&e.text()[..r.len as usize]);
            match ch {
                b'<' if r.pass => { screen.pop(); }
                b'^' => {}
                _ if r.pass => screen.push(ch as u16),
                _ => {}
            }
        }
        String::from_utf16_lossy(&screen)
    }

    fn check(cfg: Config, pairs: &str) {
        for pair in pairs.split(" | ") {
            let (keys, want) = pair.split_once(" = ").unwrap();
            assert_eq!(typed(cfg, keys), want, "{keys}");
        }
    }

    /// The three kinds of Telex, as the settings come: Simple Telex 1 and 2, and the one with [ ].
    fn styles() -> [Config; 3] {
        let simple1 = Config { fill: Fill::Marks, ..Config::default() };
        let simple2 = Config { bare_w: true, ..simple1 };
        [simple1, simple2, Config { brackets: true, ..simple2 }]
    }

    #[test]
    fn telex() {
        let c = Config::default();
        check(c, "tieengs Vieetj = tiếng Việt | dduowngf = đường | duongwfd = đường | nguwowif = người | thuowr = thuở | thuowngr = thưởng");
        check(c, "hoaf hoafn hoaif = hòa hoàn hoài | quys quynhf = quý quỳnh | gif giowf gieengs = gì giờ giếng | DDawks Lawks = Đắk Lắk");
        // other order, change of mind, take back
        check(c, "tiengse = tiếng | toansf = toàn | toansz = toan | hoomw = hơm | toanss = toans | xoongg = xôngg | xooong = xoong");
        check(c, "ddaayyy = đâyyy | 2nguwowif = 2người | ookee ddoola = ôkê đôla | palawng = palăng");
    }

    /// Marks typed late, early or crosswise.
    #[test]
    fn marks_find_their_letter_in_any_order() {
        for c in styles() {
            check(c, "chuese = chuế | chusee = chuế | dueje = duệ | dujee = duệ | huese = huế | husee = huế | huefe = huề | hufee = huề | hueje = huệ");
            check(c, "hujee = huệ | nhuese = nhuế | nhusee = nhuế | nhueje = nhuệ | nhujee = nhuệ | thuese = thuế | thusee = thuế | thuere = thuể");
            check(c, "thuree = thuể | tuese = tuế | tusee = tuế | tueje = tuệ | tujee = tuệ | uese = uế | usee = uế | uere = uể | uree = uể");
            check(c, "xuefe = xuề | xufee = xuề | xuere = xuể | xuree = xuể | gieces = giếc | giecse = giếc | gieecs = giếc | gieesc = giếc");
            check(c, "giesce = giếc | giesec = giếc | giemf = gièm | giepj = giẹp | hufmw = hừm | hufwm = hừm | humfw = hừm | humwf = hừm");
            check(c, "huwfm = hừm | huwmf = hừm | ngufmw = ngừm | ngufwm = ngừm | ngumfw = ngừm | ngumwf = ngừm | nguwfm = ngừm | nguwmf = ngừm");
            check(c, "moiws = mới | duyjete = duyệt | Gisa = Giá | hireen = hiển | chijeen = chiện | trieset = triết | ddutws = đứt | Nuwocs = Nước");
            check(c, "Kireeu = Kiểu | Thuwongf = Thường | nhajap = nhập | Giams = Giám | usy = úy | ngoeof = ngoèo | Ngoanwf = Ngoằn | khongo = không");
            check(c, "dongdof = đồng | chuaar = chuẩ | quyetes = quyết | tuyetej = tuyệt | hieuer = hiểu | neues = nếu | xauas = xấu | xuatas = xuất");
            check(c, "xuatsa = xuất | ddeso = đéo | xosa = xóa | tufy = tùy | tiesneg = tiếng | hiefen = hiền | Gifang = Giàng | heje = hệ");
            check(c, "cuuwf = cừu | cuwuf = cừu | xuaast = xuất | dduowcj = được | gisup = giúp | truongwf = trường | hopwj = hợp | dangd = đang");
            check(c, "caafn = cần | xosay = xoáy");
        }
        for fill in [Fill::Off, Fill::Marks] {
            let c = Config { telex: false, vni: true, fill, ..Config::default() };
            check(c, "chue16 = chuế | chu1e6 = chuế | due56 = duệ | du5e6 = duệ | hue16 = huế | hu1e6 = huế | hue26 = huề | hu2e6 = huề | hue56 = huệ");
            check(c, "hu5e6 = huệ | nhue16 = nhuế | nhu1e6 = nhuế | nhue56 = nhuệ | nhu5e6 = nhuệ | thue16 = thuế | thu1e6 = thuế | thue36 = thuể");
            check(c, "thu3e6 = thuể | tue16 = tuế | tu1e6 = tuế | tue56 = tuệ | tu5e6 = tuệ | ue16 = uế | u1e6 = uế | ue36 = uể | u3e6 = uể");
            check(c, "xue26 = xuề | xu2e6 = xuề | xue36 = xuể | xu3e6 = xuể | giec61 = giếc | giec16 = giếc | gie6c1 = giếc | gie61c = giếc");
            check(c, "gie1c6 = giếc | gie16c = giếc | giem2 = gièm | giep5 = giẹp | hu2m7 = hừm | hu27m = hừm | hum27 = hừm | hum72 = hừm");
            check(c, "hu72m = hừm | hu7m2 = hừm | ngu2m7 = ngừm | ngu27m = ngừm | ngum27 = ngừm | ngum72 = ngừm | ngu72m = ngừm | ngu7m2 = ngừm");
            check(c, "hoa85c = hoặc | tua62n = tuần | dau96 = đâu | hieu63 = hiểu | dieu692 = điều | tri3e6n = triển | hi3en6 = hiển | d9uo75c = được");
            check(c, "hu71o7ng = hướng | duoi96 = đuôi | Lo6i4 = Lỗi | nhu7ng4 = những | thie16u = thiếu | tieng61 = tiếng | viet65 = việt");
            check(c, "truong72 = trường | duoc975 = được | nhieu62 = nhiều");
        }
    }

    #[test]
    fn english_stays_english() {
        check(Config::default(), "aws = ắ | aws  = aws  | use  = use  | tool  = tool  | book, = book, | password  = password  | session  = session  \
            | response = response | usser = user | boosst = boost | casse  = case  | test2 = test2 | is_valid = is_valid | _tieengs Vieetj_ = _tiếng Việt_ | baos_caos = báo_cáo | aaj uwf  = ậ ừ  | passs  = pass  | terraform = terraform | C:\\Users\\x = C:\\Users\\x");
    }

    #[test]
    fn backspace() {
        let c = Config::default();
        check(c, "hoanf< = hòa | hoaf< = hò | tieengs<< = tiế | mootja< = một | hoc <j = học | vieet  <<j = việt | gocs <w = gócw | toi<<<<< = ");
    }

    /// However many wrong letters there were: once they are deleted, the word is what it was without them.
    /// In no dictionary, but people write them.
    #[test]
    fn colloquial_words_are_no_english() {
        for bare_w in [false, true] {
            let c = Config { bare_w, ..Config::default() };
            check(c, "ddoof lor  = đồ lỏ  | gais gus  = gái gú  | hos hes  = hó hé  | nem tres  = nem tré  | tias pas  = tía pá  | vui hens  = vui hén  | pas_ = pas_");
        }
        check(Config::default(), "Wi-Fi  = Wi-Fi  | wi-fi  = wi-fi  | wifi  = wifi ");
    }

    #[test]
    fn deleted_letters_leave_nothing_behind() {
        let c = Config { fill: Fill::Marks, ..Config::default() };
        // with two marks nobody takes it for English, else the next key brings the word back
        check(c, "tooijv< = tội | tooijvm<< = tội | tieengskhoong<<<<<<  = tiếng  | tiengskm<< = tiếng | laf^k<< = la");
        check(c, "lafkm<< = laf | lafkm<<  = là  | lafkm<<. = là. | thuwoth<<wngj = thượng | nguwowkm<<if = người");
        // each Backspace takes one letter, and what looks English stays
        check(c, "curve<< = cur | curve<<l  = curl  | costume<<<< = cos | password<<<<  = pass  | mustard<<<  = must  | username<<<<  = user  | user <<d  = used ");
        check(c, "affah<ir  = affair  | yellon<w  = yellow  | erro<or  = error  | dass< = da | dass<f = dà | casse< = cas");
        check(c, "tuwop<wngf = tường | tuwop< = tươ | thuowr<n = thun | nuwocs<<i = nưi | hoanf<< = hò | huow <<n = hun");
        // a letter behind q, deleted again: the word in front of it is what the screen shows, keys or letters
        check(c, "ddqux/<<<i<uas  = ddquas  | owwqu<j<a  = owqa ");
        check(Config { bare_w: true, ..c }, "ba Wfo<Ffq2<E<<<s  = ba Wfs "); // the screen shows neither, so the word is forgotten
        // w goes with the letter that it bent
        check(c, "dduwowcj<<k  = dduwk  | nguwowif<<k  = nguwk  | dduwowcj<<c = đưc | dduowcj<<k  = dduwk  | uwowng<<<ng  = ưng ");
        check(c, "qk<uas = quá | yk<eeu = yêu | qka<<<uas = úa | reqv<uest  = request  | qk abc x<uas = qk abc úa | desn<ert  = desert  | tieets <<<<<array  = array ");
        check(c, "toohc<<r = tổ | toohc<<  = too  | texm<t  = text  | hoir<cs = hóc | mixpp<<  = mix ");
        // but an everyday word is no English for that
        check(c, "sexdd<<  = sẽ  | giflaf<<<  = gì  | itsng<<  = ít  | beentr<<  = bên  | costhe<<<  = có  | carlk<<  = cả  | moonth<<  = môn  | ownch<<  = ơn  | sexd << ddi  = sẽ đi  | cosk <<  = có  | cowm <<  = cơ  | casth<<  = cá  | didn<  = đi ");
        check(c, "thoangs<<<angs = thoáng | khoais<<ais = khoái | khoais<<air = khoải | thoas<s = thos | thoas<ss = thoss");
        // the space came too early
        check(c, "vieej <t = việt | chaaj <n  = chận  | hoawc <j = hoặc | test <s  = tests  | test <  = test ");
        // what stands there stays, also when the next word follows without a space
        check(c, "Vieetj <Nam  = ViệtNam  | tieengs <Anh  = tiếngAnh  | chaof <ddungs  = chàoddungs  | mais <quas  = máiquas ");
        check(c, "Vieetj <Nam<<<  = Việt  | Vieetj <Nam<<<s  = Viết  | Vieetj <Nam <<<<s  = Viết  | Vieetj <Nam <<  = ViệtNa  | Vieetj <Nam <<<<<<nhf  = Vình ");
        check(c, "hoaf <B<n  = hoàn  | hoaf <B <<n  = hoàn  | hoaf <B n  = hòaB n ");
        // as the writer wanted it
        check(c, "tieengs^< = tieeng | tieengs^<g  = tieengg  | tieengs^ <<g  = tieengg ");
        check(Config { table: Table::VniWindows, ..c }, "tieengsvm<<< = tie\u{e1}n");
    }

    #[test]
    fn a_word_is_left_alone_after_the_focus_moved() {
        let t = |keys| typed(Config::default(), keys);
        assert_eq!(t("use "), "use ");
        assert_eq!(t("us|e use "), "úe use ");
        assert_eq!(t("thu|ongw "), "thương ");
        assert_eq!(t("|use "), "use ");
    }

    /// q closes the transcript in Claude Code, y answers a question: neither reaches the screen.
    /// An agent is recognised by the first keys that it reads. They are on the screen by then.
    #[test]
    fn a_word_goes_on_from_the_keys_on_the_screen() {
        for (early, late, text) in [
            ("d", "daay ", "đây "), ("dd", "aay ", "đây "), ("ddaa", "y ", "đây "), ("ba", "if ", "bài "), ("bai", "f ", "bài "), ("vieej", "t ", "việt "),
            ("us", "er ", "user "), ("mess", "age ", "message "), ("dda", " ", "đa "), ("claude", " ", "claude "), ("tieng", "s ", "tiếng "), ("tiengs", " ", "tiếng "),
            ("qs", "af ", "qsà "),
            // what is deleted is a letter of the screen, and what stands there is what was typed
            ("disson", "<<<s ", "dis "), ("dis", "s ", "dis "), ("disson", "<<<a ", "día "), ("tooi", "<<<a ", "ta "), ("vieejt9", "< ", "việt "),
            ("ddqs", "<uas ", "ddquas "), ("ddq", "s<uas ", "ddquas "), ("qk", "<uas ", "quá "), ("tooi[", "<s ", "toois "), ("", "as ", "á "),
        ] {
            let mut e = Engine::new(Config { fill: Fill::Marks, ..Config::default() });
            let mut screen: Vec<u16> = early.encode_utf16().collect();
            e.as_on_screen(early.as_bytes());
            for ch in late.bytes() {
                e.check(&screen);
                let edit = if ch == b'<' { e.backspace() } else { e.key(ch) };
                screen.truncate(screen.len() - edit.del as usize);
                screen.extend(&e.text()[..edit.len as usize]);
                match ch {
                    _ if !edit.pass => {}
                    b'<' => { screen.pop(); }
                    _ => screen.push(ch as u16),
                }
            }
            assert_eq!(String::from_utf16_lossy(&screen), text, "{early}|{late}");
        }
    }

    #[test]
    fn a_letter_taken_as_a_command_does_not_spoil_the_next_word() {
        for (keys, want) in [("qchayj ", "qchạy "), ("jjqchayj ", "jjqchạy "), ("ychayj ", "ychạy "), ("QoS ", "QoS "), ("nosql ", "nosql "), ("yeeu ", "yêu "), ("quys ", "quý "), ("ys ", "ý "), ("qdd", "qđ")] {
            assert_eq!(typed(Config::default(), keys), want);
        }
    }

    #[test]
    fn return_leaves_a_piece_of_a_word() {
        assert_eq!(typed(Config::default(), "ieej\n"), "iệ\n"); // between v and t
        assert_eq!(typed(Config::default(), "yes\n"), "yes\n");
        assert_eq!(typed(Config::default(), "ieej\r"), "ieej\r");
    }

    #[test]
    fn undo() {
        let c = Config::default();
        check(c, "tieengs^ = tieengs | manager^ = manager | traffic^ = traffic | toi^ = toi | tieengs^s = tieengss");
        let mut e = Engine::new(c);
        e.key(b'a');
        assert_eq!(e.undo(true), PASS);
    }

    #[test]
    fn other_methods() {
        let simple2 = Config { bare_w: true, ..Config::default() };
        let telex = Config { brackets: true, ..simple2 };
        check(telex, "tr][ngf = trường | wng = ưng | ww = w | [[ = [ | c[h< = cơ | a[0] = a[0] | 0<[ = ơ | cwowm = cươm");
        check(simple2, "tw[ = tư[ | nhwng = nhưng");
        let vni = Config { telex: false, vni: true, ..Config::default() };
        check(vni, "tie6ng1 d9uo7ng2 = tiếng đường | ma81 = mắ | a11 = a1 | hoa20 = hoa | was as = was as | 2ngu7o7i2 = 2người | mp3 = mp3");
        let both = Config { vni: true, ..telex };
        check(both, "tie6ngs dduo7ngf ]a = tiếng đường ưa");
    }

    /// Before c, ch, p and t only sắc and nặng fit, so the word fell back to its keys.
    #[test]
    fn the_right_tone_takes_the_place_of_the_wrong_one() {
        for c in styles() {
            check(c, "dduoxwcj = được | dduowxcj = được | dduowcxj = được | vieetfj = việt | mootxj = một | thuowcfs = thước | nguwowicfj = nguwowicfj");
            check(c, "dduowcxj< = đượ | dduowcxj^ = dduowcxj | dduowcxj<n  = đượn  | vieetfj, = việt,");
            // English, and a word that was taken back
            check(c, "parts  = parts  | charts  = charts  | reports  = reports  | motors  = motors  | meters  = meters  | peterson  = peterson  | vieef^tj = vieeftj");
        }
        check(styles()[2], "worms  = ướm  | worrms  = worms "); // the second r took ưở back
        check(Config { telex: false, vni: true, ..Config::default() }, "d9uo37c5 = được | vie6t25 = việt | mo6t4j = mo6t4j");
    }

    /// VNI takes the digits above the letters for marks, never those of the number pad.
    #[test]
    fn the_number_pad_types_numbers() {
        let vni = Config { telex: false, vni: true, fill: Fill::Marks, ..Config::default() };
        let both = Config { telex: true, bare_w: true, brackets: true, ..vni };
        for c in [vni, both] {
            check(c, "ma1 = má | ma#1 = ma1 | ma#1  = ma1  | ma#1<1 = má | #1#0d9 = 10đ | vie65t#2#0 = việt20 | d#9 = d9 | #2w  = 2w  | #1#0#0 = 100");
            check(c, "book#1  = book1  | test#1  = test1  | data#1  = data1  | :#1#0#0: = :100: | https://a#1b2  = https://a1b2  | toi6#1<<1 = tố");
        }
        check(both, "tooi#1 = tôi1 | book1  = book1  | [#1 = ơ1");
        for c in styles() {
            check(c, "ma#1  = ma1  | mas#1  = mas1  | mp#3  = mp3  | tests#1  = tests1 "); // as with the digits above
            check(c, "ma1  = ma1  | mas1  = mas1  | mp3  = mp3  | tests1  = tests1 ");
        }
    }

    /// 65W, 2w and 5w-40. Later in the word w is what it always is.
    #[test]
    fn w_behind_a_digit_stays() {
        let [_, simple2, telex] = styles();
        for c in [simple2, telex, Config { vni: true, ..telex }] {
            check(c, "65W  = 65W  | sacj 2w  = sạc 2w  | 5w-40 = 5w-40 | 2wx<  = 2w  | 2www = 2www | 2w <x  = 2wx ");
            check(c, "2nguwowif  = 2người  | 2nhwng  = 2nhưng  | 2x<w = 2w | 2<w = ư | 2 w = 2 ư | 2-w = 2-ư");
        }
        check(telex, "a[0] = a[0] | 0c[m = 0cơm | 0c<[ = 0[ | 0<] = ư");
    }

    #[test]
    fn options() {
        let modern = Config { modern: true, ..Config::default() };
        check(modern, "hoaf thuys hoangf quys = hoà thuý hoàng quý");
        let quick = Config { quick_start: true, quick_end: true, ..Config::default() };
        check(quick, "fair  = phải  | jof  = giò  | war  = quả  | nhahf  = nhành  | casch  = cách  | cags  = cáng  | sakhs  = sakhs  | fail  = fail  | VAG  = VANG ");
        // English stays unless the shorthand changes the word
        check(quick, "test  = test  | more  = more  | data  = data  | post  = post  | fog  = phong  | nawg  = năng  | cask  = cách  | for  = phỏ  | logs  = lóng ");
        check(quick, "wuyeen  = quyên  | wuys  = quý  | wen  = quen  | wui  = qui  | wu  = wu ");
        let mut zfwj = Config::default();
        for c in b"zfwj" {
            zfwj.first |= 1 << (c - b'a');
        }
        check(zfwj, "zoo fair jowf was = zô fải jờ wá");
        check(Config::default(), "zoo = zoo");
    }

    #[test]
    fn the_tone_key_fills_in_what_is_missing() {
        let c = Config { fill: Fill::Words, ..Config::default() };
        check(c, "tiengs = tiếng | tiegs = tiếng | tgs = tiếng | dduocj = được | duocj = được | ddj = được | nhx = những | khg = không | trg = trong | trgf = trường");
        // the next letter goes on from the keys as typed: every plain Telex order still works
        check(c, "tiengse = tiếng | cuois = cuối | cuoisw = cưới | cuowis = cưới | nguoifw = người | nhxa = nhxa | tiesng = tiéng | tiesnge = tiếng | thuorngw = thưởng");
        // a real syllable, English and capitals are never touched
        check(c, "motj = mọt | log  = log  | logs  = logs  | bash  = bash  | xss  = xss  | horror  = horror  | DNS  = DNS  | NHX = NHX | Nhx = Những | TIENGS = TIẾNG");
        check(c, "nhx^ = nhx | nhx< = nhữn | nhx  = những  | nhx, = những, | tiengs^ = tiengs");
        let marks = Config { fill: Fill::Marks, ..Config::default() };
        check(marks, "tiengs = tiếng | nguoif = người | duocj = được | dienj = điện | benhj = bệnh | neus = nếu | tuanf = tuần | cuus = cứu | vietj = việt");
        check(marks, "tiegs = tiegs | tgs = tgs | nhx = nhx | khg = khg | log  = log  | tiengse = tiếng | cuoisw = cưới | tiengs^ = tiengs");
        // twice: the way back to the letters without Esc
        check(marks, "tiengss = tiengs | motj = mọt | roif = ròi");
    }

    /// The mark goes where it would be without the letters that only draw the word out.
    #[test]
    fn a_word_is_drawn_out_before_its_mark() {
        for c in styles() {
            check(c, "choiiiif = chòiiii | hoaiiiif  = hoàiiii  | tuuuuus = túuuuu | CHOIIIIF = CHÒIIII | huiiis, = húiii, | choiiii  = choiiii ");
            check(c, "choiiiif<<< = chòi | choiiiiff = choiiiif | choiiiif^ = choiiiif | choiif = choiif | bannnj = bannnj");
            check(c, "duuude  = duuude  | suuure  = suuure  | niiice  = niiice  | fiiire  = fiiire ");
        }
        check(Config { telex: false, vni: true, ..Config::default() }, "choiiii2 = chòiiii | nheeee1 = nhéeee | chaoooo2 = chàoooo");
    }

    /// Poor, with a third o because the second one gave a hat.
    #[test]
    fn a_tone_behind_a_hat_that_was_taken_back_is_a_letter() {
        for c in styles() {
            check(c, "pooor  = poor  | dooors, = doors, | Rooof  = Roof  | hooor  = hoor  | cooos  = coos  | booof  = boof ");
            check(c, "sooosc  = soóc  | xooongf  = xoòng  | vooocj  = voọc  | xooong  = xoong  | xooongfgg  = xoònggg ");
            // drawn out behind the tone
            check(c, "khosoo  = khóo  | khosooo  = khóoo  | nhorooo  = nhỏoo  | nhesee  = nhée  | ddaayyy  = đâyyy ");
        }
        check(Config { vni: true, ..Config::default() }, "pooo3  = poo3 ");
    }

    /// At the end of a word there is only uơ. But with the horn on u before o came, the rhyme itself is meant.
    #[test]
    fn the_rhyme_alone_keeps_both_horns() {
        let [simple1, simple2, telex] = styles();
        for c in [simple1, simple2, telex] {
            check(c, "uwow  = ươ  | Uwow, = Ươ, | uow  = uơ  | huow  = huơ  | huwow  = huơ  | thuowr  = thuở  | uwowf  = uờ ");
        }
        check(telex, "][  = ươ  | w[  = ươ  | ]ow  = ươ  | u[  = uơ  | h][  = huơ  | wow  = wow ");
        check(Config { telex: false, vni: true, ..simple1 }, "u7o7  = ươ  | uo7  = uơ  | huo7  = huơ ");
    }

    /// Hịc, ngoặp, ngoém, ờng and loẻng, and names that begin with Dz.
    #[test]
    fn rhymes_and_names_that_no_dictionary_has() {
        for c in styles() {
            check(c, "hijc = hịc | hicj  = hịc  | ngoawpj = ngoặp | ngoapwj  = ngoặp  | ngoems  = ngoém  | ngoermm = ngoẻmm | owfng = ờng | owngf  = ờng  | loerng xoengr  = loẻng xoẻng ");
            check(c, "Dzungx = Dzũng | DZUXNG  = DZŨNG  | Dzoanx  = Dzoãn  | Dzeenhs  = Dzếnh  | dzoo  = dzô  | dzaayj = dzậy | dze  = dze ");
            check(c, "disc  = disc  | misc, = misc, | pics  = pics  | poems. = poems. | OEMs  = OEMs  | RISC  = RISC  | mics  = mics  | nics  = nics  | tics  = tics  | ICs  = ICs  | chics  = chics ");
        }
        check(Config { telex: false, vni: true, ..Config::default() }, "dzung4 = dzũng | hic5 = hịc | loeng3 = loẻng");
    }

    /// Vietj is việt at once. With the tone before the last letter the hat has to wait for the end of the word.
    #[test]
    fn a_missing_hat_is_filled_in_at_the_end() {
        for c in styles() {
            check(c, "viejt = viẹt | viejt  = việt  | Nguyexn, = Nguyễn, | TIESNG  = TIẾNG  | chuyejn\r = chuyện\r | dduojc  = được  | nguofi  = người  | quyesn  = quyến ");
            // real as it is, drawn out, taken back, English, and no fill
            check(c, "tosn  = tón  | viejttt  = viẹttt  | viesst  = viest  | viejt^  = viejt  | vixen  = vixen  | duran  = duran ");
        }
        check(Config::default(), "viejt  = viẹt ");
        check(Config { telex: false, vni: true, fill: Fill::Marks, ..Config::default() }, "vie5t  = viẹt ");
    }

    #[test]
    fn english_words_come_back_at_their_end() {
        for telex in [Config::default(), Config { brackets: true, bare_w: true, ..Config::default() }] {
            check(telex, "more  = more  | Post  = Post  | ROOT\r = ROOT\r | data, = data, | array  = array  | offset. = offset. | /usr/bin = /usr/bin | down  = down ");
            check(telex, "test  = test  | tets  = tét  | test\r = test\r | burst  = burst  | retest  = retest ");
            check(telex, "list_items = list_items | max( = max( | has_ = has_ | is_ok = is_ok | os_name = os_name | list[0] = list[0] | row[col] = row[col] | max[0] = max[0]");
            check(telex, "virus  = virus  | term, = term, | vius  = víu  | temr  = tẻm ");
            check(telex, "wifi  = wifi  | Wiki  = Wiki  | Sapa  = Sapa  | param( = param( | dest  = dest  | desc  = desc  | reuse. = reuse.");
            check(telex, "WC  = WC  | wto  = wto  | WTO, = WTO, | 5kW  = 5kW  | 100vw; = 100vw; | awk  = awk ");
            check(telex, "pass  = pass  | less, = less, | Miss  = Miss  | BOSS\r = BOSS\r | guess. = guess.");
            // a Vietnamese word wins, and so does a mark taken back on purpose
            check(telex, "list  = lít  | max  = mã  | gif  = gì  | dd  = đ  | posst  = post  | rooot  = root  | arr  = ar  | off  = of  | passs  = pass ");
        }
    }

    /// Nobody holds ⇧ for the second press only.
    #[test]
    fn a_capital_behind_a_small_letter_is_no_second_press() {
        for c in styles() {
            check(c, "asString  = asString  | isSet  = isSet  | hasSize( = hasSize( | ofFile  = ofFile  | maxX  = maxX ");
            check(c, "DDD = DD | ERR  = ER  | dDa  = đa  | thuongF  = thường  | Ass  = As  | aSs  = as ");
        }
    }

    /// A key pressed twice took a mark back, or it was a letter that the word has twice.
    #[test]
    fn a_doubled_letter_of_a_known_word_comes_back() {
        for c in styles() {
            check(c, "coffee  = coffee  | carrot, = carrot, | Worried. = Worried. | www.google.com = www.google.com | lorenzo  = lorenzo ");
            check(c, "isArray  = isArray  | useEffect( = useEffect( | offsetTop  = offsetTop  | setMaxBuffer  = setMaxBuffer ");
            // taken back on purpose
            check(c, "mussic  = music  | docss  = docs  | issn't  = isn't  | TexxtVN  = TextVN  | usserData  = userData  | posstArray  = postArray ");
            for word in english::WORDS.iter().copied().chain(DOUBLED.lines()) {
                let keys = if word.ends_with('_') { word.to_string() } else { format!("{word} ") };
                assert_eq!(typed(c, &keys), keys);
            }
        }
    }

    /// An app looks for the emoji while its name is typed, and vim takes :w. Only right behind a space, or where a line starts.
    #[test]
    fn a_word_behind_a_colon_stays() {
        for c in styles() {
            check(c, ":sw\r = :sw\r | :wwq = :wwq |  :beer tooi  =  :beer tôi  |  :ddepj  =  :ddepj  | a\t:cow = a\t:cow | :new_moon: tooi = :new_moon: tôi");
            // a smiley, the time, and a colon behind a word or in front of a space are what they were
            check(c, ":) tooi = :) tôi | :-)tooi = :-)tôi | 8:30  = 8:30  | gio:ddi = gio:đi | gio: ddi = gio: đi | (:ddi = (:đi | :smile:chaof = :smile:chào");
            // deleted, and typed again
            check(c, ":<tooi = tôi | :be<<<tooi = tôi | :be<<eer = :eer | :co <w = :cow | :coo_ <<<w = :cow | :be|er = :beer");
            let long = "ow".repeat(40);
            check(c, &format!(":{long} tooi = :{long} tôi | :{long}{}tooi = tôi", "<".repeat(81)));
        }
        check(Config { telex: false, vni: true, ..Config::default() }, ":a1 a1 = :a1 á | :8ball9 = :8ball9");
    }

    #[test]
    fn an_address_stays_and_a_command_is_a_name() {
        for c in styles() {
            check(c, "https://docs.google.com tooi = https://docs.google.com tôi | file:///home/caram/ = file:///home/caram/ | https://a.vn/x?id=[as]:ddi  = https://a.vn/x?id=[as]:ddi ");
            check(c, "/cost  = /cost  | /docs\r = /docs\r | sua /cost  = sua /cost  | /us/ = /us/ | /list-max  = /list-mã ");
            // only behind :// and only behind a / where a word starts
            check(c, "/tieengs  = /tiếng  | cos/khoong  = có/không  | (/cos  = (/có  | //cos  = //có  | :/ddi = :/đi | C:/ddi = C:/đi | gio://ddi ddi = gio://ddi đi");
            // deleted, and typed again
            check(c, "https://a<<<<<<<<<las = lá | https://a<<ddi = https:/đi | https://a<<</ddi = https:/đi | https://a<<<//ddi = https://ddi | https://doc <s = https://docs");
            check(c, "/<cost  = cót  | /co<<cost  = /cost  | /co<<<cost  = cót  | /cos <t  = /cost ");
            let long = "/docs".repeat(20);
            check(c, &format!("https://{long}<s tooi = https://{long} tôi"));
        }
    }

    #[test]
    fn the_names_of_emoji_stay() {
        let codes = "sw beer beers cow cow2 moon new_moon full_moon coffee tea cookie rose door sos sweat sweat_smile see_no_evil ok_hand raised_hands \
            eyes +1 -1 100 1st_place_medal wave waving_hand pray joy rofl sob heart heart_eyes broken_heart yellow_heart green_heart purple_heart \
            fire tada boom dizzy zzz star star2 sparkles sun_with_face rainbow snowflake snowman ocean four_leaf_clover seedling evergreen_tree \
            maple_leaf mushroom tulip sunflower dog cat mouse rabbit fox_face bear panda_face tiger lion_face horse racehorse unicorn_face \
            chicken penguin bird owl frog snake dragon whale dolphin fish octopus bee ant spider pizza hamburger fries taco burrito egg rice ramen \
            sushi cake doughnut wine_glass cocktail soccer basketball trophy rocket airplane taxi flag-vn warning white_check_mark x question \
            recycle lock key";
        assert_eq!(codes.split_whitespace().count(), 109);
        for c in styles().into_iter().chain([Config { telex: false, vni: true, ..Config::default() }]) {
            for code in codes.split_whitespace() {
                for keys in [format!(":{code}"), format!("ok :{code}: ")] {
                    assert_eq!(typed(c, &keys), keys);
                }
            }
        }
    }

    #[test]
    fn old_tables() {
        let tcvn = Config { table: Table::Tcvn3, ..Config::default() };
        check(tcvn, "tieengs = ti\u{d5}ng | dduowngf = \u{ae}\u{ad}\u{ea}ng | DDA = \u{a7}A");
        // two units for a marked letter, so backspace takes both
        let vni = Config { table: Table::VniWindows, ..Config::default() };
        check(vni, "tieengs = tie\u{e1}ng | dduowngf = \u{f1}\u{f6}\u{f4}\u{f8}ng | SOOS = SO\u{c1} | soos< = s | bis = b\u{ed}");
    }

    #[test]
    fn long_words_pass() {
        let long = "b".repeat(50);
        assert_eq!(typed(Config::default(), &format!("{long} tooi")), format!("{long} tôi"));
        assert_eq!(typed(Config::default(), &format!("{long}{}tooi", "<".repeat(50))), "tôi");
    }
}
