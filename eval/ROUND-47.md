# Round 47 · Where the 169 errors went

[Native camera replay](error_budget.py) of `5326d00` on 277 targets. All [18 scores](r47/budget.csv) match [Round 46](r46/paired.csv). Pairs give **64 / 32 frames**. Single values apply to both.

**The mic missed 77 / 83.** In priority order, 1 had an unclaimed crossing 35–80 ms away, 4 passed only without rebound protection, 36 / 37 matched at 0.009 and 36 / 41 stayed unmatched. None was blocked by the 16 ms lockout.

**92 / 91 went to the wrong pad.** Columns 0–3 count right regional votes on those errors, starting at the newest frame. Picking each excerpt’s best offset (newest on ties) gives a **ceiling that uses the answers**. The app cannot do this live. Cost counts correct notes that vote contradicts.

| Excerpt | Right | Mic miss | Wrong pad | 0 | 1 | 2 | 3 | Best offset | Ceiling | Cost |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Board center | 22 | 4 | 18 | 2 | 5 | 7 | 4 | 2 | 7 | 5 |
| Board edges | 21 | 11 | 7 | 1 | 1 | 2/1 | 2/1 | 2/0 | 2/1 | 5/4 |
| Desk paper | 15/14 | 9 | 11/12 | 5 | 7 | 4 | 6 | 1 | 7 | 5 |
| Pen table | 10/6 | 30/36 | 2/0 | 1/0 | 1/0 | 2/0 | 0 | 2/— | 2/0 | 1/0 |
| Rapid pen | 7 | 11/12 | 5/4 | 0 | 2/0 | 3/2 | 1/0 | 2 | 3/2 | 1 |
| Tile | 3 | 0 | 7 | 2 | 1 | 2 | 4 | 3 | 4 | 0 |
| Notebook, first | 2 | 2 | 18 | 0 | 6 | 17 | 18 | 3 | 18 | 2 |
| Notebook, return | 2 | 1/0 | 19/20 | 0 | 8/9 | 15/16 | 19/20 | 3 | 19/20 | 1 |
| Wood | 26 | 9 | 5 | 0 | 3 | 3 | 1 | 1 | 3 | 6 |
| **Total** | **108/103** | **77/83** | **92/91** | 11/10 | 34/32 | 55/52 | 55/54 | — | **65/62** | **26/24** |

**Correct among heard notes.** Under 250 ms after the previous target, repeats scored 24 of 44 and switches 74 of 135 and 70 of 129, all about 55%. At 250–500 ms repeats scored 3 of 7 and switches 2 of 5 and 2 of 6. Longer gaps had 1 of 2 repeats right and no switches. First notes scored 4 of 7 and 3 of 6.

**Guide → play at 64 frames.** Median gaps compare accepted guide taps with all play targets. Scores compare guide review with heard notes.

- Board center went from 626 to 92 ms and 11/12 to 22/40 right. Of 18 errors, 14 were fast and 7 switched pads.
- Desk paper went from 346 to 106 ms and 12/12 to 15/26. Of 11 errors, 7 were fast and 4 switched.
- Tile went from 768 to 64 ms and 9/12 to 3/10. All seven errors were fast switches.

**Largest opportunity.** The notebook accounts for 34 of 61 fast-switch errors and 35 of 59 at 32 frames. Three frames back, the vote identified all 37 / 38 notebook errors but contradicted three correct notes. Both passages share one incomplete guide. Elsewhere it would recover 18 / 16 and contradict 46 / 42. All nine excerpts have been inspected and cannot validate a fix.

**Next experiment.** On unseen tabletops with complete guides, compare guide-selected timing against default on identical strikes. Balance repeats and switches at each tempo and count fixes and losses per setup.
