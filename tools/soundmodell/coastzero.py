#!/usr/bin/env python3
"""Die noch offenen Soundeffekte von Coast Zero. Was fehlt und warum, steht in STAND.md.

  coastzero.py stand       zeigt, was noch erzeugt werden muss
  coastzero.py erzeugen    erzeugt fehlende Rohfassungen in arbeit/roh (jederzeit abbrechen, geht später weiter)
  coastzero.py seite       schneidet alles zu und füllt die Hörprobe-Seite, danach: hoerprobe.py tools/soundmodell/arbeit
Aufruf mit dem Python aus ~/KI/moss-soundeffect/venv.
"""
import json, re, sys, time
from pathlib import Path
import numpy as np
import soundfile as sf
import erzeugen as e

HIER = Path(__file__).resolve().parent
ARBEIT, SPIEL = HIER / "arbeit", HIER.parent.parent / "client" / "sounds"
R = e.RATE
# Rohfassungen: Name: (Sekunden, Fassungen je Text, Texte)
ROH = {
    "smoke": (5, 2, ["A smoke grenade hisses loudly as gas streams out.", "Pressurized gas escapes from a canister with a steady hiss that slowly fades."]),
    "zap": (3, 2, ["A defibrillator discharges with a short electric zap and a thump.", "A short strong electric shock, buzzing spark and a dull thump."]),
    "land": (3, 2, ["A person jumps down and lands on dirt with both boots, heavy thud and rustling gear.", "A heavy body lands on soft ground with a dull thump."]),
    "plunge": (4, 2, ["A person jumps into deep water, one big splash followed by bubbles.", "A diver plunges into a lake with a loud splash."]),
    "weld": (8, 3, ["Electric arc welding, steady crackling and sizzling of sparks in a workshop."]),
    "boat": (8, 3, ["A motorboat with a diesel engine drives at constant speed, water rushes along the hull."]),
    "heli": (8, 3, ["A military helicopter hovers nearby, steady chopping of the rotor blades and turbine whine."]),
    "plane": (8, 3, ["The steady loud drone of an old propeller fighter plane engine flying at full power."]),
    # Schritte als ganze Gehaufnahme, `tritte` schneidet einzelne heraus
    "concrete": (8, 3, ["A soldier walks slowly on a concrete floor in heavy boots, clear separate footsteps, close."]),
    "grass": (8, 3, ["A person walks slowly through short grass in heavy boots, soft swishing separate footsteps, close."]),
    "dirt": (8, 3, ["A person walks slowly on a dry dirt path in heavy boots, dull separate footsteps, close."]),
    "step": (8, 3, ["A person walks slowly on dry sand in heavy boots, soft gritty separate footsteps, close."]),
    "gravel": (8, 3, ["A person walks slowly on gravel in heavy boots, crunching separate footsteps, close."]),
    "wood": (8, 3, ["A person walks slowly over thick wooden planks in heavy boots, hollow knocking separate footsteps, close."]),
    "snow": (8, 3, ["A person walks slowly through packed snow in heavy boots, creaking crunching separate footsteps, close."]),
    "metal": (8, 3, ["A person walks slowly on a steel grating in heavy boots, dull metallic clanking separate footsteps, close."]),
    "puddle": (8, 3, ["A person walks slowly through shallow puddles in boots, small wet splashing separate footsteps, close."]),
    "splash": (8, 3, ["A person wades slowly through knee-deep water, separate splashing steps, close."]),
    "swim": (10, 3, ["A person swims calmly in a lake, slow separate arm strokes with gentle splashing, close."]),
    # Zweiter Versuch nach den Kommentaren
    "launch2": (4, 4, ["A firework rocket launches with a sharp ignition and a loud hissing whoosh as it flies away into the distance."]),
    "reload2": (4, 2, ["A rifle is reloaded: the magazine slides in with a click, then the charging handle is pulled back and snaps forward.", "The bolt of an assault rifle is pulled back and released with a loud metallic clack after a magazine is inserted."]),
    "pistolreload": (3, 2, ["A pistol is reloaded, a small magazine slides in with a click and the slide snaps forward.", "The slide of a handgun is racked after a fresh magazine clicks in, close up."]),
    # Bausteine, die `MISCHUNG` zusammensetzt
    "schrott": (5, 4, ["Heavy metal parts and scrap crash down and clatter onto the ground after an accident."]),
    "geroell": (5, 4, ["Stones, bricks and rubble tumble down a slope and slowly settle."]),
    "aufbruch": (3, 4, ["Thick concrete cracks and breaks apart with a deep crunching snap."]),
    "aufprall": (4, 4, ["A massive concrete slab crashes onto the ground with a deep heavy thud and scattering debris."]),
    "aeste": (3, 4, ["Large wooden branches crack and splinter loudly."]),
    "stamm": (4, 4, ["A heavy log falls onto the forest floor with a deep thud and rustling leaves."]),
    "stift": (2, 4, ["The metal safety pin is pulled out of a hand grenade, a small crisp metallic click and ring."]),
}
# Sound: Bausteine (Rohfassung, Beginn in s, Pegel, Länge in s). "name:2" = immer Fassung 2, sonst je Variante die nächste.
MISCHUNG = {
    "wreck": [("wreck", 0, 1, 2.4), ("schrott", .35, .7, 3.0)],
    "wall": [("wall:2", 0, 1, 2.6), ("geroell", .25, .8, 2.6)],
    "collapse": [("aufbruch", 0, .9, 1.2), ("collapse:4", .3, .8, 3.2), ("aufprall", 1.5, 1, 2.6)],
    "tree": [("aeste", 0, .9, 1.4), ("stamm", 1.2, 1, 2.2)],
    "throw": [("stift", 0, .6, .5), ("throw", .4, .8, .7)],
}
# Spielsound, Name auf der Seite, Rohfassung, Länge, Tiefbassgrenze in Hz
EINZELN = [("smoke", "Rauchgranate", "smoke", 3.0, 120), ("zap", "Defibrillator", "zap", .9, 70), ("land", "Landung nach Sprung", "land", .6, 50), ("plunge", "Sprung ins Wasser", "plunge", 1.8, 60),
           ("launch", "Raketenwerfer, 2. Versuch", "launch2", 1.6, 50), ("reload", "Gewehr nachladen mit Verschluss", "reload2", 1.7, 120), ("reload", "Pistole nachladen", "pistolreload", 1.2, 120)]
