//! The machine's readings: CPU, RAM, GPU and VRAM in use, as percentages.
//!
//! CPU and RAM come from Linux's own files. The graphics card's come from whichever source the machine has:
//! `nvidia-smi` for NVIDIA's driver, or the kernel's files for AMD's. A machine with neither has no GPU or VRAM
//! reading, and the caller draws none.

pub mod browser;
pub mod files;

use std::path::PathBuf;
use std::process::{Command, Stdio};

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Reading {
    pub cpu: f32,
    pub ram: f32,
    /// `None` when this machine offers no reading.
    pub gpu: Option<f32>,
    pub vram: Option<f32>,
}

/// Where graphics cards' readings come from on this machine. A machine may have both kinds at once (a card built
/// into the processor and a separate one).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
struct Cards {
    /// NVIDIA's driver answers through its own `nvidia-smi` program.
    nvidia: bool,
    /// Cards whose kernel driver publishes readings as files (AMD's does), one folder each.
    files: Vec<PathBuf>,
}

pub struct Sampler {
    last_cpu: Option<(u64, u64)>,
    cards: Cards,
}

/// (busy, total) time from the first line of `/proc/stat`.
pub fn parse_cpu_times(stat: &str) -> Option<(u64, u64)> {
    let fields: Vec<u64> = stat.lines().next()?.split_whitespace().skip(1).filter_map(|f| f.parse().ok()).collect();
    if fields.len() < 5 {
        return None;
    }
    let total: u64 = fields.iter().take(8).sum();
    Some((total - fields[3] - fields[4], total))
}

/// Memory in use as a percentage, from `/proc/meminfo`: what is not available, of the total.
pub fn parse_ram_percent(meminfo: &str) -> Option<f32> {
    let field = |name: &str| -> Option<f32> {
        meminfo.lines().find(|l| l.starts_with(name))?.split_whitespace().nth(1)?.parse().ok()
    };
    let (total, available) = (field("MemTotal:")?, field("MemAvailable:")?);
    (total > 0.0).then(|| (total - available) / total * 100.0)
}

/// One line of `nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total --format=csv,noheader,nounits`:
/// "12, 3891, 24564". Returns the card's reading; memory is in the unit the line used.
pub fn parse_nvidia_line(line: &str) -> Option<CardReading> {
    let mut parts = line.split(',').map(|p| p.trim().parse::<f32>());
    let (busy, used, total) = (parts.next()?.ok()?, parts.next()?.ok()?, parts.next()?.ok()?);
    (total > 0.0).then_some(CardReading { busy, memory_used: used, memory_total: total })
}

/// One graphics card's reading. The two memory numbers share a unit, whichever the source used.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct CardReading {
    pub busy: f32,
    pub memory_used: f32,
    pub memory_total: f32,
}

impl CardReading {
    pub fn memory_percent(&self) -> f32 {
        self.memory_used / self.memory_total * 100.0
    }
}

/// The machine's main card: the one with the most memory. `megabytes` tells each reading's memory in megabytes,
/// so cards from different sources compare.
pub fn main_card(cards: &[(CardReading, f32)]) -> Option<CardReading> {
    cards.iter().max_by(|a, b| a.1.total_cmp(&b.1)).map(|c| c.0)
}

fn read_number(path: PathBuf) -> Option<f32> {
    std::fs::read_to_string(path).ok()?.trim().parse().ok()
}

impl Default for Sampler {
    fn default() -> Self {
        Self::new()
    }
}

/// The machine's parts and amounts, for the hover card over its readings: what the percentages are of.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Details {
    /// The processor's name and how many threads it runs.
    pub cpu_name: String,
    pub threads: u32,
    /// Memory in use and in all, in gibibytes.
    pub ram_used: f32,
    pub ram_total: f32,
    /// The main graphics card: its name (empty when the machine tells none), how warm it is in degrees Celsius,
    /// and its memory in use and in all, in gibibytes. `None` where the machine gives no such reading.
    pub card_name: String,
    pub card_warm: Option<f32>,
    pub vram_used: Option<f32>,
    pub vram_total: Option<f32>,
    /// The programs holding the most of the card's memory, with how much each holds in gibibytes, most first.
    /// Empty where the driver does not say.
    pub holders: Vec<(String, f32)>,
}

