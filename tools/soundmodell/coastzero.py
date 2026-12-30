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
    "smoke2": (5, 2, ["A smoke bomb burns and pours out thick smoke with a deep rushing, fizzing hiss, outdoors.", "A burning signal flare sputters and hisses with a low rushing roar.", "Steam rushes out of a broken pipe with a full, breathy, low hiss."]),
    "heli2": (8, 3, ["An old Huey helicopter flies slowly overhead, loud distinct rotor blade slaps, wop wop wop, over a turbine.", "Loud rhythmic chopping of helicopter rotor blades, every single blade beat clearly audible."]),
    "plane2": (8, 3, ["A World War II fighter plane with a big piston engine and propeller flies at a steady speed, deep throaty buzzing drone.", "The growling radial engine of a vintage propeller airplane runs steadily, close to the cockpit."]),
    "sand": (8, 3, ["Quiet, soft, muffled footsteps on fine dry beach sand, each step a gentle dull shuffle.", "Someone walks barefoot over a soft sandy beach, very faint padded footsteps sinking into fine sand."]),
    "pistol4": (3, 3, ["A 9mm handgun fires one single loud shot outdoors, a sharp bright crack with a short echo.", "One gunshot from a semi-automatic pistol at an outdoor shooting range, a hard snappy bang that rings out briefly."]),
    "naval2": (6, 3, ["A battleship fires its huge naval gun at sea, one tremendous thunderous blast, the echo rolls far across the water.", "A heavy artillery cannon fires one shot, a violent cracking boom with a deep shockwave that rumbles away in the distance."]),
    # Bausteine, die `MISCHUNG` zusammensetzt
    "abschuss": (3, 3, ["A bazooka fires, one deep hollow thump from the launch tube with a powerful blast of air, outdoors."]),
    "rakete": (4, 3, ["A military rocket flies away, a deep roaring jet whoosh that quickly fades into the distance."]),
    "laden": (3, 4, ["A defibrillator charges up with a rising high-pitched electronic whine."]),
    "schock": (2, 4, ["A defibrillator delivers one short electric shock, a hard thump with a brief electric snap."]),
    "klatsch": (3, 4, ["A heavy body slaps flat onto the water surface with one loud hard smack and splash."]),
    "einschlag": (4, 2, ["A shell smashes into a building and the wall bursts open, a deep heavy boom with tearing masonry.", "A large concrete building starts to give way, a deep low rumbling groan and massive structural cracking."]),
    "stammbruch": (5, 2, ["A thick tree trunk slowly gives way, deep creaking and groaning wood, then it snaps with a loud crack.", "A huge old tree trunk splits and breaks with a long deep tearing of wood fibers."]),
    "baumfall": (8, 4, ["A tall tree is felled in a forest, the trunk cracks and creaks, the tree topples through the branches and crashes heavily onto the ground."]),
    "splint": (2, 2, ["A thin metal cotter pin with a ring slides out of a grenade fuse with a short scraping metal sound and a tiny ring.", "A small steel ring is yanked and a metal pin pops out, followed by the bright ping of a spring lever."]),
    "schrott": (5, 4, ["Heavy metal parts and scrap crash down and clatter onto the ground after an accident."]),
    "geroell": (5, 4, ["Stones, bricks and rubble tumble down a slope and slowly settle."]),
    "aufbruch": (3, 4, ["Thick concrete cracks and breaks apart with a deep crunching snap."]),
    "aufprall": (4, 4, ["A massive concrete slab crashes onto the ground with a deep heavy thud and scattering debris."]),
    "aeste": (3, 4, ["Large wooden branches crack and splinter loudly."]),
    "stamm": (4, 4, ["A heavy log falls onto the forest floor with a deep thud and rustling leaves."]),
    # Ersatz für `land.wav`, die letzte Aufnahme von ElevenLabs
    "getroffen": (2, 2, ["A bullet hits a soldier's armor vest with one short dull heavy thud, close up.", "One hard punch lands on a thick padded jacket, a short muffled thump, close up.",
                         "One hard slap of a heavy sandbag against leather, short dull thwack, close up."]),
    "munition": (3, 3, ["A hand grabs rifle magazines out of a metal ammunition box, brass cartridges rattle briefly, close up.", "A soldier stuffs a handful of brass bullets and a magazine into a cloth pouch, short metallic jingle and fabric rustle, close up."]),
    "munition2": (4, 3, ["A hand digs into a wooden crate full of heavy rifle cartridges, the big brass rounds clunk and rattle dully against each other, close up.",
                         "A soldier reaches into a steel ammo can, scoops up a handful of heavy cartridges with a dull metallic rattle and drops them into a canvas pouch, close up."]),
    "ausraeumen": (5, 2, ["A soldier rummages inside a steel supply locker and keeps taking out gear, items shift on the metal shelf, pouches rustle, dull clunks, close up.",
                          "Hands take several loaded magazines out of a metal cabinet one after another and stuff them into canvas pouches, continuous handling, dull clacks and fabric rustle, close up.",
                          "Someone quickly packs equipment from a metal shelf into a backpack, heavy objects bump softly, straps and cloth rustle, close up.",
                          "Rummaging through a wooden box full of mixed metal gear and small boxes, steady busy handling with soft knocks and rattles, close up."]),
    "stift": (2, 4, ["The metal safety pin is pulled out of a hand grenade, a small crisp metallic click and ring."]),
}
# Sound: Bausteine (Rohfassung, Beginn in s, Pegel, Länge in s). "name:2" = immer Fassung 2, sonst je Variante die nächste.
MISCHUNG: dict[str, list] = {}
# Spielsound, Name auf der Seite, Rohfassung, Länge, Tiefbassgrenze in Hz
EINZELN: list[tuple] = []
MISCHNAMEN = {"collapse": "Gebäude stürzt ein: Einschlag, Fall, Aufschlag", "tree": "Baum: Stamm bricht, Äste splittern, Aufschlag", "throw": "Granate: neuer Stift und Wurf",
              "zap": "Defibrillator: Aufladen und Schock", "plunge": "Sprung ins Wasser, mehr Aufklatschen"}
