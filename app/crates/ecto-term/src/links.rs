//! Web addresses in what a program printed, for the pointer: the address under a cell, and the cells it covers.
//!
//! An address is found in the text itself, as terminals do: it starts at `http://`, `https://` or `file://` and
//! runs to the first blank or character an address does not hold. A line the terminal wrapped onto more rows is
//! one line, so an address that runs past the edge is whole. Punctuation that ends a sentence after an address is
//! not part of it, and neither is a closing bracket with no opening one inside the address.

/// A link: its address, and the stretch of each row it covers (the row, its first column, how many columns).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Link {
    pub url: String,
    pub spans: Vec<(u16, u16, u16)>,
}

const SCHEMES: [&str; 3] = ["https://", "http://", "file://"];

/// A character an address can hold. (Addresses in a terminal are written in ASCII; other letters end one.)
fn in_address(c: char) -> bool {
    c.is_ascii_graphic() && !matches!(c, '<' | '>' | '"' | '`' | '{' | '}' | '|' | '^' | '\\')
}

/// The link under the cell at `row` and `col`. `rows` holds each row as one character for each column (a blank
/// where a column holds nothing of its own, such as the second half of a wide character) and whether the row
/// wraps onto the next.
pub fn find(rows: &[(Vec<char>, bool)], row: usize, col: usize) -> Option<Link> {
    if row >= rows.len() || col >= rows[row].0.len() {
        return None;
    }
    // The whole line the row is part of.
    let mut first = row;
    while first > 0 && rows[first - 1].1 {
        first -= 1;
    }
    let mut last = row;
    while rows[last].1 && last + 1 < rows.len() {
        last += 1;
    }
    let cells: Vec<(char, usize, usize)> =
        (first..=last).flat_map(|y| rows[y].0.iter().enumerate().map(move |(x, c)| (*c, y, x))).collect();
    let at = cells.iter().position(|(_, y, x)| (*y, *x) == (row, col))?;
    let starts_with = |from: usize, word: &str| {
        word.chars().enumerate().all(|(i, w)| cells.get(from + i).is_some_and(|(c, ..)| c.eq_ignore_ascii_case(&w)))
    };
    let mut from = 0;
    while from < cells.len() {
        let scheme = SCHEMES.iter().find(|scheme| starts_with(from, scheme));
        let begins = scheme.is_some() && (from == 0 || !cells[from - 1].0.is_ascii_alphanumeric());
        let Some(scheme) = scheme.filter(|_| begins) else {
            from += 1;
            continue;
        };
        let mut until = from;
        while until < cells.len() && in_address(cells[until].0) {
            until += 1;
        }
        // What ends a sentence, and a closing bracket that closes nothing inside the address, are not part of it.
        loop {
            let count = |c: char| cells[from..until].iter().filter(|(cell, ..)| *cell == c).count();
            let cut = match cells[until - 1].0 {
                '.' | ',' | ';' | ':' | '!' | '?' | '\'' => true,
                ')' => count(')') > count('('),
                ']' => count(']') > count('['),
                _ => false,
            };
            if !cut || until <= from + scheme.len() {
                break;
            }
            until -= 1;
        }
        if until > from + scheme.len() && (from..until).contains(&at) {
            let mut spans: Vec<(u16, u16, u16)> = Vec::new();
            for (_, y, x) in &cells[from..until] {
                match spans.last_mut() {
                    Some(span) if span.0 as usize == *y => span.2 += 1,
                    _ => spans.push((*y as u16, *x as u16, 1)),
                }
            }
            return Some(Link { url: cells[from..until].iter().map(|(c, ..)| *c).collect(), spans });
        }
        from = until.max(from + 1);
    }
    None
}