/// A processor's name as its maker sells it, and its thread count, from `/proc/cpuinfo`. The trade marks, the
/// core count and the clock speed the kernel's line carries are left off.
pub fn parse_cpu(cpuinfo: &str) -> (String, u32) {
    let threads = cpuinfo.lines().filter(|line| line.starts_with("processor")).count() as u32;
    let name = cpuinfo.lines().find(|line| line.starts_with("model name")).and_then(|line| line.split_once(':')).map(|(_, name)| name.trim()).unwrap_or_default();
    let mut words: Vec<&str> = Vec::new();
    for word in name.split_whitespace() {
        if word == "@" {
            break;
        }
        if matches!(word, "AMD" | "CPU" | "Processor") || word.ends_with("-Core") {
            continue;
        }
        words.push(word);
    }
    (words.join(" ").replace("(R)", "").replace("(TM)", ""), threads)
}

/// Memory in use and in all, in gibibytes, from `/proc/meminfo`.
pub fn parse_ram_amounts(meminfo: &str) -> Option<(f32, f32)> {
    let field = |name: &str| meminfo.lines().find(|line| line.starts_with(name))?.split_whitespace().nth(1)?.parse::<f32>().ok();
    let (total, available) = (field("MemTotal:")?, field("MemAvailable:")?);
    (total > 0.0).then_some(((total - available) / 1_048_576.0, total / 1_048_576.0))
}

/// One line of `nvidia-smi --query-gpu=name,temperature.gpu,memory.used,memory.total --format=csv,noheader,nounits`:
/// the card's name without its maker's, how warm it is, and its memory in use and in all, in mebibytes.
pub fn parse_nvidia_card(line: &str) -> Option<(String, f32, f32, f32)> {
    let mut parts = line.rsplitn(4, ',').map(str::trim);
    let (total, used, warm, name) = (parts.next()?.parse().ok()?, parts.next()?.parse().ok()?, parts.next()?.parse().ok()?, parts.next()?);
    Some((name.trim_start_matches("NVIDIA ").to_string(), warm, used, total))
}

/// The programs `nvidia-smi pmon -c 1 -s m` lists, each with the card memory it holds in mebibytes, the most
/// first: no more than three, and none under 100 mebibytes.
pub fn parse_holders(pmon: &str) -> Vec<(String, f32)> {
    let mut held: Vec<(String, f32)> = pmon
        .lines()
        .filter(|line| !line.trim_start().starts_with('#'))
        .filter_map(|line| {
            // gpu, pid, type, memory, (compute memory), then the program's name.
            let parts: Vec<&str> = line.split_whitespace().collect();
            let memory = parts.get(3)?.parse::<f32>().ok()?;
            let name = parts.get(5..)?.join(" ");
            (memory >= 100.0 && !name.is_empty()).then_some((name, memory))
        })
        .collect();
    held.sort_by(|a, b| b.1.total_cmp(&a.1));
    held.truncate(3);
    held
}

impl Sampler {
    /// The machine's parts and amounts now.
    pub fn details(&self) -> Details {
        let (cpu_name, threads) = std::fs::read_to_string("/proc/cpuinfo").map(|text| parse_cpu(&text)).unwrap_or_default();
        let (ram_used, ram_total) = std::fs::read_to_string("/proc/meminfo").ok().as_deref().and_then(parse_ram_amounts).unwrap_or_default();
        let mut details = Details { cpu_name, threads, ram_used, ram_total, ..Details::default() };
        let run = |args: &[&str]| {
            Command::new("nvidia-smi").args(args).stdin(Stdio::null()).stderr(Stdio::null()).output().ok().map(|out| String::from_utf8_lossy(&out.stdout).into_owned())
        };
        // The main card is the one with the most memory, as for the readings.
        let nvidia = self.cards.nvidia.then(|| run(&["--query-gpu=name,temperature.gpu,memory.used,memory.total", "--format=csv,noheader,nounits"])).flatten();
        let best = nvidia.as_deref().and_then(|text| text.lines().filter_map(parse_nvidia_card).max_by(|a, b| a.3.total_cmp(&b.3)));
        let files_best = self
            .cards
            .files
            .iter()
            .filter_map(|device| Some((device, read_number(device.join("mem_info_vram_used"))?, read_number(device.join("mem_info_vram_total"))?)))
            .max_by(|a, b| a.2.total_cmp(&b.2));
        match (best, files_best) {
            (Some((name, warm, used, total)), other) if other.is_none_or(|(_, _, bytes)| total >= bytes / 1_048_576.0) => {
                details.card_name = name;
                details.card_warm = Some(warm);
                details.vram_used = Some(used / 1024.0);
                details.vram_total = Some(total / 1024.0);
                details.holders = run(&["pmon", "-c", "1", "-s", "m"]).map(|text| parse_holders(&text)).unwrap_or_default().into_iter().map(|(name, mb)| (name, mb / 1024.0)).collect();
            }
            (_, Some((device, used, total))) => {
                details.vram_used = Some(used / 1_073_741_824.0);
                details.vram_total = Some(total / 1_073_741_824.0);
                // The kernel's sensor folder beside the card, in thousandths of a degree.
                details.card_warm = std::fs::read_dir(device.join("hwmon")).ok().and_then(|mut found| found.next()?.ok()).and_then(|sensor| read_number(sensor.path().join("temp1_input"))).map(|t| t / 1000.0);
            }
            _ => {}
        }
        details
    }

