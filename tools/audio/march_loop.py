"""Mix the marching foot's loops, one per ground, from single footsteps.

    python3 tools/audio/march_loop.py PACK_FOOTSTEPS_DIR OUT_DIR [GROUND ...]

Each step is cut out of the pack's clips (LOOPS: file -> the seconds its steps
start at), then WALKERS men are laid over each other: every man keeps the beat
with his own small lag and unevenness, and each of his steps is another cut at
another pitch and loudness. REAR more, out of step and dulled, fill the gaps
between the beats: a regiment is never silent between two steps. The men are laid on a circle, so a loop's tail runs
into its head and it repeats without a seam. Mono 16-bit, levelled to LUFS under
a -1 dBFS ceiling. Deterministic: one seed per ground.
"""
import argparse
import os
import re
import subprocess
import wave

import numpy as np
from scipy.signal import butter, sosfilt

SR = 44100
STEPS_S = 1.8  # a walking march, 108 steps a minute
BEATS = 24  # steps in a loop: 13.3 s
WALKERS = 22
LAG_S = 0.06  # how far a man's beat stands off the column's (standard deviation)
REAR, REAR_DB, REAR_HZ = 18, -9.0, 2500  # the men behind: any beat, fainter, dulled by the distance
UNEVEN_S = 0.014  # and each of his steps off his own beat
PITCH = 0.09  # a step's pitch, either way
LUFS, CEILING = -20.0, 10 ** (-1 / 20)

# ground -> (high-pass Hz: the clips' own rumble would pile up over 22 men,
#            [(clip, longest a step rings (s), its steps' starts (s))])
LOOPS = {
    "road": (90, [("footstep_on_dirt_and_gravel", 0.45, [0.0]),
                  ("hiking_boot_footsteps_on_gravel", 0.50, [0.0, 0.74, 1.43, 2.10])]),
    "grass": (130, [("soft_footstep_on_grass", 0.35, [0.04]),
                    ("grass_footsteps", 0.40, [0.12, 0.66, 1.20, 1.68, 2.23, 2.85, 3.29]),
                    ("running_footsteps_on_grass", 0.24, [0.07, 0.34, 0.61, 0.86, 1.13, 1.38, 1.66])]),
    "earth": (80, [("soil_steps", 0.32, [0.0, 0.62]),
                   ("soft_footsteps", 0.40, [0.10, 0.69, 1.31, 3.23])]),
    "rock": (90, [("hiking_boot_footsteps_on_stone", 0.45, [0.02, 0.56, 1.12, 1.67, 2.26, 2.88])]),
    "mud": (80, [("mud_steps_5", 0.36, [0.0, 0.60]),
                 ("wet_footstep_1", 0.25, [0.0])]),
    "snow": (100, [("footstep_in_snow", 0.55, [0.02])]),
}


def read(path: str) -> np.ndarray:
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.float32).astype(float)


def cuts(folder: str, clips: list, high_pass: float) -> list:
    """Every clip's steps, high-passed, faded at both ends, at one energy; grouped by clip."""
    sos = butter(2, high_pass, "highpass", fs=SR, output="sos")
    out = []
    for name, longest, starts in clips:
        x = sosfilt(sos, read(os.path.join(folder, name + ".wav")))
        steps = []
        for s in starts:
            step = x[int(s * SR):int((s + longest) * SR)].copy()
            head, tail = int(0.012 * SR), len(step) // 3
            step[:head] *= np.linspace(0, 1, head)
            step[-tail:] *= np.cos(np.linspace(0, np.pi / 2, tail)) ** 2
            steps.append(step / np.sqrt(np.sum(step ** 2)))
        out.append(steps)
    return out


def mix(banks: list, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = round(BEATS / STEPS_S * SR)
    front, rear = np.zeros(n), np.zeros(n)
    for man in range(WALKERS + REAR):
        loop = front if man < WALKERS else rear
        lag = rng.normal(0, LAG_S) if man < WALKERS else rng.uniform(0, 1 / STEPS_S)
        near = rng.uniform(0.35, 1.0)
        for beat in range(BEATS):
            bank = banks[rng.integers(len(banks))]
            step = bank[rng.integers(len(bank))]
            rate = 1 + rng.uniform(-PITCH, PITCH)
            step = np.interp(np.arange(0, len(step) - 1, rate), np.arange(len(step)), step)
            # the foot's blow, not the cut's first sample, falls on the beat
            at = round((beat / STEPS_S + lag + rng.normal(0, UNEVEN_S)) * SR) - int(np.abs(step).argmax())
            np.add.at(loop, np.arange(at, at + len(step)) % n, step * near * rng.uniform(0.7, 1.0))
    sos = butter(1, REAR_HZ, "lowpass", fs=SR, output="sos")
    rear = sosfilt(sos, np.tile(rear, 2))[n:]  # round the circle once, so the filter has settled
    loop = front + rear * 10 ** (REAR_DB / 20)
    return np.roll(loop, round(0.4 / STEPS_S * SR))  # the seam between two beats


def write(path: str, x: np.ndarray) -> None:
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())


def lufs(path: str) -> float:
    err = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", path, "-af", "ebur128", "-f", "null", "-"],
                         capture_output=True, text=True).stderr
    return float(re.findall(r"I:\s+(-?[\d.]+) LUFS", err)[-1])


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("pack")
    ap.add_argument("out")
    ap.add_argument("grounds", nargs="*", default=list(LOOPS))
    a = ap.parse_args()
    for ground in a.grounds or LOOPS:
        high_pass, clips = LOOPS[ground]
        x = mix(cuts(a.pack, clips, high_pass), list(LOOPS).index(ground) + 1)
        x *= 0.5 / np.abs(x).max()
        path = os.path.join(a.out, f"march_{ground}.wav")
        for _ in range(3):  # the ceiling's soft knee costs a little loudness: level again
            write(path, x)
            x = np.tanh(x * 10 ** ((LUFS - lufs(path)) / 20) / CEILING) * CEILING
        write(path, x)
        print(f"{path}: {len(x) / SR:.2f} s, {lufs(path):.1f} LUFS, peak {np.abs(x).max():.2f}")


if __name__ == "__main__":
    main()
