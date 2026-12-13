//! Keys, as a view hands them over. These are libghostty's own key codes behind plain names, so a view needs no
//! knowledge of libghostty.

use crate::ghostty as g;

/// A key on the keyboard, by where it sits (the W3C "code"), not by the character it gives.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Key(pub(crate) g::GhosttyKey);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum KeyAction {
    Press,
    Repeat,
    Release,
}

/// Modifier keys held during a key event.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub struct Mods(pub(crate) g::GhosttyMods);

impl Mods {
    pub const NONE: Mods = Mods(0);
    pub const SHIFT: Mods = Mods(g::MODS_SHIFT);
    pub const CTRL: Mods = Mods(g::MODS_CTRL);
    pub const ALT: Mods = Mods(g::MODS_ALT);
    pub const SUPER: Mods = Mods(g::MODS_SUPER);

    pub fn contains(self, other: Mods) -> bool {
        self.0 & other.0 == other.0
    }
}

impl std::ops::BitOr for Mods {
    type Output = Mods;
    fn bitor(self, rhs: Mods) -> Mods {
        Mods(self.0 | rhs.0)
    }
}

impl std::ops::BitOrAssign for Mods {
    fn bitor_assign(&mut self, rhs: Mods) {
        self.0 |= rhs.0;
    }
}

macro_rules! keys {
    ($($name:ident = $value:ident),* $(,)?) => {
        impl Key { $(pub const $name: Key = Key(g::$value);)* }
    };
}

keys! {
    UNIDENTIFIED = GHOSTTY_KEY_UNIDENTIFIED,
    SPACE = GHOSTTY_KEY_SPACE, BACKQUOTE = GHOSTTY_KEY_BACKQUOTE, BACKSLASH = GHOSTTY_KEY_BACKSLASH,
    BRACKET_LEFT = GHOSTTY_KEY_BRACKET_LEFT, BRACKET_RIGHT = GHOSTTY_KEY_BRACKET_RIGHT, COMMA = GHOSTTY_KEY_COMMA,
    PERIOD = GHOSTTY_KEY_PERIOD, SLASH = GHOSTTY_KEY_SLASH, SEMICOLON = GHOSTTY_KEY_SEMICOLON,
    QUOTE = GHOSTTY_KEY_QUOTE, MINUS = GHOSTTY_KEY_MINUS, EQUAL = GHOSTTY_KEY_EQUAL,
    ESCAPE = GHOSTTY_KEY_ESCAPE, TAB = GHOSTTY_KEY_TAB, BACKSPACE = GHOSTTY_KEY_BACKSPACE, ENTER = GHOSTTY_KEY_ENTER,
    NUMPAD_ENTER = GHOSTTY_KEY_NUMPAD_ENTER, INSERT = GHOSTTY_KEY_INSERT, DELETE = GHOSTTY_KEY_DELETE,
    PAUSE = GHOSTTY_KEY_PAUSE, HOME = GHOSTTY_KEY_HOME, END = GHOSTTY_KEY_END,
    ARROW_LEFT = GHOSTTY_KEY_ARROW_LEFT, ARROW_UP = GHOSTTY_KEY_ARROW_UP, ARROW_RIGHT = GHOSTTY_KEY_ARROW_RIGHT,
    ARROW_DOWN = GHOSTTY_KEY_ARROW_DOWN, PAGE_UP = GHOSTTY_KEY_PAGE_UP, PAGE_DOWN = GHOSTTY_KEY_PAGE_DOWN,
    SHIFT_LEFT = GHOSTTY_KEY_SHIFT_LEFT, CONTROL_LEFT = GHOSTTY_KEY_CONTROL_LEFT, META_LEFT = GHOSTTY_KEY_META_LEFT,
    ALT_LEFT = GHOSTTY_KEY_ALT_LEFT, CAPS_LOCK = GHOSTTY_KEY_CAPS_LOCK,
}

