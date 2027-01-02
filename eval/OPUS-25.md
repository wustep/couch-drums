# Opus round 25 · Checked the audio engine for threading and memory bugs

**I found none.** The app is unchanged, so scores are too: still 108 of 277.

Three threads use the audio engine at once while you play: mic input, speaker output, and the app's own controls. Bugs between threads rarely show up in normal tests. Earlier rounds checked loops and sensitivity trials this way, each alone. Nothing had run every part of the engine together.

## The new check

`./scripts/check-engine.sh` takes about a minute and opens no audio device.

It feeds the engine made-up taps while a third thread changes settings, pads and kits at random. It also runs speaker checks, sensitivity trials, loops, count-ins and recording. It does this under two of the compiler's checkers, one for memory and undefined behavior and one for threads. Each checker runs six combinations of sample rate (44.1 to 192 kHz) and block size (32 to 512 samples).

| | Result |
|---|---|
| Engine, 12 runs of at least a minute of audio each | No problems |
| Swift tests, memory checker | 287 pass, 1 skipped, no problems |
| Swift tests, thread checker | 287 pass, 1 skipped, no problems (20 minutes) |

## Would it notice a bug?

I planted seven, one at a time, in a scratch copy. The script failed on all seven.

| Planted bug | First sign |
|---|---|
| Queue entry published before it is fully written | Broken note |
| Tempo shared without protection | Thread checker |
| Speaker-check sound read while still recording | Thread checker |
| Loop copied while still recording | Thread checker |
| Speaker-check buffer written past its end | Memory checker |
| Queue index past its end | Memory checker |
| Drum played before its sound is made | Refused-sound test |

My first version missed two of these. It used only 64-sample blocks, and it never asked for a sound that wasn't ready. It now covers both.

## What it can't show

- It covers the C engine only. Few Swift tests use more than one thread, so a clean result there says little about the camera and screen code. I read through how camera and iPhone results reach the main thread and found no problem.
- It doesn't open real devices, so it can't check unplugging a mic or switching speakers.
- A clean run means these runs hit no bug. It doesn't prove there are none.