    pub fn new() -> Sampler {
        Sampler { last_cpu: None, cards: Self::find_cards() }
    }

    fn find_cards() -> Cards {
        let mut files: Vec<PathBuf> = std::fs::read_dir("/sys/class/drm")
            .map(|cards| {
                cards
                    .flatten()
                    .map(|entry| entry.path().join("device"))
                    .filter(|device| device.join("gpu_busy_percent").exists() && device.join("mem_info_vram_total").exists())
                    .collect()
            })
            .unwrap_or_default();
        files.sort();
        files.dedup();
        let nvidia = Command::new("nvidia-smi")
            .arg("--version")
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|status| status.success());
        Cards { nvidia, files }
    }

    /// Whether this machine offers GPU and VRAM readings at all.
    pub fn has_card(&self) -> bool {
        self.cards.nvidia || !self.cards.files.is_empty()
    }

    /// Every card that answers right now, each with its memory in megabytes.
    fn card_readings(&self) -> Vec<(CardReading, f32)> {
        let mut found = Vec::new();
        for device in &self.cards.files {
            let reading = (|| {
                let busy = read_number(device.join("gpu_busy_percent"))?;
                let used = read_number(device.join("mem_info_vram_used"))?;
                let total = read_number(device.join("mem_info_vram_total"))?;
                (total > 0.0).then_some(CardReading { busy, memory_used: used, memory_total: total })
            })();
            if let Some(reading) = reading {
                found.push((reading, reading.memory_total / (1024.0 * 1024.0))); // the kernel's files are in bytes
            }
        }
        if self.cards.nvidia {
            let output = Command::new("nvidia-smi")
                .args(["--query-gpu=utilization.gpu,memory.used,memory.total", "--format=csv,noheader,nounits"])
                .stdin(Stdio::null())
                .stderr(Stdio::null())
                .output();
            if let Ok(output) = output {
                for reading in String::from_utf8_lossy(&output.stdout).lines().filter_map(parse_nvidia_line) {
                    found.push((reading, reading.memory_total)); // nvidia-smi answers in mebibytes
                }
            }
        }
        found
    }

    /// Take a reading. CPU is the share of time since the last call, so the first call reports 0 for it.
    /// GPU and VRAM are the machine's main card's: the one with the most memory.
    pub fn sample(&mut self) -> Reading {
        let now = std::fs::read_to_string("/proc/stat").ok().as_deref().and_then(parse_cpu_times);
        let cpu = match (self.last_cpu, now) {
            (Some((busy0, total0)), Some((busy1, total1))) if total1 > total0 => {
                (busy1.saturating_sub(busy0)) as f32 / (total1 - total0) as f32 * 100.0
            }
            _ => 0.0,
        };
        self.last_cpu = now.or(self.last_cpu);
        let ram = std::fs::read_to_string("/proc/meminfo").ok().as_deref().and_then(parse_ram_percent).unwrap_or(0.0);
        let card = main_card(&self.card_readings());
        Reading { cpu, ram, gpu: card.map(|c| c.busy), vram: card.map(|c| c.memory_percent()) }
    }
}
