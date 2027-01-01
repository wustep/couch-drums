# Opus round 3 · Check playing at speed

**No tracking change, so no accuracy change.** This round lets players see a problem the app could not show them.

## Why

On our five real recordings with a finished guide, the camera got 52 of 60 separate guide taps right. In the playing that followed, it got 87 of 135 heard notes right, or 64%. Guessing between two pads gives about 50%.

Our checks use separate taps too. Check a pair leaves 0.8 seconds between them and Quick check leaves 0.95. In those recordings, most notes came less than 250 ms apart. A player can pass both checks and still get wrong drums in a song.

**Correction, added in round 4.** This section first said that playing fast causes the errors. [Round 47](ROUND-47.md) does not show that. Notes under 250 ms apart were right 98 of 179 times, and the few slower ones 6 of 14. Playing is harder than separate guide taps, and we do not know why. See [round 4](OPUS-4.md).

## What is new

**Fast check** is in **Settings → Practice**. The pair check also offers it after at least 7 of 8 correct taps with no extra hits.

1. Play eight taps taking turns, then eight in doubles, at your own speed. There are no prompts to follow.
2. A small two-row grid shows the pattern, then where each note went. Notes on the wrong pad are orange.
3. The result is one score out of 16, a score for each phrase, and roughly how fast you played. If you played slowly, it asks you to go faster.

**It only scores pads when it hears exactly eight taps.** Notes are matched to the pattern by position, so one missed tap would make every later note look wrong. A phrase with the wrong count gets one more try, then is left out of the score.

It uses whatever routing is active, so it can also show whether earlier motion or surface audio holds up at speed.

## What it cannot do

- It assumes you played the pattern. Your own mistakes count as the app's.
- One missed tap and one stray sound cancel out, and the phrase is scored as if nothing went wrong.
- It shows the problem and does not fix it.
- It saves nothing, so it does not yet provide the unseen recordings that Round 47 asks for.

## Checks

- 259 Swift tests pass, five of them new. 143 Python tests pass. The Mac app and the iPhone simulator app both build.
- An offscreen controller check covers the offer, locked controls, a miscounted phrase, scoring, repeating, cancelling, stopping and a changed setup.
- **Not tested:** a live mic and camera. In particular, nobody has confirmed that 0.9 seconds of quiet is the right moment to end a phrase.
