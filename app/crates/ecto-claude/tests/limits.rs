use ecto_claude::limits::{merged, parse, window, Limit, Window, FIVE_HOUR};
use serde_json::json;

#[test]
fn the_limits_are_read_from_claude_codes_own_words() {
    let text = "You are currently using your subscription to power your Claude Code usage\n\n\
        Current week (all models): 8% used · resets Nov 22, 10pm (America/New_York)\n\
        Current week (Fable): 12% used · resets Nov 22, 10pm (America/New_York)\n\n\
        What's contributing to your usage?\n  95%  Start fresh when you switch tasks · run /clear\n";
    assert_eq!(
        parse(text),
        [
            Limit { name: "Week".into(), percent: 8, resets: "Nov 22, 10pm (America/New_York)".into(), period: "week".into(), models: String::new(), resets_at: 0 },
            Limit { name: "Fable".into(), percent: 12, resets: "Nov 22, 10pm (America/New_York)".into(), period: "week".into(), models: "Fable".into(), resets_at: 0 },
        ]
    );
}

#[test]
fn a_limit_this_code_has_never_seen_shows_up_by_itself() {
    let text = "Current session: 41% used · resets 3pm\nCurrent week (all models): 100% used\nCurrent week (Some New Model): 7% used · resets Friday\n";
    let limits = parse(text);
    assert_eq!(limits.iter().map(|l| (l.name.as_str(), l.percent)).collect::<Vec<_>>(), [(FIVE_HOUR, 41), ("Week", 100), ("Some New Model", 7)]);
    assert_eq!(limits[1].resets, "");
}

#[test]
fn other_lines_are_not_limits() {
    assert!(parse("  95%  Start fresh when you switch tasks\nLast 24h · 1059 requests\nCurrent week: soon\nCurrent week (Fable): 250% used\n").is_empty());
    assert!(parse("").is_empty());
}

fn limit(name: &str, percent: u8) -> Limit {
    Limit { name: name.into(), percent, resets: String::new(), period: "week".into(), models: String::new(), resets_at: 0 }
}

/// The limits by name and percent.
fn shown(limits: &[Limit]) -> Vec<(&str, u8)> {
    limits.iter().map(|l| (l.name.as_str(), l.percent)).collect()
}

#[test]
fn the_five_hour_limit_is_read_from_the_status_line_when_the_account_has_one() {
    let rate_limits = json!({"five_hour": {"used_percentage": 23.5, "resets_at": 1738425600}, "seven_day": {"used_percentage": 41.2, "resets_at": 1738857600}});
    assert_eq!(window(&rate_limits, 1000), Some(Window { percent: 24, resets_at: 1738425600, seen_at: 1000 }));
    // An account without the limit sends the week alone; half a window is no window.
    assert_eq!(window(&json!({"seven_day": {"used_percentage": 25, "resets_at": 1795402800}}), 1000), None);
    assert_eq!(window(&json!({"five_hour": {"used_percentage": 23.5}}), 1000), None);
    assert_eq!(window(&json!({"five_hour": {"resets_at": 1738425600}}), 1000), None);
    assert_eq!(window(&json!({"five_hour": {"used_percentage": 140.0, "resets_at": 5000.0}}), 1000).map(|w| (w.percent, w.resets_at)), Some((100, 5000)));
}

#[test]
fn the_newer_of_the_two_five_hour_readings_is_the_one_shown() {
    let week = [limit("Week", 20), limit("Fable", 32)];
    let both = [limit(FIVE_HOUR, 41), limit("Week", 20)];
    let five = |percent, seen_at| Some(Window { percent, resets_at: 5000, seen_at });
    // The text has none: the status line's goes first.
    assert_eq!(shown(&merged(&week, 900, five(63, 800), 1000)), shown(&[limit(FIVE_HOUR, 63), limit("Week", 20), limit("Fable", 32)]));
    // Both have one: the newer stands, in the same place.
    assert_eq!(shown(&merged(&both, 900, five(63, 950), 1000)), shown(&[limit(FIVE_HOUR, 63), limit("Week", 20)]));
    assert_eq!(shown(&merged(&both, 900, five(63, 800), 1000)), shown(&both));
    // No status line, or a window past its reset: the text alone.
    assert_eq!(shown(&merged(&week, 900, None, 1000)), shown(&week));
    assert_eq!(shown(&merged(&week, 900, five(63, 950), 5000)), shown(&week));
    assert_eq!(shown(&merged(&[], 0, five(63, 950), 1000)), shown(&[limit(FIVE_HOUR, 63)]));
}