# Motoren, die sich an den jetzigen anlehnen: Name, Rohfassungen, gesuchter Takt in Hz
MOTOREN: dict[str, tuple] = {}  # alle gewählt, gebaut mit `anlehnen`
# Schritte: Name auf der Seite, wie viele im Spiel abwechseln
# Landung nach einem Sprung je Untergrund: beide Stiefel der ausgewählten Schritte (gewaehlt/), darunter ein dumpfer Aufprall
LANDUNG: dict[str, str] = {}  # alle Böden gewählt
SCHRITTE: dict[str, tuple[str, int]] = {}  # alle gewählt
# Rohfassung, wenn sie anders heißt als der Sound im Spiel, und Pegel gegenüber dem jetzigen Sound
ROHNAME, LEISER = {"step": "sand"}, {"step": .5}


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
    soll *= LEISER.get(name, 1)
    return [begrenze(y * soll / laut(y)) for _, y in teile[:zahl]]


def reihe(teile: list[np.ndarray], name: str) -> np.ndarray:
    """Schritte im Lauftempo des Spiels (1,65 m bei 5 m/s) hintereinander."""
    takt, n = int((1.2 if name == "swim" else .33) * R), 6 if name == "swim" else 8
    out = np.zeros(takt * n + R)
    for i in range(n):
        t = teile[i % len(teile)]
        out[i * takt:i * takt + len(t)] += t
    return out


def band(x: np.ndarray, tief: float, hoch: float) -> np.ndarray:
    s, f = np.fft.rfft(x), np.fft.rfftfreq(len(x), 1 / R)
    return np.fft.irfft(s / np.sqrt(1 + (tief / np.maximum(f, 1e-3)) ** 8) / np.sqrt(1 + (f / hoch) ** 8), len(x))


