#![cfg(unix)]

use std::fs;
use std::io::Write;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::thread::sleep;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

static NEXT_FIXTURE: AtomicUsize = AtomicUsize::new(0);

struct Fixture(PathBuf);

impl Fixture {
    fn new() -> Self {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let serial = NEXT_FIXTURE.fetch_add(1, Ordering::Relaxed);
        let path = std::env::temp_dir().join(format!(
            "coastzero update {}-{nonce}-{serial}",
            std::process::id()
        ));
        fs::create_dir(&path).unwrap();
        Self(path)
    }
}

impl Drop for Fixture {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn client(directory: &Path, script: &str, pack: &str) -> PathBuf {
    let (binary, data) = if cfg!(target_os = "macos") {
        let contents = directory.join("Coast Zero.app/Contents");
        fs::create_dir_all(contents.join("Resources")).unwrap();
        fs::write(contents.join("Info.plist"), "test bundle").unwrap();
        (
            contents.join("MacOS/Coast Zero"),
            contents.join("Resources/Coast Zero.pck"),
        )
    } else {
        (
            directory.join("CoastZero.x86_64"),
            directory.join("CoastZero.pck"),
        )
    };
    fs::create_dir_all(binary.parent().unwrap()).unwrap();
    fs::write(&binary, format!("#!/bin/sh\n{script}\n")).unwrap();
    fs::set_permissions(&binary, fs::Permissions::from_mode(0o755)).unwrap();
    fs::write(data, pack).unwrap();
    binary
}

fn update(replacement: &str, install: bool, success: bool) {
    let fixture = Fixture::new();
    let root = &fixture.0;
    let before = "printf old > \"$COASTZERO_TEST_RESTARTED\"";
    let installed = client(&root.join("installed"), before, "old");
    let payload = root.join("incoming");
    client(&payload, replacement, "new");
    let archive = root.join("client.part");
    let mut pack = if cfg!(target_os = "macos") {
        let mut ditto = Command::new("/usr/bin/ditto");
        ditto
            .args(["-c", "-k", "--keepParent"])
            .arg(payload.join("Coast Zero.app"))
            .arg(&archive);
        ditto
    } else {
        let mut tar = Command::new("/bin/tar");
        tar.arg("-czf")
            .arg(&archive)
            .arg("-C")
            .arg(payload)
            .arg(".");
        tar
    };
    assert!(pack.status().unwrap().success());
    let status = root.join("status");
    let restarted = root.join("restarted");
    let mut helper = Command::new(env!("CARGO_BIN_EXE_coastzero-server"))
        .arg("--client-update")
        .arg(&archive)
        .arg(&installed)
        .arg(&status)
        .args(["2-3", "0.5.0"])
        .env("COASTZERO_TEST_STATUS", &status)
        .env("COASTZERO_TEST_RESTARTED", &restarted)
        .stdin(Stdio::piped())
        .spawn()
        .unwrap();

    let deadline = Instant::now() + Duration::from_secs(8);
    while fs::read_to_string(&status).as_deref().ok() != Some("prepared") {
        if Instant::now() >= deadline || helper.try_wait().unwrap().is_some() {
            let _ = helper.kill();
            let _ = helper.wait();
            panic!(
                "Vorbereitung fehlgeschlagen: {:?}",
                fs::read_to_string(&status)
            );
        }
        sleep(Duration::from_millis(20));
    }
    assert!(fs::read_to_string(&installed).unwrap().contains(before));
    let mut pipe = helper.stdin.take().unwrap();
    if install {
        pipe.write_all(b"i").unwrap();
    }
    drop(pipe);
    assert_eq!(helper.wait().unwrap().success(), success);
    let data = if cfg!(target_os = "macos") {
        installed
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .join("Resources/Coast Zero.pck")
    } else {
        installed.with_extension("pck")
    };
    let executable = fs::read_to_string(installed).unwrap();
    assert_eq!(
        fs::read_to_string(data).unwrap(),
        if install && success { "new" } else { "old" }
    );
    if install && success {
        assert!(executable.contains(replacement));
        assert!(root.join("installed/.coastzero-update-2-3/backup").is_dir());
    } else {
        assert!(executable.contains(before));
        assert!(!root.join("installed/.coastzero-update-2-3").exists());
    }
    if !success {
        assert!(fs::read_to_string(status).unwrap().starts_with("reverted:"));
    }
}

#[test]
fn stages_then_installs_and_keeps_backup() {
    update(
        "printf started > \"$COASTZERO_TEST_STATUS\"; sleep 1",
        true,
        true,
    );
}

#[test]
fn restores_old_client_if_new_one_exits() {
    update("exit 1", true, false);
}

#[test]
fn leaves_installation_in_place_without_restart_request() {
    update("exit 1", false, true);
}
