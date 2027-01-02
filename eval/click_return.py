"""Does the speaker check tell its own click from room sound?

Mixes real room sound (local, never committed) with the click as it would come back
from generated speakers, then runs the shipped detector through couch-drums-eval.
The old check took the loudest sample above 0.001 as the click.

    python3 eval/click_return.py study PRIVATE_CLIPS OUT.csv
    python3 eval/click_return.py [LEDGER.csv]
"""
import csv, subprocess, sys, tempfile
from pathlib import Path

LEDGER = Path("eval/opus14/clicks.csv")
RATE, WINDOW, CLICKS, FFT = 48000, 11520, 12, 1 << 15
# Used to choose the detector.
TUNING = ["desk-paper", "board-edges", "board-center", "pen-table", "external/wood-walk", "holdout/pen-patterns",
          "external/tile-pairs", "external/paper-lines", "external/paper-return"]
# First opened after the detector was fixed. Stereo files: name and sample rate.
FRESH = [("search/flat", 44100), ("search/spread", 44100), ("search-extra/pre", 48000), ("search-extra/sample1", 48000),
         ("search-extra/sample2", 48000), ("search-extra/sample3", 48000)]
SPEAKERS = ["small", "laptop", "muffled", "phone", "boxy", "tinny", "bassy"]
LOUDNESS = [0.05, 0.1, 0.2, 0.4, 0.8]


def study(clips, out):
    import numpy as np
    f = np.fft.rfftfreq(FFT, 1/RATE)
    s = 2j*np.pi*np.maximum(f, 1)
    k = np.arange(480)
    click = np.fft.rfft(.24*np.sin(k*(.21+.0009*k))*np.exp(-k*.008), FFT)
    high, low = lambda c: s/(s+2*np.pi*c), lambda c: 1/(1+s/(2*np.pi*c))
    bump = lambda c, q, g: 1+g*(s*2*np.pi*c/q)/(s*s+s*2*np.pi*c/q+(2*np.pi*c)**2)
    shape = {"small": high(180), "laptop": high(400)**2*low(7000)*bump(3200, 6, 1.5), "muffled": high(200)*low(1800)**2,
             "phone": high(700)**2*low(9000)*bump(1900, 9, 2), "boxy": high(120)*bump(700, 8, 3)*low(5000),
             "tinny": high(1200)**2*low(6000), "bassy": low(3000)*bump(250, 3, 3)}

    def returned(delay, loudness, speaker, seed):
        """The click after a speaker and a small room. Loudness is the direct sound's gain."""
        rng, h, d = np.random.default_rng(seed), np.zeros(1 << 14), int(delay*RATE)
        for at, gain in [(0, 1), (101, .5), (226, -.35), (446, .25)]: h[d+at] += gain
        for i in range(160):
            at = i*.0013+.012
            if d+int(at*RATE) < len(h): h[d+int(at*RATE)] += (-1 if rng.random() < .5 else 1)*.09*np.exp(-at/.05)
        direct = np.abs(np.fft.irfft(click*shape[speaker], FFT)).max()/.24
        return loudness*np.fft.irfft(click*shape[speaker]*np.fft.rfft(h, FFT), FFT)[:WINDOW]/direct

    def takes(x, step):
        gap = RATE//4
        return [np.stack([x[i+j*gap:i+j*gap+WINDOW] for j in range(CLICKS)])
                for i in range(0, len(x)-WINDOW-(CLICKS-1)*gap, int(step*RATE))]

    def fresh(name, rate):
        x = np.fromfile(Path(clips)/"external"/(name+".f32"), "<f4").reshape(-1, 2).mean(1)
        t = np.arange(int(len(x)*RATE/rate))*rate/RATE
        return np.interp(t, np.arange(len(x)), x).astype("f4")

    sets = {"tuning": [t for n in TUNING for t in takes(np.fromfile(Path(clips)/n/"mic.f32", "<f4"), .25)],
            "fresh": [t for n, r in FRESH for t in takes(fresh(n, r), .1)]}
    exe, rows = ".build/release/couch-drums-eval", []
    for split, room in sets.items():
        for speaker, loudness in [("none", 0)]+[(s, g) for s in SPEAKERS for g in LOUDNESS]:
            used = room if speaker == "none" else room[::3]
            delays = [[.008, .02, .08, .15][i % 4] for i in range(len(used))]
            mixed = [t if speaker == "none" else t+returned(d, loudness, speaker, 5000+i)
                     for i, (t, d) in enumerate(zip(used, delays))]
            with tempfile.NamedTemporaryFile(suffix=".f32") as file:
                np.array(mixed, "<f4").tofile(file.name)
                lines = subprocess.run([exe, "click-check", file.name], text=True, capture_output=True, check=True).stdout.split("\n")
            got = [line.split() for line in lines if line]
            assert len(got) == len(used)
            row = dict(sound=split, speaker=speaker, loudness=loudness, takes=len(used), old_heard=0, old_right=0, heard=0, right=0,
                       clicks=sorted(int(g[0]) for g in got)[len(got)//2])
            for g, t, d in zip(got, mixed, delays):
                first = np.abs(t[0][:int(.22*RATE)])
                row["old_heard"] += int(first.max() > .001)
                row["heard"] += g[1] != "none"
                if speaker != "none":
                    row["old_right"] += int(first.max() > .001 and abs(first.argmax()/RATE-d) <= .003)
                    row["right"] += g[1] != "none" and abs(float(g[1])-d) <= .003
            rows.append(row)
            print(*row.values(), flush=True)
    with open(out, "w", newline="") as file:
        w = csv.DictWriter(file, rows[0].keys(), lineterminator="\n")
        w.writeheader()
        w.writerows(rows)


def read(path=LEDGER):
    with open(path) as file:
        return [{k: v if k in ("sound", "speaker", "loudness") else int(v) for k, v in r.items()} for r in csv.DictReader(file)]


def report(rows):
    for split in ("tuning", "fresh"):
        quiet = next(r for r in rows if r["sound"] == split and r["speaker"] == "none")
        print(f"{split}: no click played, {quiet['takes']} takes: old check passed {quiet['old_heard']}, new {quiet['heard']}")
        for loudness in map(str, LOUDNESS):
            some = [r for r in rows if r["sound"] == split and r["loudness"] == loudness]
            n = sum(r["takes"] for r in some)
            pct = lambda key: f"{100*sum(r[key] for r in some)/n:.1f}%"
            wrong = sum(r["heard"]-r["right"] for r in some)
            worst = min(100*r["heard"]/r["takes"] for r in some)
            print(f"  loudness {loudness}: old right {pct('old_right')} | new right {pct('right')}, wrong {wrong} of {n}, "
                  f"heard in the worst speaker {worst:.1f}%, clicks {max(r['clicks'] for r in some)}")


if __name__ == "__main__":
    if sys.argv[1:2] == ["study"]: study(sys.argv[2], sys.argv[3])
    else: report(read(*sys.argv[1:2]))
