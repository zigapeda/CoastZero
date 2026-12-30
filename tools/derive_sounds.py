#!/usr/bin/env python3
"""Leitet Sounds aus vorhandenen Aufnahmen in client/sounds ab, ohne Credits zu verbrauchen.

Aufruf:  python tools/derive_sounds.py
Bisher: "naval" (Schiffsgeschütz des Kreuzers) aus "cannon": tiefer, wuchtiger und mit
rollendem Nachhall über dem Wasser. Benötigt numpy.
"glass" (zerspringende Scheibe) entsteht ganz aus Tönen und Rauschen.
"""
import wave
from pathlib import Path

import numpy as np

SOUNDS = Path(__file__).resolve().parent.parent / "client" / "sounds"


def read(name: str) -> tuple[np.ndarray, int]:
    with wave.open(str(SOUNDS / f"{name}.wav")) as w:
        assert w.getnchannels() == 1 and w.getsampwidth() == 2
        rate = w.getframerate()
        data = np.frombuffer(w.readframes(w.getnframes()), np.int16).astype(np.float64) / 32768
    return data, rate


def write(name: str, data: np.ndarray, rate: int) -> None:
    pcm = (np.clip(data, -1, 1) * 32767).astype(np.int16)
    with wave.open(str(SOUNDS / f"{name}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(pcm.tobytes())


def lowpass(data: np.ndarray, rate: int, cutoff: float) -> np.ndarray:
    """Einpoliger Tiefpass."""
    a = np.exp(-2 * np.pi * cutoff / rate)
    out = np.empty_like(data)
    y = 0.0
    for i, x in enumerate(data):
        y = (1 - a) * x + a * y
        out[i] = y
    return out


def naval() -> None:
    src, rate = read("cannon")
    # Tiefer und länger: um gut eine Quinte nach unten.
    slow = 0.66
    t = np.arange(0, len(src) - 1, slow)
    shot = np.interp(t, np.arange(len(src)), src)
    # Wucht: Bässe kräftig dazu, das Original bleibt für den Knall.
    shot = shot + 1.6 * lowpass(shot, rate, 160)
    # Rollender Nachhall: verzögerte, immer dumpfere Kopien wie Echos von Wasser und Küste.
    length = int(rate * 4.2)
    out = np.zeros(length)
    out[:min(len(shot), length)] += shot[:length]
    for delay, gain, cutoff in [(0.16, 0.45, 900), (0.34, 0.38, 600), (0.58, 0.3, 420), (0.9, 0.22, 300), (1.3, 0.16, 220), (1.85, 0.1, 180)]:
        echo = lowpass(shot, rate, cutoff) * gain
        start = int(delay * rate)
        n = min(len(echo), length - start)
        if n > 0:
            out[start:start + n] += echo[:n]
    fade = np.ones(length)
    tail = int(rate * 1.2)
    fade[-tail:] = np.linspace(1, 0, tail) ** 2
    out *= fade
    out = np.tanh(out * 1.4)
    out *= 0.89 / np.max(np.abs(out))
    write("naval", out, rate)
    print(f"naval.wav: {length / rate:.1f} s")


def glass() -> None:
    rate = 22050
    rng = np.random.default_rng(1944)
    length = int(rate * 1.3)
    t = np.arange(length) / rate
    noise = rng.standard_normal(length)
    out = (noise - lowpass(noise, rate, 2500)) * np.exp(-t / 0.035) * 0.6  # der Bruch selbst
    # Danach klirren einzelne Splitter: kurze, hohe, unharmonische Töne, erst dicht, dann seltener.
    for _ in range(90):
        start = int(min(rng.exponential(0.2), 1.1) * rate)
        s = t[: length - start]
        ping = sum(np.sin(2 * np.pi * f * s + rng.uniform(0, 6)) for f in rng.uniform(2200, 9000, 3))
        out[start:] += ping * np.exp(-s / rng.uniform(0.012, 0.06)) * rng.uniform(0.03, 0.16) * np.exp(-start / rate / 0.5)
    out[-2000:] *= np.linspace(1, 0, 2000)
    write("glass", out * 0.85 / np.max(np.abs(out)), rate)


if __name__ == "__main__":
    naval()
    glass()