#[test]
fn each_limit_says_what_it_runs_over_and_which_models_it_counts() {
    let limits = parse("Current session: 41% used · resets 3pm\nCurrent week (all models): 20% used\nCurrent week (Some New Model): 7% used\n");
    let said: Vec<_> = limits.iter().map(|l| (l.period.as_str(), l.models.as_str(), l.resets_at)).collect();
    assert_eq!(said, [("session", "", 0), ("week", "", 0), ("week", "Some New Model", 0)]);
    // The status line's five-hour limit comes with the moment it resets.
    let five = merged(&[], 0, Some(Window { percent: 63, resets_at: 5000, seen_at: 950 }), 1000);
    assert_eq!((five[0].period.as_str(), five[0].resets_at), ("session", 5000));
}

/// What Claude Code 2.1.358 prints for `/usage`, whole (the list under "Last 7d" is cut short, as it was seen).
const USAGE_2_1_358: &str = "You are currently using your subscription to power your Claude Code usage\n\
\n\
Current week (all models): 5% used · day 2 of 7 · resets Jan 3, 2027, 10pm (America/New_York)\n\
Current week (Fable): 6% used · resets Jan 3, 2027, 10pm (America/New_York)\n\
\n\
What's contributing to your usage?\n\
Approximate · sessions on this machine only · shares overlap\n\
\n\
Last 24h · 1624 requests · 4 sessions\n\
\x20 83%  Start fresh when you switch tasks · run /clear\n\
\x20 72%  Review sessions active over many hours · whole sessions with requests in 8 or more separate hours\n\
\x20 49%  Check which model \"general-purpose\" subagents use\n\
\x20 Top subagents: general-purpose 49%, fork 24%, design-and-copy-rulings 2%\n\
\x20 Top MCP servers: playwright 3%\n\
\n\
Last 7d · 4122 requests · 5 sessions\n\
\x20 98%  Review sessions active over many hours · whole sessions with requests in 8 or more separate hours\n";

#[test]
fn claude_code_2_1_358_gives_the_week_and_the_fable_week_and_nothing_else() {
    let limits = parse(USAGE_2_1_358);
    let said: Vec<_> = limits.iter().map(|l| (l.name.as_str(), l.percent, l.resets.as_str(), l.period.as_str(), l.models.as_str())).collect();
    assert_eq!(
        said,
        [
            ("Week", 5, "Jan 3, 2027, 10pm (America/New_York)", "week", ""),
            ("Fable", 6, "Jan 3, 2027, 10pm (America/New_York)", "week", "Fable"),
        ]
    );
}

#[test]
fn a_part_between_the_percent_and_the_reset_is_not_the_reset_and_does_not_hide_it() {
    let line = |parts: &str| parse(&format!("Current week (all models): 5% used{parts}\n"));
    for parts in [" · day 2 of 7 · resets Jan 3, 10pm", " · day 2 of 7 · a new part · resets Jan 3, 10pm", " · resets Jan 3, 10pm · day 2 of 7", " · resets Jan 3, 10pm"] {
        let limits = line(parts);
        assert_eq!((limits.len(), limits[0].percent, limits[0].resets.as_str()), (1, 5, "Jan 3, 10pm"), "{parts}");
    }
    assert_eq!(line(" · day 2 of 7")[0].resets, "");
}

#[test]
fn only_a_top_level_line_in_the_limits_section_is_a_limit() {
    // Indented, as the contributing lists are, or in a section after the limits: not limits.
    assert!(parse("  Current week (all models): 9% used · resets Jan 3, 10pm\n").is_empty());
    assert_eq!(parse("Current week (Fable): 9% used\n").len(), 1);
    let later = "Current week (all models): 5% used\n\nWhat's contributing to your usage?\nCurrent week (Fable): 9% used\nCurrent session: 3% used\n";
    assert_eq!(parse(later).iter().map(|l| (l.name.as_str(), l.percent)).collect::<Vec<_>>(), [("Week", 5)]);
}
