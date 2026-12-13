//! Qt's key codes to the terminal's keys.
//!
//! A key goes by its place on the keyboard (Qt's native scan code, read in `ecto_term::Layout`) whenever Qt gives
//! one. The functions here are what is left for a key event with no scan code (the test driver's, or a platform
//! that reports none): they go by the character on the key, which is right for a US layout only.

use ecto_term::{Key, Mods};

const fn special(n: i32) -> i32 {
    0x0100_0000 + n
}

pub fn mods(qt_mods: u32) -> Mods {
    let mut mods = Mods::NONE;
    for (flag, m) in [(0x0200_0000, Mods::SHIFT), (0x0400_0000, Mods::CTRL), (0x0800_0000, Mods::ALT), (0x1000_0000, Mods::SUPER)] {
        if qt_mods & flag != 0 {
            mods |= m;
        }
    }
    mods
}

/// The character Qt's key code stands for, as a Unicode code point, or 0 for a key that types nothing (Qt numbers
/// those from 0x01000000 up). Qt gives a letter's key code in upper case whatever the layout.
pub fn layout_char(qt_key: i32) -> u32 {
    if (0x20..special(0)).contains(&qt_key) {
        qt_key as u32
    } else {
        0
    }
}

/// The terminal's key, and the character the key gives with no modifier held (0 when it gives none).
pub fn key(qt_key: i32, qt_mods: u32) -> (Key, u32) {
    let keypad = qt_mods & 0x2000_0000 != 0;
    // Letters: Qt always reports the upper case code.
    if (0x41..=0x5a).contains(&qt_key) {
        return (Key::letter((qt_key - 0x41) as u8), (qt_key + 0x20) as u32);
    }
    if (0x30..=0x39).contains(&qt_key) {
        let n = (qt_key - 0x30) as u8;
        return (if keypad { Key::numpad(n) } else { Key::digit(n) }, qt_key as u32);
    }
    // Shifted digits on a US layout.
    if let Some(i) = ")!@#$%^&*(".bytes().position(|b| b as i32 == qt_key) {
        return (Key::digit(i as u8), b'0' as u32 + i as u32);
    }
    if (0x20..0x7f).contains(&qt_key) {
        let found = match qt_key as u8 as char {
            ' ' => Some((Key::SPACE, ' ')),
            '`' | '~' => Some((Key::BACKQUOTE, '`')),
            '\\' | '|' => Some((Key::BACKSLASH, '\\')),
            '[' | '{' => Some((Key::BRACKET_LEFT, '[')),
            ']' | '}' => Some((Key::BRACKET_RIGHT, ']')),
            ',' | '<' => Some((Key::COMMA, ',')),
            '.' | '>' => Some((Key::PERIOD, '.')),
            '/' | '?' => Some((Key::SLASH, '/')),
            ';' | ':' => Some((Key::SEMICOLON, ';')),
            '\'' | '"' => Some((Key::QUOTE, '\'')),
            '-' | '_' => Some((Key::MINUS, '-')),
            '=' | '+' => Some((Key::EQUAL, '=')),
            _ => None,
        };
        if let Some((key, base)) = found {
            return (key, base as u32);
        }
    }
    if (special(0x30)..=special(0x30 + 24)).contains(&qt_key) {
        return (Key::function((qt_key - special(0x30)) as u8 + 1), 0);
    }
    let key = match qt_key - special(0) {
        0x00 => Key::ESCAPE,
        0x01 | 0x02 => Key::TAB, // Tab, and Backtab (Shift+Tab)
        0x03 => Key::BACKSPACE,
        0x04 => Key::ENTER,
        0x05 => Key::NUMPAD_ENTER,
        0x06 => Key::INSERT,
        0x07 => Key::DELETE,
        0x08 => Key::PAUSE,
        0x10 => Key::HOME,
        0x11 => Key::END,
        0x12 => Key::ARROW_LEFT,
        0x13 => Key::ARROW_UP,
        0x14 => Key::ARROW_RIGHT,
        0x15 => Key::ARROW_DOWN,
        0x16 => Key::PAGE_UP,
        0x17 => Key::PAGE_DOWN,
        0x20 => Key::SHIFT_LEFT,
        0x21 => Key::CONTROL_LEFT,
        0x22 => Key::META_LEFT,
        0x23 => Key::ALT_LEFT,
        0x24 => Key::CAPS_LOCK,
        _ => Key::UNIDENTIFIED,
    };
    (key, 0)
}