SCHLEIFEN = [("weld", "Schweißen", 120), ("boat", "Boot", 35), ("heli", "Hubschrauber", 30), ("plane", "Flugzeug", 40)]
MISCHNAMEN = {"wreck": "Fahrzeug explodiert, mit Trümmern", "wall": "Wand stürzt ein, mehr Trümmer", "collapse": "Gebäude stürzt ein: Aufbrechen, Fall, Aufschlag", "tree": "Baum: Äste brechen, Stamm fällt", "throw": "Granate: Stift und Wurf"}
# Schritte: Name auf der Seite, wie viele im Spiel abwechseln
SCHRITTE = {"concrete": ("Schritte auf Beton", 3), "grass": ("Schritte auf Gras", 3), "dirt": ("Schritte auf Erde", 3), "step": ("Schritte auf Sand", 4), "gravel": ("Schritte auf Kies", 3), "wood": ("Schritte auf Holz", 3),
            "snow": ("Schritte auf Schnee", 3), "metal": ("Schritte auf Metall", 3), "puddle": ("Schritte in Pfützen", 3), "splash": ("Waten im Wasser", 2), "swim": ("Schwimmen", 3)}


def roh(name: str) -> list[Path]:
    return sorted(p for p in (ARBEIT / "roh").glob(f"{name}_*.flac") if re.fullmatch(rf"{name}_\d+", p.stem))


