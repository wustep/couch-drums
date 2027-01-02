# Opus round 29 · Keep playing when the camera gets knocked

**Follow camera shifts never worked on a plain tabletop. Now it does.** If the camera is knocked, the outlines usually find their pads again within about a second. The real score without a knock is still 108 of 277, with no note different.

## What was wrong

- The app looked for detail only around each pad. A bare table has almost none, so it found **none** of 180 pretend knocks on the nine real clips.
- After a small knock, one outline could move without the other. That scored worse than not following at all (409 against 430).
- What a pad learned stayed at its old place even when its outline moved.

## What changed

- The app learns which details in the **whole picture** stay put. It moves only when most of them have left their place and agree on a new one, twice in a row.
- It straightens the picture instead of moving the outlines, so learned pads still match.
- Opening **Outlines** after a knock now moves what each pad learned along with its outline.
- With too little steady detail, such as a bare white table and moving arms, it stays where it is.

## Scores

Real clips with a **pretend** knock: the picture is shifted when the scored part starts, in four directions. Correct notes out of 1,108. These are not the real baseline.

| Knock, share of width | None | 1% | 2.5% | 5% | 10% | 15% |
|---|---|---|---|---|---|---|
| Before | 432 | 428 | 409 | 421 | 404 | 375 |
| After | 432 | 428 | 427 | 426 | 429 | 419 |

The rule was set before measuring, and this passes it: no loss without a knock, no loss at any size, a gain at 5% and 10%, no movement while the camera is still, and under 2 ms extra on the slowest 1% of frames (at most 0.3 ms).

- **Films I didn't tune on:** of 187 public films, 177 read as still and 9 settle once by 2 or 3 pixels. One moves by 9 pixels, and there the camera really was knocked.
- **10% and 15% were scored just before a last small fix** that stops outlines flipping by 2 pixels. The other sizes were repeated after it and didn't change.
- **Opening Outlines after a knock:** moving what was learned gives 16 more right at 10% and 28 more at 15%, but 3 fewer at 2.5% and 5%. I set no rule for this part.

## Limits

- 14 of 36 combinations of clip and direction are still not followed at 5% or more, mostly sideways knocks where only a table edge is visible, and clips with little steady detail.
- A real knock also tilts and blurs the picture. I chose the settings on the same nine clips.
- It needs about two seconds of steady picture first, and reaches about a sixth of the picture.
- Not tested on a live camera.

## Checks

Both apps build. 297 Swift tests pass and 1 is skipped. 165 Python tests pass. After the last fix I repeated the camera tests only. No screen changed, so there are no pictures. To repeat: `couch-drums-eval multi-limb DIRECTORY --bump=RIGHT,DOWN` and `couch-drums-eval outlines FILM`.
