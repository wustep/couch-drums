# Round 41 · Does the setting still help?

After choosing **Use earlier motion** or **Use surface audio**, open **Settings → Practice → Start pair check**. You can do this again if your lighting, hands or materials change. The camera alternative stays silent. The new result shows the two scores for the same eight taps, including how many correct choices were lost. A tie can hide both fixes and mistakes.

- Earlier motion compares the usual zone that the audio callback would have played with the one it actually used. It includes the fallback for a hand returning from a previous strike.
- Surface audio compares the assisted pad with the camera choice at the input deadline. No picture arriving during the 5 ms sound capture can improve the camera score. An ordinary live output callback could see a newer picture.
- **Done** keeps the current choice. **Check again** starts a fresh check with that choice still playing. Turning off earlier motion ends the session adjustment. Turning off surface audio updates the saved setup. Neither shortcut changes the guides.

The review requires two mic pads, Ensemble and extra wait off, and either an active timing correction or two learned surfaces with sound assistance on. It needs the full check through rest, exactly one mic response per prompt, and a matching rendered note and comparison choice on every response. An extra, miss, chord or stale decision prevents the comparison. A setup edit, rotation or dropped event invalidates the shortcut. The check keeps no recording.

The mixed order gives two same-pad transitions, five switches and one opening tap. The opening tap is included only in the total. The prompts are intended targets. The app cannot know if a player actually hit the requested pad.

## Generated three-performance test

Five existing room geometries at 25 and 30 fps each get three independently rendered performances with the same twelve-tap guide. All use the app’s eight prompts at 0.8-second intervals, two doubles, four silent gestures by the opposite hand and a two-second rest. The second and third performances vary impact position, strength and response time with separate fixed seeds. The ten first performances reproduce the inputs frozen for the preceding camera study.

For every room and rate, the test simulates 0, 30, 50 and 80 ms of camera delivery delay at each buffer size. The first check selects a trial, the repeat determines eligibility, and the third performance has no influence on either decision. An independent ordinary engine runs alongside each trial. The active review must agree with both its own paired choices and that separate engine. The production camera, detector, impact queue and routing run synchronously without a device.

| Buffer | Camera first | Camera repeat | Camera third | Offered | Qualified | Third on qualified conditions | Third with all other conditions unchanged |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 64f | 214/320 | 228/320 | 216/320 | 29/40 | 14/40 | 62 → 112/112 | 266/320 |
| 32f | 214/320 | 225/320 | 216/320 | 29/40 | 15/40 | 68 → 120/120 | 268/320 |

These are simulated choices assuming every eligible trial is kept. **All offers were for surface audio.** At each buffer size, ten same-material offers changed no choices on the repeat. Five other offers at 64f and four at 32f fixed only one choice and were rejected. The qualified corrections fixed 43 and 47 repeat cues, then 50 and 52 third-performance cues, without spoiling a correct choice. At zero imposed delay only three of ten qualified at either buffer size. Those three gained nine correct pads on the third performance at both sizes.

The benefits came entirely from three simulated geometries with distinct surface sounds. The same room and guide contribute multiple related conditions. The session timing option is covered separately by silent callback tests that deliberately replace three wrong choices and one correct one at both buffer sizes. The new display reports both kinds of change. No timing offer occurred naturally in this generated set.

## Existing recordings and controls

The nine private two-pad excerpts contain no complete exercise at this cadence. They can still test the paired routing behavior. At native timing the 64-frame camera scored 108/277 and sound assistance scored 107/277, with four fixes and five spoils. At 32 frames both scored 103/277 with six fixes and six spoils. Each buffer size lost four correct switches. Some excerpts share guide data and camera views. These comparisons cannot establish how often a player should keep a setting.

The existing [earlier motion](ROUND-35.md) and [surface audio](ROUND-36.md) replays each checked 664 paired conditions across 83 real and generated inputs. The 156 default score and event comparisons also stayed identical. The original private tabletop score remains 68/160 and 63/160, with the separate generated six-pad rooms at 480/573 and 478/573. There is no change to the default sound or camera route.

## Reproduce

[Generated inputs](r41/inputs.csv) contain hashes only. The [baseline](r41/baseline.csv) uses the engine frozen at `fff2ab6`. The harness checks a later app build against those same responses and scores. It renders under a fresh directory in `build/`. Pass `--prepare` to print the isolated Swift test invocation, then use `--collect` after it finishes.

```sh
python3 -B eval/pair_cadence.py --ref fff2ab6 --work build/r41/before
python3 -B eval/pair_cadence.py --ref WORKTREE --work build/r41/after \
    --reuse-inputs build/r41/before/inputs
cmp build/r41/before/scores.csv eval/r41/baseline.csv
cmp build/r41/after/scores.csv eval/r41/baseline.csv
swift test -c release
python3 -B -m unittest discover -s eval -p 'test_*.py'
```

The 231 Swift tests and 136 Python tests include checks for mismatched mic times, stale decisions, interruptions and mixed outcomes. Offscreen controls cover both adjustment types and explicit turn-off. No live room, speaker, or phone was used.
