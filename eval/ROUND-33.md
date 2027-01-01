# Round 33 · When the same hand strikes again

**The improvement is confined to generated performances.** In a new set of twelve generated phrases, each rendered twice, the camera recovered 18 assignments at each block size. Those represent twelve distinct strikes in five performances. The private recordings retained the same responses, including the poor tabletop results.

## What the camera sees

A hand can rise from one strike and begin the next while the other hand moves down. On a slow camera, the rising part of this motion can dominate a three-picture comparison. [Round 31](ROUND-31.md) checked whether another microphone crossing fell inside those pictures. The previous strike can also fall just before the first picture.

When a learned two-pad correction would switch a single note, the tracker now looks for **a lift followed by a descent on the original pad**. It requires measured vertical movement in both consecutive intervals, with opposite signs. If the oldest picture is closer in time to the preceding mic crossing than to the current one, the original pad and both of its visual scores are restored. At an exact midpoint the longer comparison stands. A missing or flat interval supplies no evidence of a turn. Without a measured turn the existing overlap rule still applies.

The callback, the surface-audio route and offline replay share the same time comparison. A previous crossing counts even when it played no voice. The earlier-motion trial still compares its choice with the one the usual route would have made at this crossing. The camera uses only pictures it already has. This adds no waiting, changes no attack threshold and leaves chords alone.

## Private recordings

The [delivery replay](check_pair_traces.py) checks event digests, counts, guide acceptance and the additional 5 ms playback scoring for assisted notes against the [last unchanged reference](r31/surface.csv). It covers nine excerpts at four fixed delays, plus jitter, skips, stalls and a delay step at three phases on four of them. Both buffer sizes include the ordinary and assisted routes. The perturbed tests also include earlier motion. All 1,296 comparisons matched. These are repeated measurements, and the two notebook passages share a guide.

| Native timing | Targets | Camera 64 | Camera 32 | Assisted 64 | Assisted 32 |
|---|---:|---:|---:|---:|---:|
| Original tabletop excerpts | 160 | 68 | 63 | 67 | 63 |
| Wood | 40 | 26 | 26 | 26 | 26 |
| Rapid pen | 23 | 7 | 7 | 7 | 7 |
| Tile | 10 | 3 | 3 | 3 | 3 |
| Notebook, first passage | 22 | 2 | 2 | 2 | 2 |
| Notebook, return | 22 | 2 | 2 | 2 | 2 |

The separate indoor camera controls stayed at 200/242 correct with 83 marked scrape triggers per size. The edited couch retained 171/210. These results leave unfamiliar tabletops and handling noise as release blockers.

## Generated performances

All four families use matched fingerprints, guide acceptance, trigger counts, emission times, velocities and chord completion. Scores include missed targets in the denominator. The two block sizes and both routing modes reuse the same input. Every changed target was a same-pad repeat. No previously correct assignment was lost relative to Round 32.

### Mixed sticking used to develop the rule

[20 takes](r31/window-frozen.csv) · [Before and after](r33/window.csv) · [Changed cues](r33/window-cues.csv)

| Frames | Added delay | Camera out of 960 | Assisted out of 960 |
|---:|---:|---:|---:|
| 64 | 0 ms | 828 → 836 | 884 → 886 |
| 32 | 0 ms | 825 → 833 | 879 → 881 |
| 64 | 30 ms | 636 → 638 | 801 → 802 |
| 32 | 30 ms | 632 → 634 | 797 → 798 |

Across the two delays and both modes these corrections cover ten distinct strikes in seven scenes. The native camera result still loses three previously correct notes per size compared with [Round 29](r31/window-vs29.csv), two switches and one repeat. That older comparison matters because the original longer-motion rule introduced errors in this set.

### A new test with matched hand movements

[Generator](sticking_pairs.py) · [24 takes](r33/sticking-frozen.csv) · [Before and after](r33/sticking.csv) · [Changed cues](r33/sticking-cues.csv)

We froze the returning-hand condition before this test. Twelve performances each contain doubles, triples, alternating hands and a mixed phrase. Render each once with the usual wrist path and once with added silent gestures in the other hand's rests. Both versions share the guide, target contacts, waveform and camera geometry. The 1,152 targets comprise 408 repeats, 648 hand switches and 96 phrase starts, including both versions. The cameras span 21–45 fps. The scene and sound models share code with the development exercises.

| Frames | Added delay | Camera out of 1,152 | Assisted out of 1,152 |
|---:|---:|---:|---:|
| 64 | 0 ms | 1,005 → 1,023 | 1,075 → 1,080 |
| 32 | 0 ms | 1,003 → 1,021 | 1,072 → 1,077 |
| 64 | 30 ms | 786 → 797 | 954 → 959 |
| 32 | 30 ms | 788 → 799 | 952 → 957 |

Six native camera corrections occurred in both versions, five only without added motion and one only with it. The score gap between versions grew from 29 to 33 out of 576, despite gains in each version. Quiet movement of the other hand remains a problem. The 32-frame detector missed one contact in both versions of one performance. The 64-frame detector matched all targets. The optional 5 ms playback shift retained the fixes. The 36 and 45 fps controls kept every assignment.

The same condition was also checked against the earlier, rejected stricter overlap rule. Switching to the actual shipped reference produced identical paired event traces on these 24 takes. This reuses one generated test set. Neither set showed changes at 50 or 80 ms added delay.

### Unchanged controls

The [15 alternating-roll exercises](r33/rebound.csv) and [15 original two-pad exercises](r33/standard.csv) kept every assignment at all four delays. The roll exercises still emitted 164 extra voices at native timing per size. The separate six-pad synthetic scenes stayed at 480/573 and 478/573.

## Reproduction

Use the same generator environment as [Round 30](ROUND-30.md). The real-input checks require the original ignored recordings. Only generated target numbers appear in the new cue tables.

```sh
export VECLIB_MAXIMUM_THREADS=1
mkdir -p build/r33/before
git archive 49e6077 Package.swift Sources Tests eval/Info.plist | tar -xf - -C build/r33/before
swift build --package-path build/r33/before -c release --product couch-drums-eval
swift build -c release --product couch-drums-eval
swift test -c release
after=.build/release/couch-drums-eval
for family in standard rebound window sticking; do
  python3 -B eval/two_pad_replay.py --before "build/r33/before/$after" --after "$after" \
    --family "$family" --out "build/r33/$family" --cues
  cmp "build/r33/$family/two-paired.csv" "eval/r33/$family.csv"
done
for family in window sticking; do
  cmp "build/r33/$family/two-cues.csv" "eval/r33/$family-cues.csv"
done
python3 -B eval/check_pair_traces.py
for q in 64 32; do
  python3 -B eval/check_replay.py --tag astra33 --quantum "$q" --skip-build --modes default \
    --parts couch all confirm synthetic private holdout tile
done
python3 -B -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
bash scripts/render.sh
```

The release build passed 191 Swift tests, 104 Python tests and 78 default replay conditions per block size. The Mac and simulator apps and unsigned phone archive passed the bundle checks. Offscreen guide, camera and sensitivity checks passed. The reopened Mac executable matched the release build. We have not tested live playing or a physical phone.
