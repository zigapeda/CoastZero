//! Echter Server auf einem lokalen UDP-Port mit zwei Protokoll-Clients.

use std::net::{SocketAddr, UdpSocket};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, OnceLock};
use std::thread;
use std::time::{Duration, Instant};

use coastzero_server::auth::{self, Proof};
use coastzero_server::client::Client;
use coastzero_server::level::{Level, BTN_FWD};
use coastzero_server::proto::*;
use coastzero_server::report;
use coastzero_server::server::{Access, NetSim, Server};
use coastzero_server::sim::{Class, Cmd, Config, DUMMY};

/// Grundschlüssel aller Testpasswörter, einmal vorab: Ohne Optimierung dauert jeder Sekunden, mitten in
/// einem Test liefe derweil die Sitzung ab.
fn key(password: &str) -> Option<Proof> {
    static KEYS: OnceLock<Vec<(&str, Proof)>> = OnceLock::new();
    let keys = KEYS.get_or_init(|| {
        let jobs = ["geheim", "chef", "falsch"].map(|p| (p, thread::spawn(move || auth::base_key(p))));
        jobs.into_iter().map(|(p, job)| (p, job.join().unwrap())).collect()
    });
    (!password.is_empty()).then(|| keys.iter().find(|k| k.0 == password).expect("Testpasswort").1)
}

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
    start_with(cfg, netsim, "", "")
}

fn start_with(cfg: Config, netsim: NetSim, password: &str, admin_password: &str) -> Running {
    start_at("127.0.0.1:0", cfg, netsim, password, admin_password)
}

fn start_at(bind: &str, cfg: Config, netsim: NetSim, password: &str, admin_password: &str) -> Running {
    let mut server = Server::bind(bind, cfg, netsim).unwrap();
    server.access = Access { join: key(password), admin: key(admin_password), host_only: false };
    server.verbose = false;
    run(server)
}

fn run(mut server: Server) -> Running {
    let addr = server.local_addr().unwrap();
    let stop = Arc::new(AtomicBool::new(false));
    let flag = stop.clone();
    let handle = thread::spawn(move || server.run(|| flag.load(Ordering::Relaxed)));
    Running { addr, stop, handle: Some(handle) }
}

/// Fragt wie der Client vor dem Beitritt; liefert Gesamtgröße und Inhalt des Stücks.
fn privacy_chunk(socket: &UdpSocket, index: u16) -> (usize, Vec<u8>) {
    let question = ask_privacy(7, index);
    socket.send(&question).unwrap();
    let mut buf = [0u8; 2048];
    let n = socket.recv(&mut buf).unwrap();
    assert!(n <= question.len(), "die Antwort ist nie größer als die Frage");
    let mut r = Reader::new(&buf[..n]);
    assert_eq!((r.header(), r.u32()), (Some((PRIVACY, VERSION)), Some(7)));
    let total = r.u16().unwrap() as usize;
    assert_eq!(r.u16(), Some(index));
    (total, r.rest().to_vec())
}

