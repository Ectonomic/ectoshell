//! The default browser is found as the desktop finds it and asked for a new window, from made-up folders: no
//! browser is started and nothing of the machine's own setup is read.

use ecto_machine::browser::{new_window_command, new_window_command_for_page};
use std::fs;
use std::path::PathBuf;

fn folders(name: &str) -> (PathBuf, PathBuf) {
    let base = std::env::temp_dir().join(format!("ecto-browser-test-{}-{name}", std::process::id()));
    let _ = fs::remove_dir_all(&base);
    let (config, data) = (base.join("config"), base.join("data"));
    fs::create_dir_all(&config).unwrap();
    fs::create_dir_all(data.join("applications")).unwrap();
    (config, data)
}

fn browser(data: &PathBuf, id: &str, exec: &str) {
    fs::write(data.join("applications").join(id), format!("[Desktop Entry]\nName=A browser\nExec={exec}\n\n[Desktop Action new-window]\nExec=/opt/other/thing\n")).unwrap();
}

#[test]
fn a_chromium_kind_gets_a_new_window_with_the_address() {
    let (config, data) = folders("chromium");
    browser(&data, "made-up-chrome.desktop", "/opt/made-up/chrome %U");
    fs::write(config.join("mimeapps.list"), "[Default Applications]\nx-scheme-handler/https=made-up-chrome.desktop;\n").unwrap();
    let command = new_window_command("https://example.test/a?b=c", &[config], &[data], &[]);
    assert_eq!(command, Some(vec!["/opt/made-up/chrome".into(), "--new-window".into(), "https://example.test/a?b=c".into()]));
}

#[test]
fn a_firefox_kind_keeps_its_own_words_and_a_quoted_path() {
    let (config, data) = folders("firefox");
    browser(&data, "made-up-firefox.desktop", "\"/opt/made up/firefox\" --name made-up %u");
    fs::write(config.join("mimeapps.list"), "[Added Associations]\nx-scheme-handler/https=wrong.desktop;\n[Default Applications]\nx-scheme-handler/http=made-up-firefox.desktop\n").unwrap();
    let command = new_window_command("http://127.0.0.1:8994/", &[config], &[data], &[]);
    assert_eq!(command, Some(vec!["/opt/made up/firefox".into(), "--name".into(), "made-up".into(), "--new-window".into(), "http://127.0.0.1:8994/".into()]));
}

#[test]
fn the_desktops_own_list_comes_before_the_plain_one_and_a_missing_file_is_passed_over() {
    let (config, data) = folders("order");
    browser(&data, "chromium-two.desktop", "/opt/two/chromium %U");
    fs::write(config.join("mimeapps.list"), "[Default Applications]\nx-scheme-handler/https=gone.desktop;chromium-two.desktop\n").unwrap();
    assert_eq!(new_window_command("https://example.test/", &[config.clone()], &[data.clone()], &[]).unwrap()[0], "/opt/two/chromium");
    browser(&data, "brave-one.desktop", "/opt/one/brave %U");
    fs::write(config.join("made-mimeapps.list"), "[Default Applications]\nx-scheme-handler/https=brave-one.desktop\n").unwrap();
    assert_eq!(new_window_command("https://example.test/", &[config], &[data], &["made".into()]).unwrap()[0], "/opt/one/brave");
}

#[test]
fn an_unknown_browser_another_kind_of_address_and_no_default_are_left_to_the_desktop() {
    let (config, data) = folders("unknown");
    assert_eq!(new_window_command("https://example.test/", &[config.clone()], &[data.clone()], &[]), None, "no default browser");
    browser(&data, "stranger.desktop", "/opt/stranger/web %U");
    fs::write(config.join("mimeapps.list"), "[Default Applications]\nx-scheme-handler/https=stranger.desktop\n").unwrap();
    assert_eq!(new_window_command("https://example.test/", &[config.clone()], &[data.clone()], &[]), None, "a browser not known to take the flag");
    browser(&data, "stranger.desktop", "/opt/made-up/chrome %U");
    assert_eq!(new_window_command("file:///made/up.html", &[config.clone()], &[data.clone()], &[]), None, "not a web address");
    assert_eq!(new_window_command("mailto:someone@example.test", &[config], &[data], &[]), None, "not a web address");
}

#[test]
fn a_page_of_the_panel_may_be_a_file_and_other_callers_keep_to_the_web() {
    let (config, data) = folders("page");
    browser(&data, "made-up-chrome.desktop", "/opt/made-up/chrome %U");
    fs::write(config.join("mimeapps.list"), "[Default Applications]\nx-scheme-handler/https=made-up-chrome.desktop;\n").unwrap();
    let file = "file:///made/up/page.html";
    assert_eq!(new_window_command_for_page(file, &[config.clone()], &[data.clone()], &[]), Some(vec!["/opt/made-up/chrome".into(), "--new-window".into(), file.into()]));
    assert!(new_window_command_for_page("FILE:///made/up/page.html", &[config.clone()], &[data.clone()], &[]).is_some(), "the scheme's case does not matter");
    assert_eq!(new_window_command(file, &[config.clone()], &[data.clone()], &[]), None, "the plain rule still keeps files to the desktop");
    assert_eq!(new_window_command_for_page("https://example.test/", &[config.clone()], &[data.clone()], &[]).map(|c| c.len()), Some(3), "a web page goes as before");
    assert_eq!(new_window_command_for_page("mailto:someone@example.test", &[config.clone()], &[data.clone()], &[]), None, "a page is never a mail address");
    assert_eq!(new_window_command_for_page("ftp://example.test/a", &[config], &[data], &[]), None, "only web and file pages");
}
