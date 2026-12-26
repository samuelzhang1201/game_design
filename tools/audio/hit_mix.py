"""Mix the sounds of a blow that lands: a thud with a blade's bite over it.

    python3 tools/audio/hit_mix.py BODY_IMPACTS_DIR SOUNDZA_DIR OUT_DIR

A body thud alone is all below 300 Hz, which a laptop's speakers do not give back, so each cut
lays a weapon on armour or cloth over it, high-passed so that the thud keeps the low end. `CUTS`
names the thud, the layer, where in its file the layer's own attack is, its speed and its level.
Both attacks stand on the first sample. Mono 44.1 kHz 16-bit, peak -3 dBFS. Deterministic.
"""
import argparse
import os
import wave

import numpy as np
from scipy.signal import butter, sosfilt

from march_loop import SR, read

SECONDS, FADE, HIGH_PASS_HZ, PEAK_DB = 0.26, 0.12, 500, -3.0
SLASH, CLANK, SLAM = "swords_melee/sword_slash_hit", "swords_melee/metal_armor_clank", "hits_impacts/slam_1"
# cut -> (thud, [(layer, its attack s, speed, dB of its peak against the thud's)])
CUTS = {
    1: ("868714__benparamoreaudio__bodyhit_1", [(SLASH, 0.0, 1.0, -3.0)]),
    2: ("868715__benparamoreaudio__bodyhit_2", [(CLANK, 0.10, 0.92, -5.0), (SLASH, 0.0, 1.12, -6.0)]),
    3: ("868716__benparamoreaudio__bodyhit_3", [(SLASH, 0.0, 0.88, -3.0)]),
    4: ("868717__benparamoreaudio__bodyhit_4", [(SLAM, 0.0, 1.1, -3.0), (SLASH, 0.0, 1.2, -6.0)]),
    5: ("868718__benparamoreaudio__bodyhit_5", [(CLANK, 0.10, 1.06, -7.0), (SLASH, 0.0, 0.95, -5.0)]),
}


def from_attack(x: np.ndarray) -> np.ndarray:
    """From just before the first sample within 20 dB of the peak, at a peak of 1."""
    first = int(np.argmax(np.abs(x) > np.abs(x).max() * 0.1))
    return x[max(first - 32, 0) :] / np.abs(x).max()


def fitted(x: np.ndarray, n: int) -> np.ndarray:
    return np.pad(x[:n], (0, max(n - len(x), 0)))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("bodies")
    ap.add_argument("pack")
    ap.add_argument("out")
    a = ap.parse_args()
    n, fade = int(SECONDS * SR), int(FADE * SR)
    sos = butter(2, HIGH_PASS_HZ, "highpass", fs=SR, output="sos")
    for number, (thud, layers) in CUTS.items():
        mix = fitted(from_attack(read(os.path.join(a.bodies, thud + ".wav"))), n)
        for name, attack, speed, db in layers:
            x = read(os.path.join(a.pack, name + ".wav"))[int(attack * SR) :]
            x = np.interp(np.arange(0, len(x) - 1, speed), np.arange(len(x)), x)
            x = sosfilt(sos, fitted(from_attack(x), n))
            mix += x / np.abs(x).max() * 10 ** (db / 20)
        mix[-fade:] *= np.linspace(1.0, 0.0, fade) ** 2
        mix *= 10 ** (PEAK_DB / 20) / np.abs(mix).max()
        with wave.open(os.path.join(a.out, f"impact_hit_{number}.wav"), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes((mix * 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    main()
