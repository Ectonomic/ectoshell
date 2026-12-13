//! Stopping a relay: its port is let go, every connection is cut, and no thread or socket of it is left. One test
//! runs it all in turn, because a thread and a socket are counted for the whole process.

mod common;

use common::{wait_until, Client, Page, StandIn};
use ecto_cdp::Relay;
use std::io::Read;
use std::net::{TcpListener, TcpStream};
use std::time::Duration;

/// The threads of this process whose names begin with `cdp-`, the names the relay gives its threads.
fn relay_threads() -> Vec<String> {
    std::fs::read_dir("/proc/self/task")
        .unwrap()
        .filter_map(|task| std::fs::read_to_string(task.unwrap().path().join("comm")).ok())
        .map(|name| name.trim().to_string())
        .filter(|name| name.starts_with("cdp-"))
        .collect()
}

fn open_files() -> usize {
    std::fs::read_dir("/proc/self/fd").unwrap().count()
}

#[test]
fn stopping_a_relay_frees_its_port_and_ends_its_threads() {
    let browser = StandIn::start(&[Page { id: "PAGE-A", session: "SESSION-A" }]);
    // Let the browser's own side settle: a file or two of its own are counted before and after alike.
    let baseline = open_files();
    assert!(relay_threads().is_empty(), "no relay thread before any relay: {:?}", relay_threads());

    let relay = Relay::start(browser.port).unwrap();
    let port = relay.port();
    relay.show_only(Some("PAGE-A"));
    let mut clients = vec![Client::connect(&relay), Client::connect(&relay)];
    for client in &mut clients {
        client.send(serde_json::json!({"id": 1, "method": "Target.getTargets"}));
        client.settle();
    }
    // A client that connects and says nothing, and one that stops in the middle of its request.
    let mut silent = TcpStream::connect(("127.0.0.1", port)).unwrap();
    let mut half = TcpStream::connect(("127.0.0.1", port)).unwrap();
    std::io::Write::write_all(&mut half, b"GET /json/list HTT").unwrap();
    wait_until("the relay's threads to be running", || relay_threads().len() >= 4);
    assert!(open_files() > baseline);

    // Stopping must not wait on a connection that is quiet: it is asked on a thread, so that a stop that hangs fails
    // here and does not hang the test.
    let (done, finished) = std::sync::mpsc::channel();
    let stopping = relay.clone();
    std::thread::spawn(move || {
        stopping.stop();
        let _ = done.send(());
    });
    finished.recv_timeout(Duration::from_secs(5)).expect("stopping the relay did not finish in 5 seconds");

    assert_eq!(relay_threads(), Vec::<String>::new(), "a thread of the relay is left");
    // The port is free: it can be bound again, and nothing answers a connection to it before that.
    drop(TcpListener::bind(("127.0.0.1", port)).expect("the port is let go"));
    assert!(TcpStream::connect(("127.0.0.1", port)).is_err(), "something still listens on the port");
    // Every client was cut.
    for stream in [&mut silent, &mut half] {
        stream.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
        assert_eq!(stream.read(&mut [0u8; 16]).unwrap_or(0), 0, "a connection was left open");
    }
    clients.iter().for_each(|client| client.wait_for("the connection to be closed", |lines| lines.iter().any(|l| l == "CLOSED")));
    // And no socket of the relay's is left: the process holds no more files than before it ran. The browser's own
    // threads let go of their ends as they find them closed, so this waits for them.
    drop((silent, half));
    drop(clients);
    wait_until("the files to be let go", || open_files() <= baseline);

    // Stopping again, and a clone of the relay stopped, do nothing and do not hang.
    relay.stop();
    relay.clone().stop();
}
