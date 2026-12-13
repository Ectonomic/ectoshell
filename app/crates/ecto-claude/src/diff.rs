//! The lines of a file before and after a change, set side by side: which were taken out, which were put in, and
//! the unchanged lines around them. Written here because Ectoshell takes no outside diff library.

use serde::Serialize;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    /// A line that did not change, shown for context.
    Same,
    Add,
    Del,
    /// Unchanged lines left out between two changes.
    Gap,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct Line {
    pub kind: Kind,
    /// The line's number before the change (0 when it was not there), and after (0 when it is gone).
    pub old: u32,
    pub new: u32,
    pub text: String,
    /// When one line was rewritten into another: where the changed part starts and ends in this line, counted in
    /// characters. Both 0 when nothing is marked.
    pub mark_from: u32,
    pub mark_to: u32,
}

/// Above this many cells the line-by-line comparison of the changed middle is skipped, and the whole middle is
/// shown as taken out and put in.
const MAX_CELLS: usize = 2_000_000;

enum Op {
    Same(usize, usize),
    Del(usize),
    Add(usize),
}

/// The steps that turn `a` into `b`, keeping as many lines as possible (the longest common subsequence).
fn steps(a: &[&str], b: &[&str]) -> Vec<Op> {
    let prefix = a.iter().zip(b).take_while(|(x, y)| x == y).count();
    let suffix = a[prefix..].iter().rev().zip(b[prefix..].iter().rev()).take_while(|(x, y)| x == y).count();
    let (mid_a, mid_b) = (&a[prefix..a.len() - suffix], &b[prefix..b.len() - suffix]);
    let mut ops: Vec<Op> = (0..prefix).map(|i| Op::Same(i, i)).collect();
    let (n, m) = (mid_a.len(), mid_b.len());
    if n.saturating_mul(m) > MAX_CELLS {
        ops.extend((0..n).map(|i| Op::Del(prefix + i)));
        ops.extend((0..m).map(|j| Op::Add(prefix + j)));
    } else {
        // table[i][j]: the most lines that mid_a[i..] and mid_b[j..] share, in order.
        let width = m + 1;
        let mut table = vec![0u32; (n + 1) * width];
        for i in (0..n).rev() {
            for j in (0..m).rev() {
                table[i * width + j] = if mid_a[i] == mid_b[j] {
                    table[(i + 1) * width + j + 1] + 1
                } else {
                    table[(i + 1) * width + j].max(table[i * width + j + 1])
                };
            }
        }
        let (mut i, mut j) = (0, 0);
        while i < n || j < m {
            if i < n && j < m && mid_a[i] == mid_b[j] {
                ops.push(Op::Same(prefix + i, prefix + j));
                i += 1;
                j += 1;
            } else if i < n && (j == m || table[(i + 1) * width + j] >= table[i * width + j + 1]) {
                ops.push(Op::Del(prefix + i));
                i += 1;
            } else {
                ops.push(Op::Add(prefix + j));
                j += 1;
            }
        }
    }
    ops.extend((0..suffix).map(|k| Op::Same(a.len() - suffix + k, b.len() - suffix + k)));
    ops
}

/// Where two lines differ: the range of characters in each that is not their shared start or shared end. `None`
/// when they share too little for the marking to mean anything.
fn changed_part(old: &str, new: &str) -> Option<((u32, u32), (u32, u32))> {
    let (o, n): (Vec<char>, Vec<char>) = (old.chars().collect(), new.chars().collect());
    let mut start = o.iter().zip(&n).take_while(|(x, y)| x == y).count();
    let mut end = o[start..].iter().rev().zip(n[start..].iter().rev()).take_while(|(x, y)| x == y).count();
    let shared = start + end;
    // Measured against the shorter line: words put into a line leave all of the old line shared.
    if shared == 0 || shared * 2 < o.len().min(n.len()) {
        return None;
    }
    // Mark whole words: "15 s" rewritten to "15 seconds" marks "s" and "seconds", not the letters after the s.
    while start > 0 && o[start - 1].is_alphanumeric() {
        start -= 1;
    }
    while end > 0 && o[o.len() - end].is_alphanumeric() {
        end -= 1;
    }
    Some(((start as u32, (o.len() - end) as u32), (start as u32, (n.len() - end) as u32)))
}

/// The changed lines of a file with `context` unchanged lines around each change. Empty when nothing changed.
pub fn lines(before: &str, after: &str, context: usize) -> Vec<Line> {
    let (a, b): (Vec<&str>, Vec<&str>) = (before.lines().collect(), after.lines().collect());
    let ops = steps(&a, &b);
    let line = |kind, old: usize, new: usize, text: &str| Line { kind, old: old as u32, new: new as u32, text: text.to_string(), mark_from: 0, mark_to: 0 };
    let mut all: Vec<Line> = Vec::with_capacity(ops.len());
    // Within one change the lines taken out come first, then the lines put in.
    let mut at = 0;
    while at < ops.len() {
        match ops[at] {
            Op::Same(i, j) => {
                all.push(line(Kind::Same, i + 1, j + 1, a[i]));
                at += 1;
            }
            _ => {
                let end = at + ops[at..].iter().take_while(|op| !matches!(op, Op::Same(..))).count();
                let gone: Vec<usize> = ops[at..end].iter().filter_map(|op| if let Op::Del(i) = op { Some(*i) } else { None }).collect();
                let come: Vec<usize> = ops[at..end].iter().filter_map(|op| if let Op::Add(j) = op { Some(*j) } else { None }).collect();
                let first = all.len();
                all.extend(gone.iter().map(|i| line(Kind::Del, i + 1, 0, a[*i])));
                all.extend(come.iter().map(|j| line(Kind::Add, 0, j + 1, b[*j])));
                // As many out as in: each line was rewritten, so mark what changed inside it.
                if gone.len() == come.len() {
                    for k in 0..gone.len() {
                        if let Some((old_part, new_part)) = changed_part(a[gone[k]], b[come[k]]) {
                            (all[first + k].mark_from, all[first + k].mark_to) = old_part;
                            (all[first + gone.len() + k].mark_from, all[first + gone.len() + k].mark_to) = new_part;
                        }
                    }
                }
                at = end;
            }
        }
    }
    // Keep each change and the lines within `context` of one; the rest becomes a gap.
    let changed: Vec<usize> = all.iter().enumerate().filter(|(_, l)| l.kind != Kind::Same).map(|(i, _)| i).collect();
    if changed.is_empty() {
        return Vec::new();
    }
    let mut keep = vec![false; all.len()];
    for at in &changed {
        for slot in keep.iter_mut().take((at + context + 1).min(all.len())).skip(at.saturating_sub(context)) {
            *slot = true;
        }
    }
    let mut shown = Vec::new();
    let mut last_kept: Option<usize> = None;
    for (index, kept) in all.into_iter().enumerate().filter(|(index, _)| keep[*index]) {
        if last_kept.is_some_and(|last| index > last + 1) {
            shown.push(Line { kind: Kind::Gap, old: 0, new: 0, text: String::new(), mark_from: 0, mark_to: 0 });
        }
        last_kept = Some(index);
        shown.push(kept);
    }
    shown
}

/// How many lines a change put in and took out.
pub fn tally(lines: &[Line]) -> (u32, u32) {
    let count = |kind| lines.iter().filter(|l| l.kind == kind).count() as u32;
    (count(Kind::Add), count(Kind::Del))
}
