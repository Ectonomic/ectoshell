use ecto_claude::diff::{lines, tally, Kind};

fn kinds(before: &str, after: &str, context: usize) -> Vec<(Kind, u32, u32, String)> {
    lines(before, after, context).into_iter().map(|l| (l.kind, l.old, l.new, l.text)).collect()
}

#[test]
fn a_rewritten_line_shows_out_then_in_with_its_neighbors_and_the_changed_part_marked() {
    let before = "a\nb\n  <small>15 s</small>\nd\ne\nf\n";
    let after = "a\nb\n  <small>15 seconds</small>\nd\ne\nf\n";
    let shown = lines(before, after, 2);
    let brief: Vec<(Kind, u32, u32)> = shown.iter().map(|l| (l.kind, l.old, l.new)).collect();
    assert_eq!(brief, [(Kind::Same, 1, 1), (Kind::Same, 2, 2), (Kind::Del, 3, 0), (Kind::Add, 0, 3), (Kind::Same, 4, 4), (Kind::Same, 5, 5)]);
    let (gone, come) = (&shown[2], &shown[3]);
    let part = |l: &ecto_claude::diff::Line| l.text.chars().skip(l.mark_from as usize).take((l.mark_to - l.mark_from) as usize).collect::<String>();
    assert_eq!((part(gone).as_str(), part(come).as_str()), ("s", "seconds"), "whole words are marked");
    assert_eq!(tally(&shown), (1, 1));
}

#[test]
fn lines_that_share_little_are_not_marked() {
    let shown = lines("alpha\n", "something else entirely\n", 2);
    assert!(shown.iter().all(|l| (l.mark_from, l.mark_to) == (0, 0)));
}

#[test]
fn a_new_file_is_all_lines_put_in_and_an_emptied_one_all_taken_out() {
    assert_eq!(kinds("", "one\ntwo\n", 2), [(Kind::Add, 0, 1, "one".into()), (Kind::Add, 0, 2, "two".into())]);
    assert_eq!(kinds("one\ntwo\n", "", 2), [(Kind::Del, 1, 0, "one".into()), (Kind::Del, 2, 0, "two".into())]);
    assert!(lines("same\n", "same\n", 2).is_empty());
}

#[test]
fn changes_far_apart_are_parted_by_a_gap_and_line_numbers_follow_each_side() {
    let before: String = (1..=20).map(|i| format!("line {i}\n")).collect();
    let after = before.replace("line 3\n", "line 3\nnew\n").replace("line 18\n", "");
    let shown = kinds(&before, &after, 1);
    assert_eq!(
        shown,
        [
            (Kind::Same, 3, 3, "line 3".into()),
            (Kind::Add, 0, 4, "new".into()),
            (Kind::Same, 4, 5, "line 4".into()),
            (Kind::Gap, 0, 0, String::new()),
            (Kind::Same, 17, 18, "line 17".into()),
            (Kind::Del, 18, 0, "line 18".into()),
            (Kind::Same, 19, 19, "line 19".into()),
        ]
    );
}

#[test]
fn a_moved_block_keeps_the_most_lines_it_can() {
    let shown = lines("a\nb\nc\nd\n", "c\nd\na\nb\n", 0);
    assert_eq!(tally(&shown), (2, 2), "two lines move, two stay");
}

#[test]
fn a_very_large_change_still_gives_an_answer() {
    let before: String = (0..3000).map(|i| format!("old {i}\n")).collect();
    let after: String = (0..3000).map(|i| format!("new {i}\n")).collect();
    assert_eq!(tally(&lines(&before, &after, 2)), (3000, 3000));
}

#[test]
fn a_change_between_words_marks_only_what_was_put_in() {
    let shown = lines("font-weight: 500; }\n", "font-weight: 500; white-space: nowrap; }\n", 0);
    let come = shown.iter().find(|l| l.kind == Kind::Add).unwrap();
    let part: String = come.text.chars().skip(come.mark_from as usize).take((come.mark_to - come.mark_from) as usize).collect();
    assert_eq!(part, "white-space: nowrap; ");
    let gone = shown.iter().find(|l| l.kind == Kind::Del).unwrap();
    assert_eq!(gone.mark_from, gone.mark_to, "nothing was taken out of the old line");
}