#[test]
fn the_privacy_statement_is_readable_before_joining() {
    for text in ["", "Kurz", &"Größe ".repeat(MAX_PRIVACY / 8)] {
        let mut server = Server::bind("127.0.0.1:0", Config { players: 2, bots: false, ..Config::default() }, NetSim::default()).unwrap();
        server.privacy = text.to_string();
        // Auch ohne Passwort ist die Erklärung zu lesen.
        server.access = Access { join: key("geheim"), ..Access::default() };
        server.verbose = false;
        let server = run(server);
        let socket = UdpSocket::bind("127.0.0.1:0").unwrap();
        socket.connect(server.addr).unwrap();
        socket.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
        let (total, mut got) = privacy_chunk(&socket, 0);
        assert_eq!(total, text.len());
        for index in 1..total.div_ceil(PRIVACY_CHUNK) {
            got.extend(privacy_chunk(&socket, index as u16).1);
        }
        assert_eq!(String::from_utf8(got).unwrap(), text);
        assert!(privacy_chunk(&socket, u16::MAX).1.is_empty(), "hinter dem Ende kommt nichts");
        // Zu kleine Fragen bleiben unbeantwortet, und die Frage belegt keinen Platz.
        socket.set_read_timeout(Some(Duration::from_millis(200))).unwrap();
        socket.send(&ask_privacy(7, 0)[..40]).unwrap();
        assert!(socket.recv(&mut [0u8; 2048]).is_err());
        assert!(Client::connect_with(server.addr, "A", Class::Rifle, key("geheim").as_ref()).is_ok());
    }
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
    let server = start(Config { players: 13, team_one: 0, difficulty: DUMMY, ..Config::default() }, netsim);
    let mut c = vec![
        Client::connect(server.addr, "Sani", Class::Medic).unwrap(),
        Client::connect(server.addr, "Schütze", Class::Sniper).unwrap(),
    ];
    assert_ne!(c[0].player, c[1].player);
    assert_eq!(c[0].level_hash, Level::builtin().hash);
    let (a, b) = (c[0].player, c[1].player);
    assert!(drive(&mut c, 3.0, |c| c[0].entity(b).is_some() && c[1].entity(a).is_some()), "sehen einander");
    assert_eq!(c[0].last.entities.len(), 14, "2 Menschen + 12 Bots, der überzählige geht erst, wenn er fällt");
    assert_eq!((c[0].last.class, c[1].last.class), (2, 1));

    let z0 = c[0].last.pos.z;
    c[0].cmd.yaw = std::f32::consts::PI; // übers Deck, weg vom Turm
    c[0].cmd.buttons = BTN_FWD;
    assert!(drive(&mut c, 6.0, |c| c[0].last.pos.z > z0 + 5.0 && c[1].entity(a).is_some_and(|e| e.pos.z > z0 + 5.0)), "Bewegung beim Mitspieler sichtbar");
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
    let server = start(Config { bots: false, players: 2, ..Config::default() }, NetSim::default());
    // Auch wer noch kein Team hat, belegt einen Platz.
    let _first = Client::connect_to(server.addr, "A", Class::Rifle, None).unwrap();
    let _second = Client::connect(server.addr, "B", Class::Rifle).unwrap();
    assert!(Client::connect(server.addr, "C", Class::Rifle).is_err());
}

#[test]
fn a_password_protects_the_server() {
    let server = start_with(Config { bots: false, ..Config::default() }, NetSim::default(), "geheim", "");
    let refused = |password: &str| match Client::connect_with(server.addr, "A", Class::Rifle, key(password).as_ref()) {
        Err(e) => e.to_string().ends_with(&REJECT_PASSWORD.to_string()),
        Ok(_) => false,
    };
    assert!(refused(""));
    assert!(refused("falsch"));
    // Nach dem Fehlversuch wartet der Server kurz; der Client wiederholt sich, bis es klappt.
    let c = Client::connect_with(server.addr, "A", Class::Rifle, key("geheim").as_ref()).unwrap();
    assert!(!c.admin_available, "ohne Adminpasswort keine Verwaltung");
}

/// Wiederholt einen Befehl wie der Spielclient, bis der Server ihn bestätigt.
fn command(c: &mut [Client], number: u32, mut send: impl FnMut(&mut Client)) -> u8 {
    let started = Instant::now();
    while started.elapsed() < Duration::from_secs(8) {
        send(&mut c[0]);
        if drive(c, 0.2, |c| c[0].admin.ack == number) {
            return c[0].admin.result;
        }
    }
    panic!("Befehl {number} blieb unbeantwortet");
}

