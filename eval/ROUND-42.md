# Round 42 · Keep the last usable camera guide

Six microphone hits can finish a guide even when no useful picture covers most taps. Previously, a retake could silently erase the camera profile and replace the pad’s other calibration. A retake that fails to form a camera profile now leaves the previous guide intact. That includes the learned sound, mic level and any evidence about the direction of the stroke.

In **Learn zones**, the six bars still count accepted mic hits. If fewer of those taps have a usable motion example, the app shows the camera count separately. At review, **Kept your previous guide** means the new data was discarded. Check that the contact point and the moving hand are visible, improve the light, then choose **Retry**. If you moved the camera, the old guide may no longer fit the scene.

The camera needs at least three valid scene vectors. A fresh guide can still learn a sound and level even if no camera profile is available. A valid replacement still updates the entire guide. The counter measures usable motion data, which may include movement elsewhere in the frame. It cannot tell if the player hit the intended zone.

## Interruption replay

The [test](guide_retake.py) learns the original setup once at each buffer size. It then simulates reacquiring one previously learned pad, using the same six guide sounds while retaining only its first two usable camera examples. The target pad is the only change. The other side, audio thresholds, labels and later performances are held constant. A new sound is used in the separate controller and unit tests to verify that the failed attempt cannot silently change the previously stored level or sound.

The old path applies the interrupted guide, which removes that side’s visual profile. The protected path uses the same retake as the app. Every protected setup and played-note trace matched its ordinary pre-retake counterpart. A guide that never had a usable scene profile cannot lose one, so it is excluded from the interruption test.

### Existing private recordings

Seven of nine two-pad excerpts had an eligible side. Twelve sides qualified and six were ineligible. Each eligible side gets a separate simulated failure. The 380 targets repeat portions of the original 277 labels, with shared readings in some clips. Matching uses the original 35 ms windows.

| Buffer | Original, no interruption | Old fallback | Preserved guide | Fixed | Spoiled | Better / worse / tied retakes |
| --- | --- | --- | --- | --- | --- | --- |
| 64f | 108/277 | 136/380 | 178/380 | 68 | 26 | 6 / 4 / 2 |
| 32f | 103/277 | 134/380 | 176/380 | 66 | 24 | 6 / 4 / 2 |

The old fallback sometimes guessed better. At each buffer size eight of twelve protected comparisons spoiled at least one previously correct fallback choice. No timing match was recovered or lost.

### Generated pair checks

The ten [Round 41](ROUND-41.md) first checks at 25 and 30 fps contribute twenty one-sided interruptions. The app’s prompt windows and first-response rule apply. At both buffer sizes, the unchanged setup scored 63/80. With each side tested independently, the fallback scored 128/160 and protection retained 126/160. There were twelve fixes, fourteen spoils, six better results, eight worse and six ties. Mic coverage stayed unchanged.

**Protection cost two correct assignments against the generated fallback at each buffer size.** The guarantee is preservation of the existing setup when calibration data is missing. A saved profile can itself make mistakes. Nothing here measures how common a real interruption is or how a genuinely new performance would calibrate.

## Reproduce

The generated test runs without private recordings. Run the second command with the local inputs for both cohorts. Each work directory must be new. Only aggregate counts are checked in.

```sh
python3 -B eval/guide_retake.py --work build/r42/generated --family generated
python3 -B eval/guide_retake.py --work build/r42/retake
cmp build/r42/retake/private.csv eval/r42/private.csv
cmp build/r42/retake/generated.csv eval/r42/generated.csv
swift test -c release
python3 -B -m unittest discover -s eval -p 'test_*.py'
```

All 235 release Swift tests passed. Both default replay grids retained all 78 conditions. The four original private tabletop excerpts stayed at 68/160 and 63/160 at 64f and 32f. The separate generated six-pad rooms stayed at 480/573 and 478/573. Offscreen controls exercised stale input, retry, cancellation, keeping an earlier score and returning to Check a pair. No live recording or speaker probe was used.