def fehlt() -> list[tuple[str, int, str, float, int]]:
    out = []
    for name, (sek, je, texte) in ROH.items():
        for t, text in enumerate(texte):
            out += [(name, t * je + i + 1, text, sek, 80 + i) for i in range(je) if not (ARBEIT / "roh" / f"{name}_{t * je + i + 1}.flac").exists()]
    return out


def laut(x: np.ndarray) -> float:
    return float(e.huelle(x, 50).max())


def begrenze(x: np.ndarray) -> np.ndarray:
    return np.where(np.abs(x) > .7, np.sign(x) * (.7 + .25 * np.tanh((np.abs(x) - .7) / .25)), x)


def spiel(name: str) -> np.ndarray:
    return sf.read(SPIEL / f"{name}.wav")[0]


def lies(p: Path) -> np.ndarray:
    x, rate = sf.read(p)
    assert rate == 2 * R, p
    return x


def tritte(name: str, p: Path, zahl: int) -> list[np.ndarray]:
    """Die gleichmäßigsten einzelnen Tritte (oder Schwimmzüge) einer Aufnahme."""
    wasser = name in ("splash", "swim")
    x = e.fertig(lies(p), 7.5 if name != "swim" else 9.5, 60 if wasser else 80, False)
    k = int({"swim": .95, "splash": .5, "puddle": .45, "metal": .45}.get(name, .36) * R)
    h, abstand, gipfel = e.huelle(x, 60 if wasser else 25), int((.6 if wasser else .3) * R), []
    for i in np.argsort(-h):
        if h[i] < h.max() * .2 or len(gipfel) >= 12:
            break
        if i + k < len(x) and all(abs(i - j) > abstand for j in gipfel):
            gipfel.append(int(i))
    teile = []
    for g in gipfel:
        i = g
        while i > max(0, g - int((.25 if wasser else .07) * R)) and h[i] > h[g] * .15:
            i -= 1
        y, v, a = x[i:i + k].copy(), int(.02 * R) if wasser else 48, int(k * .45)
        y[:v] *= np.linspace(0, 1, v)
        y[-a:] *= np.linspace(1, 0, a) ** 1.5
        teile.append((h[g], y))
    if len(teile) < 2:
        return []
    mitte = np.median([t[0] for t in teile])
    teile.sort(key=lambda t: abs(np.log(t[0] / mitte)))
    soll = np.mean([laut(spiel(f"{name}{i + 1}")) for i in range(zahl)])
    return [begrenze(y * soll / laut(y)) for _, y in teile[:zahl]]


def reihe(teile: list[np.ndarray], name: str) -> np.ndarray:
    """Schritte im Lauftempo des Spiels (1,65 m bei 5 m/s) hintereinander."""
    takt, n = int((1.2 if name == "swim" else .33) * R), 6 if name == "swim" else 8
    out = np.zeros(takt * n + R)
    for i in range(n):
        t = teile[i % len(teile)]
        out[i * takt:i * takt + len(t)] += t
    return out


