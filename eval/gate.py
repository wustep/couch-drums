"""Apply the frozen regression veto to the four already trained models."""
import csv
from pathlib import Path
import sys


def decide(rows):
    def clears(model, baseline, metrics):
        return all(float(r[model][m]) >= float(r[baseline][m]) for r in rows for m in metrics)

    fallback = "temporal" if clears("temporal", "regional", ["zone", "zoned_f1"]) else "conservative"
    if (clears("boosted", "regional", ["zone", "zoned_f1"])
            and clears("boosted", fallback, ["zoned_f1"])):
        return "boosted"
    # If projection itself regresses, use the unmodified visual control.
    if fallback == "conservative" and not clears(fallback, "regional", ["zone", "zoned_f1"]):
        return "regional"
    return fallback


def gate(directory):
    groups = {}
    for quantum, name in [(32, "fixture-32.csv"), (64, "fixture.csv")]:
        with (directory / name).open() as results:
            for row in csv.DictReader(results):
                if row["split"] == "heldout" and row["predict"] == "1":
                    assert int(row["quantum"]) == quantum and int(row["expected"]) == 210
                    groups.setdefault((quantum, int(row["lag_ms"])), {})[row["model"]] = row
    for lag in [0, 30, 50, 80]:
        print(lag, decide([groups[q, lag] for q in [32, 64]]))


if __name__ == "__main__":
    gate(Path(sys.argv[1]))
