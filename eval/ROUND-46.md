# Round 46 · Which notes changed since Round 28?

**Camera accuracy on unfamiliar tabletops still blocks release.** All real gains came from two development exercises. The camera fixed four notes on board edges and fourteen on wood at each buffer size. Neither route lost a correct real note.

[Fresh replay](r46/paired.csv) of `f84decb` → `5326d00` on identical inputs at **64 / 32 frames**. Arrows mark changes. Correct notes match the pad within 35 ms of the target at native timing, before the surface playback delay. Extras are unmatched notes. Every input had the same extras count across builds and routes.

## Real recordings

| Recording | Targets | Camera | Surface audio | Extras |
|---|---:|---:|---:|---:|
| Four original tabletops | 160 | 64→68 / 59→63 | 64→67 / 62→63 | 2 / 3 |
| Wood | 40 | 12→26 / 12→26 | 12→26 / 12→26 | 0 / 0 |
| Rapid pen | 23 | 7 / 7 | 7 / 7 | 0 / 0 |
| Tile | 10 | 3 / 3 | 3 / 3 | 0 / 0 |
| Notebook, first passage | 22 | 2 / 2 | 2 / 2 | 3 / 3 |
| Notebook, return | 22 | 2 / 2 | 2 / 2 | 4 / 4 |
| **Nine private excerpts** | **277** | **90→108 / 85→103** | **90→107 / 88→103** | **9 / 10** |
| 15 indoor rooms | 242 | 200 / 200 | 208 / 207 | 131 / 132 |
| Edited couch | 210 | 171 / 171 | 174 / 176 | 12 / 13 |

The notebook replay learns only one of its two pads because its left guide stops at 4 of 6 taps. The live app would not move on from that.

Surface audio fell back to camera on both pen excerpts and both notebook passages. The passages share a guide and informed [timing experiments](ROUND-27.md). The [indoor recordings](ROUND-11.md) and [edited couch](ROUND-13.md) also informed development.

## Generated scenes

| Family | Targets | Camera | Surface audio | Extras |
|---|---:|---:|---:|---:|
| Standard (15) | 640 | 555 / 555 | 621 / 621 | 65 / 65 |
| Rebound (15) | 540 | 497→502 / 496→501 | 516→517 / 513→514 | 164 / 164 |
| Window (20) | 960 | 814→836 / 811→833 | 873→886 / 868→881 | 0 / 0 |
| Sticking (24) | 1,152 | 1,020→1,023 / 1,018→1,021 | 1,079→1,080 / 1,076→1,077 | 0 / 0 |
| Six-pad rooms (5) | 573 | 480 / 478 | 479 / 477 | 89 / 88 |

At both sizes the camera fixed 25 window assignments and spoiled three. **`window22-sunroom` fell from 46 to 45 and `window24-workbench` from 45 to 44.** `window22-night-sofa` stayed at 40 with one fix and one loss. No other row lost a correct note.

[Reproduce](final_compare.py) with local media and `python3 -B eval/final_compare.py --before f84decb --after 5326d00`. Only a reporting hook was added to each clean export. All 248 Swift, 137 Python and five focused tests passed.