fn an_admin_runs_the_server(netsim: NetSim) {
    let server = start_with(Config { players: 6, team_one: 0, difficulty: 0, ..Config::default() }, netsim, "", "chef");
    let mut c = vec![
        Client::connect(server.addr, "Chef", Class::Rifle).unwrap(),
        Client::connect(server.addr, "Gast", Class::Rifle).unwrap(),
    ];
    assert!(c[0].admin_available);
    let (me, guest) = (c[0].player, c[1].player);
    assert_eq!(command(&mut c, 1, |c| c.admin(1, ADMIN_KICK, &[guest])), ADMIN_DENIED);
    assert_eq!(command(&mut c, 2, |c| c.login(2, &key("falsch").unwrap())), ADMIN_WRONG_PASSWORD);
    assert_eq!(command(&mut c, 3, |c| c.login(3, &key("chef").unwrap())), ADMIN_OK);
    assert!(c[0].admin.admin && !c[1].admin.admin);

    assert_eq!(command(&mut c, 4, |c| c.admin(4, ADMIN_DIFFICULTY, &[2])), ADMIN_OK);
    assert_eq!(command(&mut c, 5, |c| c.admin(5, ADMIN_CREW, &[12, 1, 3])), ADMIN_OK);
    assert_eq!((c[0].admin.difficulty, c[0].admin.players, c[0].admin.bots, c[0].admin.team_one), (2, 12, true, 3));
    assert_eq!(command(&mut c, 6, |c| c.admin(6, ADMIN_DIFFICULTY, &[9])), ADMIN_INVALID);
    assert_eq!(command(&mut c, 7, |c| c.admin(7, ADMIN_MAP, &[200, 0])), ADMIN_INVALID);

    // Mehrfach geschickt, aber nur einmal ausgeführt.
    let silo = Level::load(3, true).hash;
    assert_eq!(command(&mut c, 8, |c| (0..3).for_each(|_| c.admin(8, ADMIN_MAP, &[3, 1]))), ADMIN_OK);
    assert!(drive(&mut c, 3.0, |c| c.iter().all(|c| c.last.level_hash == silo && c.last.reversed)), "alle wechseln");
    let round = c[0].last.round;
    assert_eq!(command(&mut c, 9, |c| (0..3).for_each(|_| c.admin(9, ADMIN_RESTART, &[]))), ADMIN_OK);
    assert!(drive(&mut c, 3.0, |c| c[0].last.round == round + 1));
    drive(&mut c, 0.3, |_| false);
    assert_eq!(c[0].last.round, round + 1);

    assert_eq!(command(&mut c, 10, |c| c.admin(10, ADMIN_KICK, &[me])), ADMIN_INVALID, "nicht sich selbst");
    assert_eq!(command(&mut c, 11, |c| c.admin(11, ADMIN_BAN, &[guest])), ADMIN_INVALID, "nicht die eigene Adresse");
    assert_eq!(command(&mut c, 12, |c| c.admin(12, ADMIN_KICK, &[guest])), ADMIN_OK);
    assert!(drive(&mut c, 3.0, |c| c[1].rejected == Some(REJECT_KICKED) && c[0].entity(guest).is_none()));
    // Ein Kick ist keine Sperre.
    Client::connect(server.addr, "Gast", Class::Rifle).unwrap();
}

#[test]
fn an_admin_runs_the_server_over_udp() {
    an_admin_runs_the_server(NetSim::default());
}

#[test]
fn an_admin_runs_the_server_with_loss_and_jitter() {
    an_admin_runs_the_server(NetSim { loss: 10.0, jitter_ms: 40.0 });
}

#[test]
fn without_an_admin_password_nobody_becomes_admin() {
    let server = start(Config { bots: false, ..Config::default() }, NetSim::default());
    let mut c = vec![Client::connect(server.addr, "A", Class::Rifle).unwrap()];
    assert!(!c[0].admin_available);
    assert_eq!(command(&mut c, 1, |c| c.login(1, &Proof::default())), ADMIN_WRONG_PASSWORD);
    assert!(!c[0].admin.admin);
}

