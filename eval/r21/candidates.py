"""Reconstruct the three rejected R21 onset gates in a new scratch directory only."""
from pathlib import Path
import argparse
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from attack_controls import archive_detector


def prepare(out, name):
    out.mkdir(parents=True, exist_ok=False)
    archive_detector(out)
    header = out/"include/DrumDSP.h"
    header.write_text(header.read_text().replace("float strikeFloor;", "float strikeFloor, meanBody, meanEdge;"))
    detector = out/"Detector.c"
    code = detector.read_text().replace("d->previous = 0;", """d->previous = 0;
        d->meanBody *= expf(-(time-d->lastEnd)/0.008);
        d->meanEdge *= expf(-(time-d->lastEnd)/0.008);""")
    extra = ""
    if name == "motion":
        extra += """d->approach > d->lastHit && time >= d->approach && time - d->approach <= 0.067
              && reference <= threshold * 0.25f
              && """
    if name != "mean":
        extra += """(d->until == 0 || time - d->lastHit >= 0.060)
              && d->meanEdge >= (threshold * 0.17f) * (threshold * 0.17f)
              && """
    else:
        code = code.replace("bool separated = rms", "bool separated = fresh || rms")
    anchor = "    d->olderLevel = d->priorLevel;\n    d->olderTreble"
    if code.count(anchor) != 1:
        raise ValueError("Expected the pinned R20 detector")
    code = code.replace(anchor, """    bool fresh = """ + extra + """rms*rms > 4*d->meanBody && high*high > 4*d->meanEdge
              && peak >= 4*threshold && edge >= 4*threshold && high >= 0.7f*threshold
              && peak >= 0.45f*d->tailPeak && edge >= 0.25f*d->tailPeak;
    float update = 1 - expf(-n/(rate*0.008));
    d->meanBody += update * (rms*rms - d->meanBody);
    d->meanEdge += update * (high*high - d->meanEdge);
    attack = attack || fresh;
""" + anchor)
    detector.write_text(code.replace("if (!strong && high < 7 * fast", "if (!strong && !fresh && high < 7 * fast"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("name", choices=("mean", "late", "motion"))
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    prepare(args.out, args.name)
