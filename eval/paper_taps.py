#!/usr/bin/env python3
"""Independent weak timing labels for 70–110 s of the Commons paper taps video."""
import json
from pathlib import Path
import subprocess
import sys
import numpy as np

pcm = subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-i", sys.argv[1],
    "-ss", "70", "-t", "40", "-vn", "-ac", "1", "-ar", "48000", "-f", "f32le", "-"])
x = np.frombuffer(pcm, dtype="<f4")
assert len(x) == 40 * 48000
# 20 ms Hann windows every 5 ms. Positive spectral change, 300 Hz to
# 12 kHz, with a centered one-second noise estimate. No real-time detector.
win = np.lib.stride_tricks.sliding_window_view(x, 960)[::240]
spec = np.log1p(np.abs(np.fft.rfft(win * np.hanning(960)))[:, 6:241] * 3)
flux = np.maximum(np.diff(spec, axis=0), 0).sum(axis=1)
neighborhood = np.lib.stride_tricks.sliding_window_view(np.pad(flux, 100, mode="edge"), 201)
median = np.median(neighborhood, axis=1)
mad = np.median(np.abs(neighborhood - median[:, None]), axis=1)
strong = (flux > median + 4 * mad) & (flux > 2 * np.median(flux))
chosen = []
for i in np.argsort(-flux):
    if strong[i] and all(abs(i - other) >= 10 for other in chosen):
        chosen.append(i)
labels = [dict(time=round(float(i)*.005+.015, 4), zone="paper", velocity=0) for i in sorted(chosen)]
Path(sys.argv[2]).write_text(json.dumps(labels, indent=2)+"\n")
print(len(labels), "candidate attacks in 40 seconds")
