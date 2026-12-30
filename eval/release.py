#!/usr/bin/env python3
"""Recompute each gate from counts. Reject missing rows or a changed protocol."""
import csv
from pathlib import Path
import sys


ZONES = "leftKick rightKick snare rackTom floorTom hiHat ride crash1 crash2".split()


def failures(row):
    counts = [tuple(map(int, row[name].split('/'))) for name in ZONES]
    expected, detected, matched, correct, chords, complete = (
        int(row[k]) for k in ('expected', 'detected', 'matched', 'correct', 'chords', 'complete'))
    if (any(not 0 <= k <= n for k, n in counts) or sum(n for _, n in counts) != expected
            or sum(k for k, _ in counts) != correct or not 0 <= correct <= matched <= min(expected, detected)
            or not 0 <= complete <= chords or expected <= 0):
        return ["inconsistent-counts"]
    if row['scene'] == 'fixture' and [n for _, n in counts] != [39, 58, 40, 16, 10, 41, 5, 1, 0]:
        return ["wrong-support"]
    recalls = [k/n for k, n in counts if n]
    floors = {
        'zoned-precision': correct/max(1, detected) >= .90,
        'zoned-recall': correct/expected >= .90,
        'macro': sum(recalls)/len(recalls) >= .75,
        'minimum': min(recalls) >= .4,
        'chords': not chords or complete/chords >= .5,
        'note-F1': 2*matched/(expected+detected) >= .90,
        'zoned-F1': 2*correct/(expected+detected) >= .75,
    }
    return [k for k, ok in floors.items() if not ok]


def verify_metrics(row):
    return not failures(row)


def compare_defaults(rows):
    """Compare one shippable model across delays, never an oracle per lag."""
    results = {}
    for model in ('round5', 'forecast', 'automatic'):
        sweep = sorted((r for r in rows if r['model'] == model), key=lambda r: int(r['lag_ms']))
        if [int(r['lag_ms']) for r in sweep] != [0, 30, 50, 80]:
            return "missing or duplicate comparison"
        if any(r['default_model'] != 'automatic' for r in sweep):
            return "unexpected default"
        settings = ('scene', 'split', 'quantum', 'trigger', 'predict', 'expected', 'chords',
                    'raw_onsets', 'onset_f1', 'surface_audio', 'lookahead_ms', 'retrigger_ms')
        if any(r[k] != rows[0][k] for r in sweep for k in settings):
            return "mismatched comparison"
        results[model] = sum(2*int(r['correct'])/(int(r['expected'])+int(r['detected']))
                             for r in sweep) / len(sweep)
    if results['automatic'] < max(results.values()):
        return "default trails a comparator on mean zoned F1"
    return None


def gate(root, report=False):
    errors = []
    if report:
        print("Validation · vision only · zero look-ahead")
        print("frames  lag_ms   zoned_precision  zoned_recall  correct  emitted  reference  chords")
    for file, scenes in [('fixture', ['fixture']), ('fixture-32', ['fixture']),
                         ('regular', [f'synthetic-{i}' for i in range(3)]),
                         ('challenge', [f'chords-{i}' for i in range(3)])]:
        with (root/f'{file}.csv').open() as f:
            rows = list(csv.DictReader(f))
        for scene in scenes:
            real = scene == 'fixture'
            if real:
                issue = compare_defaults(rows)
                if issue:
                    errors.append(f"{file} {issue}")
            runs = [r for r in rows if r['scene'] == scene and r['model'] == 'automatic'
                    and r['split'] == ('validation' if real else 'full')]
            if sorted(int(r['lag_ms']) for r in runs) != [0, 30, 50, 80]:
                errors.append(f"{file}/{scene} missing or duplicate lags")
            if len(set((r['raw_onsets'], r['onset_f1']) for r in runs)) != 1:
                errors.append(f"{file}/{scene} inconsistent microphone path")
            for r in runs:
                name = f"{file if real else scene} {r['lag_ms']} ms"
                if real and report:
                    print(f"{r['quantum']:>6}  {r['lag_ms']:>6}   {float(r['zoned_precision']):>15.2%}  "
                          f"{float(r['zoned_recall']):>12.2%}  {r['correct']:>7}  {r['detected']:>7}  "
                          f"{r['expected']:>9}  {r['complete']:>2}/{r['chords']}")
                why = failures(r)
                if (int(r['pairs']) + int(r['triples']) != int(r['complete'])
                        or min(int(r['pairs']), int(r['triples'])) < 0):
                    errors.append(name+" inconsistent chords")
                if why:
                    errors.append(name+' '+'|'.join(why))
                if set(r['gate_failures'].split('|')) - {''} != set(why):
                    errors.append(name+" inconsistent Swift verdict")
                correct = int(r['correct'])
                for key, denom in [('zoned_precision', 'detected'), ('zoned_recall', 'expected')]:
                    if not abs(float(r[key]) - correct/max(1, int(r[denom]))) <= .00000051:
                        errors.append(name+" inconsistent "+key)
                if (r['trigger'] != 'Mic + camera' or r['predict'] != '1'
                        or r['quantum'] != ('32' if file == 'fixture-32' else '64')
                        or r['default_model'] != r['model'] or float(r['lookahead_ms']) != 0
                        or r['surface_audio'] != '0' or float(r['retrigger_ms']) != 32
                        or int(r['expected']) != (210 if real else 64)
                        or int(r['chords']) != (24 if real else 16 if file == 'challenge' else 0)):
                    errors.append(name+" wrong protocol")
    return errors


if __name__ == '__main__':
    problems = gate(Path(sys.argv[1] if len(sys.argv)>1 else "eval/r6"), report=True)
    print(*problems, sep='\n')
    print("RELEASE BLOCKED" if problems else "PASS")
    sys.exit(bool(problems))
