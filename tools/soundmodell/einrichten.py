#!/usr/bin/env python3
"""Richtet das lokale Soundmodell MOSS-SoundEffect v2.0 ein (Apache 2.0), außerhalb des Repos.

Aufruf:  python tools/soundmodell/einrichten.py [--karte nvidia|amd] [--rate 8]
Braucht git und uv (https://docs.astral.sh/uv/). Lädt rund 16 GB; --rate begrenzt das Modell auf so viele MB/s.
Ziel ist ~/KI/moss-soundeffect, anders über die Umgebungsvariable MOSS_DIR. Abgebrochene Downloads laufen weiter.
"""
import argparse, hashlib, os, shutil, subprocess, sys, time, urllib.request
from pathlib import Path

ZIEL = Path(os.environ.get("MOSS_DIR", Path.home() / "KI" / "moss-soundeffect"))
CODE = "6d24d68d3cb785c9ce8b627e18e1ae83c162c7f0"  # geprüfter Stand von github.com/OpenMOSS/MOSS-TTS
STAND = "517659da401f2702565ddafda9379efc7ccfc6ab"
NETZ = f"https://huggingface.co/OpenMOSS-Team/MOSS-SoundEffect-v2.0/resolve/{STAND}/"
DATEIEN = [  # Pfad, Größe, SHA-256 (nur große Dateien)
    ("README.md", 4098, ""),
    ("model_index.json", 504, ""),
    ("scheduler/scheduler_config.json", 134, ""),
    ("text_encoder/config.json", 726, ""),
    ("text_encoder/generation_config.json", 239, ""),
    ("text_encoder/model-00001-of-00002.safetensors", 3441185608, "169ad53ec313c3a34b06c0809216e4fc072cce444a5d4ff2b59690d064130ed5"),
    ("text_encoder/model-00002-of-00002.safetensors", 622329984, "912becff8d60672aa8628ef08c05898d9adf17c2ad4ae3caf99b065622fdeff9"),
    ("text_encoder/model.safetensors.index.json", 25605, ""),
    ("tokenizer/merges.txt", 1671853, ""),
    ("tokenizer/tokenizer.json", 11422654, "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4"),
    ("tokenizer/tokenizer_config.json", 9732, ""),
    ("tokenizer/vocab.json", 2776833, ""),
    ("transformer/config.json", 311, ""),
    ("transformer/diffusion_pytorch_model.safetensors", 5664274560, "bda86e4d6730ff47cea47851d219880191e9d21d4d264b21a6ffe7cb2db9dfb0"),
    ("vae/config.json", 169, ""),
    ("vae/vae_128d_48k.pth", 1486465965, "07e6139ff33bd21ba8a7a7f40ed24aab13ac0d100cd686f8a9f3e03dc5251cb1"),
]


def lade(pfad: str, groesse: int, summe: str, rate: float) -> None:
    ziel = ZIEL / "modell" / pfad
    ziel.parent.mkdir(parents=True, exist_ok=True)
    if not (ziel.exists() and ziel.stat().st_size == groesse):
        teil = ziel.with_name(ziel.name + ".teil")
        da = teil.stat().st_size if teil.exists() else 0
        if da >= groesse:
            da = 0  # unbrauchbarer Rest, von vorn
        anfrage = urllib.request.Request(NETZ + pfad, headers={"Range": f"bytes={da}-"} if da else {})
        with urllib.request.urlopen(anfrage, timeout=60) as r, open(teil, "ab" if r.status == 206 else "wb") as f:
            start, menge = time.time(), 0
            while block := r.read(1 << 18):
                f.write(block)
                menge += len(block)
                if rate:
                    time.sleep(max(0.0, menge / (rate * 1e6) - (time.time() - start)))
        if teil.stat().st_size < groesse:
            sys.exit(f"{pfad}: Verbindung abgebrochen. Einfach noch einmal starten, es geht dort weiter.")
        teil.replace(ziel)
    if summe:
        with open(ziel, "rb") as f:
            if hashlib.file_digest(f, "sha256").hexdigest() != summe:
                ziel.unlink()
                sys.exit(f"{pfad}: Prüfsumme falsch, Datei gelöscht. Bitte noch einmal starten.")
    print("ok", pfad, flush=True)


def main() -> None:
    if sys.version_info < (3, 11):
        sys.exit("Bitte mit Python 3.11 oder neuer starten.")
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--karte", choices=["nvidia", "amd"], default="nvidia" if shutil.which("nvidia-smi") else "amd")
    p.add_argument("--rate", type=float, default=0, help="höchstens so viele MB/s für das Modell")
    a = p.parse_args()
    if a.karte == "amd" and sys.platform != "linux":
        sys.exit("AMD-Karten gehen hier nur unter Linux. Mit Nvidia-Karte: --karte nvidia")
    uv = shutil.which("uv") or shutil.which("uv", path=str(Path.home() / ".local/bin"))
    if not uv or not shutil.which("git"):
        sys.exit("Es fehlt git oder uv (https://docs.astral.sh/uv/).")
    ZIEL.mkdir(parents=True, exist_ok=True)
    quelle = ZIEL / "quelle"
    if not quelle.exists():
        subprocess.run(["git", "clone", "-q", "--no-checkout", "https://github.com/OpenMOSS/MOSS-TTS.git", str(quelle)], check=True)
    # Immer auf den geprüften Stand, auch wenn ein früherer Versuch abgebrochen ist.
    subprocess.run(["git", "-C", str(quelle), "checkout", "-q", CODE], check=True)
    venv = ZIEL / "venv"
    if not venv.exists():
        subprocess.run([uv, "venv", "-q", "--python", "3.12", str(venv)], check=True)
    python = venv / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
    subprocess.run([uv, "pip", "install", "--python", str(python), "--torch-backend", "cu128" if a.karte == "nvidia" else "rocm6.4",
                    "torch==2.9.0", "torchaudio==2.9.0", "torchvision==0.24.0", "-e", str(quelle / "moss_soundeffect_v2")], check=True)
    for d in DATEIEN:
        lade(*d, a.rate)
    subprocess.run([str(python), "-c", "import torch; assert torch.cuda.is_available(), 'Grafikkarte nicht erkannt'; print('Karte:', torch.cuda.get_device_name(0))"], check=True)
    print(f"\nFertig. Sounds erzeugen mit:\n  {python} tools/soundmodell/erzeugen.py \"A single gunshot with a short echo.\" --name schuss")


if __name__ == "__main__":
    main()
