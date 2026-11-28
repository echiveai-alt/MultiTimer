#!/usr/bin/env python3
"""Generate original, deterministic alert sounds using only Python's standard library."""
from pathlib import Path
import math
import struct
import wave

OUTPUT = Path(__file__).resolve().parent.parent / "Sources/MultiTimerApp/Resources"
RATE = 44100


def write_sound(name, notes, length):
    samples = []
    for i in range(round(RATE * length)):
        time = i / RATE
        sample = 0.0
        for start, frequency, duration in notes:
            t = time - start
            if 0 <= t < duration:
                attack = min(1.0, t / 0.008)
                release = min(1.0, (duration - t) / 0.04)
                envelope = attack * release * math.exp(-5 * t / duration)
                sample += envelope * (
                    math.sin(2 * math.pi * frequency * t)
                    + 0.22 * math.sin(2 * math.pi * frequency * 2 * t)
                )
        samples.append(sample)
    peak = max(abs(value) for value in samples) or 1
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUTPUT / name), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(RATE)
        output.writeframes(b"".join(struct.pack("<h", round(value / peak * 26000)) for value in samples))


if __name__ == "__main__":
    write_sound("transition.wav", [(0, 1046.5, 0.5), (0.35, 1318.51, 0.6)], 1.0)
    write_sound("finish.wav", [(0, 659.25, 0.7), (0.3, 830.61, 0.7), (0.6, 1046.5, 1.0)], 1.7)
