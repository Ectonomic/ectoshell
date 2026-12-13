//! The machine's parts and amounts, read from the text the kernel and the graphics driver's tool give.

use ecto_machine::{parse_cpu, parse_holders, parse_nvidia_card, parse_ram_amounts};

#[test]
fn a_processors_name_is_its_makers_and_its_threads_are_counted() {
    let amd = "processor\t: 0\nmodel name\t: AMD Ryzen 5 5600X 6-Core Processor\nprocessor\t: 1\nmodel name\t: AMD Ryzen 5 5600X 6-Core Processor\n";
    assert_eq!(parse_cpu(amd), ("Ryzen 5 5600X".to_string(), 2));
    let intel = "processor\t: 0\nmodel name\t: Intel(R) Core(TM) i7-9700K CPU @ 3.60GHz\n";
    assert_eq!(parse_cpu(intel), ("Intel Core i7-9700K".to_string(), 1));
    assert_eq!(parse_cpu(""), (String::new(), 0));
}

#[test]
fn memory_is_what_is_not_available_of_the_total_in_gibibytes() {
    let (used, total) = parse_ram_amounts("MemTotal:       33554432 kB\nMemFree:         1000000 kB\nMemAvailable:   20971520 kB\n").unwrap();
    assert!((total - 32.0).abs() < 0.05 && (used - 12.0).abs() < 0.05, "{used} of {total}");
    assert_eq!(parse_ram_amounts("MemTotal: 0 kB\nMemAvailable: 0 kB\n"), None);
}

#[test]
fn a_cards_line_and_the_programs_holding_its_memory_are_read() {
    assert_eq!(parse_nvidia_card("NVIDIA GeForce RTX 3060, 31, 2048, 12288"), Some(("GeForce RTX 3060".to_string(), 31.0, 2048.0, 12288.0)));
    assert_eq!(parse_nvidia_card("nonsense"), None);
    let pmon = "# gpu         pid   type     fb   ccpm    command \n# Idx           #    C/G     MB     MB    name \n    0       1201   C+G    812      0    kwin_wayland   \n    0       1302     G     96      0    plasma-keyboard\n    0       1350     G      7      0    Xwayland       \n    0       1411   C+G   1530      0    plasmashell    \n    0       2077   C+G    140      0    firefox        \n    0          -     -      -      -    -              \n";
    assert_eq!(parse_holders(pmon), vec![("plasmashell".to_string(), 1530.0), ("kwin_wayland".to_string(), 812.0), ("firefox".to_string(), 140.0)]);
    assert!(parse_holders("").is_empty());
}
