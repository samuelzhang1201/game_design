"""Cut a clip to its air noise: the tones ringing in it are removed.

    python3 tools/audio/detone.py IN.wav OUT.wav [--seconds 0.24] [--fade 0.10] [--peak-db -3]

Each short-time spectrum is replaced by its median over a wide band (narrow
resonances vanish, the broad shape stays) and given a fixed pseudo-random phase,
so the result is the clip's own swish as plain noise. Mono 44.1 kHz in and out
(convert with ffmpeg first). Deterministic: the phases come from a fixed seed.
"""
import argparse
import wave

import numpy as np
from numpy.lib.stride_tricks import sliding_window_view

N, HOP, BAND_HZ = 1024, 256, 900.0


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("out")
    ap.add_argument("--seconds", type=float, default=0.24)
    ap.add_argument("--fade", type=float, default=0.10)
    ap.add_argument("--peak-db", type=float, default=-3.0)
    a = ap.parse_args()
    w = wave.open(a.src)
    assert w.getnchannels() == 1 and w.getsampwidth() == 2, "mono 16-bit wanted"
    sr = w.getframerate()
    x = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(float)
    x = np.pad(x[: int(a.seconds * sr)], (N, N))
    k = int(BAND_HZ / (sr / N)) | 1
    win = np.hanning(N)
    rng = np.random.default_rng(1450)
    y = np.zeros(len(x))
    norm = np.zeros(len(x))
    for i in range(0, len(x) - N, HOP):
        mag = np.abs(np.fft.rfft(x[i : i + N] * win))
        smooth = np.median(sliding_window_view(np.pad(mag, (k // 2, k // 2), mode="edge"), k), axis=1)
        phase = rng.uniform(0, 2 * np.pi, len(smooth))
        y[i : i + N] += np.fft.irfft(smooth * np.exp(1j * phase), N) * win
        norm[i : i + N] += win**2
    y = (y / np.maximum(norm, 1e-6))[N : len(x) - N]
    fade = int(a.fade * sr)
    y[-fade:] *= np.linspace(1.0, 0.0, fade)
    y[: int(0.004 * sr)] *= np.linspace(0.0, 1.0, int(0.004 * sr))
    y *= 10 ** (a.peak_db / 20) * 32767 / np.abs(y).max()
    out = wave.open(a.out, "wb")
    out.setnchannels(1)
    out.setsampwidth(2)
    out.setframerate(sr)
    out.writeframes(y.astype("<i2").tobytes())


if __name__ == "__main__":
    main()