def seite() -> None:
    ziel, liste = ARBEIT / "fertig", []
    ziel.mkdir(parents=True, exist_ok=True)

    def eintrag(kennung: str, name: str, alt: Path, toene: list[np.ndarray], info: str = "", schleife: bool = False) -> None:
        if not toene:
            return
        varianten = [dict(name="Jetzt im Spiel", datei=str(alt))]
        for i, y in enumerate(toene, 1):
            e.schreibe(ziel / f"{kennung}_{i}.wav", y, R)
            varianten.append(dict(name=f"Neu {i}", datei=str(ziel / f"{kennung}_{i}.wav")))
        liste.append(dict(id=kennung + "_w", name=name, info=info, schleife=schleife, brauch=1, varianten=varianten))

    for sound, name, quelle, lang, tief in EINZELN:
        soll = laut(spiel(sound))
        toene = [e.fertig(lies(p), lang, tief, False) for p in roh(quelle)]
        eintrag(quelle, name, SPIEL / f"{sound}.wav", [begrenze(y * soll / laut(y)) for y in toene])
    for sound, bausteine in MISCHUNG.items():
        vorrat = [[ARBEIT / "roh" / f"{q.replace(':', '_')}.flac"] if ":" in q else roh(q) for q, *_ in bausteine]
        leer = [q for v, (q, *_) in zip(vorrat, bausteine) if not (v and v[0].exists())]
        if leer:
            print(f"{MISCHNAMEN[sound]}: ausgelassen, es fehlt {', '.join(leer)} in arbeit/roh")
            continue
        soll, toene = laut(spiel(sound)), []
        for i in range(max(map(len, vorrat))):
            mix = np.zeros(int(max(t + l for _, t, _, l in bausteine) * R) + 1)
            for v, (_, start, pegel, lang) in zip(vorrat, bausteine):
                y = e.fertig(lies(v[i % len(v)]), lang, 40, False)
                s = int(start * R)
                mix[s:s + len(y)] += y * pegel / laut(y)
            toene.append(begrenze(mix * soll / laut(mix)))
        eintrag(sound, MISCHNAMEN[sound], SPIEL / f"{sound}.wav", toene, "Aus mehreren Aufnahmen gemischt")
    for sound, name, tief in SCHLEIFEN:
        alt = spiel(sound)
        toene = [e.fertig(lies(p), 4, tief, True) for p in roh(sound)]
        eintrag(sound, name, SPIEL / f"{sound}.wav", [begrenze(y * np.sqrt((alt ** 2).mean() / (y ** 2).mean())) for y in toene], "Läuft in Schleife", True)
    for sound, (name, zahl) in SCHRITTE.items():
        e.schreibe(ziel / f"alt_{sound}.wav", reihe([spiel(f"{sound}{i + 1}") for i in range(zahl)], sound), R)
        reihen = []
        for p in roh(sound):
            teile = tritte(sound, p, zahl)
            if teile:
                reihen.append(reihe(teile, sound))
                for i, t in enumerate(teile, 1):  # einzeln für das Spiel: tritt_<sound>_<Neu-Nummer>_<i>.wav
                    e.schreibe(ziel / f"tritt_{sound}_{len(reihen)}_{i}.wav", t, R)
        eintrag(sound, name, ziel / f"alt_{sound}.wav", reihen, "Mehrere hintereinander im Tempo des Spiels")
    (ARBEIT / "liste.json").write_text(json.dumps(liste, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"{len(liste)} Sounds auf der Seite. Starten: {sys.executable} {HIER / 'hoerprobe.py'} {ARBEIT}")


def main() -> None:
    befehl = sys.argv[1] if len(sys.argv) == 2 else ""
    if befehl == "stand":
        offen = fehlt()
        for n in dict.fromkeys(o[0] for o in offen):
            print(f"{n}: {sum(o[0] == n for o in offen)} fehlen")
        print(f"zusammen {len(offen)} Fassungen, rund {len(offen) * 25 // 60 + 1} Minuten auf einer RX 9070")
    elif befehl == "erzeugen":
        offen = fehlt()
        if offen:
            (ARBEIT / "roh").mkdir(parents=True, exist_ok=True)
            modell = e.lade_modell()
        for n, nr, text, sek, seed in offen:
            start = time.time()
            x = modell(text, sek, seed, e.CFG)
            ziel = ARBEIT / "roh" / f"{n}_{nr}.flac"
            teil = ziel.with_suffix(".neu")
            sf.write(teil, x / max(np.abs(x).max(), 1e-6) * .95, 2 * R, format="FLAC", subtype="PCM_16")
            teil.replace(ziel)
            print(f"{n} {nr}: {time.time() - start:.0f} s", flush=True)
    elif befehl == "seite":
        seite()
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
