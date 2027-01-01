# Round 38 · Live camera delivery

A camera set to 60 fps can deliver fewer usable images. Open **Settings → Camera** during live play to see how many frames reach the pads. On Mac, click the readout above the preview. Compare two camera positions or devices while playing the same pattern. **Check a pair** can then tell you which pads actually sounded.

## Reading the numbers

- **Target** is the frame rate requested from the camera format. **Analyzed** counts results accepted on the control queue per elapsed second. Frames discarded before that point do not count.
- **Avg. age** measures the age of the latest available picture over time. It includes the camera's delivery delay, resizing, analysis, handoff and the wait until a new picture arrives. At 25 fps with 30 ms of camera delay and 8 ms of processing, a new picture arrives 38 ms old. Just before the next picture arrives it is 78 ms old. Average age is 58 ms.
- **Max gap** is the longest time without an update in the measured interval. A delayed frame followed by a burst can leave the average rate nearly unchanged.

The rolling interval grows from half a second to two seconds. Both edges include partial waits. A frame that stays available for twice as long contributes twice as much time to the average. The meter retains at most 1,024 pairs of timestamps in memory, resets on camera restart, rotation or resolution change and shows a waiting state after 150 ms without an accepted result. The existing watchdog still handles disconnection. A missing, future or substituted timestamp with a positive interval in the window suppresses age. Rate and gap remain available.

These clocks describe the camera path. They cannot measure preview latency, speaker output or tap accuracy. **Auto** still uses each frame's delay at the camera callback, before analysis. A fixed lag and look-ahead still apply as before. Nothing in the meter adjusts decisions, enables recording or writes a log.

## Imposed schedules on real clips

The [clock scan](camera_freshness.py) uses the frozen [Round 31](ROUND-31.md) vision results and reproduces all 416 schedules across four private exercises and two audio buffer sizes. These are simulations over existing performances. Replaying a frame makes it immediately available at the simulated callback. There is no simulated analysis cost. Each row below averages the full play intervals of four exercises and three phases at a 30 ms base delay. The clock values are the same at both buffer sizes.

| Delivery schedule | Mean callback delay | Mean available age | Mean of longest gaps | Frames/s |
| --- | ---: | ---: | ---: | ---: |
| Jitter | 30.0 ms | 49.2 ms | 51.3 ms | 26.3 |
| Jitter and one skipped frame in 15 | 30.0 ms | 51.7 ms | 88.9 ms | 24.5 |
| Jitter and 55 ms stalls | 31.7 ms | 51.0 ms | 96.7 ms | 26.2 |

[All schedules](r38/freshness.csv) include constant delay and a 40 ms increase after the guide. Across the schedules, the [correlation](r38/associations.csv) of available age with correct assignments per target was −0.74 on board edges and −0.55 on wood at both sizes. The two notebook passages went the other way, around +0.93 and +0.96. They share a guide. The same exercises, phases and buffer sizes reuse taps. Guide samples can also change under each schedule. These are descriptive associations, with equal weight per condition. They do not establish an age threshold for choosing a different pad.

## Verification

The standalone clock tests cover steady delivery, dropped pictures, serialized bursts, the guide boundary and grouping by exercise. Swift tests also cover callback and processing delays, clipping, ring wrap, stale readouts, recovery and invalid timestamps. Offscreen controls exercise a 60 fps target with 29.5 fps delivered, a stall and missing timestamps.

Run from the repository root. The scan and replay comparisons require the ignored local inputs. Only aggregate tables are included.

```sh
swift test -c release
swift build -c release --product couch-drums-eval
python3 -B -m unittest discover -s eval -p 'test_*.py'
python3 -B eval/camera_freshness.py --out build/r38
cmp build/r38/freshness.csv eval/r38/freshness.csv
cmp build/r38/associations.csv eval/r38/associations.csv
for q in 64 32; do
  VECLIB_MAXIMUM_THREADS=1 python3 -B eval/check_replay.py --tag r38 --quantum "$q" --skip-build \
    --modes default --parts couch all confirm synthetic private holdout tile
done
bash scripts/build.sh
bash scripts/render.sh
```

All 215 Swift tests and 125 Python tests passed. At 64 and 32 frames, all 78 default replay conditions per size matched the saved rows and event fingerprints. In the current build, native private scores stayed at 68/160 and 63/160. The separate generated six-pad scenes stayed at 480/573 and 478/573. The 15 indoor controls stayed at 200/242 and the edited couch fixture at 171/210. Tabletop accuracy and scrape rejection still block release.

The Mac, simulator and unsigned iPhone archive passed bundle checks. The installed Mac executable matched the release build and the app reopened. Layouts were rendered offscreen. No live hardware timing, permission flows or audio probes were exercised.
