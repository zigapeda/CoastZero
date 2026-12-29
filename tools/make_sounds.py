#!/usr/bin/env python3
"""Erzeugt die Spielsounds in client/sounds mit ElevenLabs (Text zu Soundeffekt).

Aufruf:  python tools/make_sounds.py [--force] [NAME ...]
Ohne Namen entstehen nur fehlende Sounds; --force erzeugt die genannten neu.
Jede Erzeugung kostet Credits. Der Schlüssel steht in .env (ELEVENLABS_API_KEY=...),
ersatzweise in der gleichnamigen Umgebungsvariable. Benötigt numpy.
"""
import io
import json
import os
import sys
import urllib.error
import urllib.request
import wave
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "client" / "sounds"
RATE = 24000
URL = f"https://api.elevenlabs.io/v1/sound-generation?output_format=wav_{RATE}"

GUN = "Single {}, one shot only, outdoors, close perspective, dry and punchy, very short tail, no music"
STEP = "One single footstep of a military boot on dry sandy soil, close, dry, no ambience, {}"
# Schritte je Untergrund: SURFACES in client/scripts/sound.gd
WALK = "One single footstep of a military boot {}, close, dry recording, no ambience, no music, {}"
GROUNDS = {
    "grass": "on short grass, soft swish of blades with a dull thud",
    "dirt": "on firm packed earth, dull low thud with a little grit",
    "concrete": "on hard concrete, clear firm heel tap with rubber sole",
    "gravel": "on loose gravel and broken stone, crunchy",
    "wood": "on thick wooden planks, hollow knock",
    "snow": "on packed snow, creaking crunch",
}
# Mit dem Satz oben klang Metall wie Beton und die Pfütze jedes Mal anders, darum eigene Beschreibungen.
STEEL = "Single footstep on a hollow metal catwalk, bright metallic clang with a short ringing tail, close, dry, no music"
PUDDLE = "Single footstep splashing in a shallow puddle, wet splash with water droplets, close, no ambience, no music"
TAKES = ["medium weight", "slightly softer", "firm heel, a little heavier"]
SWIM = "One single swimming arm stroke at the water surface, {}, close, calm open water, no voice, no music"
LOOP = "Steady continuous {}, constant speed, close exterior perspective, no start or stop, no music, no voices"
# Name: (Beschreibung, erzeugte Sekunden, behaltene Sekunden, Art)
SOUNDS = {
    "step1": (STEP.format("medium weight"), 0.6, 0.3, "shot"),
    "step2": (STEP.format("slightly gritty"), 0.6, 0.3, "shot"),
    "step3": (STEP.format("soft"), 0.6, 0.3, "shot"),
    "step4": (STEP.format("firm heel"), 0.6, 0.3, "shot"),
    "splash1": ("One single footstep wading through shallow water, close, short splash", 0.8, 0.5, "shot"),
    "splash2": ("One quick boot step into knee-deep water, close, short splash", 0.8, 0.5, "shot"),
    "land": ("Soldier with gear landing on dirt after a small jump, short heavy thud with cloth rustle", 0.8, 0.5, "shot"),
    "rifle": (GUN.format("assault rifle gunshot, 5.56 mm"), 1.0, 0.7, "shot"),
    "sniper": (GUN.format("powerful bolt-action sniper rifle gunshot, .308 caliber, loud crack"), 1.6, 1.4, "shot"),
    "smg": (GUN.format("9 mm submachine gun shot, light and snappy"), 0.8, 0.5, "shot"),
    "carbine": (GUN.format("short carbine rifle gunshot, mid caliber"), 1.0, 0.6, "shot"),
    "pistol": (GUN.format("9 mm pistol gunshot"), 0.8, 0.6, "shot"),
    "mg": (GUN.format("heavy vehicle-mounted machine gun shot, deep and mechanical"), 0.8, 0.5, "shot"),
    "cannon": ("Single tank main gun firing, massive deep boom with pressure wave, outdoors, one shot, no music", 2.2, 2.0, "shot"),
    "flak": (GUN.format("40 mm anti-aircraft autocannon shot, hard metallic crack with deep punch and heavy recoil clank"), 1.0, 0.7, "shot"),
    "flakburst": ("Single anti-aircraft flak shell bursting high in the air, short dull airburst crack, distant, no debris, no music", 1.2, 0.9, "shot"),
    "reload": ("Reloading an assault rifle: magazine out, new magazine in, bolt released, close, dry, no gunshot", 1.6, 1.5, "shot"),
    "blast1": ("Single grenade explosion outdoors, deep punch with falling debris, no music", 2.2, 2.0, "shot"),
    "blast2": ("Single high explosive blast nearby, sharp crack and low rumble, dirt raining down, no music", 2.2, 2.0, "shot"),
    "wreck": ("Armored vehicle blowing up, one huge fuel explosion with deep boom, tearing metal and heavy debris clattering down, outdoors, no music", 3.5, 3.3, "shot"),
    "wall": ("Brick wall collapsing after an explosion, heavy chunks of masonry and rubble crashing down, debris settling, outdoors, no music", 2.6, 2.2, "shot"),
    "collapse": ("Small concrete building collapsing, roof crashing down with a deep rumble, heavy debris and dust settling, outdoors, no music, no voices", 4.5, 3.8, "shot"),
    "tree": ("Tree trunk snapping with a loud wooden crack, then falling and crashing onto the ground with rustling branches, outdoors, no music", 2.6, 2.4, "shot"),
    "launch": ("Single shoulder-fired rocket launcher firing, whoosh and ignition blast, close", 1.4, 1.2, "shot"),
    "throw": ("Grenade pin pulled, then a quick arm throw whoosh with cloth, close, no explosion", 0.8, 0.7, "shot"),
    "place": ("Small metal military device set down on dirt with a short click, close", 0.7, 0.6, "shot"),
    "smoke": ("Smoke grenade hissing as it releases thick smoke, steady gas hiss fading out", 3.0, 3.0, "shot"),
    "zap": ("Defibrillator discharge, short electric zap with a thump, no voice", 0.9, 0.8, "shot"),
    "weld": (LOOP.format("electric arc welding crackle and sizzling sparks"), 3.0, 2.2, "loop"),
    "tank": (LOOP.format("heavy tank diesel engine rumble with metal tracks clanking while driving"), 5.0, 4.0, "loop"),
    "boat": (LOOP.format("landing craft diesel motor with water rushing along the hull"), 5.0, 4.0, "loop"),
    "heli": (LOOP.format("military transport helicopter rotor chop and turbine"), 5.0, 4.0, "loop"),
    "plane": (LOOP.format("vintage propeller fighter plane engine drone at full power"), 5.0, 4.0, "loop"),
    "swim1": (SWIM.format("water pushed aside and gentle splashing"), 1.2, 0.9, "shot"),
    "swim2": (SWIM.format("softer, with trickling water"), 1.2, 0.9, "shot"),
    "swim3": (SWIM.format("stronger pull with a short gurgle"), 1.2, 0.9, "shot"),
    "plunge": ("One person jumping into deep water, single full body splash with bubbles, close, no voice, no music", 2.0, 1.6, "shot"),
}
for _ground, _text in GROUNDS.items():
    for _n, _take in enumerate(TAKES, 1):
        SOUNDS[f"{_ground}{_n}"] = (WALK.format(_text, _take), 0.7, 0.35, "shot")
