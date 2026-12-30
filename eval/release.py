#!/usr/bin/env python3
"""Fail closed if any required automatic run is missing or below a Swift Score gate."""
import csv
from pathlib import Path
import sys


ZONES = "leftKick rightKick snare rackTom floorTom hiHat ride crash1 crash2".split()


def verify_metrics(row):
    """Validate the denominators and gate inputs from independent raw counts."""
    counts = [tuple(map(int, row[name].split('/'))) for name in ZONES]
    expected, detected, matched, correct, chords, complete = (
        int(row[k]) for k in ('expected', 'detected', 'matched', 'correct', 'chords', 'complete'))
    if (any(not 0 <= k <= n for k, n in counts) or sum(n for _, n in counts) != expected
            or sum(k for k, _ in counts) != correct or not 0 <= correct <= matched <= min(expected, detected)
            or not 0 <= complete <= chords or expected <= 0):
        return False
    if row['scene'] == 'fixture' and [n for _, n in counts] != [39, 58, 40, 16, 10, 41, 5, 1, 0]:
        return False
    recalls = [k/n for k, n in counts if n]
    return (min(recalls) >= .4 and sum(recalls)/len(recalls) >= .75 and (not chords or complete/chords >= .5)
            and 2*matched/(expected+detected) >= .90 and 2*correct/(expected+detected) >= .75)


def gate(root):
    errors = []
    for file, scenes in [('fixture', ['fixture']), ('regular', [f'synthetic-{i}' for i in range(3)]),
                         ('challenge', [f'chords-{i}' for i in range(3)])]:
        with (root/f'{file}.csv').open() as f:
            rows = list(csv.DictReader(f))
        for scene in scenes:
            runs = [r for r in rows if r['scene'] == scene and r['model'] == 'automatic'
                    and r['split'] == ('heldout' if scene == 'fixture' else 'full')]
            if sorted(int(r['lag_ms']) for r in runs) != [0, 30, 50, 80]:
                errors.append(f"{scene} missing or duplicate lags")
            if len(set((r['raw_onsets'], r['onset_f1']) for r in runs)) != 1:
                errors.append(f"{scene} inconsistent microphone path")
            for r in runs:
                name = f"{scene} {r['lag_ms']} ms"
                if r['gate_failures']:
                    errors.append(name+' '+r['gate_failures'])
                elif not verify_metrics(r):
                    errors.append(name+" raw counts fail gate")
                if (r['trigger'] != 'Mic + camera' or r['predict'] != '1' or r['quantum'] != '64'
                        or int(r['expected']) != (210 if scene == 'fixture' else 64)
                        or int(r['chords']) != (24 if scene == 'fixture' else 16 if file == 'challenge' else 0)):
                    errors.append(name+" wrong protocol")
    return errors


if __name__ == '__main__':
    failures = gate(Path(sys.argv[1] if len(sys.argv)>1 else "eval/r5"))
    print(*failures, sep='\n')
    print("RELEASE BLOCKED" if failures else "PASS")
    sys.exit(bool(failures))