impl Key {
    /// The letter keys: 0 is A, 25 is Z.
    pub fn letter(n: u8) -> Key {
        Key(g::GHOSTTY_KEY_A + (n.min(25) as g::GhosttyKey))
    }
    /// The digit row: 0 through 9.
    pub fn digit(n: u8) -> Key {
        Key(g::GHOSTTY_KEY_DIGIT_0 + (n.min(9) as g::GhosttyKey))
    }
    /// The number pad's digits: 0 through 9.
    pub fn numpad(n: u8) -> Key {
        Key(g::GHOSTTY_KEY_NUMPAD_0 + (n.min(9) as g::GhosttyKey))
    }
    /// The function keys: 1 is F1, up to F25.
    pub fn function(n: u8) -> Key {
        Key(g::GHOSTTY_KEY_F1 + (n.clamp(1, 25) as g::GhosttyKey - 1))
    }
}

/// What the layout made of one key press: the key by its place on the keyboard, the character that key gives
/// with no modifier held, and the text the press stands for.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Typed {
    pub key: Key,
    pub unshifted: u32,
    pub text: String,
}

/// Where each key sits, by the X keyboard's native key code (the Linux kernel's code plus 8). This is the table
/// Ghostty's own GTK and embedded front ends look keys up in (`src/input/keycodes.zig`, the xkb column, which
/// comes from Chromium's `dom_code_data.inc`), taken as it stands there. Sorted by code, for a binary search.
const XKB_KEYS: &[(u32, g::GhosttyKey)] = &[
    (9, g::GHOSTTY_KEY_ESCAPE), // Escape
    (10, g::GHOSTTY_KEY_DIGIT_1), // Digit1
    (11, g::GHOSTTY_KEY_DIGIT_2), // Digit2
    (12, g::GHOSTTY_KEY_DIGIT_3), // Digit3
    (13, g::GHOSTTY_KEY_DIGIT_4), // Digit4
    (14, g::GHOSTTY_KEY_DIGIT_5), // Digit5
    (15, g::GHOSTTY_KEY_DIGIT_6), // Digit6
    (16, g::GHOSTTY_KEY_DIGIT_7), // Digit7
    (17, g::GHOSTTY_KEY_DIGIT_8), // Digit8
    (18, g::GHOSTTY_KEY_DIGIT_9), // Digit9
    (19, g::GHOSTTY_KEY_DIGIT_0), // Digit0
    (20, g::GHOSTTY_KEY_MINUS), // Minus
    (21, g::GHOSTTY_KEY_EQUAL), // Equal
    (22, g::GHOSTTY_KEY_BACKSPACE), // Backspace
    (23, g::GHOSTTY_KEY_TAB), // Tab
    (24, g::GHOSTTY_KEY_Q), // KeyQ
    (25, g::GHOSTTY_KEY_W), // KeyW
    (26, g::GHOSTTY_KEY_E), // KeyE
    (27, g::GHOSTTY_KEY_R), // KeyR
    (28, g::GHOSTTY_KEY_T), // KeyT
    (29, g::GHOSTTY_KEY_Y), // KeyY
    (30, g::GHOSTTY_KEY_U), // KeyU
    (31, g::GHOSTTY_KEY_I), // KeyI
    (32, g::GHOSTTY_KEY_O), // KeyO
    (33, g::GHOSTTY_KEY_P), // KeyP
    (34, g::GHOSTTY_KEY_BRACKET_LEFT), // BracketLeft
    (35, g::GHOSTTY_KEY_BRACKET_RIGHT), // BracketRight
    (36, g::GHOSTTY_KEY_ENTER), // Enter
    (37, g::GHOSTTY_KEY_CONTROL_LEFT), // ControlLeft
    (38, g::GHOSTTY_KEY_A), // KeyA
    (39, g::GHOSTTY_KEY_S), // KeyS
    (40, g::GHOSTTY_KEY_D), // KeyD
    (41, g::GHOSTTY_KEY_F), // KeyF
    (42, g::GHOSTTY_KEY_G), // KeyG
    (43, g::GHOSTTY_KEY_H), // KeyH
    (44, g::GHOSTTY_KEY_J), // KeyJ
    (45, g::GHOSTTY_KEY_K), // KeyK
    (46, g::GHOSTTY_KEY_L), // KeyL
    (47, g::GHOSTTY_KEY_SEMICOLON), // Semicolon
    (48, g::GHOSTTY_KEY_QUOTE), // Quote
    (49, g::GHOSTTY_KEY_BACKQUOTE), // Backquote
    (50, g::GHOSTTY_KEY_SHIFT_LEFT), // ShiftLeft
    (51, g::GHOSTTY_KEY_BACKSLASH), // Backslash
    (52, g::GHOSTTY_KEY_Z), // KeyZ
    (53, g::GHOSTTY_KEY_X), // KeyX
    (54, g::GHOSTTY_KEY_C), // KeyC
    (55, g::GHOSTTY_KEY_V), // KeyV
    (56, g::GHOSTTY_KEY_B), // KeyB
    (57, g::GHOSTTY_KEY_N), // KeyN
    (58, g::GHOSTTY_KEY_M), // KeyM
    (59, g::GHOSTTY_KEY_COMMA), // Comma
    (60, g::GHOSTTY_KEY_PERIOD), // Period
    (61, g::GHOSTTY_KEY_SLASH), // Slash
    (62, g::GHOSTTY_KEY_SHIFT_RIGHT), // ShiftRight
    (63, g::GHOSTTY_KEY_NUMPAD_MULTIPLY), // NumpadMultiply
    (64, g::GHOSTTY_KEY_ALT_LEFT), // AltLeft
    (65, g::GHOSTTY_KEY_SPACE), // Space
    (66, g::GHOSTTY_KEY_CAPS_LOCK), // CapsLock
    (67, g::GHOSTTY_KEY_F1), // F1
    (68, g::GHOSTTY_KEY_F2), // F2
    (69, g::GHOSTTY_KEY_F3), // F3
    (70, g::GHOSTTY_KEY_F4), // F4
    (71, g::GHOSTTY_KEY_F5), // F5
    (72, g::GHOSTTY_KEY_F6), // F6
    (73, g::GHOSTTY_KEY_F7), // F7
    (74, g::GHOSTTY_KEY_F8), // F8
    (75, g::GHOSTTY_KEY_F9), // F9
    (76, g::GHOSTTY_KEY_F10), // F10
    (77, g::GHOSTTY_KEY_NUM_LOCK), // NumLock
    (78, g::GHOSTTY_KEY_SCROLL_LOCK), // ScrollLock
    (79, g::GHOSTTY_KEY_NUMPAD_7), // Numpad7
    (80, g::GHOSTTY_KEY_NUMPAD_8), // Numpad8
    (81, g::GHOSTTY_KEY_NUMPAD_9), // Numpad9
    (82, g::GHOSTTY_KEY_NUMPAD_SUBTRACT), // NumpadSubtract
    (83, g::GHOSTTY_KEY_NUMPAD_4), // Numpad4
    (84, g::GHOSTTY_KEY_NUMPAD_5), // Numpad5
    (85, g::GHOSTTY_KEY_NUMPAD_6), // Numpad6
    (86, g::GHOSTTY_KEY_NUMPAD_ADD), // NumpadAdd
    (87, g::GHOSTTY_KEY_NUMPAD_1), // Numpad1
    (88, g::GHOSTTY_KEY_NUMPAD_2), // Numpad2
    (89, g::GHOSTTY_KEY_NUMPAD_3), // Numpad3
    (90, g::GHOSTTY_KEY_NUMPAD_0), // Numpad0
    (91, g::GHOSTTY_KEY_NUMPAD_DECIMAL), // NumpadDecimal
    (95, g::GHOSTTY_KEY_F11), // F11
    (96, g::GHOSTTY_KEY_F12), // F12
    (104, g::GHOSTTY_KEY_NUMPAD_ENTER), // NumpadEnter
    (105, g::GHOSTTY_KEY_CONTROL_RIGHT), // ControlRight
    (106, g::GHOSTTY_KEY_NUMPAD_DIVIDE), // NumpadDivide
    (107, g::GHOSTTY_KEY_PRINT_SCREEN), // PrintScreen
    (108, g::GHOSTTY_KEY_ALT_RIGHT), // AltRight
    (110, g::GHOSTTY_KEY_HOME), // Home
    (111, g::GHOSTTY_KEY_ARROW_UP), // ArrowUp
    (112, g::GHOSTTY_KEY_PAGE_UP), // PageUp
    (113, g::GHOSTTY_KEY_ARROW_LEFT), // ArrowLeft
    (114, g::GHOSTTY_KEY_ARROW_RIGHT), // ArrowRight
    (115, g::GHOSTTY_KEY_END), // End
    (116, g::GHOSTTY_KEY_ARROW_DOWN), // ArrowDown
    (117, g::GHOSTTY_KEY_PAGE_DOWN), // PageDown
    (118, g::GHOSTTY_KEY_INSERT), // Insert
    (119, g::GHOSTTY_KEY_DELETE), // Delete
    (125, g::GHOSTTY_KEY_NUMPAD_EQUAL), // NumpadEqual
    (127, g::GHOSTTY_KEY_PAUSE), // Pause
    (133, g::GHOSTTY_KEY_META_LEFT), // MetaLeft
    (134, g::GHOSTTY_KEY_META_RIGHT), // MetaRight
    (135, g::GHOSTTY_KEY_CONTEXT_MENU), // ContextMenu
    (141, g::GHOSTTY_KEY_COPY), // Copy
    (143, g::GHOSTTY_KEY_PASTE), // Paste
    (145, g::GHOSTTY_KEY_CUT), // Cut
    (191, g::GHOSTTY_KEY_F13), // F13
    (192, g::GHOSTTY_KEY_F14), // F14
    (193, g::GHOSTTY_KEY_F15), // F15
    (194, g::GHOSTTY_KEY_F16), // F16
    (195, g::GHOSTTY_KEY_F17), // F17
    (196, g::GHOSTTY_KEY_F18), // F18
    (197, g::GHOSTTY_KEY_F19), // F19
    (198, g::GHOSTTY_KEY_F20), // F20
    (199, g::GHOSTTY_KEY_F21), // F21
    (200, g::GHOSTTY_KEY_F22), // F22
    (201, g::GHOSTTY_KEY_F23), // F23
    (202, g::GHOSTTY_KEY_F24), // F24
];

