//! Harness. CONFIG is method[,option...]: telex vni simple1 simple2 both; tcvn3 vniwin modern
//! quickstart quickend zfwj.
//!   vietkey replay CONFIG CASES OUT   every state of every case, for comparison with another engine
//!   vietkey breaks CONFIG CASES GROUPS...  words that change when a break character follows
//!   vietkey bench CONFIG STREAM       time per key
//!   vietkey type CONFIG KEYS...       the screen after each key
//!   vietkey screen CONFIG < KEYS      the screen at the end, Return as a new line; several, if NUL is between them
//!   vietkey fuzz CONFIG SEED MILLIONS random keys against a model of the screen
use std::alloc::{GlobalAlloc, Layout, System};
use std::fmt::Write;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use vietkey::{Config, Edit, Engine, Fill, Table};

struct Counting;
static ALLOCS: AtomicU64 = AtomicU64::new(0);
unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 { ALLOCS.fetch_add(1, Relaxed); System.alloc(l) }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) { System.dealloc(p, l) }
}
#[global_allocator]
static A: Counting = Counting;

extern "C" { fn clock_gettime_nsec_np(clock: u32) -> u64; }
fn now() -> u64 { unsafe { clock_gettime_nsec_np(8) } } // CLOCK_UPTIME_RAW

fn config(spec: &str) -> Config {
    let mut c = Config::default();
    for word in spec.split(',') {
        match word {
            "telex" => { c.bare_w = true; c.brackets = true }
            "vni" => { c.telex = false; c.vni = true }
            "simple1" => {}
            "simple2" => c.bare_w = true,
            "both" => { c.vni = true; c.bare_w = true; c.brackets = true }
            "tcvn3" => c.table = Table::Tcvn3,
            "vniwin" => c.table = Table::VniWindows,
            "modern" => c.modern = true,
            "marks" => c.fill = Fill::Marks,
            "words" => c.fill = Fill::Words,
            "quickstart" => c.quick_start = true,
            "quickend" => c.quick_end = true,
            "zfwj" => for l in b"zfwj" { c.first |= 1 << (l - b'a') },
            _ => panic!("{word}"),
        }
    }
    c
}

fn feed(e: &mut Engine, ch: u8) -> Edit {
    match ch { 8 => e.backspace(), 27 => e.undo(true), _ => e.key(ch) }
}

/// What the app shows after the edit.
fn apply(screen: &mut Vec<u16>, e: &Engine, ch: u8, r: Edit) {
    assert!(r.del as usize <= screen.len(), "deletes {} of {}", r.del, screen.len());
    screen.truncate(screen.len() - r.del as usize);
    screen.extend(&e.text()[..r.len as usize]);
    if r.pass {
        if ch == 8 { screen.pop(); } else if ch != 27 { screen.push(ch as u16); }
    }
}

/// \x01: the last letter comes once more, because its key is held down.
fn screen(cfg: Config, keys: &str) -> String {
    let (mut e, mut screen) = (Engine::new(cfg), vec![]);
    for ch in keys.replace('\n', "\r").bytes() {
        if ch == 1 {
            e.repeated();
            screen.extend(screen.last().copied());
            continue;
        }
        let r = feed(&mut e, ch);
        apply(&mut screen, &e, ch, r);
    }
    String::from_utf16_lossy(&screen).replace('\r', "\n")
}

fn replay(cfg: Config, cases: &str, out: &str) {
    let mut e = Engine::new(cfg);
    let mut text = String::new();
    for line in std::fs::read_to_string(cases).unwrap().lines() {
        let keys = line.split('\t').nth(2).unwrap().replace("\\b", "\x08").replace("\\e", "\x1b");
        e.reset();
        let mut screen: Vec<u16> = vec![];
        for (n, ch) in keys.bytes().enumerate() {
            let r = feed(&mut e, ch);
            apply(&mut screen, &e, ch, r);
            if n > 0 { text.push('\t'); }
            write!(text, "{} {} {} {}", !r.pass as u8, r.del, r.len, String::from_utf16_lossy(&screen)).unwrap();
        }
        text.push('\n');
    }
    std::fs::write(out, text).unwrap();
}

/// A finished word must stay as it is when any break character follows.
fn breaks(cfg: Config, name: &str, cases: &str, groups: &[String]) {
    let text = std::fs::read_to_string(cases).unwrap();
    let (mut n, mut changed) = (0, std::collections::BTreeMap::<String, Vec<char>>::new());
    for line in text.lines() {
        let f: Vec<&str> = line.split('\t').collect();
        let keys = f[2].trim_end();
        let run = |keys: &str| {
            let (mut e, mut screen) = (Engine::new(cfg), vec![]);
            for ch in keys.bytes() { let r = feed(&mut e, ch); apply(&mut screen, &e, ch, r); }
            String::from_utf16_lossy(&screen)
        };
        if !groups.iter().any(|g| f[0].starts_with(g.as_str())) || keys.contains('\\') { continue }
        // only cases that give the wanted word before the break
        let word = run(keys);
        if word != f[1].trim_end() { continue }
        for b in " ,.\n-/_".chars() {
            n += 1;
            let after = run(&format!("{keys}{b}"));
            if after != format!("{word}{b}") { changed.entry(format!("{keys} {word}>{}", &after[..after.len() - 1])).or_default().push(b); }
        }
    }
    println!("{name}: {n} lượt, đổi {}", changed.len());
    for (k, b) in changed.iter().take(40) { println!("   {k}  {b:?}"); }
}

