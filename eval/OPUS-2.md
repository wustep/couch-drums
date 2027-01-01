# Opus round 2 · Setup that says what to do next

**No tracking change, so no accuracy change.** This round makes first run shorter and gives it an end.

## What was wrong

- **Setup skipped the step the camera depends on.** The welcome sheet told players to line up the outlines. The steps that followed never mentioned it.
- **New players got the longest setup without being asked.** First launch loaded nine pads, which means nine outlines and 54 learning taps. The two- and five-pad layouts were in a template menu.
- **It was easy to miss and had no ending.** Each step was one line of small text above the buttons. After the last pad, the screen looked the same as if setup had never run.

## What changed

- **Welcome** is three short lines and a privacy note, down from 70 words to 24. On first launch it asks how many pads you want: 2, 5 or 9, with the number of taps each takes. Nine-pad Couch is still preselected.
- **Setup is one card with one main button per step:** place the outlines, clap three times, check the speaker, learn your pads. The first step opens the outlines ready to drag.
- **It ends.** "Ready to play" offers a Quick check. If pads were skipped, it says how many still need taps and offers to learn them.
- **The camera fills the space during setup.** On iPhone the on-screen pads come back at the end.
- The speaker step tells headphone players to skip it.
- The learning card says "Pad 2 of 5" instead of "Zone 2 of 5", to match the other text on it.
- The welcome sheet has a landscape layout on iPhone, and scrolls when nothing else fits.

Opening **Quick start** from Settings later never changes the setup in use.

## Checks

- 254 Swift tests and 142 Python tests pass. The Mac app and the iPhone simulator app both build.
- An offscreen controller check walks the whole flow: choosing a kit, placing outlines, starting and cancelling the clap, skipping every pad, resuming, cancelling and stopping.
- Every other existing screen was compared with its earlier render. Differences were too small to see.
- **Not tested:** a live camera and mic, a real first launch on a device, VoiceOver and large text sizes. The clap and the speaker click were not run, because testing was silent.
