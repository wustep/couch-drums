# Opus round 4 · Why is playing worse than the guide?

**No tracking change. Two ideas were tested and neither shipped.** The round also corrects how we read the real score.

## Finished and unfinished guides

The app needs six accepted taps on each pad before it uses what it learned. In four of our nine real recordings, the mic heard too few guide taps, so the learned comparison never ran. The live app would not finish the guide in that state.

| Camera, no delay | 64-frame blocks | 32-frame blocks |
|---|---|---|
| Five recordings with a finished guide | 87 of 168 | 86 of 168 |
| Four with an unfinished guide | 21 of 109 | 17 of 109 |
| All nine, the number we usually quote | 108 of 277 | 103 of 277 |

The unfinished ones are `pen-table`, `pen-patterns`, `paper-lines` and `paper-return`. Quote the two groups separately. Accuracy still blocks release, because 87 of 168 is only 52%.

**With a finished guide, separate guide taps were right 52 of 60 times and heard notes in the playing that followed 87 of 135.** Speed is not shown to be the cause. [Round 47](ROUND-47.md) has only 14 heard notes with a longer gap before them, and 6 were right. Both my round 3 report and my review of Round 47 blamed speed, and both are corrected.

## The tests

Nine real recordings and 74 generated two-pad scenes, at four camera delays and both block sizes. I said beforehand that the generated scenes would choose a rule, and that I would drop it if it lost any correct real note.

### 1. Old motion left in the averages

The camera features include running averages of 52 and 150 ms, which can still hold the previous stroke. Seven variants shortened, rescaled or removed them.

- **Not the cause.** With no delay, no variant gained more than 2 of 277 real notes. The best result anywhere was 4 more, at 50 ms.
- The generated scenes chose the one-frame version. On the real recordings it lost up to 3 correct notes, so it was dropped.
- The three-frame version lost no real notes, and gained 2 at most. Choosing it now would mean picking a winner from the test recordings, for almost nothing.

### 2. Teach the guide from played notes

The fast check gives 16 notes whose pads are known. This test added the first 16 heard notes of each passage to the guide and scored only the notes after them. Three recordings were too short to leave any.

| Camera delay | Real, 64 frames | Fixed | Lost | Generated scenes, net |
|---|---|---|---|---|
| 0 ms | 45 → 50 of 70 heard | 7 | 2 | −9 of 2,089 |
| 30 ms | 44 → 49 of 70 heard | 7 | 2 | +11 of 2,084 |
| 50 ms | 42 → 43 of 70 heard | 7 | 6 | −21 of 2,073 |
| 80 ms | 46 → 42 of 70 heard | 5 | 9 | −76 of 2,075 |

- **Dropped.** It loses correct real notes at every delay and makes one generated family worse at every delay.
- The gain with little delay is 7 fixed against 2 lost, which could easily be chance. It deserves another look when we have new recordings.
- Using only the played notes, without the guide, was worse.
- My first run also learned from two-hand chords, which the fast check never contains. I removed them after seeing that result. It did not change the decision, and the ledger keeps both versions.

## What this suggests

In the five finished recordings, the learned evidence barely separates the two pads. A score of 0.5 is a coin flip and 1.0 is perfect. They average 0.56, and the generated families average 0.75 to 0.88. So adjusting a threshold will not fix it, and **the generated scenes are much easier than real tabletops**. That separation check came from scratch analysis and is not in the ledger.

The next real step is new recordings with finished guides. More tuning on these nine is unlikely to help.

## Checks

- The [runner](played_examples.py) builds `46c834d` with [the study patch](opus4/study.diff) and writes [totals only](opus4/scores.csv). With the patch active but set to change nothing, every note matched the normal build.
- Baselines match the Round 47 ledger for all nine recordings at both sizes.
- 147 Python tests pass, four of them new. No app or tracking code changed in this round.
- **Not tested:** the 15 six-pad rooms, since nothing passed the first step.