fn bench(cfg: Config, stream: &str) {
    let keys = std::fs::read(stream).unwrap();
    let passes = if keys.len() > 10000 { 200 } else { 2000 };
    let mut e = Engine::new(cfg);
    let mut ns = vec![0f64; passes];
    let (mut sum, mut dels, mut edits) = (0u64, 0u64, 0u64);
    let before = ALLOCS.load(Relaxed);
    for slot in ns.iter_mut() {
        let t = now();
        for _ in 0..20 {
            for &ch in &keys {
                let r = feed(&mut e, ch);
                dels += r.del as u64;
                edits += !r.pass as u64;
                for &u in &e.text()[..r.len as usize] { sum = sum.wrapping_mul(31).wrapping_add(u as u64); }
            }
        }
        *slot = (now() - t) as f64 / (20 * keys.len()) as f64;
    }
    let allocs = ALLOCS.load(Relaxed) - before;
    ns.sort_by(|a, b| a.total_cmp(b));
    let runs = 20 * passes as u64;
    println!("ns/key best={:.1} median={:.1} p99={:.1} worst={:.1} allocs={allocs} edits={} deletions={} sum={sum:x} state={}B",
        ns[0], ns[passes / 2], ns[passes * 99 / 100], ns[passes - 1], edits / runs, dels / runs, std::mem::size_of::<Engine>());
}

/// Random typing with many backspaces: the engine must never delete more than is there, and
/// what it believes is on the screen must be there.
fn fuzz(cfg: Config, seed: u64, millions: u64) {
    let mut x = seed.wrapping_mul(0x9E3779B97F4A7C15) | 1;
    let mut rnd = |n: u64| { x ^= x << 13; x ^= x >> 7; x ^= x << 17; (x >> 11) % n };
    let common = b"aeiouyaeiouydsfrxjwzwaeonghtcmpkqulgbvrDAEOUSFWJ[]0123456789";
    let mut e = Engine::new(cfg);
    let mut screen: Vec<u16> = vec![];
    for _ in 0..millions * 1_000_000 {
        let ch = match rnd(100) {
            _ if screen.last().is_some_and(|c| [b':' as u16, b'/' as u16].contains(c)) && rnd(4) == 0 => b'/', // ://
            0..=17 => 8,
            18..=27 => b" ,.-/\n:_("[rnd(9) as usize],
            28 => 27,
            29 if rnd(20) == 0 => { e.reset(); screen.clear(); continue }
            29 if rnd(5) == 0 => { e.focus_changed(); continue }
            // 1 to 8 letters while Vietnamese is off, then it comes on
            29 if rnd(2) == 0 => {
                let early: Vec<u8> = (0..1 + rnd(8)).map(|_| common[rnd(common.len() as u64) as usize]).collect();
                e.as_on_screen(&early);
                screen.extend(early.iter().map(|&c| c as u16));
                e.check(&screen);
                continue
            }
            _ => common[rnd(common.len() as u64) as usize],
        };
        let r = if ch.is_ascii_digit() && rnd(4) == 0 { e.number(ch) } else { feed(&mut e, ch) };
        if ch == 8 && screen.is_empty() { continue }
        apply(&mut screen, &e, ch, r);
        if ch == b'\n' { screen.clear(); } else { e.check(&screen); }
        if screen.len() > 400 { e.reset(); screen.clear(); }
    }
    println!("fuzz ok: {millions} triệu phím, hạt giống {seed}");
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let cfg = config(&a[2]);
    match a[1].as_str() {
        "replay" => replay(cfg, &a[3], &a[4]),
        "breaks" => breaks(cfg, &a[2], &a[3], &a[4..]),
        "bench" => bench(cfg, &a[3]),
        "type" => for keys in &a[3..] {
            let (mut e, mut screen) = (Engine::new(cfg), vec![]);
            for ch in keys.replace("\\b", "\x08").replace("\\e", "\x1b").bytes() {
                let r = feed(&mut e, ch);
                apply(&mut screen, &e, ch, r);
                print!("{} | ", String::from_utf16_lossy(&screen));
            }
            println!();
        },
        "screen" => {
            let shown: Vec<_> = std::io::read_to_string(std::io::stdin()).unwrap().split('\0').map(|keys| screen(cfg, keys)).collect();
            print!("{}", shown.join("\0"));
        }
        "fuzz" => fuzz(cfg, a[3].parse().unwrap(), a[4].parse().unwrap()),
        _ => panic!("replay | breaks | bench | type | screen | fuzz"),
    }
}
