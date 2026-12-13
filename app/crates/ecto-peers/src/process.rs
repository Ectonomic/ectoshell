//! Which process is which. A process id alone does not say: the system hands an id to a new program once the old
//! one has ended. An id together with the moment that process started does.

use std::io;

/// The start time in field 22 of a `/proc/<pid>/stat` line, in clock ticks since the machine booted.
///
/// Field 2 is the program's name in parentheses, and the name may hold spaces, brackets and parentheses of its own
/// (a program may name itself anything), so the fields are counted from the last `)` on the line, never from the
/// first. Everything after it is plain numbers and letters without spaces, and begins with field 3, the state.
pub fn parse_start_time(stat: &str) -> Option<u64> {
    let after_name = &stat[stat.rfind(')')? + 1..];
    // Field 3 is the first one here, so field 22 is the twentieth.
    after_name.split_whitespace().nth(22 - 3)?.parse().ok()
}

/// The start time of a running process. `NotFound` when no process has that id, `InvalidData` when the kernel's
/// line cannot be read as expected.
pub fn start_time_of(pid: u32) -> io::Result<u64> {
    let stat = std::fs::read_to_string(format!("/proc/{pid}/stat"))?;
    parse_start_time(&stat).ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData, "an unreadable /proc stat line"))
}
