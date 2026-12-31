"""Replay a new 25 Hz setup separately from the earlier holdout inventories."""
from pathlib import Path

import holdout
from round13 import PRIVATE, VERSIONS, write

PAPER = holdout.Exercise("paper", "paper-lines", PRIVATE/"external/paper-lines",
                         "c31ecfb6cd9df57ecf65b7cc5f59ed66066f0e307f3801674e1886beef8a75e0",
                         22, Path("eval/r26/paper64.csv"), fps=25)


def measure(q):
    # The original archived engines use the fixed 64-frame replay quantum.
    versions = VERSIONS if q == 64 else ("default", "ensemble")
    rows = holdout.collect(versions, PAPER, quantum=q)
    holdout.audit(rows, PAPER, versions)
    return rows


if __name__ == "__main__":
    root = Path("build/r26")
    root.mkdir(parents=True, exist_ok=True)
    for q in (64, 32):
        write(root/f"paper{q}.csv", measure(q))
