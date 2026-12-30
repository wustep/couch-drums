#!/usr/bin/env python3
"""Recreate the per-zone Markdown tables from unrounded counts, without decoding media."""
import csv
from pathlib import Path
from release import ZONES

base = Path(__file__).parent / "r5"
header = "Run|Lag ms|Notes|P|R|F1|Zone|Zoned F1|Macro|Min|Chords|Left kick|Right kick|Snare|Rack tom|Floor tom|Hi-hat|Ride|Crash 1|Crash 2|Vel MAE"


def read(name):
    with (base / (name+".csv")).open() as f:
        return list(csv.DictReader(f))


def table_header(text):
    print("|"+text+"|")
    print("|"+"---|"*(1+text.count("|")))


def ratio(k, n):
    return f"{k}/{n}" if n else "—"


def pct(x):
    return f"{x*100:.1f}"


def table(data):
    table_header(header)
    for title, group, model, part in data:
        for lag in (0, 30, 50, 80):
            rows = [r for r in read(group) if r['split']==part and r['model']==model and int(r['lag_ms'])==lag]
            assert len(rows) == (1 if group == 'fixture' else 3)
            counts = [tuple(map(sum, zip(*(map(int, r[k].split('/')) for r in rows)))) for k in ZONES]
            refs, notes, matched, correct, c, total = (sum(int(r[k]) for r in rows) for k in
                ('expected', 'detected', 'matched', 'correct', 'complete', 'chords'))
            assert sum(k for k, n in counts)==correct and sum(n for k, n in counts)==refs
            rates = [k/n for k,n in counts if n]
            mae = sum(int(r['matched'])*float(r['velocity_mae']) for r in rows)/matched
            cells = [title, str(lag), str(notes), f'{matched/notes:.3f}', f'{matched/refs:.3f}',
                     f'{2*matched/(notes+refs):.3f}', pct(correct/matched), f'{2*correct/(notes+refs):.3f}',
                     pct(sum(rates)/len(rates)), pct(min(rates)), ratio(c,total)]
            print("|"+"|".join(cells+[ratio(k,n) for k,n in counts]+[f'{mae:.1f}'])+"|")
    print()


if __name__ == '__main__':
    print('### Development cross-validation\n')
    table_header('Run|Lag ms|F1|Zone|Zoned F1|Macro|Min|Chords %|Left kick|Right kick|Snare|Rack tom|Floor tom|Hi-hat|Ride|Crash 1|Crash 2')
    for row in read("cv"):
        if row['detector'] not in ('selected', 'guided', 'templates'):
            continue
        cells=[row['detector'],row['lag']]
        for key in ['f1','accuracy','zoned_f1','macro','min','chords']+ZONES:
            value = row[key]
            cells.append("—" if not value else f"{float(value):.3f}" if key in ('f1','zoned_f1') else pct(float(value)))
        print("|"+"|".join(cells)+"|")
    print('\n### Held-out 210 strikes\n')
    table([(label, 'fixture', model, 'heldout') for label,model in
           [('R4','round4'),('R5','automatic'),('Guided','guided')]])
    print('### Full 524 strikes, including training\n')
    table([('R5','fixture','automatic','full')])
    print('### Synthetic, pooled over three angles per family\n')
    table([(family+' '+label, file, model,'full') for family,file in [('Regular','regular'),('Pairs','challenge')]
           for label,model in [('R4','round4'),('R5','automatic')]])
