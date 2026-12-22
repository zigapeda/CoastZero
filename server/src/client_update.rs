//! Vollständiges Client-Update. Der Client prüft das Release-Archiv vor dem Aufruf.

use std::ffi::OsString;
use std::fs;
use std::io::{self, Read};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread::sleep;
use std::time::{Duration, Instant};

const APPLY: u8 = b'i';

struct Replacement {
    incoming: PathBuf,
    installed: PathBuf,
    backup: PathBuf,
}

fn invalid(message: &str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidInput, message)
}

fn extract(archive: &Path, destination: &Path) -> io::Result<()> {
    let mut command = if cfg!(target_os = "macos") {
        let mut ditto = Command::new("/usr/bin/ditto");
        ditto.args(["-x", "-k"]).arg(archive).arg(destination);
        ditto
    } else {
        let tar = if cfg!(windows) {
            PathBuf::from(
                std::env::var_os("SystemRoot").ok_or_else(|| invalid("SystemRoot fehlt"))?,
            )
            .join("System32")
            .join("tar.exe")
        } else {
            PathBuf::from("/bin/tar")
        };
        let mut tar = Command::new(tar);
        tar.arg("-xf").arg(archive).arg("-C").arg(destination);
        tar
    };
    let status = command
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()?;
    if !status.success() {
        return Err(invalid("Das Release-Archiv konnte nicht entpackt werden"));
    }
    Ok(())
}

fn install_root(executable: &Path) -> io::Result<&Path> {
    let directory = executable
        .parent()
        .ok_or_else(|| invalid("Client-Verzeichnis fehlt"))?;
    if cfg!(target_os = "macos") {
        let contents = directory
            .parent()
            .ok_or_else(|| invalid("App-Bundle fehlt"))?;
        let bundle = contents
            .parent()
            .ok_or_else(|| invalid("App-Bundle fehlt"))?;
        if directory.file_name().and_then(|name| name.to_str()) != Some("MacOS")
            || contents.file_name().and_then(|name| name.to_str()) != Some("Contents")
            || bundle.extension().and_then(|extension| extension.to_str()) != Some("app")
            || !contents.join("Info.plist").is_file()
        {
            return Err(invalid(
                "Der Client muss aus einem App-Bundle gestartet werden",
            ));
        }
        Ok(bundle)
    } else {
        Ok(directory)
    }
}

fn replacements(
    executable: &Path,
    root: &Path,
    stage: &Path,
) -> io::Result<(Vec<Replacement>, PathBuf)> {
    let payload = stage.join("payload");
    let backup = stage.join("backup");
    if cfg!(target_os = "macos") {
        let incoming = payload.join("Coast Zero.app");
        let binary = Path::new("Contents/MacOS/Coast Zero");
        if !incoming.join(binary).is_file()
            || !incoming.join("Contents/Info.plist").is_file()
            || !incoming.join("Contents/Resources/Coast Zero.pck").is_file()
        {
            return Err(invalid(
                "Im Release-Archiv fehlt die vollständige macOS-App",
            ));
        }
        let replacement = Replacement {
            incoming,
            installed: root.to_owned(),
            backup: backup.join(root.file_name().unwrap()),
        };
        return Ok((vec![replacement], root.join(binary)));
    }

    let release_exe = if cfg!(windows) {
        "CoastZero.exe"
    } else {
        "CoastZero.x86_64"
    };
    let mut files = Vec::new();
    for (incoming, installed) in [
        (payload.join(release_exe), executable.to_owned()),
        (
            payload.join("CoastZero.pck"),
            executable.with_extension("pck"),
        ),
    ] {
        if !incoming.is_file() || !installed.is_file() {
            return Err(invalid(
                "Im Release-Archiv oder Spielordner fehlen Client-Dateien",
            ));
        }
        let saved = backup.join(installed.file_name().unwrap());
        files.push(Replacement {
            incoming,
            installed,
            backup: saved,
        });
    }
    Ok((files, executable.to_owned()))
}

fn rename(from: &Path, to: &Path) -> io::Result<()> {
    let deadline = Instant::now() + Duration::from_secs(8);
    loop {
        match fs::rename(from, to) {
            Err(error)
                if cfg!(windows)
                    && matches!(error.raw_os_error(), Some(5 | 32))
                    && Instant::now() < deadline =>
            {
                sleep(Duration::from_millis(100));
            }
            result => return result,
        }
    }
}

