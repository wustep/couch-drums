"""Could the mic hear fast taps through the last tap's ring?

Tests the detector in opus21/hidden-taps.patch, which learns from the guide how
sharp a real tap is. Apply the patch, run swift build -c release, then run this.
The app does not contain the patch. Real recordings are replayed at the usual and
the softer mic setting, with the guide as recorded and as if it was finished.
Field recordings use their first twelve hits as the guide. Totals only are written.
"""
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np

from attack_controls import DRIVER, recordings, tally
from guide_offers import TABLETOPS
from round13 import LAGS, PRIVATE, write
from stroke_replay import FOLDERS

OUT = Path("eval/opus21")
EXE = Path(".build/release/couch-drums-eval").resolve()
ENV = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}
CASES = {"as recorded": [], "guide finished": ["--hidden-taps-anyway"]}


def replay(task):
    folder, q, flags = task
    run = subprocess.run([EXE, "multi-limb", folder, "--quantum", str(q), *flags],
                         env=ENV, text=True, capture_output=True, check=True)
    return [json.loads(line) for line in run.stdout.splitlines()]


def real():
    folders = {**{n: PRIVATE/n for n in TABLETOPS}, **FOLDERS}
    for mic, soft in (("usual", []), ("softer", ["--softer-guide"])):
        for q in (64, 32):
            for case, flags in CASES.items():
                with ThreadPoolExecutor(6) as pool:
                    before = list(pool.map(replay, [(f, q, soft+["--no-hidden-taps"]) for f in folders.values()]))
                    after = list(pool.map(replay, [(f, q, soft+flags) for f in folders.values()]))
                for i, ms in enumerate(LAGS):
                    for name, a, b in zip(folders, before, after, strict=True):
                        row = dict(mic=mic, guide=case, quantum=q, lag_ms=ms, scene=name, targets=a[i]["expected"])
                        for arm, r in (("before", a[i]), ("after", b[i])):
                            row |= {f"{arm}_right": r["correct"], f"{arm}_heard": r["matched"],
                                    f"{arm}_extra": r["detected"]-r["matched"]}
                        yield row


def field():
    source = DRIVER.replace("argc != 3", "argc != 4").replace("CDDetector d = {0};", "CDDetector d = {.sharpFloor=atof(argv[3])};")
    with TemporaryDirectory() as folder:
        exe = Path(folder)/"detector"
        subprocess.run(["clang", "-O3", "-I", "Sources/DrumDSP/include", "-x", "c", "-", "Sources/DrumDSP/Detector.c",
                        "-o", exe], input=source.encode(), check=True)
        for kind, name, rate, x, marks, _ in recordings():
            if kind != "field":
                continue
            guide = [t for t, k in marks if k == "hit"][:12]
            rest = [m for m in marks if m[0] > guide[-1]+.085]
            for q in (64, 32):
                def fire(floor):
                    data = subprocess.check_output([exe, str(q), str(rate), repr(floor)], input=x.tobytes())
                    return [float(t) for t in data.split()]
                usual = fire(0.)
                heard = [t for t in usual if any(abs(t-g) <= .035 for g in guide)]
                edges = [np.abs(np.diff(x[round(t*rate):round((t+.005)*rate)])).max()*rate/48000 for t in heard]
                row = dict(take=name[:19], quantum=q)
                for arm, notes in (("before", usual), ("after", fire(float(np.median(edges))/2))):
                    counts = tally(rest, [t for t in notes if t > guide[-1]+.05])
                    row |= {f"{arm}_{k}": v for k, v in counts.items() if k not in ("hits", "scratches", "unknown")}
                    row |= {k: counts[k] for k in ("hits", "scratches")}
                yield row


if __name__ == "__main__":
    rows = list(real())
    write(OUT/"real.csv", rows)
    for mic in ("usual", "softer"):
        for case in CASES:
            for q in (64, 32):
                for ms in LAGS:
                    group = [r for r in rows if (r["mic"], r["guide"], r["quantum"], r["lag_ms"]) == (mic, case, q, ms)]
                    print(f"{mic:6} {case:14} {q} {ms:2} ms · " + " · ".join(
                        f"{k} {sum(r['before_'+k] for r in group)} → {sum(r['after_'+k] for r in group)}"
                        for k in ("right", "heard", "extra")))
    rows = list(field())
    write(OUT/"field.csv", rows)
    for q in (64, 32):
        total = Counter()
        for r in rows:
            if r["quantum"] == q:
                total.update({k: v for k, v in r.items() if k not in ("take", "quantum")})
        print(q, dict(total))
