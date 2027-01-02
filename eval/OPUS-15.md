# Opus round 15 · Setup and checks at large iPhone text

Many people raise the text size in iOS Settings. No screenshot covered that, and at the largest standard size (body text 23 points instead of 17) several setup screens lost words. This round fixes those screens. Tracking and audio are untouched.

## What was wrong

- **Setup titles were cut off:** "Check the speak…" on a regular iPhone, and "No cli…" on a small one.
- **Messages were squeezed beside their button,** down to one word per line on a small iPhone.
- **On a small iPhone, the welcome screen scrolled,** so the start button could be out of sight.
- **Prompts and results were cut off:** "Ready · Snare ·…", "Right z…", "16/…" and "MIDI saved · 3…". "Sensitivity" broke in the middle of the word.

## What changed

- The step count ("2 of 3") gives way before a title does. The progress bar still shows the step.
- A message moves above its button when the space beside it is too narrow.
- On the welcome screen, the buttons stay in view and only the text above them scrolls.
- During checks and recordings, the prompt matters more than the name of the check, so the name goes first.
- Results drop the percentages and keep the counts when space is short. Saved takes can use more lines.
- **The main screen stops growing at the largest standard size.** iOS has five bigger accessibility sizes. This screen doesn't scroll, so they would push the controls off it. The welcome screen still grows, and so do Settings and the check results.

At the large size, 49 of 144 iPhone screens changed. At the standard size, 11 iPhone screens changed and no Mac screen did: ten saved-take cards have a little more room, and on a small iPhone the soft-tap prompt is no longer shrunk.

## Limits

- **These are Mac renders with iPhone text sizes, not an iPhone.** Button sizes are estimates. Check setup once on a device with the text size turned up.
- The five accessibility sizes were not drawn.
- Small labels with a fixed size, such as pad names and the sound picker, still don't grow.
- On a small iPhone with large text, the camera view gets small during the guide, and pad names can overlap.

## Checks

- Both apps build. 275 Swift tests pass and one study is skipped by default. 157 Python tests pass. The offscreen controller checks pass at both text sizes.
- `RENDER_TEXT=large ./scripts/render.sh` draws the large screens.

This round also corrects two sentences in the [round 14 report](OPUS-14.md) that overstated its results.
