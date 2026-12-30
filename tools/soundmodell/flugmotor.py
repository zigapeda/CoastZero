# Flugzeugmotor rein rechnerisch. Alles laeuft im Kreis (FFT-Filter, ganze Perioden), daher ist die Schleife nahtlos.
import json, sys
from pathlib import Path
import numpy as np, soundfile as sf
R, T = 24000, 4.0
N = int(R * T); f = np.fft.rfftfreq(N, 1 / R); t = np.arange(N) / R
A = Path("tools/soundmodell/arbeit"); alt, _ = sf.read("client/sounds/plane.wav")
def filt(x, H): return np.fft.irfft(np.fft.rfft(x) * H, N)
def reson(gipfel):  # Auspuff und Zelle: (Hz, Guete, Staerke)
    return sum(g / (1 + 1j * q * (f / m - m / np.maximum(f, 1))) for m, q, g in gipfel)
def norm(x): return x / np.sqrt((x ** 2).mean())
def dba(x):
    a = 12194**2 * f**4 / ((f**2 + 20.6**2) * np.sqrt((f**2 + 107.7**2) * (f**2 + 737.9**2)) * (f**2 + 12194**2)) * 1.26
    return 10 * np.log10((filt(x, a) ** 2).mean())
def motor(seed, zyl, takte, blaetter, umdreh, rau, gipfel, prop, wind, dumpf, naht_v=0.0):
    rng = np.random.default_rng(seed)
    # Viertakter: je Arbeitsspiel zuendet jeder Zylinder einmal, jeder etwas anders, jedes Mal leicht verschieden.
    puls = np.zeros(N); kraft = 1 + rau * rng.normal(size=zyl); versatz = rau * 0.12 * rng.normal(size=zyl)
    schweb = 1 + 0.004 * naht_v * np.sin(2 * np.pi * np.arange(takte) / takte)
    for k in range(takte):
        for z in range(zyl):
            p = (k + (z + versatz[z] + 0.05 * rau * rng.normal()) / zyl) / takte * N * 1.0 + 0.004 * naht_v * R * np.sin(2 * np.pi * 2 * k / takte)
            i = int(np.floor(p)); r = p - i; a = kraft[z] * (1 + 0.35 * rau * rng.normal())
            puls[i % N] += a * (1 - r); puls[(i + 1) % N] += a * r
    # Druckstoss: steiler Anstieg, Abklingen, dazu Zischen des ausstroemenden Gases
    d = np.arange(N) / R; form = np.exp(-d / 0.0016) - 0.72 * np.exp(-d / 0.0045)
    huell = filt(puls, np.fft.rfft(np.exp(-d / 0.0025)))
    gas = rng.normal(size=N) * np.maximum(huell, 0)
    roh = norm(filt(puls, np.fft.rfft(form))) + 0.35 * norm(gas)
    aus = norm(np.tanh(1.3 * norm(filt(roh, 0.25 + reson(gipfel)))))
    # Propeller: Blaetter schlagen die Luft, tiefer Stoss und verwirbeltes Rauschen
    ph = blaetter * umdreh * t / T * 2 * np.pi
    ein = 1 + 0.18 * np.sin(2 * np.pi * umdreh * t / T + 1)
    schlag = np.exp(3.2 * (np.cos(ph) - 1)) * ein
    stoss = norm(filt(schlag - schlag.mean(), 1 / (1 + (f / 260) ** 2)))
    wirbel = norm(filt(rng.normal(size=N), 1 / (1 + (f / 900) ** 2) * (f > 90)) * (0.25 + schlag))
    luft = norm(filt(rng.normal(size=N), np.where(f > 40, 1 / (1 + (f / 500) ** 1.3), 0)))
    x = aus * (0.75 + 0.45 * schlag) + prop * (0.8 * stoss + 0.6 * wirbel) + wind * luft
    lang = 1 + 0.05 * np.sin(2 * np.pi * t / T) + 0.04 * np.sin(2 * np.pi * 3 * t / T + 2)
    return filt(x * lang, (f > 28) / (1 + (f / dumpf) ** 2))