for _n in (1, 2, 3):
    SOUNDS[f"metal{_n}"] = (STEEL, 1.0, 0.5, "shot")
    SOUNDS[f"puddle{_n}"] = (PUDDLE, 1.0, 0.5, "shot")


def api_key() -> str:
    env = ROOT / ".env"
    if env.exists():
        for line in env.read_text(encoding="utf-8-sig").splitlines():
            name, _, value = line.partition("=")
            value = value.strip().strip("\"'")
            if name.strip() == "ELEVENLABS_API_KEY" and value:
                return value
    key = os.environ.get("ELEVENLABS_API_KEY", "")
    if not key:
        sys.exit("Kein Schlüssel: ELEVENLABS_API_KEY in .env eintragen.")
    return key


def generate(key: str, text: str, seconds: float) -> np.ndarray:
    body = {"text": text, "duration_seconds": seconds, "prompt_influence": 0.6, "model_id": "eleven_text_to_sound_v3"}
    request = urllib.request.Request(URL, json.dumps(body).encode(), {"xi-api-key": key, "Content-Type": "application/json"})
    try:
        raw = urllib.request.urlopen(request, timeout=120).read()
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"HTTP {e.code}: {e.read()[:300].decode(errors='replace')}") from None
    with wave.open(io.BytesIO(raw)) as w:
        assert w.getsampwidth() == 2 and w.getframerate() == RATE
        data = np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(np.float64) / 32768
        return data.reshape(-1, w.getnchannels()).mean(axis=1)


