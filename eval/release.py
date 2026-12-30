#!/usr/bin/env python3
"""Fail closed if any required automatic run is missing or below a Swift Score gate."""
import csv
from pathlib import Path
import sys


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
                if (r['trigger'] != 'Mic + camera' or r['predict'] != '1' or r['quantum'] != '64'
                        or int(r['expected']) != (210 if scene == 'fixture' else 64)
                        or int(r['chords']) != (24 if scene == 'fixture' else 16 if file == 'challenge' else 0)):
                    errors.append(name+" wrong protocol")
    return errors


if __name__ == '__main__':
    failures = gate(Path('eval/r5'))
    print(*failures, sep='\n')
    print("RELEASE BLOCKED" if failures else "PASS")
    sys.exit(bool(failures))
