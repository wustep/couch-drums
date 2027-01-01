# Round 36 · Is surface audio worth the wait?

**Try surface audio** lets you hear the effect for one pair check before changing the setup. In the private development recordings at native timing, surface audio fixed some repeats and spoiled four switches at both buffer sizes. It helped on the generated exercises. The default stays off.

## How to compare your pads

1. Learn both pads in **Table pair** or another two-pad setup. Use **Mic + camera** with Ensemble, surface audio and extra wait off. Keep normal camera timing.
2. Run **Check a pair**. If you played one note for every cue, had no extras and heard the wrong pad at least twice, the results can offer **Try surface audio**. An earlier-motion suggestion takes precedence when the camera consistently reverses both pads.
3. Repeat the eight cues and rest for two seconds. You hear the assisted route. Its 5 ms capture and the time spent waiting for processing both affect how it feels. The app restores normal play when the check ends.
4. Compare **Camera at impact** and **With surface audio**. Choose **Use surface audio** to save the setting for this setup if the wait feels right. **Done** leaves it off. You can always change the existing switch in Settings.

### What earns the offer to save

The camera score uses the visual choice available to the surface router at the mic crossing. A picture arriving during the 5 ms capture cannot help either score. The router runs once. Only the assisted choice can reach the speakers. Ordinary low-latency playback may see a newer picture by the time its output callback runs. This check isolates the effect of sound on the camera choice at the input deadline.

- The actual note must match the assisted decision at the **same input timestamp** on each of the eight taps. Both routes must choose one pad. Physical pad IDs distinguish two pads with the same instrument.
- The mic window includes the whole rest. The two detector copies use the same threshold and learned floor. They must agree on one crossing per prompt with no extras. Silence, a chord, a non-mic response, missing output, interruption or lost queue write cannot earn a save.
- Sound must fix at least two choices and spoil none on those same strikes. Each pad must score at least three of four. The score must beat the first check with no decline on either pad. A cleaner second performance alone cannot pass.
- A setup edit, rotation or device restart invalidates the comparison. The trial retains only temporary times and pad indices for scoring. Switching routes clears stale latency measurements. No cue or expected answer enters the router.

The short exercise can miss failures in faster performances. It cannot estimate how often scrapes will fire the microphone. An unchanged score costs no extra wait after the check.

## Paired replay

[Scores by requested transition](r36/scores.csv) · [Changes at every crossing](r36/routes.csv) · [Mixed-order windows](r36/mixed.csv) · [Cadence coverage](r36/coverage.csv)

The [offline comparison](surface_orders.py) verifies both event digests against the [private](r31/surface.csv) and [generated](ROUND-33.md) ledgers at 64 and 32 frames and four camera delays. It checks the guide counts, one-to-one 35 ms matching, score by transition, input fingerprints, and the result after adding only the 5 ms capture to active assistance. Arrival at the speaker also depends on queues and hardware. The score denominator includes missed targets. First taps, chords and taps following chords count separately from repeats and switches. A fixed or spoiled label follows rematching. One changed output can affect several labels.

### Private recordings

Five of the nine excerpts had two completed sound profiles, covering 168 of 277 labels. The others keep the camera choice. Some excerpts share a performance or guide. These totals describe the exercise bank, with no estimate of generalization to other players.

| Frames | Added delay | Camera | Assisted | After capture | Fixed / spoiled | Repeats | Switches |
|---|---:|---:|---:|---:|---:|---:|---:|
| 64 | 0 ms | 108 | 107 | 107 | 4 / 5 | 4 / 1 | 0 / 4 |
| 32 | 0 ms | 103 | 103 | 103 | 6 / 6 | 6 / 2 | 0 / 4 |
| 64 | 30 ms | 110 | 116 | 115 | 14 / 8 | 9 / 6 | 5 / 2 |
| 32 | 30 ms | 102 | 106 | 105 | 14 / 10 | 8 / 7 | 6 / 3 |
| 64 | 50 ms | 118 | 122 | 121 | 11 / 7 | 8 / 5 | 3 / 2 |
| 32 | 50 ms | 113 | 115 | 114 | 12 / 10 | 8 / 6 | 4 / 4 |
| 64 | 80 ms | 133 | 135 | 134 | 13 / 11 | 8 / 7 | 5 / 4 |
| 32 | 80 ms | 129 | 127 | 126 | 12 / 14 | 7 / 8 | 5 / 6 |

The final three columns give fixes and spoils at input time. At native timing the original four tabletops accounted for all the changes, going from 68 to 67 of 160 at 64 frames and tying at 63 at 32. No private passage improved both transition types there. All 157 changed decisions across the repeated private grid went from one pad to another. Camera and microphone accuracy remain release blockers.

### Generated exercises

| Native timing | Targets | Camera → assisted, 64 | Fixed / spoiled | Camera → assisted, 32 | Fixed / spoiled |
|---|---:|---:|---:|---:|---:|
| Standard | 640 | 555 → 621 | 70 / 4 | 555 → 621 | 70 / 4 |
| Rebound | 540 | 502 → 517 | 22 / 7 | 501 → 514 | 20 / 7 |
| Window | 960 | 836 → 886 | 77 / 27 | 833 → 881 | 76 / 28 |
| Sticking | 1,152 | 1,023 → 1,080 | 57 / 0 | 1,021 → 1,077 | 56 / 0 |

All 74 generated exercises completed the guides. Every one of the 4,944 changed decisions in the repeated generated grid was a single-pad substitution. The 5 ms shift preserved generated correct counts. A gain in every family still hides spoiled taps in three of them.

### Coverage and limits

The private recordings contained just one contiguous run with the new order, in either orientation. It never had eight clean single responses. The generated rooms had 16 overlapping runs with the order. At native timing 14 had two complete guides and eight unambiguous singles on both routes. At each block size five of those 14 had at least two fixes, no spoiled choices and three or more correct hits per pad. **None of the 83 inputs fit the actual cue timing.** The mixed-order table counts off-tempo windows as diagnostics only. It cannot supply an initial check, establish a quiet rest or tell us how many players would qualify.

## Reproduce

Use the ignored private inputs and [generated folders](ROUND-33.md#reproduction). Only aggregate counts are checked in. The unit tests also audit the tables without any media.

```sh
swift test -c release
swift build -c release --product couch-drums-eval
VECLIB_MAXIMUM_THREADS=1 python3 -B eval/surface_orders.py --jobs 4 --out build/r36 \
  --standard build/r33/standard/two --rebound build/r33/rebound/two \
  --window build/r33/window/two --sticking build/r33/sticking/two
for table in scores routes mixed coverage; do cmp build/r36/$table.csv eval/r36/$table.csv; done
python3 -B -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
bash scripts/render.sh
```

All 203 Swift tests and 121 Python tests passed. Both routes in all 664 comparisons reproduced their earlier event digests. A silent 32/64-frame callback test changed the camera picture 2 ms into every capture and verified all eight choices against the earlier picture. Offscreen controls covered saving, cancellation, stale results and rotation. The Mac, simulator and unsigned iPhone archive passed bundle checks. The Mac was reinstalled, compared and reopened. We did not test live play on a phone or measure speaker latency.
