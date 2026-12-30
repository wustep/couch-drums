"""Diagnostic only. Reproduce every R10 vision error after the sealed results were saved."""
import csv
import json
from concurrent.futures import ThreadPoolExecutor

from r10_data import BUILD, DATA
import r10_review
from round10 import run
from round9_summary import write


def main():
    out = BUILD / "postmortem"
    out.mkdir(exist_ok=True, parents=True)
    run("r10", "indoor", out, trace=True)
    if (out/"r10-indoor.csv").read_bytes() != (DATA/"r10-indoor.csv").read_bytes():
        raise ValueError("Postmortem must reproduce all frozen results")
    entries = []
    records = json.loads((DATA/"indoor.json").read_text())
    for r in records:
        with (BUILD/"trace"/(r["name"]+".csv")).open() as file:
            entries.extend(dict(part="indoor", scene=r["name"], **row) for row in csv.DictReader(file))
    with ThreadPoolExecutor(4) as pool:
        strips = pool.map(lambda pair: r10_review.strip(pair, records=records), enumerate(entries))
        r10_review.pages(list(strips), 4, "postmortem")
    write(out/"events.csv", entries)


if __name__ == "__main__":
    main()
