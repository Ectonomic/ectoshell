use ecto_machine::{main_card, parse_cpu_times, parse_nvidia_line, parse_ram_percent, CardReading, Sampler};

#[test]
fn cpu_times_are_read() {
    //            user nice system idle iowait irq softirq steal
    let stat = "cpu  100 0 50 800 50 0 0 0 0 0\ncpu0 1 2 3 4 5 6 7 8 9 10\n";
    assert_eq!(parse_cpu_times(stat), Some((150, 1000)));
    assert_eq!(parse_cpu_times("cpu 1 2\n"), None);
    assert_eq!(parse_cpu_times(""), None);
}

#[test]
fn memory_in_use_is_what_is_not_available() {
    let meminfo = "MemTotal:       1000 kB\nMemFree:         100 kB\nMemAvailable:    250 kB\n";
    assert_eq!(parse_ram_percent(meminfo), Some(75.0));
    assert_eq!(parse_ram_percent("MemTotal: 1000 kB\n"), None);
}

#[test]
fn nvidia_lines_are_read() {
    let card = parse_nvidia_line("12, 6141, 24564").unwrap();
    assert_eq!((card.busy, card.memory_percent()), (12.0, 25.0));
    assert_eq!(parse_nvidia_line("[N/A], 1, 2"), None);
    assert_eq!(parse_nvidia_line("5, 1, 0"), None);
    assert_eq!(parse_nvidia_line(""), None);
}

#[test]
fn a_real_reading_is_sane() {
    let mut sampler = Sampler::new();
    let first = sampler.sample();
    assert_eq!(first.cpu, 0.0, "the first reading has nothing to compare against");
    std::thread::sleep(std::time::Duration::from_millis(200));
    let reading = sampler.sample();
    let percent = |v: f32| (0.0..=100.0).contains(&v);
    assert!(percent(reading.cpu), "cpu {}", reading.cpu);
    assert!(reading.ram > 0.0 && percent(reading.ram), "ram {}", reading.ram);
    // A machine without a card that reports gives none for both; with one, both are percentages.
    assert_eq!(reading.gpu.is_some(), sampler.has_card());
    assert_eq!(reading.vram.is_some(), reading.gpu.is_some());
    if let (Some(gpu), Some(vram)) = (reading.gpu, reading.vram) {
        assert!(percent(gpu) && percent(vram), "gpu {gpu} vram {vram}");
    }
}

#[test]
fn the_main_card_is_the_one_with_the_most_memory() {
    let built_in = CardReading { busy: 3.0, memory_used: 256.0, memory_total: 512.0 };
    let separate = CardReading { busy: 90.0, memory_used: 8000.0, memory_total: 32000.0 };
    assert_eq!(main_card(&[(built_in, 512.0), (separate, 32000.0)]), Some(separate));
    assert_eq!(main_card(&[(separate, 32000.0), (built_in, 512.0)]), Some(separate));
    assert_eq!(main_card(&[]), None);
}