def anlehnen(x: np.ndarray, alt: np.ndarray, takt: tuple[float, float], tiefe: float) -> np.ndarray:
    """Gibt einer Motoraufnahme Klangfarbe und Schlagrhythmus des jetzigen Sounds; die Schleife enthält ganze Schläge."""
    f, g = np.fft.rfftfreq(len(x), 1 / R), np.geomspace(30, 11000, 60)
    def farbe(y: np.ndarray) -> np.ndarray:
        s, q = np.abs(np.fft.rfft(y)) ** 2, np.fft.rfftfreq(len(y), 1 / R)
        return np.array([s[(q >= m / 1.15) & (q < m * 1.15)].mean() for m in g]) / len(y)
    db = np.clip(5 * np.log10(farbe(alt) / farbe(x)), -10, 10) * 2
    x = np.fft.irfft(np.fft.rfft(x) * 10 ** (np.interp(np.log(np.maximum(f, 1)), np.log(g), db) / 20), len(x))
    zeit, best = np.arange(len(alt)) / R, (0.0, takt[0])
    h = e.huelle(alt, 4)
    for hz in np.arange(*takt, .02):
        best = max(best, (abs((h * np.exp(-2j * np.pi * hz * zeit)).mean()), hz))
    schlaege, out = round(best[1] * len(x) / R), np.zeros(len(x))
    for lo, hi in ((20, 150), (150, 450), (450, 1500), (1500, 11500)):
        h, y = e.huelle(band(alt, lo, hi), 4), band(x, lo, hi)
        fach = (zeit * best[1] % 1 * 48).astype(int)
        form = np.array([h[fach == k].mean() for k in range(48)])
        form = np.maximum(1 + tiefe * (form / form.mean() - 1), .05)
        phase = np.arange(len(x)) * schlaege / len(x) % 1 * 48
        eigen = np.interp(np.arange(len(x)), np.arange(0, len(x), 2400), e.huelle(np.tile(y, 3), 200)[len(x):2 * len(x)][::2400])
        out += y / (eigen + 1e-6) * eigen.mean() * np.interp(phase, np.arange(49), np.append(form, form[0]))
    return out


