# Round 43 · Shorten the ring of one pad

In **Mix**, select a pad and increase **Damping**. Try it on a cymbal or a long imported sample. Use **Audition** to compare the next strike. The slider starts at **Off** and is saved separately for each pad in each sound setting. Older setups keep their original sound.

A strike keeps the setting it started with, including when a recorded loop repeats it. The envelope leaves the first 5 ms intact. At 50%, gain then falls by 60 dB over 240 ms. At 100%, that takes 60 ms. Changing pitch, source rate or output rate preserves that decay time. The renderer stops the voice below −100 dB or at the end of the sample, whichever comes first.

## Paired offline renders

The [test](damping.py) builds both the previous DSP from `fac3941` and the current one with their respective headers. The previous DSP was unchanged through Round 42. At each buffer size it plays 36 instruments × three velocities × three alternates, plus six strikes on a generated noise sample. Direct pad commands and queued mic impacts both run through the production mixer. The import runs at 48 and 44.1 kHz output. All built-ins run at 48 kHz.

Across 64f and 32f, all 660 **Off** renders matched the earlier stereo samples byte for byte. All 1,320 damped renders preserved the first 5 ms exactly. The test compares the remaining samples with the time-based gain curve, checks both channels and verifies the strike's time, zone and velocity. The two buffer sizes gave identical [audio hashes and measurements](r43/damping.csv).

The table shows the change in pooled stereo energy **after** the initial 5 ms, relative to Off. A short sample has less energy left for the envelope to remove.

| Source | 50% | 100% |
| --- | ---: | ---: |
| Metal | −7.120 dB | −12.127 dB |
| Acoustic | −6.753 dB | −11.798 dB |
| Electronic | −5.720 dB | −10.355 dB |
| Felt | −3.707 dB | −8.171 dB |
| Generated import at 48 kHz | −17.582 dB | −23.611 dB |
| Generated import at 44.1 kHz | −17.612 dB | −23.606 dB |

## Detection and playback checks

Both default replay grids retained all 78 conditions. The four original private tabletop excerpts remained at 68/160 at 64f and 63/160 at 32f. The separate generated six-pad rooms remained at 480/573 and 478/573. Playback changes occur downstream of detection. These offline checks do not measure acoustic feedback in a room or hardware latency.

All 239 Swift and 136 Python tests passed. Additional Swift tests cover saving, changing a setting during playback, repeated loop strikes, tuning across two octaves and 44.1, 48 and 96 kHz output. All 24 previous loop comparisons matched. The loop snapshot, mic comparison and sound bank stress tests passed with address, undefined behavior and thread sanitizers.

## Reproduce

Run on macOS with the branch history available. The render test uses generated audio in memory and needs no camera, speakers or private media.

```sh
python3 -B eval/damping.py
swift test -c release
python3 -B -m unittest discover -s eval -p 'test_*.py'
```

The full replay comparison also needs the local private inputs.

```sh
swift build -c release --product couch-drums-eval
for q in 64 32; do
  python3 -B eval/check_replay.py --tag damping --quantum "$q" --skip-build \
    --modes default --parts couch all confirm synthetic private holdout tile
done
```
