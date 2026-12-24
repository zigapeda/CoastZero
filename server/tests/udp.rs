//! Echter Server auf einem lokalen UDP-Port mit zwei Protokoll-Clients.

use std::net::SocketAddr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

use coastzero_server::client::Client;
use coastzero_server::level::{Level, BTN_FWD};
use coastzero_server::server::{NetSim, Server};
use coastzero_server::sim::{Class, Config, DUMMY};

struct Running {
    addr: SocketAddr,
    stop: Arc<AtomicBool>,
    handle: Option<thread::JoinHandle<()>>,
}

impl Drop for Running {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        let _ = self.handle.take().unwrap().join();
    }
}

fn start(cfg: Config, netsim: NetSim) -> Running {
    let mut server = Server::bind("127.0.0.1:0", cfg, netsim).unwrap();
    server.verbose = false;
    let addr = server.local_addr().unwrap();
    let stop = Arc::new(AtomicBool::new(false));
    let flag = stop.clone();
    let handle = thread::spawn(move || server.run(|| flag.load(Ordering::Relaxed)));
    Running { addr, stop, handle: Some(handle) }
}

/// Sendet im 30-Hz-Takt, bis die Bedingung gilt.
fn drive(clients: &mut [Client], secs: f32, mut done: impl FnMut(&[Client]) -> bool) -> bool {
    let started = Instant::now();
    while started.elapsed().as_secs_f32() < secs {
        for c in clients.iter_mut() {
            c.send();
            c.poll();
        }
        if done(clients) {
            return true;
        }
        thread::sleep(Duration::from_millis(33));
    }
    false
}

fn two_clients_share_a_round(netsim: NetSim) {
    let server = start(Config { bots: 12, difficulty: DUMMY, ..Config::default() }, netsim);
    let mut c = vec![
        Client::connect(server.addr, "Sani", Class::Medic).unwrap(),
        Client::connect(server.addr, "Schütze", Class::Sniper).unwrap(),
    ];
    assert_ne!(c[0].player, c[1].player);
    assert_eq!(c[0].level_hash, Level::builtin().hash);
    let (a, b) = (c[0].player, c[1].player);
    assert!(drive(&mut c, 3.0, |c| c[0].entity(b).is_some() && c[1].entity(a).is_some()), "sehen einander");
    assert_eq!(c[0].last.entities.len(), 14, "2 Menschen + 12 Bots");
    assert_eq!((c[0].last.class, c[1].last.class), (2, 1));

    let z0 = c[0].last.pos.z;
    c[0].cmd.buttons = BTN_FWD;
    assert!(drive(&mut c, 6.0, |c| c[0].last.pos.z < z0 - 5.0 && c[1].entity(a).is_some_and(|e| e.pos.z < z0 - 5.0)), "Bewegung beim Mitspieler sichtbar");
    assert!(c[0].last.ack > 0);
    c[0].cmd.buttons = 0;

    assert!(drive(&mut c, 2.0, |c| c[0].last.round == c[1].last.round && c[0].last.tickets == c[1].last.tickets && c[0].last.progress == c[1].last.progress));
    assert!(c.iter().all(|c| c.largest <= 1400 && c.snapshots > 20));

    // Abmelden entfernt die Figur bei den anderen.
    c[0].bye();
    let mut rest = c.split_off(1);
    assert!(drive(&mut rest, 8.0, |c| c[0].entity(a).is_none()), "Abmeldung sichtbar");
}

#[test]
fn two_clients_over_udp() {
    two_clients_share_a_round(NetSim::default());
}

#[test]
fn two_clients_over_udp_with_loss_and_jitter() {
    two_clients_share_a_round(NetSim { loss: 10.0, jitter_ms: 40.0 });
}

#[test]
fn a_full_server_rejects_the_next_player() {
    let server = start(Config { bots: 0, max_players: 1, ..Config::default() }, NetSim::default());
    let _first = Client::connect(server.addr, "A", Class::Rifle).unwrap();
    assert!(Client::connect(server.addr, "B", Class::Rifle).is_err());
}
