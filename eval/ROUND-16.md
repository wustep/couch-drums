# Round 16 · Felt

**Felt** is a quieter, more tightly damped kit for pad and live playing. Choose it in the sound switcher. In a large library, choose **Add Felt kit** in the sound menu. Metal remains the starting sound on new setups. Existing setups keep the active slot, mixes and imported files they had before this change. Selecting Felt adds it once if missing.

Each of the nine instruments has three velocity layers with three alternate strikes per layer. The lower register pairs a rounded mallet transient with damped head modes. The snare adds a short noise band. The ride retains a defined stick tone, while the crashes have a wider filtered wash. Strike position changes partial balance. Harder contacts brighten the attack and sustain a little longer. All 81 new samples are prepared at 48 kHz before rendering. They add about 4.14 MiB of resident sample data per DSP kit. There is no synthesis or allocation in the audio callback for a kit switch.

## Isolated, silent comparison

The [per-instrument results](r16/kit_metrics.csv) compare Acoustic and Felt with identical route gain, center pan, tuning and velocity. Each comparison pools three round-robin variations. Peak is the largest absolute sample. RMS uses the same three-second window for every strike. T90 is the median time by which 90% of the strike energy has arrived.

| Velocity | Median energy change vs Acoustic | Range across nine instruments |
|---|---:|---:|
| 32 | −7.44 dB | −13.20 to −6.60 dB |
| 80 | −7.33 dB | −10.56 to −5.58 dB |
| 115 | −6.73 dB | −9.63 to −4.12 dB |

All 27 instrument and velocity pairs had lower peaks, lower RMS and shorter T90. At velocity 80 the left kick went from 62.31 to 30.81 ms and the second crash from 350.35 to 87.98 ms. Across the 27 pairs the median Felt/Acoustic T90 ratio was 45.3%. These are digital signal measurements. There was no listening test, loudspeaker measurement or claim about perceived loudness.

The harness also builds the pre-change DSP from `ca1a896`. All 243 original stereo waveforms and 81 cycle repeats matched byte for byte. All 108 current route and velocity combinations produced finite, nonzero, unclipped output with three distinct alternates. A fourth strike reproduced the first. The adapter works in memory and writes no audio.

## Reproduction

All 122 Release Swift tests and 36 Python tests passed. The Swift suite checks all 36 built-in routes with reordered settings and pads, imported samples, and exact legacy setup preservation. Both Release schemes and the unsigned iOS device build passed. The [Round 13 ledger](r13/scores.csv) matched in **140/140** conditions. That includes all 40 generated-room and 32 private-tabletop conditions, scored separately. The comparison runner now processes the two modes in sequence and limits simultaneous indoor decoders to two. A second serial pass reproduced all 32 private conditions.

```sh
python3 eval/kit_waveforms.py
swift test -c release
python3 -m unittest discover -s eval -p 'test_*.py'
python3 eval/check_replay.py --tag r16
```

Pass `--write` to the waveform audit to refresh the paired CSV. The replay check requires the local Round 13 materials. It compares recognition on unchanged input, so it cannot measure speaker bleed from the new kit. The recognition and device limitations in the earlier reports still apply.
