//! Letters as code units: Unicode, and the two old 8-bit tables that legacy fonts use.

/// By vowel number, then tone: none, sắc, huyền, hỏi, ngã, nặng.
const UNICODE: [[u16; 6]; 12] = [
    row("aáàảãạ"), row("âấầẩẫậ"), row("ăắằẳẵặ"), row("eéèẻẽẹ"), row("êếềểễệ"), row("iíìỉĩị"),
    row("oóòỏõọ"), row("ôốồổỗộ"), row("ơớờởỡợ"), row("uúùủũụ"), row("ưứừửữự"), row("yýỳỷỹỵ"),
];

const fn row(s: &str) -> [u16; 6] {
    let (s, mut out, mut n, mut i) = (s.as_bytes(), [0; 6], 0, 0);
    while i < s.len() {
        let c = s[i] as u16;
        let (value, used) = if c < 0x80 {
            (c, 1)
        } else if c < 0xE0 {
            ((c & 31) << 6 | (s[i + 1] & 63) as u16, 2)
        } else {
            ((c & 15) << 12 | ((s[i + 1] & 63) as u16) << 6 | (s[i + 2] & 63) as u16, 3)
        };
        out[n] = value;
        n += 1;
        i += used;
    }
    out
}

const TCVN3: [[u16; 6]; 12] = [
    [0x61, 0xB8, 0xB5, 0xB6, 0xB7, 0xB9], [0xA9, 0xCA, 0xC7, 0xC8, 0xC9, 0xCB], [0xA8, 0xBE, 0xBB, 0xBC, 0xBD, 0xC6],
    [0x65, 0xD0, 0xCC, 0xCE, 0xCF, 0xD1], [0xAA, 0xD5, 0xD2, 0xD3, 0xD4, 0xD6], [0x69, 0xDD, 0xD7, 0xD8, 0xDC, 0xDE],
    [0x6F, 0xE3, 0xDF, 0xE1, 0xE2, 0xE4], [0xAB, 0xE8, 0xE5, 0xE6, 0xE7, 0xE9], [0xAC, 0xED, 0xEA, 0xEB, 0xEC, 0xEE],
    [0x75, 0xF3, 0xEF, 0xF1, 0xF2, 0xF4], [0xAD, 0xF8, 0xF5, 0xF6, 0xF7, 0xF9], [0x79, 0xFD, 0xFA, 0xFB, 0xFC, 0xFE],
];

/// VNI Windows writes a letter and then its marks as a second character.
const VNI_PLAIN: [u16; 6] = [0, 0xF9, 0xF8, 0xFB, 0xF5, 0xEF];
const VNI_HAT: [u16; 6] = [0xE2, 0xE1, 0xE0, 0xE5, 0xE3, 0xE4];
const VNI_BREVE: [u16; 6] = [0xEA, 0xE9, 0xE8, 0xFA, 0xFC, 0xEB];
const VNI_I: [u16; 6] = [0x69, 0xED, 0xEC, 0xE6, 0xF3, 0xF2];

#[derive(Clone, Copy, PartialEq)]
pub enum Table {
    Unicode,
    Tcvn3,
    VniWindows,
}

/// Code units of vowel number `v` (1 to 12). The second is 0 when one is enough.
pub fn vowel(table: Table, v: usize, tone: usize, upper: bool) -> [u16; 2] {
    match table {
        Table::Unicode => {
            let c = UNICODE[v - 1][tone];
            // capitals sit 32 lower in Latin-1, one lower in the other blocks
            [if !upper { c } else if c < 0x100 { c - 32 } else { c - 1 }, 0]
        }
        Table::Tcvn3 => {
            let c = TCVN3[v - 1][tone];
            // a letter with a tone has no capital: old documents use a capital font for it
            [if !upper { c } else if c < 0x80 { c - 32 } else if tone == 0 { c - 7 } else { c }, 0]
        }
        Table::VniWindows => {
            let [a, b] = match v {
                1 => [0x61, VNI_PLAIN[tone]],
                2 => [0x61, VNI_HAT[tone]],
                3 => [0x61, VNI_BREVE[tone]],
                4 => [0x65, VNI_PLAIN[tone]],
                5 => [0x65, VNI_HAT[tone]],
                6 => [VNI_I[tone], 0],
                7 => [0x6F, VNI_PLAIN[tone]],
                8 => [0x6F, VNI_HAT[tone]],
                9 => [0xF4, VNI_PLAIN[tone]],
                10 => [0x75, VNI_PLAIN[tone]],
                11 => [0xF6, VNI_PLAIN[tone]],
                _ if tone == 5 => [0xEE, 0],
                _ => [0x79, VNI_PLAIN[tone]],
            };
            if upper { [a - 32, b.saturating_sub(32)] } else { [a, b] }
        }
    }
}

pub fn stroked_d(table: Table, upper: bool) -> u16 {
    match (table, upper) {
        (Table::Unicode, false) => 0x111,
        (Table::Unicode, true) => 0x110,
        (Table::Tcvn3, false) => 0xAE,
        (Table::Tcvn3, true) => 0xA7,
        (Table::VniWindows, false) => 0xF1,
        (Table::VniWindows, true) => 0xD1,
    }
}
