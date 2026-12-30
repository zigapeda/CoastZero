#!/usr/bin/env python3
"""Erzeugt Soundeffekte mit dem lokalen Modell MOSS-SoundEffect v2.0. Einrichten: einrichten.py, Regeln: README.md

Aufruf (mit dem Python aus ~/KI/moss-soundeffect/venv):
  erzeugen.py "A grenade explodes outdoors with a sharp bang." --name explosion --sekunden 5 --behalten 2.5
  erzeugen.py "Steady helicopter rotor chop." --name heli --sekunden 8 --behalten 4 --schleife
Legt in --ziel (sonst ./proben) Rohfassungen, fertige WAVs (mono, 24 kHz) und liste.json für hoerprobe.py ab.
"""
import argparse, json, os, sys, time, wave
from pathlib import Path

os.environ["TORCHDYNAMO_DISABLE"] = "1"  # sonst baut das Modell CUDA-Graphen, die es auf AMD nicht gibt
os.environ["HF_HUB_OFFLINE"] = "1"
import numpy as np

MOSS = Path(os.environ.get("MOSS_DIR", Path.home() / "KI" / "moss-soundeffect"))
RATE = 24000
# Bewährte Einstellungen: cfg 4 (Vorgabe) übersteuert Knalle, 3 klingt sauberer.
SCHRITTE, CFG, SHIFT = 100, 3.0, 5.0


def lade_modell():
    import torch
    from moss_soundeffect_v2 import MossSoundEffectPipeline
    pipe = MossSoundEffectPipeline.from_pretrained(str(MOSS / "modell"), torch_dtype=torch.bfloat16, device="cuda")
    ganz, sek = pipe.engine.vae.decode, [30]

    def decode(z):
        # Es werden immer 30 s berechnet. Nur den gebrauchten Anfang umwandeln und das große
        # Teilmodell so lange auslagern, sonst reichen 16 GB Grafikspeicher nicht.
        pipe.engine.dit.to("cpu")
        torch.cuda.empty_cache()
        ton = ganz(z[..., :int(np.ceil(z.shape[-1] * min(30, sek[0] + 1) / 30))])
        torch.cuda.empty_cache()
        pipe.engine.dit.to("cuda")
        return ton

    pipe.engine.vae.decode = decode

    def erzeuge(text: str, sekunden: float, seed: int, cfg: float) -> np.ndarray:
        sek[0] = sekunden
        ton = pipe(prompt=text, seconds=sekunden, num_inference_steps=SCHRITTE, cfg_scale=cfg, sigma_shift=SHIFT, seed=seed)
        return ton[0].detach().float().cpu().mean(0).numpy().astype(np.float64)

    assert pipe.sample_rate == 2 * RATE
    return erzeuge


def schreibe(pfad: Path, x: np.ndarray, rate: int) -> None:
    with wave.open(str(pfad), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())


def huelle(x: np.ndarray, ms: float) -> np.ndarray:
    n = max(1, int(RATE * ms / 1000))
    return np.sqrt(np.convolve(x * x, np.ones(n) / n, "same") + 1e-12)


