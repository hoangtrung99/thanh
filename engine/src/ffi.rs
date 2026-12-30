//! C interface. A bug in the engine must not take the keyboard down: a panic resets the
//! engine and lets the key through.
use crate::{Config, Edit, Engine, Fill, Table, PASS};
use std::panic::{catch_unwind, AssertUnwindSafe};

fn guarded(e: &mut Engine, f: impl FnOnce(&mut Engine) -> Edit) -> Edit {
    catch_unwind(AssertUnwindSafe(|| f(e))).unwrap_or_else(|_| {
        e.reset();
        PASS
    })
}

/// `method`: 0 Telex, 1 VNI, 2 Simple Telex 1, 3 Simple Telex 2, 4 Telex and VNI together.
/// `table`: 0 Unicode, 1 TCVN3, 2 VNI Windows. `first`: bit 0 is a; f, j, w, z may be set.
#[repr(C)]
pub struct VkConfig {
    pub method: u8,
    pub table: u8,
    pub modern: bool,
    pub quick_start: bool,
    pub quick_end: bool,
    pub first: u32,
    pub fill: u8,
}

impl From<&VkConfig> for Config {
    fn from(c: &VkConfig) -> Config {
        Config {
            telex: c.method != 1,
            vni: matches!(c.method, 1 | 4),
            bare_w: matches!(c.method, 0 | 3 | 4),
            brackets: matches!(c.method, 0 | 4),
            modern: c.modern,
            quick_start: c.quick_start,
            quick_end: c.quick_end,
            first: c.first,
            fill: match c.fill {
                1 => Fill::Marks,
                2 => Fill::Words,
                _ => Fill::Off,
            },
            table: match c.table {
                1 => Table::Tcvn3,
                2 => Table::VniWindows,
                _ => Table::Unicode,
            },
        }
    }
}

#[no_mangle]
pub extern "C" fn vk_new(config: &VkConfig) -> Box<Engine> {
    Box::new(Engine::new(config.into()))
}

#[no_mangle]
pub extern "C" fn vk_free(_engine: Option<Box<Engine>>) {}

#[no_mangle]
pub extern "C" fn vk_key(e: &mut Engine, ch: u8) -> Edit {
    guarded(e, |e| e.key(ch))
}

#[no_mangle]
pub extern "C" fn vk_number(e: &mut Engine, digit: u8) -> Edit {
    guarded(e, |e| e.number(digit))
}

#[no_mangle]
pub extern "C" fn vk_backspace(e: &mut Engine) -> Edit {
    guarded(e, |e| e.backspace())
}

#[no_mangle]
pub extern "C" fn vk_repeated(e: &mut Engine) -> bool {
    e.repeated()
}

/// # Safety
/// `letters` points to `count` ASCII characters.
#[no_mangle]
pub unsafe extern "C" fn vk_as_on_screen(e: &mut Engine, letters: *const u8, count: usize) {
    let letters = if count == 0 { &[] } else { std::slice::from_raw_parts(letters, count) };
    guarded(e, |e| {
        e.as_on_screen(letters);
        PASS
    });
}

#[no_mangle]
pub extern "C" fn vk_undo(e: &mut Engine, cancelled: bool) -> Edit {
    guarded(e, |e| e.undo(cancelled))
}

#[no_mangle]
pub extern "C" fn vk_reset(e: &mut Engine) {
    e.reset();
}

#[no_mangle]
pub extern "C" fn vk_focus_changed(e: &mut Engine) {
    e.focus_changed();
}

/// The text of the last edit, valid until the next call.
#[no_mangle]
pub extern "C" fn vk_text(e: &Engine) -> *const u16 {
    e.text().as_ptr()
}
