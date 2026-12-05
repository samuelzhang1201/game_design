"""Take a loop's room echo out: the late reverb tail is suppressed per frequency.

    python3 tools/audio/dereverb.py IN.wav OUT.wav [--t60 1.2] [--floor-db -25] [--lufs SOURCE]

Late-reverb spectral suppression (Lebart / Habets): the reverb power at a frame
is the power one delay earlier decayed by the room's T60; each bin keeps
1 - reverb/total of itself, never below the floor. The clip is processed as a
circle (three copies, the middle kept), so a seamless loop stays seamless.
Mono 16-bit in and out; the result keeps the source's loudness (ffmpeg ebur128) under a -1 dBFS ceiling.
Deterministic.
"""
import argparse
import re
import subprocess
import wave

import numpy as np
from scipy.ndimage import minimum_filter1d, uniform_filter, uniform_filter1d

N, HOP, DELAY_S = 2048, 256, 0.05


def lufs(path: str) -> float:
    err = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", path, "-af", "ebur128", "-f", "null", "-"],
                         capture_output=True, text=True).stderr
    return float(re.findall(r"I:\s+(-?[\d.]+) LUFS", err)[-1])


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("out")
    ap.add_argument("--t60", type=float, default=1.2)
    ap.add_argument("--floor-db", type=float, default=-25.0)
    ap.add_argument("--lufs", type=float, default=None, help="default: the source's own")
    a = ap.parse_args()
    w = wave.open(a.src)
    assert w.getnchannels() == 1 and w.getsampwidth() == 2, "mono 16-bit wanted"
    sr = w.getframerate()
    x = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(float) / 32768
    n = len(x)
    target = a.lufs if a.lufs is not None else lufs(a.src)
    xx = np.tile(x, 3)
    win = np.hanning(N)
    starts = range(0, len(xx) - N, HOP)
    spec = np.array([np.fft.rfft(xx[i : i + N] * win) for i in starts])
    power = uniform_filter(np.abs(spec) ** 2, size=(3, 3), mode="nearest")
    d = max(1, round(DELAY_S * sr / HOP))
    decay = np.exp(-2 * (3 * np.log(10) / a.t60) * d * HOP / sr)
    late = np.zeros_like(power)
    late[d:] = decay * power[:-d]
    gain = np.maximum(1 - late / np.maximum(power, 1e-12), 10 ** (a.floor_db / 20))
    gain = uniform_filter(gain, size=(3, 5), mode="nearest")
    y = np.zeros(len(xx))
    norm = np.zeros(len(xx))
    for k, i in enumerate(starts):
        y[i : i + N] += np.fft.irfft(spec[k] * gain[k], N) * win
        norm[i : i + N] += win**2
    y = (y / np.maximum(norm, 1e-6))[n : 2 * n]
    out = wave.open(a.out, "wb")
    out.setnchannels(1)
    out.setsampwidth(2)
    out.setframerate(sr)
    out.writeframes(np.clip(y * 32767, -32767, 32767).astype("<i2").tobytes())
    out.close()
    # Loudness, then a circular 5 ms brickwall at -1 dBFS (twice: limiting lowers loudness a little).
    ceiling = 10 ** (-1 / 20)
    for _ in range(2):
        y *= 10 ** ((target - lufs(a.out)) / 20)
        g = np.minimum(1.0, ceiling / np.maximum(np.abs(y), 1e-9))
        g = uniform_filter1d(minimum_filter1d(g, 221, mode="wrap"), 221, mode="wrap")
        y *= g
        out = wave.open(a.out, "wb")
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(sr)
        out.writeframes(np.clip(y * 32767, -32767, 32767).astype("<i2").tobytes())
        out.close()


if __name__ == "__main__":
    main()