def fertig(x: np.ndarray, behalten: float, tief: float, schleife: bool) -> np.ndarray:
    """Unhörbaren Tiefbass weg, 48 -> 24 kHz, auf den Einsatz schneiden, Ende ausblenden, Pegel setzen."""
    n, k = len(x), int(behalten * RATE)
    f = np.fft.rfftfreq(2 * n, 1 / (2 * RATE))
    s = np.fft.rfft(x, 2 * n) / np.sqrt(1 + (tief / np.maximum(f, 1e-3)) ** 8)
    s[f > 11500] = 0
    x = np.fft.irfft(s, 2 * n)[:n:2]
    if schleife:  # Ende in den Anfang blenden, damit nichts knackst
        x = x[RATE // 2:-RATE // 4]
        blende = min(RATE // 2, k // 2, len(x) - k)
        if blende <= 0:
            sys.exit("Für eine Schleife muss --sekunden mindestens 1,5 s länger sein als --behalten.")
        x, t = x[-(k + blende):], np.linspace(0, np.pi / 2, blende)
        y = x[blende:].copy()
        y[-blende:] = y[-blende:] * np.cos(t) + x[:blende] * np.sin(t)
        return y / np.abs(y).max() * 0.7
    h = huelle(x, 10)
    i = max(0, int(np.argmax(h > h.max() * 0.1)) - RATE // 250)
    y = x[i:i + k].copy()
    y = np.pad(y, (0, k - len(y)))
    e = int(k * 0.3)
    y[-e:] *= np.linspace(1, 0, e) ** 1.5
    y[:24] *= np.linspace(0, 1, 24)
    return y / np.abs(y).max() * 0.9


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("text", nargs="+", help="Beschreibung auf Englisch, mehrere möglich")
    p.add_argument("--name", required=True)
    p.add_argument("--sekunden", type=float, default=5, help="erzeugte Länge, höchstens 30")
    p.add_argument("--behalten", type=float, default=2, help="Länge des fertigen Sounds")
    p.add_argument("--fassungen", type=int, default=3, help="je Beschreibung")
    p.add_argument("--tief", type=float, default=45, help="Tiefbass unterhalb dieser Frequenz (Hz) entfernen")
    p.add_argument("--cfg", type=float, default=CFG)
    p.add_argument("--seed", type=int, default=1)
    p.add_argument("--schleife", action="store_true")
    p.add_argument("--takt", type=float, default=0, help="Schussabstand in s, gibt auf der Hörprobe-Seite den Knopf Dauerfeuer")
    p.add_argument("--vergleich", type=Path, help="vorhandene WAV zum Vergleich auf der Seite")
    p.add_argument("--ziel", type=Path, default=Path("proben"))
    a = p.parse_args()
    if Path(a.name).name != a.name or not 0 < a.sekunden <= 30:
        p.error("--name ohne Pfad, --sekunden zwischen 0 und 30")
    if a.behalten < 0.05 or (a.schleife and a.sekunden < a.behalten + 1.5):
        p.error("--behalten mindestens 0.05; bei --schleife muss --sekunden 1,5 s länger sein als --behalten")
    ziel = a.ziel.resolve()
    (ziel / "roh").mkdir(parents=True, exist_ok=True)
    varianten = [dict(name="Bisher", datei=str(a.vergleich.resolve()))] if a.vergleich else []
    erzeuge, nr = lade_modell(), 0
    for text in a.text:
        for i in range(a.fassungen):
            nr += 1
            start = time.time()
            x = erzeuge(text, a.sekunden, a.seed + i, a.cfg)
            spitze = np.abs(x).max()
            if spitze < 0.01:
                print(f"{a.name} {nr}: stumm, ausgelassen", flush=True)
                continue
            schreibe(ziel / "roh" / f"{a.name}_{nr}.wav", x / spitze * 0.95, 2 * RATE)
            schreibe(ziel / f"{a.name}_{nr}.wav", fertig(x, a.behalten, a.tief, a.schleife), RATE)
            varianten.append(dict(name=f"Neu {nr}", datei=str(ziel / f"{a.name}_{nr}.wav")))
            print(f"{a.name} {nr}: {time.time() - start:.0f} s, übersteuert {(np.abs(x) > 0.95).mean() * 100:.2f} %", flush=True)
    datei = ziel / "liste.json"
    liste = [e for e in json.loads(datei.read_text(encoding="utf-8")) if e["id"] != a.name] if datei.exists() else []
    eintrag = dict(id=a.name, name=a.name, info=" / ".join(a.text), schleife=a.schleife, brauch=1, varianten=varianten)
    if a.takt:
        eintrag["takt"] = a.takt
    datei.write_text(json.dumps(liste + [eintrag], ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"Anhören: {sys.executable} {Path(__file__).with_name('hoerprobe.py')} {ziel}")


if __name__ == "__main__":
    main()