/// Selbst gehostet: Gäste sehen keine Verwaltung, der Host meldet sich trotzdem an.
#[test]
fn a_hosted_game_offers_administration_only_to_the_host() {
    let mut server = Server::bind("127.0.0.1:0", Config { bots: false, ..Config::default() }, NetSim::default()).unwrap();
    server.access = Access { admin: key("chef"), host_only: true, ..Access::default() };
    server.verbose = false;
    let server = run(server);
    let mut c = vec![Client::connect(server.addr, "Host", Class::Rifle).unwrap()];
    assert!(!c[0].admin_available);
    assert_eq!(command(&mut c, 1, |c| c.login(1, &key("chef").unwrap())), ADMIN_OK);
}

/// Wer mitliest, kann weder Befehle ändern oder wiederholen noch den Admin aussperren.
#[test]
fn forged_and_replayed_admin_commands_do_nothing() {
    let server = start_with(Config { bots: false, difficulty: 0, ..Config::default() }, NetSim::default(), "", "chef");
    let mut c = vec![Client::connect(server.addr, "Chef", Class::Rifle).unwrap()];
    assert_eq!(command(&mut c, 1, |c| c.login(1, &key("chef").unwrap())), ADMIN_OK);
    let old_login = c[0].admin_packet(1, ADMIN_LOGIN, c[0].id());
    assert!(!old_login.windows(4).any(|w| w == b"chef"), "das Passwort steht nicht im Paket");

    let real = c[0].admin_packet(2, ADMIN_DIFFICULTY, &[2]);
    let mut other_value = real.clone();
    other_value[13] = 1;
    let mut other_number = real.clone();
    other_number[8..12].copy_from_slice(&u32::MAX.to_le_bytes());
    let mut false_login = old_login.clone();
    false_login[8..12].copy_from_slice(&9u32.to_le_bytes());
    let bare = &real[..real.len() - 32];
    for forged in [&other_value[..], &other_number, &false_login, bare, &real[..12]] {
        c[0].send_raw(forged);
    }
    drive(&mut c, 1.3, |_| false);
    let state = c[0].admin;
    assert_eq!((state.ack, state.admin, state.difficulty), (1, true, 0), "Fälschungen ändern nichts");
    assert_eq!(command(&mut c, 2, |c| c.send_raw(&real)), ADMIN_OK);
    assert_eq!(c[0].admin.difficulty, 2);
    assert_eq!(command(&mut c, 3, |c| c.admin(3, ADMIN_DIFFICULTY, &[0])), ADMIN_OK);
    c[0].send_raw(&real);
    drive(&mut c, 0.3, |_| false);
    assert_eq!((c[0].admin.ack, c[0].admin.difficulty), (3, 0), "nur einmal ausgeführt");

    // Die Anmeldung einer anderen Sitzung gilt hier nicht.
    let mut thief = vec![Client::connect(server.addr, "Dieb", Class::Rifle).unwrap()];
    let mut stolen = old_login;
    stolen[4..8].copy_from_slice(&thief[0].session.to_le_bytes());
    assert_eq!(command(&mut thief, 1, |c| c.send_raw(&stolen)), ADMIN_WRONG_PASSWORD);
    assert!(!thief[0].admin.admin);
}

#[test]
fn a_recorded_join_cannot_be_replayed() {
    let server = start_with(Config { bots: false, ..Config::default() }, NetSim::default(), "geheim", "");
    let open = || {
        let s = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
        s.connect(server.addr).unwrap();
        s.set_read_timeout(Some(Duration::from_secs(2))).unwrap();
        s
    };
    let ask = |s: &std::net::UdpSocket, packet: &[u8]| {
        s.send(packet).unwrap();
        let mut buf = [0u8; 2048];
        loop {
            let n = s.recv(&mut buf).unwrap();
            if matches!(buf[3], WELCOME | REJECT | CHALLENGE) {
                return buf[..n].to_vec();
            }
        }
    };
    let owner = open();
    let asked = ask(&owner, &hello(7, "A", None));
    assert_eq!(asked[3], CHALLENGE);
    let challenge = asked[8..24].try_into().unwrap();
    let id = [5; 16];
    let seal = auth::seal(&key("geheim").unwrap(), auth::JOIN, &id);
    let recorded = hello(7, "A", Some((challenge, id, auth::proof(&seal, 7, &challenge, &[]))));
    assert!(!recorded.windows(6).any(|w| w == b"geheim"));

    assert_eq!(ask(&open(), &recorded)[3], CHALLENGE, "von einer anderen Adresse");
    let welcome = ask(&owner, &recorded);
    assert_eq!(welcome[3], WELCOME);
    assert_eq!(ask(&owner, &recorded), welcome, "verlorenes WELCOME kommt noch einmal");
    let mut bye = Writer::packet(BYE);
    bye.0.extend_from_slice(&welcome[8..12]);
    owner.send(&bye.0).unwrap();
    let again = ask(&owner, &recorded);
    assert_eq!(again[3], CHALLENGE, "nach dem Abmelden");
    assert_ne!(again[8..24], challenge);
}