impl Key {
    /// The key at a native key code of the X keyboard (the Linux kernel's code plus 8), which is what Qt reports as
    /// a key event's native scan code on X11 and Wayland. [`Key::UNIDENTIFIED`] when the code names no known key.
    pub fn from_xkb_keycode(code: u32) -> Key {
        match XKB_KEYS.binary_search_by_key(&code, |&(c, _)| c) {
            Ok(i) => Key(XKB_KEYS[i].1),
            Err(_) => Key::UNIDENTIFIED,
        }
    }

    /// For a letter key, its place in the alphabet on a US keyboard (0 is A, 25 is Z).
    pub fn letter_index(self) -> Option<u8> {
        (g::GHOSTTY_KEY_A..=g::GHOSTTY_KEY_Z).contains(&self.0).then(|| (self.0 - g::GHOSTTY_KEY_A) as u8)
    }

    /// The character this key gives on a US keyboard with no modifier held, when it gives one.
    fn us_char(self) -> Option<char> {
        let k = self.0;
        let letters = g::GHOSTTY_KEY_A..=g::GHOSTTY_KEY_Z;
        let digits = g::GHOSTTY_KEY_DIGIT_0..=g::GHOSTTY_KEY_DIGIT_9;
        if letters.contains(&k) {
            return Some((b'a' + (k - g::GHOSTTY_KEY_A) as u8) as char);
        }
        if digits.contains(&k) {
            return Some((b'0' + (k - g::GHOSTTY_KEY_DIGIT_0) as u8) as char);
        }
        Some(match k {
            g::GHOSTTY_KEY_SPACE => ' ',
            g::GHOSTTY_KEY_BACKQUOTE => '`',
            g::GHOSTTY_KEY_BACKSLASH => '\\',
            g::GHOSTTY_KEY_BRACKET_LEFT => '[',
            g::GHOSTTY_KEY_BRACKET_RIGHT => ']',
            g::GHOSTTY_KEY_COMMA => ',',
            g::GHOSTTY_KEY_PERIOD => '.',
            g::GHOSTTY_KEY_SLASH => '/',
            g::GHOSTTY_KEY_SEMICOLON => ';',
            g::GHOSTTY_KEY_QUOTE => '\'',
            g::GHOSTTY_KEY_MINUS => '-',
            g::GHOSTTY_KEY_EQUAL => '=',
            _ => return None,
        })
    }
}

