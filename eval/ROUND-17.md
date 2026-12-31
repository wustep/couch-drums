# Round 17 · Capture a pad performance

The Record control was unavailable until live camera and mic capture were ready. In pad mode it now offers **Record MIDI**. Play by touch, pointer, keyboard or accessibility action. The first accepted hit starts the file. Choose **Finish MIDI** to save it, then **Show in Finder** on Mac or share the file on iPhone. Camera playtests and the optional virtual CoreMIDI output have separate controls.

## What goes into the file

- The pad input path records each accepted audio command at its original host time, including its assigned instrument and velocity. An immediate Finish keeps the last command. This measures accepted input, with no claim about what reached the speaker.
- The file uses Standard MIDI File format 0, percussion channel 10 and 960 ticks per quarter note. The Practice tempo is fixed for the take. Each timestamp is rounded against the integer tempo encoded in the file. Chords keep their common tick. Short releases allow fast rolls on the same pad.
- A DAW supplies its own sounds. The file contains no samples, mix settings, click track, camera frames or microphone data. Selecting Record MIDI does not open a device. The first strike starts the usual output-only pad engine.
- The metronome, timing grid and pad dynamics remain available. Live capture, kit changes, mixer edits and setup switching wait for Finish. Normal shutdown, backgrounding on iPhone and audio interruption finish a running take. Recording also finishes at 50,000 hits or four hours after the first hit. Empty takes write nothing.
- Files are written atomically to the Couch Drums folder in Documents. A failed write freezes the take in memory. Use **Retry MIDI** before quitting. A crash or force quit can lose unsaved notes.

## Silent verification

The Swift tests compare the bytes to independently parsed ticks, note-ons and releases. They cover simultaneous hands, same-tick retriggers, reversed input order, extreme time deltas and tempo bounds. AudioToolbox loads the exported data as a one-track sequence in memory. Further tests exercise an unwritable destination followed by retry, an empty take, consecutive saves, a 41-hit take beyond the visual history and the size and duration limits.

The preview harness exercises the actual Studio controller with an unstarted audio graph and temporary directory. It checks an instrument override, velocity, rejected taps, an earlier tap outside the take and Finish before the first render. It also renders Mac and compact layouts, including a 320-point phone with the beat guide and a landscape phone. These are layout checks. Physical touch, DAW playback and device timing remain untested.

```sh
swift test -c release
python3 -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
bash scripts/render.sh
python3 eval/check_replay.py --tag r17
```

All 132 Release Swift tests and 36 Python tests passed. The Release Mac, unsigned iOS simulator and unsigned iOS device builds passed. Both iOS bundles retained the expected identifier and manifest, with the encryption key absent.

All **140/140** paired conditions matched the [Round 13 ledger](r13/scores.csv), including every reported count and trace digest. The dense couch matched in 8 conditions, the indoor controls in 60, the generated scenes in 40 and the private tabletop excerpts in 32. At native timing the generated set still scored 473/610 correct/emitted by default and 471/624 with Ensemble. The private set scored 61/108 and 62/112 respectively. This feature makes no change to recognition.
