# Opus round 22 · Simpler Settings

**Settings now shows what a player would change. Everything else is in one closed Advanced row per page.** No setting was removed, and no default or saved value changed. The mic, camera and scoring code is untouched, so the real score is still 108 of 277.

## The problem

Live play and first-run setup read well. Settings did not. It put engineering controls such as **I/O buffer**, **Retrigger guard** and **Look-ahead** next to volume, and explained them in long footnotes. It also used different words from setup: setup says **Check the speaker**, Settings said **Measure return**.

## What changed

| Page | Always shown | In Advanced |
|---|---|---|
| Audio | Delay, input, output, volume, speaker check | Buffer, speaker level and delay, active route |
| Camera | Live readings, camera, mirror, zones, follow shifts | Camera lag, re-anchor |
| Playing | Trigger, sensitivity, each pad, chords, on-screen pads | Mic threshold, repeat guard, wait for camera, curve, surface audio |
| Practice | Metronome, checks, recordings | None |
| Connect | Pairing, MIDI | None |

- **Plain names.** Each Advanced control has one line that says when to change it, such as "Raise it if one tap plays twice."
- **A way forward when stopped.** Rows that need the mic used to be greyed out with no button. Audio, Playing and Practice now offer **Go live** in the same group.
- **Camera lag stays visible when it matters.** Advanced starts open if a lag is set or the camera needs one.
- **Checks are grouped by what they test:** every pad, or two pads. Their prompts already say what to do, so the instructions are gone from Settings.
- **The speaker check says "Checked"** only after it has heard its own clicks. The latency test no longer fills in that row.

Page length in points, same state before and after:

| | Audio | Camera | Playing | Practice | Connect |
|---|---:|---:|---:|---:|---:|
| iPhone | 674 → 574 | 728 → 572 | 1218 → 869 | 1296 → 1060 | 645 → 599 |
| Mac | 665 → 654 | 630 → 506 | 1032 → 779 | 1081 → 939 | 317 → 302 |

## Also fixed

- At large iPhone text sizes the captions grew but the labels did not, so captions were bigger than the labels they explain. Both now grow, and long labels wrap.
- On the smallest iPhone the tempo showed as "110…". It now shows "110".

## Checks

- Both apps build. 287 Swift tests pass and 1 is skipped. 165 Python tests pass. The offscreen controller checks pass.
- Of the existing screens, only Settings pages changed at normal text size.
- I looked at all five iPhone pages at normal size, and on the smallest iPhone at the largest standard text size. `scripts/render.sh` now draws every page full length.
- **Not tested:** opening and closing Advanced by touch, VoiceOver, and a real iPhone.
