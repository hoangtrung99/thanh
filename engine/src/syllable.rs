//! What a Vietnamese syllable can look like, as tables built at compile time.

/// Every rhyme: its vowels, then the finals that can close them ("-" is no final).
/// Taken from the 6,600 syllables of a dictionary, see NOTICE.md, plus tuýp, híc, ờng, ngoặp, ngoém and loẻng.
const RHYMES: [(&str, &str); 55] = [
    ("a", "- c ch k m n ng nh p t"), ("ă", "c k m n ng p t"), ("â", "c m n ng p t"),
    ("e", "- c m n ng p t"), ("ê", "- c ch m n ng nh p t"),
    ("i", "- c ch m n nh p t"), ("y", "-"),
    ("o", "- c m n ng p t"), ("ô", "- c m n ng p t"), ("ơ", "- m n ng p t"),
    ("u", "- c k m n ng p t"), ("ư", "- c m n ng t"),
    ("ai", "-"), ("ao", "-"), ("au", "-"), ("ay", "-"), ("âu", "-"), ("ây", "-"),
    ("eo", "-"), ("êu", "-"), ("ia", "-"), ("iu", "-"), ("oi", "-"), ("ôi", "-"), ("ơi", "-"),
    ("ua", "-"), ("ưa", "-"), ("ui", "-"), ("ưi", "-"), ("ưu", "-"),
    ("iê", "c m n ng p t"), ("yê", "m n ng t"),
    ("oa", "- c ch m n ng nh p t"), ("oă", "c m n ng p t"), ("oe", "- m n ng t"), ("oo", "c ng"),
    ("uâ", "n ng t"), ("uê", "- ch nh"), ("uô", "c m n ng t"), ("uơ", "-"),
    ("ươ", "c m n ng p t"), ("uy", "- ch n nh p t"),
    ("iêu", "-"), ("yêu", "-"), ("oai", "-"), ("oao", "-"), ("oay", "-"), ("oeo", "-"),
    ("uây", "-"), ("uôi", "-"), ("uya", "-"), ("uyê", "n t"), ("uyu", "-"), ("ươi", "-"), ("ươu", "-"),
];

/// Finals are bit numbers in the tables below.
pub const NONE: u32 = 0;
pub const K: u32 = 3;
/// Not a Vietnamese final. No table entry has this bit.
pub const BAD: u32 = 15;

/// A final of one or two letters; `b` is 0 when there is only one.
pub const fn final_of(a: u8, b: u8) -> u32 {
    match (a, b) {
        (b'c', 0) => 1,
        (b'c', b'h') => 2,
        (b'k', 0) => K,
        (b'm', 0) => 4,
        (b'n', 0) => 5,
        (b'n', b'g') => 6,
        (b'n', b'h') => 7,
        (b'p', 0) => 8,
        (b't', 0) => 9,
        _ => BAD,
    }
}

/// c ch k p t: the tone can only be sắc or nặng.
pub const fn is_stop(f: u32) -> bool {
    matches!(f, 1 | 2 | 3 | 8 | 9)
}

/// Vowel number from 1 to 12, in the order a â ă e ê i o ô ơ u ư y. 0 for anything else.
pub const fn vowel(letter: u8, mark: u8) -> usize {
    match letter {
        b'a' => 1 + mark as usize,
        b'e' if mark < 2 => 4 + mark as usize,
        b'i' if mark == 0 => 6,
        b'o' => 7 + mark as usize,
        b'u' if mark != 1 => 10 + mark as usize / 2,
        b'y' if mark == 0 => 12,
        _ => 0,
    }
}

/// Indexed by up to three vowel numbers, four bits each; the bits are finals.
pub struct Rhymes {
    /// Can still become a rhyme: marks may be missing, letters may follow.
    pub open: [u16; 4096],
    /// Is a rhyme once the missing marks are added.
    pub near: [u16; 4096],
    /// Is a rhyme as it stands.
    pub whole: [u16; 4096],
}

pub static TABLE: Rhymes = build();

/// One letter of `RHYMES`: base letter, mark, bytes used.
const fn letter(s: &[u8], i: usize) -> (u8, u8, usize) {
    match s[i] {
        0xC3 => (if s[i + 1] == 0xA2 { b'a' } else if s[i + 1] == 0xAA { b'e' } else { b'o' }, 1, 2),
        0xC4 => (b'a', 2, 2),
        0xC6 => (if s[i + 1] == 0xA1 { b'o' } else { b'u' }, 2, 2),
        c => (c, 0, 1),
    }
}

const fn build() -> Rhymes {
    let mut t = Rhymes { open: [0; 4096], near: [0; 4096], whole: [0; 4096] };
    let mut r = 0;
    while r < RHYMES.len() {
        let (vowels, finals) = (RHYMES[r].0.as_bytes(), RHYMES[r].1.as_bytes());
        let (mut marked, mut bare, mut len, mut i) = ([0; 3], [0; 3], 0, 0);
        while i < vowels.len() {
            let (base, mark, used) = letter(vowels, i);
            marked[len] = vowel(base, mark);
            bare[len] = vowel(base, 0);
            len += 1;
            i += used;
        }
        // "n" on the way to "ng" counts as open
        let (mut exact, mut partial, mut i) = (0u16, 1u16 << NONE, 0);
        while i < finals.len() {
            let two = i + 1 < finals.len() && finals[i + 1] != b' ';
            if finals[i] == b'-' {
                exact |= 1 << NONE;
            } else {
                exact |= 1 << final_of(finals[i], if two { finals[i + 1] } else { 0 });
                partial |= 1 << final_of(finals[i], 0);
            }
            i += if two { 3 } else { 2 };
        }
        // every way to have typed the first letters with only some of the marks
        let mut typed = 1;
        while typed <= len {
            let mut marks = 0;
            while marks < 1 << typed {
                let (mut code, mut k) = (0, 0);
                while k < typed {
                    code = code * 16 + if marks >> k & 1 == 1 { marked[k] } else { bare[k] };
                    k += 1;
                }
                if typed < len {
                    t.open[code] |= 1 << NONE;
                } else {
                    t.open[code] |= exact | partial;
                    t.near[code] |= exact;
                    if marks + 1 == 1 << typed {
                        t.whole[code] |= exact;
                    }
                }
                marks += 1;
            }
            typed += 1;
        }
        r += 1;
    }
    t
}
