# Opus round 17 · Score a folder of new takes

**No app or tracking change.** Camera accuracy on unfamiliar tables is still the release blocker. Our nine real recordings give 108 of 277, and tuning on them has stopped helping. The next gain has to come from new recordings, so this round makes them quick to score and harder to use up by accident.

## What to record

Each take is 20 to 40 seconds. Set up two pads, go live, then open **Settings → Practice → Record pair…** and choose **Record slow and fast taps**.

Six surfaces, two takes each, would add up to 192 labelled fast taps. Unlike four of our nine recordings, each scored take also has a finished guide:

1. A bare hard table in daylight, tapped with fingers.
2. The same table in the evening with one lamp.
3. Something soft: a couch cushion, a bed or folded cloth.
4. Two different objects, such as a notebook and the table.
5. Two pads almost touching.
6. A low coffee table, with the device at the angle you would really use.

If you can, record some on the Mac and some on the iPhone. Place the outlines again for each surface.

**Before scoring anything, make a folder named `Kept back` and move both takes from two of the surfaces into it.** They will be the fair test. Keep both takes of a surface on the same side, because takes of one table are too alike to test each other.

## How to score them

On a Mac, after `swift build -c release`:

```
.build/release/couch-drums-eval takes
```

It reads `Documents/Couch Drums`, or any folder you name. iPhone takes need to be copied to the Mac first, as whole folders. The output looks like this, here with generated takes:

```
Fast-2027-01-01T08-12-33Z-A1B2C1  live 16/16 · relearned 16/16 · 32 frames 16/16 · 0 extra
Fast-2027-01-02T08-12-33Z-A1B2C2  live 16/16 · relearned 16/16 · 32 frames 16/16 · 0 extra

Total, 2 takes · live 32/32 · relearned 32/32 · 32 frames 32/32 · 0 extra
1 take kept back, not scored. Use --kept-back once a change is final.
```

- **Live** is what the player heard.
- **Relearned** learns both pads again from the recorded guide taps. Use it to compare tracking changes.
- Takes with an unfinished guide, no complete fast phrase or damaged files are listed but left out of the total.

## Limits

- The command has only run on generated takes. I did not open anyone's recordings folder.
- It measures which pad was chosen. A phrase with the wrong number of taps gets no labels, so missed taps don't show up here. A missed tap plus an extra sound still adds up to eight and would be labelled wrongly, so look at the taps before trusting a badly scored phrase.
- Nothing enforces **Kept back**. `--kept-back` works at any time, so it relies on people waiting.

## Checks

- Five new Python tests run the command on generated takes: totals, kept-back takes, a damaged take, other recordings and empty or missing folders. They are skipped without a release build. 162 Python tests pass.
- The app, its tracking and its Swift tests are untouched since round 16.
