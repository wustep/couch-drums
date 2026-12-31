# Round 15 · Beat guide and tap tempo

In **Settings → Practice**, tap at least twice at the desired pace. Start the metronome to see four numbered beats over the pads. Set click volume to zero for a silent pulse. The drums keep their normal volume. The metronome still starts off.

The fraction on the strip changes the timing grid. Quarter notes, eighth notes and sixteenths share the same underlying quarter-note click. The orange dot is the latest hit. Left of the mint line is early, right is late. The label shows the signed direction and magnitude in milliseconds. At slow tempos the plot caps at 100 ms on either side so small errors stay visible. The label always reports the full offset. On Mac the guide also shows mean absolute error across the displayed hits.

## Timing contract

* The DSP publishes the host timestamp of the sample that starts the bar. A tempo change rescales the remaining beat and rebases the bar in the same callback. A request counter invalidates a stale snapshot until the render thread has applied a change. Starting, stopping, changing routes and completing a finite count-in invalidate old timing. The output thread takes no locks and allocates no memory for this feature.
* Four lights read that clock independently of the view's refresh rate. When the output is rendered ahead, a negative phase wraps into the preceding bar. Click volume zero leaves this clock running.
* The guide compares each input event's host timestamp to its nearest grid line. Early values are negative. Voices arriving within 12 ms of the first voice count once. The 16-hit history resets on grid, tempo or transport changes. It never changes note scheduling, velocity or detection. Feedback pauses for checks, recordings, calibration and sensor pairing. Practice offsets stay in memory.
* Tap tempo takes a median over up to five intervals, ignores bounces below 180 ms and starts over after a pause. On established slow tempos a single skipped beat can span more than 2.5 seconds without resetting the run.

**Interpretation.** This measures where reported hits fall relative to the rendered clock. It does not correct for hardware latency, speaker distance, camera exposure or human reaction time. A consistent offset may include device delay. The chart makes no claim about how many beats a player intended to hit.

## Verification

The in-memory tests inspected generated buffers directly at 44.1 kHz, 48 kHz and a fractional output rate. They covered the first sample of each downbeat, a muted fourth-beat tempo change, count-ins, resets, signed offsets before and after bar boundaries, rapid strokes, chords, invalid inputs, saved preferences, tempo changes and dropped or extra taps. The full Release suite passed 118 Swift tests. All 35 Python tests passed.

The compact preview exposed a transport button beyond the right edge and a grid forced into a scroll view at 320 points. The narrow layout now uses an icon with a VoiceOver label for Go live and keeps all nine pads visible at 320 × 550 points. Larger custom kits still scroll. Mac and iPhone-sized snapshots exercise portrait, small portrait and landscape. Actual device display and acoustic timing remain unverified.

All **140 of 140** default and Ensemble comparisons matched the [frozen per-take counts and trace digests](r13/scores.csv). At native timing the default still scored 171/195 correct/emitted on the couch, 200/365 on the 15 visual indoor controls, 473/610 in the generated rooms and 61/108 on private tabletop excerpts. The timing display does not remedy the documented recognition failures.

```sh
swift test -c release
python3 -m unittest discover -s eval -p 'test_*.py'
python3 eval/check_replay.py --tag r15
```