V12 = [(110, 3, 1.0), (235, 4, .8), (520, 5, .55), (1150, 5, .35), (2300, 5, .15)]
STERN = [(75, 2.5, 1.2), (160, 3, .9), (340, 4, .6), (780, 4, .3), (1700, 5, .12)]
V = [
    motor(1, 12, 70, 3, 63, .22, V12, .55, .22, 3500),
    motor(2, 18, 60, 3, 66, .30, STERN, .60, .25, 2600),
    motor(3, 9, 62, 3, 60, .45, STERN, .55, .20, 2400, 1.0),
    motor(4, 18, 60, 3, 66, .28, STERN, 1.25, .30, 2200),
    motor(5, 12, 76, 4, 57, .35, V12, .80, .18, 5000, .6),
]
def pfeifen(seed, toene, hauch):
    """Lader oder Lufteinlass: Toene (Hz, Staerke) mit leichtem Schwanken, dazu schmales Rauschen um jeden Ton."""
    rng = np.random.default_rng(seed); x = np.zeros(N)
    wank = 2.2 * np.sin(2 * np.pi * t / T) + 0.9 * np.sin(2 * np.pi * 3 * t / T + 1)   # Phase in rad, im Kreis
    beben = 1 + 0.15 * np.sin(2 * np.pi * 5 * t / T) + 0.1 * np.sin(2 * np.pi * 9 * t / T + 2)
    for hz, g in toene:
        hz = round(hz * T) / T
        ton = np.sin(2 * np.pi * hz * t + wank * hz / 1500 + rng.uniform(0, 6))
        rausch = norm(filt(rng.normal(size=N), np.exp(-((f - hz) / (0.03 * hz)) ** 2)))
        x += g * ((1 - hauch) * 1.41 * ton + hauch * rausch) * beben
    return x
v12, stern = V[0], V[1]
V += [
    norm(v12) + pfeifen(11, [(2240, .13), (1120, .05), (4480, .03)], .25),
    norm(v12) + pfeifen(11, [(2240, .30), (1120, .10), (4480, .07)], .25),
    norm(stern) + pfeifen(12, [(980, .22), (1470, .13), (2010, .06)], .7),
    norm(v12) + pfeifen(11, [(2240, .055), (1120, .03)], .5),
    norm(stern) + pfeifen(12, [(980, .09), (1470, .045)], .8),
]
def hoch(gipfel, k): return [(m * k, q, g) for m, q, g in gipfel]
V += [
    motor(4, 18, 69, 3, 76, .28, hoch(STERN, 1.12), 1.05, .28, 2400),
    motor(4, 18, 79, 3, 87, .28, hoch(STERN, 1.28), .95, .26, 2700),
    motor(4, 18, 72, 4, 70, .28, hoch(STERN, 1.35), .85, .26, 2600),
]
soll, vs = dba(alt), [dict(name="Jetzt im Spiel", datei="client/sounds/plane.wav")]
for i, x in enumerate(V, 1):
    x = x * 10 ** ((soll - dba(x)) / 20)
    if abs(x).max() > .95: x = .95 * np.tanh(x / .95)
    ziel = A / "fertig" / f"planesyn_{i}.wav"; sf.write(ziel, x, R, subtype="PCM_16"); vs.append(dict(name=f"Neu {i}", datei=str(ziel)))
    y, _ = sf.read(ziel); P = abs(np.fft.rfft(y)) ** 2; b = [round(100 * P[(f >= a) & (f < c)].sum() / P.sum()) for a, c in ((0, 100), (100, 300), (300, 1000), (1000, 12000))]
    print(i, f"dB(A) {dba(y):.1f} (soll {soll:.1f}) Spitze {abs(y).max():.2f} Naht {abs(y[0]-y[-1]):.3f} uebl. Schritt {np.abs(np.diff(y)).mean():.3f}/{np.abs(np.diff(y)).max():.3f} Baender% {b}")
P = abs(np.fft.rfft(alt)) ** 2; print("jetzt", [round(100 * P[(f >= a) & (f < c)].sum() / P.sum()) for a, c in ((0, 100), (100, 300), (300, 1000), (1000, 12000))])
json.dump([dict(id="planesyn_w", name="Flugzeug, rein berechnet ohne KI", info="Läuft in Schleife. 1 V12, 2 Doppelsternmotor, 3 Sternmotor rau, 4 wie 2 mit starkem Propeller, 5 V12 hoch und hell, 6 wie 1 mit leisem Laderpfeifen, 7 wie 1 mit starkem Laderpfeifen, 8 wie 2 mit pfeifenden Lufteinlässen, 9 V12 mit einem Hauch Pfeifen, 10 Sternmotor mit einem Hauch Pfeifen, 11 wie 4 etwas schneller, 12 wie 4 deutlich schneller, 13 wie 4 mit Vierblattpropeller", schleife=True, brauch=1, varianten=vs)], open(A / "liste.json", "w", encoding="utf-8"), ensure_ascii=False)

for i in (4, 11, 12, 13):
    y, _ = sf.read(A / "fertig" / f"planesyn_{i}.wav"); P = abs(np.fft.rfft(y)) ** 2
    print(i, "Schwerpunkt unter 1 kHz: %.0f Hz" % ((P * f)[f < 1000].sum() / P[f < 1000].sum()))