/// Zwei Adressen auf einem Rechner: der Admin kommt über IPv4, der Gast über IPv6. Unter Windows nimmt
/// ein IPv6-Socket ohne Weiteres kein IPv4 an.
#[cfg(unix)]
#[test]
fn a_banned_address_stays_out_until_it_is_unbanned() {
    let server = start_at("[::]:0", Config { bots: false, ..Config::default() }, NetSim::default(), "", "chef");
    let port = server.addr.port();
    let guest_socket = std::net::UdpSocket::bind("[::1]:0").unwrap();
    guest_socket.connect(("::1", port)).unwrap();
    guest_socket.set_read_timeout(Some(Duration::from_secs(2))).unwrap();
    let join = |nonce: u32| {
        guest_socket.send(&hello(nonce, "Gast", None)).unwrap();
        let mut buf = [0u8; 2048];
        loop {
            let n = guest_socket.recv(&mut buf).unwrap();
            if matches!(buf[3], WELCOME | REJECT) && buf[4..8] == nonce.to_le_bytes() {
                return buf[..n].to_vec();
            }
        }
    };
    let mut c = vec![Client::connect(([127, 0, 0, 1], port).into(), "Chef", Class::Rifle).unwrap()];
    // Erst mit einem Team bekommt der Gast eine Figur und damit eine Nummer.
    let session = u32::from_le_bytes(join(1)[8..12].try_into().unwrap());
    guest_socket.send(&input(session, &[Cmd { seq: 1, team: 2, ..Cmd::default() }])).unwrap();
    let me = c[0].player;
    let seen = |c: &[Client]| c[0].last.entities.iter().map(|e| e.id).find(|id| *id != me);
    assert!(drive(&mut c, 2.0, |c| seen(c).is_some()));
    let guest = seen(&c).unwrap();
    assert_eq!(command(&mut c, 1, |c| c.login(1, &key("chef").unwrap())), ADMIN_OK);
    assert_eq!(command(&mut c, 2, |c| c.admin(2, ADMIN_BAN, &[guest])), ADMIN_OK);
    assert_eq!(c[0].admin.bans, 1);
    assert_eq!((join(2)[3], join(2)[8]), (REJECT, REJECT_BANNED));
    assert_eq!(command(&mut c, 3, |c| c.admin(3, ADMIN_UNBAN_ALL, &[])), ADMIN_OK);
    assert_eq!(join(3)[3], WELCOME);
}