/// A character a person could be typing: not a control character, and a real Unicode scalar value.
fn printable(c: u32) -> Option<char> {
    char::from_u32(c).filter(|c| !c.is_control())
}

fn single(mut it: impl Iterator<Item = char>, same: char) -> char {
    match (it.next(), it.next()) {
        (Some(c), None) => c,
        _ => same,
    }
}

/// Remembers what the keyboard layout gave each key, so a press can be told by its place and by its character.
///
/// Qt (and any toolkit) reports a key's character at the level the modifiers pick, and nothing about the other
/// levels. The terminal's key encoder wants the character a key gives with no modifier held, which a toolkit
/// gives only for the key as it was pressed alone. So the layout remembers each key's plain character the first
/// time the key is pressed without Shift; until then a shifted key falls back to its character on a US keyboard.
#[derive(Default)]
pub struct Layout {
    plain: std::collections::HashMap<u32, char>,
}

impl Layout {
    pub fn new() -> Layout {
        Layout::default()
    }

    /// Read one key press. `xkb_keycode` is the toolkit's native key code (0 when it has none), `layout_char` the
    /// character the layout gives this key at the level the modifiers pick, as a Unicode code point in either
    /// case (0 for a key that types nothing), and `text` what the toolkit says the press typed (modifiers such as
    /// Ctrl turn it into a control character). `None` when the code names no known key: the caller then goes by
    /// the character, which is right for a US layout only.
    pub fn press(&mut self, xkb_keycode: u32, layout_char: u32, mods: Mods, text: &str) -> Option<Typed> {
        let key = Key::from_xkb_keycode(xkb_keycode);
        if key == Key::UNIDENTIFIED {
            return None;
        }
        let shift = mods.contains(Mods::SHIFT);
        let (unshifted, shown) = match printable(layout_char) {
            None => (None, None),
            Some(c) => {
                let lower = single(c.to_lowercase(), c);
                let upper = single(c.to_uppercase(), c);
                if lower != upper {
                    // A letter: its unshifted form is the lower case one, whatever case the toolkit reports.
                    (Some(lower), Some(if shift { upper } else { lower }))
                } else {
                    if !shift {
                        self.plain.insert(xkb_keycode, c);
                    }
                    let plain = if shift { self.plain.get(&xkb_keycode).copied().or_else(|| key.us_char()).or(Some(c)) } else { Some(c) };
                    (plain, Some(c))
                }
            }
        };
        let typed = !text.is_empty() && !text.chars().any(char::is_control);
        let text = match (typed, shown) {
            (true, _) => text.to_string(),
            (false, Some(c)) => c.to_string(),
            (false, None) => String::new(),
        };
        Some(Typed { key, unshifted: unshifted.map_or(0, |c| c as u32), text })
    }
}

/// The native key codes the table above holds, in order. For a check against the library's own source.
pub fn known_xkb_keycodes() -> Vec<u32> {
    XKB_KEYS.iter().map(|&(code, _)| code).collect()
}