def anschlag(name: str, sek: float, tief: float) -> np.ndarray:
    """Der erste Schlag eines schon gewählten Schusses, auf Spitze 1."""
    x = sf.read(HIER / "gewaehlt" / f"{name}.wav")[0]
    x = x[max(0, int(np.argmax(np.abs(x) > .3 * np.abs(x).max())) - 48):][:int(sek * R)]
    x = band(np.pad(x, (0, R // 10)), tief, 11500)[:len(x)] * np.linspace(1, 0, len(x)) ** 2
    return x / np.abs(x).max()


def dazu(x: np.ndarray, y: np.ndarray, start: float = 0) -> np.ndarray:
    out, s = x.copy(), int(start * R)
    out[s:s + len(y)] += y
    return out


def ton(sek: float, verlauf: list[tuple[float, float]], ab: float) -> np.ndarray:
    """Sinus, dessen Höhe (Zeit, Hz) folgt und mit `ab` Sekunden ausklingt."""
    t = np.arange(int(sek * R)) / R
    hz = np.interp(t, [v[0] for v in verlauf], [v[1] for v in verlauf])
    return np.sin(2 * np.pi * np.cumsum(hz) / R) * np.exp(-t / ab) * np.minimum(t / .002, 1)


def teil(name: str, sek: float, tief: float, hoch: float = 11500, tempo: float = 1) -> np.ndarray:
    """Eine Rohaufnahme ab ihrem Einsatz auf Pegel 1; `tempo` < 1 macht sie langsamer und tiefer, also größer."""
    x = e.fertig(lies(ARBEIT / "roh" / f"{name}.flac"), sek * tempo, 30, False)
    x = np.interp(np.arange(0, len(x) - 1, tempo), np.arange(len(x)), x)
    x = band(np.pad(x, (0, R // 10)), tief, hoch)[:len(x)]
    return x / laut(x)


def lege(sek: float, *teile: tuple[float, float, np.ndarray]) -> np.ndarray:
    """Teile (Beginn in s, Pegel, Ton) übereinander; die letzten 0,4 s blenden aus."""
    out = np.zeros(int(sek * R))
    for start, pegel, y in teile:
        s = int(start * R)
        y = y[:len(out) - s]
        out[s:s + len(y)] += pegel * y
    out[-int(.4 * R):] *= np.linspace(1, 0, int(.4 * R))
    return out


def schwelle(sek: float, tief: float, hoch: float, seed: int, form: float) -> np.ndarray:
    """Rauschen, das bis zum Ende anschwillt: Fallwind und Laub."""
    x = band(np.random.default_rng(seed).standard_normal(int(sek * R)), tief, hoch)
    return x / x.std() * .3 * np.linspace(0, 1, len(x)) ** form


def kreuzer() -> list[np.ndarray]:
    """Schiffsgeschütz: harter Knall, Druckwelle, dann ein Echo, das immer dumpfer über das Wasser wegrollt."""
    kern = [teil(p.stem, 3.2, 30) for p in roh("naval2")]
    kanone = sf.read(HIER / "gewaehlt" / "cannon.wav")[0]
    kern += [np.interp(np.arange(0, len(kanone) - 1, v), np.arange(len(kanone)), kanone) / laut(kanone) for v in (.62, .75)]
    out = []
    for i, k in enumerate(kern):
        k = dazu(k, anschlag(("cannon", "sniper")[i % 2], .12, 250) * .9)
        k = dazu(k, ton(.9, [(0, 70), (.15, 42), (.9, 28)], .3) * .8)
        echo = [(t, g, band(k, 30, f)) for t, g, f in ((.35, .32, 700), (.75, .24, 450), (1.25, .17, 320), (1.9, .11, 220))]
        y = lege(4.4, (0, 1, k), *echo)
        y[-R:] *= np.linspace(1, 0, R)
        out.append(begrenze(y * .95 / np.abs(y).max()))
    return out


def pistole() -> list[np.ndarray]:
    """Die bisherige Wahl heller und lauter, dazu neue Schüsse; alle für das Ohr so laut wie der Karabiner minus 2 dB."""
    def gehoert(x: np.ndarray) -> float:
        return laut(band(x, 500, 5000))
    wahl = sf.read(HIER / "gewaehlt" / "pistol.wav")[0]
    hell = wahl + 1.2 * band(wahl, 700, 3500)
    out = []
    for y in [hell] + [e.fertig(lies(p), .75, 70, False) for p in roh("pistol4")]:
        y = y * gehoert(spiel("carbine")) * .8 / gehoert(y)
        out.append(begrenze(y))
    return out


def nachformen(x: np.ndarray, alt: np.ndarray) -> np.ndarray:
    """Gibt einer kurzen Aufnahme Klangfarbe und Lautstärkeverlauf des jetzigen Sounds, der Inhalt bleibt der neue."""
    n = min(len(x), len(alt))
    x, alt, g, f = x[:n], alt[:n], np.geomspace(200, 11000, 30), np.fft.rfftfreq(n, 1 / R)
    def farbe(y: np.ndarray) -> np.ndarray:
        s = np.abs(np.fft.rfft(y)) ** 2
        return np.array([s[(f >= m / 1.2) & (f < m * 1.2)].mean() for m in g])
    db = np.clip(10 * np.log10(farbe(alt) / farbe(x)), -18, 18)
    db -= db.max()
    y = np.fft.irfft(np.fft.rfft(x) * 10 ** (np.interp(np.log(np.maximum(f, 1)), np.log(g), db) / 20), n)
    ist, soll = e.huelle(y, 12), e.huelle(alt, 12)
    return y / (ist + .03 * ist.max()) * soll


def bauen() -> list[tuple[str, str, Path, list[np.ndarray], str]]:
    """Fünfte Runde: Teil für Teil gebaut, die Aufschläge sitzen auf den Zeiten von level_view.gd."""
    haus, baum, stift, defi = [], [], [], []
    for i in range(1, 5):
        wums = ton(.7, [(0, 75), (.12, 48), (.7, 34)], .22)
        rutsch = teil(f"geroell_{i}", .8, 350) * np.linspace(.25, 1, int(.8 * R))[:len(teil(f"geroell_{i}", .8, 350))]
        haus.append(lege(3.0, (0, 2.8, anschlag(("cannon", "naval", "blast2", "cannon")[i - 1], .3, 60)), (.12, 1.5, rutsch),
                         (.88, 1.1, wums), (.88, 1.0, teil(f"aufprall_{i}", 1.4, 40)), (1.0, .4, teil(f"geroell_{i % 4 + 1}", 2.0, 250))))
        riss = teil(f"aeste_{i}", .9, 60, 6000, .5)
        baum.append(lege(2.6, (0, 1.0, riss), (.1, .45, teil(f"aeste_{i % 4 + 1}", .8, 200, tempo=.8)), (.25, 1.2, schwelle(.75, 300, 5000, i, 1.8)),
                         (1.0, 1.2, ton(.6, [(0, 82), (.1, 50), (.6, 38)], .16)), (1.0, 1.0, teil(f"stamm_{i}", 1.4, 40)), (1.02, .5, teil(f"aeste_{(i + 1) % 4 + 1}", .5, 500)),
                         (1.0, .5, schwelle(.9, 900, 7000, i + 9, 1.5)[::-1])))
    for name in ("stift_1", "stift_2", "stift_3", "stift_4", "splint_1", "splint_3"):
        stift.append(nachformen(e.fertig(lies(ARBEIT / "roh" / f"{name}.flac"), .5, 200, False), spiel("throw")[:int(.5 * R)]))
    t = np.arange(int(.9 * R)) / R
    kondensator = (np.sin(2 * np.pi * np.cumsum(1400 + 2600 * (1 - np.exp(-t / .35))) / R) * .5 + .5 * np.sin(2 * np.pi * np.cumsum(700 + 1300 * (1 - np.exp(-t / .35))) / R)) * (.3 + .7 * t / .9)
    brummen = np.tanh(3 * np.sin(2 * np.pi * 100 * t)) * .5 * (.4 + .6 * t / .9) + .35 * np.sin(2 * np.pi * np.cumsum(900 + 700 * t / .9) / R) * t / .9
    knister = band(np.random.default_rng(3).standard_normal(int(.16 * R)), 2500, 11000)
    knister *= (np.random.default_rng(4).random(len(knister) // 60 + 1).repeat(60)[:len(knister)] > .45) * np.exp(-np.arange(len(knister)) / R / .05)
    piep = ton(.08, [(0, 2000)], .5) * np.hanning(int(.08 * R))
    for lauf in [teil(f"laden_{i}", .9, 200) for i in range(1, 5)] + [kondensator, brummen]:
        lauf = lauf[:len(t)] * np.minimum(1, (.9 - t[:len(lauf)]) / .03) * np.minimum(1, t[:len(lauf)] / .02)
        defi.append(lege(1.95, (0, .28 / max(laut(lauf), 1e-6) * .7, lauf), (.93, .3, piep), (1.04, .3, piep), (1.2, 1.0, ton(.35, [(0, 120), (.06, 62), (.35, 45)], .09)),
                         (1.2, .4, knister), (1.215, .5, teil("land_1", .3, 60, 1500))))
    fertig = []
    for sound, kennung, name, toene, info in (("throw", "throw4", "Granate: Stift, echte Aufnahmen wie der jetzige Klang geformt", stift, "Sechs verschiedene Aufnahmen mit Klangfarbe und Verlauf des jetzigen Sounds"),
                                              ("zap", "zap4", "Defibrillator: neues Aufladen, Piepen und Stoß wie deine Neu 4", defi, "1 bis 4 aufgenommen, 5 hohes Kondensatorpfeifen, 6 tiefes Brummen")):
        soll = laut(spiel(sound)) * (1 if sound != "throw" else .8)
        fertig.append((kennung, name, SPIEL / f"{sound}.wav", [begrenze(y * soll / laut(y)) for y in toene], info))
    return fertig


def schrank() -> list[np.ndarray]:
    """Griff in die Patronenkiste, aufgebaut auf `munition_4`: langsamer und dunkler, damit die Patronen Gewicht haben."""
    def patronen(tempo: float, hoch: float, hell: float) -> np.ndarray:
        x = teil("munition_4", 1.1, 250, 11500, tempo)
        y = band(x, 250, hoch) + hell * x
        return y / laut(y)
    kiste = teil("munition_3", .35, 90, 2600, .75)                     # Magazin stößt an die Kistenwand
    griff = teil("getroffen_4", .2, 80, 900)                           # Hand und Tasche
    tasche = schwelle(.35, 350, 2600, 5, 1.2) * np.hanning(int(.35 * R))
    tasche /= laut(tasche)
    grob, tief = patronen(.72, 4200, .25), patronen(.58, 3400, .2)
    return [patronen(.8, 5000, .35), grob,
            lege(1.5, (0, .5, kiste), (.06, 1, grob)),
            lege(1.6, (0, .5, kiste), (.06, 1, grob), (1.0, .3, tasche), (1.12, .45, griff)),
            lege(1.7, (0, .55, kiste), (.06, 1, tief), (1.1, .3, tasche), (1.22, .5, griff))]


def schrank_folge() -> list[np.ndarray]:
    """`munition2_5` und `munition2_6` (auf der Seite Neu 10 und 11) hintereinander: greifen, dann einstecken."""
    def griff(nr: int, dauer: float) -> np.ndarray:
        x = e.fertig(lies(roh("munition2")[nr - 1]), 1.4, 90, False)[:int(dauer * R)].copy()
        n = int(.12 * R)
        x[-n:] *= np.linspace(1, 0, n) ** 2
        return x / laut(x)
    a, z = griff(5, .8), griff(6, .85)
    return [lege(1.65, (0, 1, a), (.75, 1, z)), lege(1.4, (0, 1, a), (.5, 1, z)), lege(1.2, (0, 1, a), (.3, .9, z)),
            lege(1.65, (0, 1, z), (.75, 1, a)), lege(1.4, (0, .7, a), (.5, 1, z)),
            lege(2.45, (0, 1, a), (.75, 1, z), (1.55, .9, np.interp(np.arange(0, len(a) - 1, .94), np.arange(len(a)), a)))]


def ausraeumen() -> list[np.ndarray]:
    """Je Aufnahme die 2,4 s, in denen am gleichmäßigsten hantiert wird; so lang dauert das Auffüllen am Schrank."""
    out = []
    for p in roh("ausraeumen"):
        x, k, best = e.fertig(lies(p), 4.9, 90, False), int(2.4 * R), None
        h = np.minimum(e.huelle(x, 50), .35 * laut(x))  # einzelne laute Schläge zählen nicht mehr als stetiges Kramen
        for i in range(0, int(1.0 * R), R // 20):
            wert = h[i:i + k].mean() + .5 * h[i:i + R // 4].mean()
            if best is None or wert > best[0]:
                best = wert, i
        y = x[best[1]:best[1] + k].copy()
        y[:R // 50] *= np.linspace(0, 1, R // 50)
        y[-R // 4:] *= np.linspace(1, 0, R // 4)
        out.append(y)
    return out


LANDUNG_LAUT = .227  # Lautheit der früheren `land.wav`, an der sich die Landungen ausrichten


def landungen(sound: str) -> list[np.ndarray]:
    """Drei Fassungen, jede mit anderem Aufprall und anderer Schrittfolge."""
    tritt, soll, out = [sf.read(HIER / "gewaehlt" / f"{sound}{i}.wav")[0] for i in (1, 2, 3)], LANDUNG_LAUT * LEISER.get(sound, 1), []
    for i, p in enumerate((roh("land")[0], roh("land")[1], roh("land")[3])):
        mix = np.zeros(int(.65 * R))
        for y, start, pegel in ((e.fertig(lies(p), .6, 50, False), 0, .7), (tritt[i], 0, 1), (tritt[(i + 1) % 3], .045, .8)):
            s = int(start * R)
            y = y[:len(mix) - s]
            mix[s:s + len(y)] += y * pegel / laut(y)
        out.append(begrenze(mix * soll / laut(mix)))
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
    for kennung, name, sound, lang, tief, info in (("getroffen", "Du wirst getroffen", "hurt", .4, 45, "Kurz und dumpf; bei Dauerfeuer oft hintereinander zu hören"),
                                                   ("munition", "Munitionsschrank: Griff in die Patronenkiste", "ammo", 1.1, 120, "Beim Auffüllen am Schrank")):
        alt = spiel(sound)
        toene = [e.fertig(lies(p), lang, tief, False) for p in roh(kennung)]
        eintrag(kennung, name, SPIEL / f"{sound}.wav", [begrenze(y * laut(alt) / laut(y)) for y in toene], info)
        if kennung == "munition" and roh("munition2"):
            toene = schrank() + [e.fertig(lies(p), 1.4, 90, False) for p in roh("munition2")]
            eintrag("munition2", "Munitionsschrank, zweite Runde", ziel / "munition_4.wav", [begrenze(y * laut(alt) / laut(y)) for y in toene],
                    "Zum Vergleich steht oben deine Neu 4. 1 bis 5 sind daraus gebaut: 1 etwas schwerer, 2 viel schwerer, 3 mit Kiste, 4 mit Kiste und Tasche, 5 am tiefsten. 6 bis 11 sind neue Aufnahmen")
            eintrag("ausraeumen", "Munitionsschrank: Sachen herausholen, ganze 2,4 s", SPIEL / "ammo.wav", [begrenze(y * laut(alt) / laut(y)) for y in ausraeumen()],
                    "1 (im Spiel) und 2 im Metallspind kramen, 3 und 4 Magazine in Taschen stecken, 5 und 6 in den Rucksack packen, 7 und 8 in einer Holzkiste kramen")
            eintrag("munition3", "Munitionsschrank: Neu 10 und 11 hintereinander", ziel / "munition2_10.wav",
                    [begrenze(y * laut(alt) / laut(y)) for y in schrank_folge()],
                    "1 nacheinander, 2 dichter, 3 greift ineinander, 4 umgekehrt (erst 11, dann 10), 5 wie 2 mit leiserem Anfang, 6 wie 1 mit drittem Griff, füllt die 2,5 s am Schrank")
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
        eintrag(sound + "2", MISCHNAMEN[sound], SPIEL / f"{sound}.wav", toene, "Aus mehreren Aufnahmen gemischt")
    if roh("naval2"):
        eintrag("naval2", "Kreuzergeschütz: harter Knall mit rollendem Echo", SPIEL / "naval.wav", kreuzer(), "1 bis 6 neue Aufnahmen, 7 und 8 aus deiner Panzerkanone, tiefer gestimmt")
    for sound, name in LANDUNG.items():
        eintrag(f"land_{sound}", f"Landung nach Sprung: {name}", SPIEL / f"land_{sound}.wav", landungen(sound), "Aus deinen ausgewählten Schritten gemischt")
    for sound, (name, quellen, takt) in MOTOREN.items():
        alt = spiel(sound)
        toene = [anlehnen(e.fertig(lies(ARBEIT / "roh" / f"{q}.flac"), 4, 40, True), alt, takt, tiefe) for q in quellen for tiefe in (1.0, 1.7)]
        eintrag(sound + "3", name, SPIEL / f"{sound}.wav", [begrenze(y * np.sqrt((alt ** 2).mean() / (y ** 2).mean())) for y in toene], "Läuft in Schleife; Klangfarbe und Takt an den jetzigen angelehnt, gerade Nummern mit stärkeren Schlägen", True)
    for sound, (name, zahl) in SCHRITTE.items():
        e.schreibe(ziel / f"alt_{sound}.wav", reihe([spiel(f"{sound}{i + 1}") for i in range(zahl)], sound), R)
        reihen = []
        for p in roh(ROHNAME.get(sound, sound)):
            teile = tritte(sound, p, zahl)
            if teile:
                reihen.append(reihe(teile, sound))
                for i, t in enumerate(teile, 1):  # einzeln für das Spiel: tritt_<sound>_<Neu-Nummer>_<i>.wav
                    e.schreibe(ziel / f"tritt_{sound}_{len(reihen)}_{i}.wav", t, R)
        eintrag(ROHNAME.get(sound, sound), name, ziel / f"alt_{sound}.wav", reihen, "Mehrere hintereinander im Tempo des Spiels")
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