def shape(x: np.ndarray, keep: float, kind: str) -> np.ndarray:
    n = int(keep * RATE)
    x = x - x.mean()
    if kind == "loop":
        # Das Ende in den Anfang blenden, damit die Schleife ohne Knacks läuft.
        fade = min(int(0.5 * RATE), len(x) - n)
        x = x[-(n + fade):]
        t = np.linspace(0, np.pi / 2, fade)
        out = x[fade:].copy()
        out[-fade:] = out[-fade:] * np.cos(t) + x[:fade] * np.sin(t)
        return out / max(np.abs(out).max(), 1e-6) * 0.7
    # Stille davor abschneiden, sonst kommt der Ton zu spät.
    loud = np.abs(x) > np.abs(x).max() * 0.06
    start = max(0, int(np.argmax(loud)) - int(0.002 * RATE))
    x = x[start:start + n].copy()
    fade = min(len(x) // 3, int(0.15 * RATE))
    x[-fade:] *= np.linspace(1, 0, fade) ** 2
    x[:24] *= np.linspace(0, 1, 24)
    return x / max(np.abs(x).max(), 1e-6) * 0.9


def even(x: np.ndarray) -> np.ndarray:
    """Alle Schritte gleich laut wie die auf Sand (lautestes Zwanzigstel bei -14 dB), Spitzen weich begrenzt."""
    n = RATE // 20
    for _ in range(4):
        loud = np.sqrt(np.convolve(x * x, np.ones(n) / n, "same").max())
        x = 0.95 * np.tanh(x * 10 ** (-14 / 20) / max(loud, 1e-6) / 0.95)
    return x


def soften(x: np.ndarray, top: float) -> np.ndarray:
    """Höhen oberhalb von `top` Hz sanft wegnehmen."""
    f = np.fft.rfftfreq(len(x), 1 / RATE)
    return np.fft.irfft(np.fft.rfft(x) / (1 + (f / top) ** 4), len(x))


def deck(x: np.ndarray, name: str) -> np.ndarray:
    """Stahldeck: schwerer Stiefeltritt, dahinter leise der tiefer gestimmte Klang. Allein klingt der nach Stöckelschuhen."""
    with wave.open(str(OUT / f"dirt{name[-1]}.wav")) as w:
        boot = soften(np.frombuffer(w.readframes(w.getnframes()), "<i2") / 32768, 1600)
    ring = soften(np.interp(np.arange(len(x)) * 0.85, np.arange(len(x)), x), 2000)
    ring *= np.minimum(1, np.arange(len(x)) / (0.03 * RATE))  # ohne den spitzen Anschlag
    ring *= np.linspace(1, 0, len(x)) ** 1.5
    x = 0.8 * even(ring)
    x[:len(boot)] += even(boot)[:len(x)]
    return even(x)


def tread(x: np.ndarray, name: str) -> np.ndarray:
    """Unter den Spritzer einer Pfütze einen leisen Tritt auf Beton legen, sonst zischt nur Wasser."""
    with wave.open(str(OUT / f"concrete{name[-1]}.wav")) as w:
        boot = np.frombuffer(w.readframes(w.getnframes()), "<i2") / 32768
    x = even(x)
    x[:len(boot)] += 0.55 * boot[:len(x)]
    return even(x)


def make(key: str, name: str) -> str:
    text, seconds, keep, kind = SOUNDS[name]
    x = shape(generate(key, text, seconds), keep, kind)
    if name[:-1] == "puddle":
        x = tread(x, name)
    elif name[:-1] == "metal":
        x = deck(x, name)
    elif name[:-1] in GROUNDS or name[:-1] == "swim":
        x = even(x)
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((x * 32767).astype("<i2").tobytes())
    return f"{name}: {len(x) / RATE:.2f} s"


def main() -> None:
    args = sys.argv[1:]
    names = [a for a in args if a != "--force"]
    unknown = set(names) - set(SOUNDS)
    if unknown or ("--force" in args and not names):
        sys.exit(f"Unbekannt: {sorted(unknown)}" if unknown else "--force braucht Namen.")
    OUT.mkdir(exist_ok=True)
    todo = names if "--force" in args else [n for n in names or SOUNDS if not (OUT / f"{n}.wav").exists()]
    key = api_key() if todo else ""
    failed = 0
    # Metall und Pfütze mischen Schritte auf Erde und Beton ein, die müssen vorher fertig sein.
    mixed = [n for n in todo if n[:-1] in ("metal", "puddle")]
    with ThreadPoolExecutor(3) as pool:
        for batch in ([n for n in todo if n not in mixed], mixed):
            for name, job in [(n, pool.submit(make, key, n)) for n in batch]:
                try:
                    print(job.result())
                except Exception as e:
                    failed += 1
                    print(f"{name}: FEHLER {e}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