fn launch(executable: &Path) -> Command {
    let mut process = Command::new(executable);
    process
        .current_dir(executable.parent().unwrap())
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    process
}

fn start_updated(executable: &Path, status: &Path, token: &str, version: &str) -> io::Result<()> {
    let mut child = launch(executable)
        .arg("--")
        .arg(format!("--update-ready={token}:{version}"))
        .spawn()?;
    let deadline = Instant::now() + Duration::from_secs(45);
    while Instant::now() < deadline {
        if child.try_wait()?.is_some() {
            return Err(invalid("Der neue Client wurde vor dem Start beendet"));
        }
        if fs::read_to_string(status)
            .as_deref()
            .is_ok_and(|message| message == "started")
        {
            return Ok(());
        }
        sleep(Duration::from_millis(100));
    }
    let _ = child.kill();
    child.wait()?;
    Err(invalid("Der neue Client hat seinen Start nicht bestätigt"))
}

fn replace(
    files: &[Replacement],
    executable: &Path,
    next: &Path,
    status: &Path,
    token: &str,
    version: &str,
) -> io::Result<()> {
    let mut moved = 0;
    let mut backed_up = 0;
    let result = (|| {
        for file in files {
            rename(&file.installed, &file.backup)?;
            backed_up += 1;
            rename(&file.incoming, &file.installed)?;
            moved += 1;
        }
        start_updated(next, status, token, version)
    })();

    if let Err(error) = result {
        for file in files[..moved].iter().rev() {
            rename(&file.installed, &file.incoming)?;
        }
        for file in files[..backed_up].iter().rev() {
            rename(&file.backup, &file.installed)?;
        }
        fs::write(status, format!("reverted: {error}"))?;
        launch(executable)
            .args(["--", "--update-reverted"])
            .spawn()?;
        return Err(error);
    }
    Ok(())
}

pub fn run(args: &[OsString]) -> io::Result<()> {
    let [archive, executable, status, token, version] = args else {
        return Err(invalid("Ungültige Parameter für das Client-Update"));
    };
    let (archive, executable, status) =
        (Path::new(archive), Path::new(executable), Path::new(status));
    let token = token
        .to_str()
        .filter(|token| !token.is_empty() && token.bytes().all(|c| c.is_ascii_digit() || c == b'-'))
        .ok_or_else(|| invalid("Ungültige Kennung für das Client-Update"))?;
    let version = version
        .to_str()
        .ok_or_else(|| invalid("Ungültige Client-Version"))?;
    let root = install_root(executable)?;
    let parent = if cfg!(target_os = "macos") {
        root.parent().unwrap()
    } else {
        root
    };
    let lock = fs::OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(false)
        .open(parent.join(".coastzero-update.lock"))?;
    lock.try_lock().map_err(|error| {
        io::Error::other(format!(
            "Der Spielordner wird bereits aktualisiert: {error}"
        ))
    })?;
    let stage = parent.join(format!(".coastzero-update-{token}"));
    fs::create_dir(&stage)?;
    let preparation = (|| {
        fs::create_dir(stage.join("payload"))?;
        extract(archive, &stage.join("payload"))?;
        let plan = replacements(executable, root, &stage)?;
        fs::create_dir(stage.join("backup"))?;
        fs::write(status, "prepared")?;
        Ok(plan)
    })();
    let (files, next) = match preparation {
        Ok(plan) => plan,
        Err(error) => {
            let _ = fs::remove_dir_all(&stage);
            return Err(error);
        }
    };

    let mut input = io::stdin().lock();
    let mut command = [0];
    if input.read_exact(&mut command).is_err() || command[0] != APPLY {
        fs::remove_dir_all(stage)?;
        let _ = fs::remove_file(status);
        return Ok(());
    }
    // Die Eingabe-Pipe schließt, wenn der laufende Client den Neustart durchführt.
    while input.read(&mut command)? != 0 {}
    let result = replace(&files, executable, &next, status, token, version);
    if result.is_ok() {
        let _ = fs::remove_dir_all(stage.join("payload"));
        let _ = fs::remove_file(status);
    } else if fs::read_to_string(status).is_ok_and(|s| s.starts_with("reverted:")) {
        let _ = fs::remove_dir_all(stage);
    }
    result
}
