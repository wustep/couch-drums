# Round 14 · Expressive pads

**Play without turning on the camera or mic.** Choose a response next to the hit history or in **Settings → Playing → Pad velocity**. The selected response stays on this device when switching setups. Old preferences keep the original fixed velocity.

| Response | Soft · 32 | Normal · 100 | Accent · 127 |
|---|---|---|---|
| Fixed | | Anywhere | |
| Height | Bottom 10% | Mid-height | Top 10% |
| Center | Outer rim | Halfway to rim | Center |
| Mac pad keys | Option | No modifier | Shift |
| VoiceOver | Play softly | Activate | Play accent |

Height and Center interpolate continuously between those landmarks, rounding once to a MIDI velocity. Center uses the pad's width and height independently so wide and tall pads have the same reach. Mac key commands share the grid's layout order. On iPhone each finger plays once at touch-down, even when another finger still holds that pad. Lifts and cancellations only release the visual state. Live strikes keep their existing per-zone calibration.

## Verification

The Swift tests cover preference migration, reset behavior, both response curves, boundary clamping, duplicate instruments and the key order. One in-memory mixer test submits two hits to the same pad and a third to a neighboring pad before a single render callback. It receives three manual events at velocities 32, 100 and 127 in order, with no duplicate. This checks the mixer handoff. Physical iPhone multi-touch, keyboard delivery and audible output still need hands-on testing.

The Mac, portrait phone and landscape phone layouts were rendered with fixture state. In the first compact layout the scale crossed the cymbals. It now sits in the upper corner. Both Release app schemes and the unsigned device build passed, including the device identifier, privacy manifest and export-key checks.

## Detector comparison

**All 140 paired conditions matched Round 13**, including the 80 ms stress case. The 102 Release Swift tests and 35 Python tests passed.

The new [replay check](check_replay.py) compares each condition to the [Round 13 ledger](r13/scores.csv), including trace digests, fixed inputs, guide acceptance and assignments. The couch digest covers matched reference assignments. The remaining traces include full emitted events. It writes to a separate run directory so the baseline cannot silently become the candidate.

| Group | Conditions per mode | Default at native timing · correct / emitted | Ensemble at native timing · correct / emitted |
|---|---:|---:|---:|
| Dense couch · 210 targets | 4 | 171/195 | 172/209 |
| Nine indoor controls · 90 targets | 18 | 76/154 visual, 78/154 assisted | 76/154 visual, 78/154 assisted |
| Six confirmations · 152 targets | 12 | 124/211 visual, 130/211 assisted | 124/211 visual, 130/211 assisted |
| Generated rooms · 573 targets | 20 | 473/610 | 471/624 |
| Private tabletop · 160 targets | 16 | 61/108 | 62/112 |

Run the full paired check with the local materials, or select just the generated inputs with `--parts synthetic`.

```sh
python3 eval/check_replay.py --tag r14
swift test -c release
python3 -m unittest discover -s eval -p 'test_*.py'
```

## Two detector experiments stayed out

* A pre-onset friction veto removed one of 83 reviewed scrape matches across the indoor controls and lost a legitimate attack. It changed nothing in the six confirmation takes. A five-millisecond spectral screen removed three scrapes at the cost of twelve attacks. These were post-detection rejection simulations with the existing guard held fixed.
* A sharp high-frequency attack exception after the rebound window recovered seven attacks on the pen exercise. The private set went from 61/108 to 67/115 correct/emitted at native timing. Every gain came from that one performance. All indoor traces stayed identical, while at 50 ms the couch added a wrong note and its velocity error rose across all four delays. At 80 ms private F1 slipped from 44.0% to 43.6%. The exception needs an independent noisy-room test before it can earn a place in the default detector.

All comparisons used local files. No live capture or audible probe was needed. The [Round 13 release limitations](ROUND-13.md) still apply.