fn humans_choose_and_change_their_team(netsim: NetSim) {
    let server = start(Config { players: 8, team_one: 2, difficulty: DUMMY, ..Config::default() }, netsim);
    let join = |name: &str| Client::connect_to(server.addr, name, Class::Rifle, None).unwrap();
    let mut all = vec![join("A"), join("B"), join("C"), join("D")];
    // Vor der Wahl gibt es keine Figur, nur den Stand beider Teams.
    assert!(drive(&mut all, 3.0, |c| c.iter().all(|c| c.lobby.level_hash == c.level_hash && c.lobby.bots == [2, 6])));
    assert!(all.iter().all(|c| c.snapshots == 0 && c.player == 0));
    // Drei Menschen in Team 1, obwohl dort nur zwei vorgesehen sind.
    for (c, team) in all.iter_mut().zip([1, 2, 1, 1]) {
        c.cmd.team = team;
    }
    assert!(drive(&mut all, 3.0, |c| c.iter().all(|c| c.player != 0)));
    assert!(all.iter().all(|c| !c.last.alive), "erst den Einstiegspunkt wählen");
    all.iter_mut().for_each(|c| c.cmd.spawn = 1);
    assert!(drive(&mut all, 3.0, |c| c.iter().all(|c| c.last.alive)));
    assert_eq!(all.iter().map(|c| c.last.team).collect::<Vec<_>>(), [0, 1, 0, 0]);
    let ids: Vec<u8> = all.iter().map(|c| c.player).collect();
    let foes = |c: &Client| ids.iter().map(|id| c.entity(*id).is_some_and(|e| e.flags & 2 != 0)).collect::<Vec<_>>();
    assert!(drive(&mut all, 3.0, |c| foes(&c[0]) == [false, true, false, false] && foes(&c[1]) == [true, false, true, true]));
    // Wer wechselt, behält seine Nummer und sieht die Lage von der anderen Seite.
    all[0].cmd.team = 2;
    assert!(drive(&mut all, 3.0, |c| c[0].last.team == 1 && !c[0].last.alive && foes(&c[0]) == [false, false, true, true]));
    assert_eq!(all[0].player, ids[0]);
    assert!(drive(&mut all, 9.0, |c| c[0].last.alive));
}

#[test]
fn humans_choose_and_change_their_team_over_udp() {
    humans_choose_and_change_their_team(NetSim::default());
}

#[test]
fn humans_choose_and_change_their_team_with_loss_and_jitter() {
    humans_choose_and_change_their_team(NetSim { loss: 10.0, jitter_ms: 40.0 });
}

