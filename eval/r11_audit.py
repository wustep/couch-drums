"""Recheck the R10 indoor movie logs against the source WAV, MP4 audio and R11 callbacks."""
import json
from pathlib import Path
import subprocess

import numpy as np

from round11 import BUILD, ROSTER
from round9_summary import write


def channel(path):
    pcm = subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-vn", "-af",
                                   "pan=mono|c0=c0", "-ar", "96000", "-f", "f32le", "-"])
    return np.frombuffer(pcm, "<f4")


def db(x):
    return round(float(20 * np.log10(max(x, 1e-10))), 3)


def check(name):
    record = next(r for r in ROSTER if r["name"] == name)
    prefix = "build/eval-media/vis-data/" + record["stem"]
    marks = [s.split() for s in Path(prefix + "_times.txt").read_text().splitlines()]
    wav, camera = (channel(prefix + suffix) for suffix in ("_mic.wav", "_mic.mp4"))
    old, new = [json.loads((Path("build")/d/"local"/(name+".json")).read_text()) for d in ("demo", "demo2")]
    if any(old[k] != new[k] for k in ("source", "first", "end", "fpsNum", "fpsDen", "samples", "references")):
        raise ValueError("Changed excerpt or original marks")
    for note in old["notes"]:
        t, frame = note["time"], note["frameUsed"]
        age = t - frame*1001/30000
        if not 0 <= age < 1001/30000:
            raise ValueError("Frame outside causal interval")
        index = min(range(len(marks)), key=lambda j: abs(float(marks[j][0])-t))
        annotated = abs(float(marks[index][0])-t) <= .035
        original = any(abs(z["time"]-t) <= .035 for z in old["references"])
        # Compare the raw left channels, independently of the synthesized soundtrack.
        center = round(96000*t)
        x = wav[center-480:center+2400].astype(float)
        y = camera[center-5280:center+7200].astype(float)
        correlation = np.correlate(y, x, mode="valid")
        best = int(correlation.argmax())
        coefficient = correlation[best]/(np.linalg.norm(x)*np.linalg.norm(y[best:best+len(x)]))
        retained = [n for n in new["notes"] if abs(t-n["time"]) <= .035]
        def rms(a, b):
            return db(np.sqrt(np.mean(wav[center+a*96:center+b*96]**2)))
        yield dict(scene=name, source_s=f"{t:.6f}", clip_s=f"{t-old['first']*1001/30000:.6f}",
                   range_mark=int(original), row=index+1 if annotated else "",
                   action=marks[index][2] if annotated else "", r10_zone=note["zone"],
                   frame=frame, age_ms=round(1000*age, 3), peak_dbfs=db(max(abs(wav[center:center+960]))),
                   rms5_dbfs=rms(0, 5), rms15_100_dbfs=rms(15, 100), mp4_lag_samples=best-4800,
                   correlation=round(float(coefficient), 5), r11_zone="|".join(n["zone"] for n in retained))


if __name__ == "__main__":
    BUILD.mkdir(parents=True, exist_ok=True)
    write(BUILD/"demo-audit.csv", [r for name in ("room01", "room02") for r in check(name)])
