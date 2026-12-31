# Round 20 · One bar and a fast two-hand test

## Play a bar

Set the tempo in **Settings → Practice** and choose **Loop** beside the pad history. There is no countdown. The first pad or keyboard strike starts four beats. The strip shows recording in orange and playback in mint. Play over the loop without changing it. **Clear loop** prevents future repeats and lets sounding voices decay. The loop also clears when the audio session ends.

The output callback records each pad's rendered offset, route and velocity. Notes that first sounded together repeat together. No grid correction is applied. Each repeat uses the kit's usual variation cycle. The bar starts on the first output frame at or after its ideal downbeat, measured from the original start. This avoids rounding each new bar independently. Toggling the optional metronome mid-loop keeps that downbeat. The display samples the clock and never schedules notes.

The loop holds up to 128 strikes in memory and flags overflow. It takes pad input only. New strikes still reach the beat guide and virtual MIDI source. Repeated notes light the pads and stay out of both. Recording MIDI, changing setups and starting live capture are separate actions, locked until the loop is cleared.

## New private real test · fast alternating contacts

We froze a previously unused passage and labels before scoring. It contains 23 single contacts (12 on one side, 11 on the other) in about two seconds. Intervals span 43–126 ms, with a median of 76 ms. The passage is disjoint in time from the original test but shares a player, performance and room. It tests speed and offers no independent evidence about a new player. At 30 fps some contacts are motion-blurred. Two attacks are particularly soft. Nine intervals are below 70 ms, so the ±35 ms matching windows overlap. Each note can match only once.

Each build accepted 5/6 and 3/6 guide prompts. Neither pad acquired a complete profile. This is **uncalibrated routing**. The [16 paired rows](r20/holdout.csv) compare main at `8b5d78b`, original R12 at `840e4bf` and both current modes. Cells give correct side / emitted notes. Every emission trace matched across the four versions at its respective delay.

| Added camera delay | R11 | R12 | Default | Ensemble | Wrong side | Missed | Unmatched extras | Zoned F1 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 0 ms | 7/12 | 7/12 | 7/12 | 7/12 | 5 | 11 | 0 | 40.0% |
| 30 ms | 7/12 | 7/12 | 7/12 | 7/12 | 5 | 11 | 0 | 40.0% |
| 50 ms | 8/12 | 8/12 | 8/12 | 8/12 | 4 | 11 | 0 | 45.7% |
| 80 ms | 8/12 | 8/12 | 8/12 | 8/12 | 4 | 11 | 0 | 45.7% |

Only 12 onsets reached routing. Lowering camera error alone could therefore recover at most five more notes at native timing. This test shows no R12 gain or regression on the uncalibrated path. It cannot resolve calibrated chord performance. The [Round 13 decision](ROUND-13.md) stands. Release remains blocked.

## Regression checks

The [previous ledger](r13/scores.csv) stayed fixed. The paired replay matched 140/140 conditions including all counts and trace digests. These are the native-timing correct / emitted counts.

| Set | References | Default | Ensemble |
|---|---:|---:|---:|
| Dense couch, edited soundtrack | 210 | 171/195 | 172/209 |
| 15 real indoor controls, vision | 242 | 200/365 | 200/365 |
| Same controls, assisted | 242 | 208/365 | 208/365 |
| Five synthetic scenes | 573 | 473/610 | 471/624 |
| Four prior private tabletop excerpts | 160 | 61/108 | 62/112 |

The 152 Release Swift tests include frame-by-frame chord timing over eight bars at 137 BPM and 44.1 kHz with changing block sizes, full queues of loop notes, cancellation, rearming, audio reset and the metronome switch. All 40 Python tests passed. All 324 stereo renders and 108 cycle repeats matched Round 17. The thread-sanitized bank test reported 72 ordered strikes with no drops. Release builds passed on Mac, iOS Simulator and unsigned iOS device. The Mac and phone previews and controller checks used no input devices or speaker playback. Physical touch timing and speaker output remain untested.

```sh
swift test -c release
python3 -m unittest discover -s eval -p 'test_*.py'
python3 eval/kit_waveforms.py --selective
bash scripts/build.sh
bash scripts/render.sh
python3 eval/check_replay.py --tag r20
python3 -B eval/holdout.py
```

The last two commands need the local fixtures. The last also needs the two archived evaluators built by the [Round 13 protocol](ROUND-13-PROTOCOL.md). Only counts, metrics and digests leave the ignored private directory. The ledger tests run without those recordings.