fn a_report_reaches_the_server(name: &str, netsim: NetSim) {
    let dir = std::env::temp_dir().join(format!("coastzero-{name}-{}", std::process::id()));
    let mut server = Server::bind("127.0.0.1:0", Config { bots: false, ..Config::default() }, netsim).unwrap();
    server.verbose = false;
    server.reports = Some(dir.clone());
    let server = run(server);
    let mut c = [Client::connect(server.addr, "Melder", Class::Rifle).unwrap()];
    let data: Vec<u8> = (0..60_000u32).map(|i| (i * 7 % 251) as u8).collect();
    let chunks: Vec<&[u8]> = data.chunks(1200).collect();
    let done = drive(&mut c, 20.0, |c| {
        let (id, have, state) = c[0].report;
        for (k, chunk) in chunks.iter().enumerate().skip(if id == 9 { have as usize } else { 0 }).take(8) {
            c[0].report_chunk(9, data.len() as u32, k as u32, chunk);
        }
        state == report::SAVED
    });
    assert!(done, "Bericht bestätigt");
    let files: Vec<_> = std::fs::read_dir(&dir).unwrap().flatten().collect();
    assert_eq!(files.len(), 1, "Wiederholungen legen nichts doppelt ab");
    assert_eq!(std::fs::read(files[0].path()).unwrap(), data);
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_running_server_deletes_expired_reports() {
    let dir = std::env::temp_dir().join(format!("coastzero-alt-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let (old, other) = (dir.join("bugreport-20200101-000000-spieler0.zip"), dir.join("eigenes.zip"));
    std::fs::write(&old, b"x").unwrap();
    std::fs::write(&other, b"x").unwrap();
    let mut server = Server::bind("127.0.0.1:0", Config { bots: false, ..Config::default() }, NetSim::default()).unwrap();
    server.verbose = false;
    server.reports = Some(dir.clone());
    let _server = run(server);
    let started = Instant::now();
    while old.exists() && started.elapsed().as_secs() < 5 {
        thread::sleep(Duration::from_millis(20));
    }
    assert!(!old.exists() && other.exists());
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_report_reaches_the_server_over_udp() {
    a_report_reaches_the_server("bericht", NetSim::default());
}

#[test]
fn a_report_reaches_the_server_with_loss_and_jitter() {
    a_report_reaches_the_server("bericht-verlust", NetSim { loss: 10.0, jitter_ms: 40.0 });
}

#[test]
fn a_server_without_a_folder_refuses_reports() {
    let server = start(Config { bots: false, ..Config::default() }, NetSim::default());
    let mut c = [Client::connect(server.addr, "Melder", Class::Rifle).unwrap()];
    assert!(drive(&mut c, 3.0, |c| {
        c[0].report_chunk(1, 3, 0, b"abc");
        c[0].report == (1, 0, report::REFUSED)
    }));
}

/// Wartet still, bis der Server die Verbindung aufgegeben hat.
fn fall_silent() {
    thread::sleep(Duration::from_millis(5600));
}

fn server_with(cfg: Config, reserved: Duration) -> Running {
    let mut server = Server::bind("127.0.0.1:0", cfg, NetSim::default()).unwrap();
    server.reserved = reserved;
    server.verbose = false;
    run(server)
}

#[test]
fn a_lost_connection_can_be_resumed_from_a_new_port() {
    let server = server_with(Config { bots: false, players: 2, ..Config::default() }, Duration::from_secs(30));
    let mut c = vec![Client::connect(server.addr, "A", Class::Medic).unwrap()];
    let (id, round, pos) = (c[0].player, c[0].last.round, c[0].last.pos);
    // Bemerkt der Server nichts, zieht dieselbe Sitzung nur um.
    c[0].resume().unwrap();
    let mut other = Client::connect(server.addr, "B", Class::Rifle).unwrap();
    assert!(Client::connect(server.addr, "C", Class::Rifle).is_err(), "keine Doppelbelegung, aber voll");
    for _ in 0..170 {
        other.send();
        other.poll();
        thread::sleep(Duration::from_millis(33));
    }
    assert!(other.entity(id).is_none(), "wer weg ist, steht nicht herum");
    assert!(Client::connect(server.addr, "C", Class::Rifle).is_err(), "der Platz bleibt reserviert");
    c[0].resume().unwrap();
    let tick = c[0].last.tick;
    assert!(drive(&mut c, 3.0, |c| c[0].last.tick > tick + 5));
    let s = &c[0].last;
    assert_eq!((c[0].player, s.round, s.class, s.alive), (id, round, Class::Medic as u8, true));
    assert!((s.pos.x - pos.x).hypot(s.pos.z - pos.z) < 1.0);
}

#[test]
fn an_expired_or_abandoned_reservation_is_gone() {
    let server = server_with(Config { bots: false, players: 2, ..Config::default() }, Duration::from_millis(300));
    let mut c = Client::connect(server.addr, "A", Class::Rifle).unwrap();
    fall_silent();
    assert_eq!(c.resume(), Err(REJECT_EXPIRED));
    let mut c = Client::connect(server.addr, "A", Class::Rifle).unwrap();
    c.bye();
    thread::sleep(Duration::from_millis(100));
    assert_eq!(c.resume(), Err(REJECT_EXPIRED), "wer sich abmeldet, kommt nur neu herein");
}

#[test]
fn a_reservation_does_not_outlive_the_round() {
    let mut server = Server::bind("127.0.0.1:0", Config { bots: false, players: 4, ..Config::default() }, NetSim::default()).unwrap();
    server.access = Access { join: None, admin: key("chef"), host_only: false };
    server.verbose = false;
    let server = run(server);
    let mut gone = Client::connect(server.addr, "A", Class::Rifle).unwrap();
    let mut c = vec![Client::connect(server.addr, "Chef", Class::Rifle).unwrap()];
    let base = key("chef").unwrap();
    assert_eq!(command(&mut c, 1, |c| c.login(1, &base)), ADMIN_OK);
    drive(&mut c, 5.8, |_| false);
    assert_eq!(command(&mut c, 2, |c| c.admin(2, ADMIN_RESTART, &[])), ADMIN_OK);
    assert_eq!(gone.resume(), Err(REJECT_ROUND_OVER));
}
