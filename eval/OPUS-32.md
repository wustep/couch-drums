# Opus round 32 · Move every outline with one drag

**When the camera moves, every outline is off by the same amount. Before, you had to drag each pad back by itself, up to nine times.** Now **Move all** in Outlines does it with one drag, and the **Camera moved** card opens straight into it.

It also plays better. What the camera learned about a pad is tied to a place in the picture. Dragging a pad by itself leaves that behind. **Move all** brings it along.

## Scores

Real clips with a **pretend** camera shift in four directions, and the outlines put back exactly. Correct notes out of 1,108. These are not the real baseline.

| Shift, share of width | 10% | 15% | 25% |
|---|---|---|---|
| Each pad dragged by itself | 417 | 399 | 400 |
| **Move all** | **434** | **422** | **423** |

| Rule, set before measuring | Result |
|---|---|
| a. Real score unchanged | Passes. 108 and 103 of 277, all 72 rows the same |
| b. Move all scores at least as high in total at every size | Passes, by 17, 23 and 23 |
| c. Dragging one pad works as before | Holds. That code didn't change, and the app check confirms Move all is off until chosen |
| d. Moving all and dragging back changes nothing | Passes, even when pads leave the picture on the way |

Most of the gain is in `wood-walk` and the two drawing boards. `desk-paper` loses 2, 2 and 8 of its notes.

## Limits

- It moves outlines. It doesn't turn or resize them, so a camera at a new angle or distance still needs **Move one** and **Learn pads**.
- The scores assume a perfect drag. A hand is less exact, and a real move also tilts the picture.
- Not tried on a phone. Dragging while the camera runs is the part to check.

## Checks

Both apps build. 308 Swift tests ran with no failures, one of them skipped. 165 Python tests pass. The app check also covers renaming a pad between drags and pressing Done in the middle of one. No other screen changed. Pictures are in `build/screenshots/opus-r32/`.
