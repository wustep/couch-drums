# Opus round 30 · Say so when the camera moved too far

**If the camera moves too far to follow, a card now says so, and the app no longer gets lost for good when the room changes.** The real score is still 108 of 277, with no note different.

## What changed

- **Camera moved** card with an **Outlines** button. It stays until the camera is back, even roughly, or the outlines are fixed.
- If someone who sat in view leaves, the app learns the room again and can follow the next knock.
- An independent read of rounds 29 and 30 found seven faults. All are fixed:
  1. Pressing **Done** in Outlines could throw the outlines off the pads, if the camera moved while they were open.
  2. The new card would have gone away after 30 seconds with the outlines still wrong.
  3. Following stayed off for the whole session if the phone was aimed for more than a few seconds first. A covered lens looked like a knock.
  4. In landscape, the card could open Outlines in the middle of a recording.
  5. Stop and Go live, or a new mic, lost the followed position.
  6. Opening Outlines after a knock could flatten a pad at the edge of the picture for good.
  7. Turning an iPhone kept the old shift for a moment.

## Rule, set before measuring

| | Rule | Result |
|---|---|---|
| a | Real score unchanged | **Passes.** 108 and 103 of 277, all 72 rows the same |
| b | No knock size scores lower than round 29 | **Passes**, see below |
| c | No card on the nine real clips, and on at most 2 of 187 public films | **Missed as written.** It shows on one clip and one film |
| d | After a 25% or 40% knock, the card shows in at least half of the cases with enough steady detail | **Only just.** 21 of 42 |
| e | Following works again within 15 seconds of the room changing | **Passes** in a generated test, which allows 13 seconds |

- **c:** in that clip (`paper-return`) someone really moves the notebook at 31.5 s, and the card shows at 33.2 s. I think it is right to show it, but I wrote the rule without knowing about the move. The one film is a false card.
- **d:** this leaves out `paper-return`, where the card is already showing, and `tile-pairs`, which ends within a second of the knock. The misses are mostly sideways knocks where only a table edge is visible.

Real clips with a **pretend** knock, correct notes out of 1,108. These are not the real baseline.

| Knock, share of width | None | 1% | 2.5% | 5% | 10% | 15% |
|---|---|---|---|---|---|---|
| Round 29 | 432 | 428 | 427 | 426 | 429 | 419 |
| Round 30 | 432 | 428 | 427 | 426 | 431 | 420 |

All of the difference is in one clip, `pen-patterns`. It had too little steady detail before, and trying again now finds enough to follow 12 of its 16 knocks of 2.5% or more.

## Limits

- A false card costs one tap. It changes no sound.
- After switching to another setup and back, a followed position is lost.
- I chose the settings on the same nine clips. Nothing here was tested on a live camera.

## Checks

Both apps build. 306 Swift tests ran with no failures, one of them skipped. 165 Python tests pass. 428 existing screens are pixel for pixel the same. Pictures of the card are in `build/screenshots/opus-r30/`.

The first half was pushed early in `c479db9` because the Mac's battery was low. Fault 2 was in that half, but no screen used it yet. Most of the others date from round 29.
