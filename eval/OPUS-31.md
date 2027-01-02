# Opus round 31 · The big button on a check result is the next step

**Every check result used to end in a big "Check again" button, even when the sheet itself suggested a fix.** Repeating a check without changing anything rarely changes the result. Now the big button is that fix, and **Check again** sits beside it.

## What changed

| The sheet says | Big button before | Big button now |
|---|---|---|
| Try another mic sensitivity, camera timing or surface audio | Check again | **Try…** |
| All right, now try playing fast | Check again | **Fast check** |
| A pad is often taken for another | Check again | **Relearn** that pad, then the check starts again by itself |
| Anything else | Check again | Check again |

- **Relearn** becomes the big button only when a pad got fewer than three of four taps right. That is the bar the app already uses. Other pads keep their smaller **Relearn** link.
- The score is green only when every tap was right. Before, even 0 of 8 was green.
- Each action appears once per sheet, and no text was added.

## Limits

- I haven't watched anyone use it. Whether **Relearn** fixes a mixed-up pad more often than moving its outline is not measured.
- On a small iPhone the two buttons stack, which leaves about 50 points less for the results above. They scroll.

## Checks

Both apps build. 307 Swift tests ran with no failures, one of them skipped. 165 Python tests pass. The real score is unchanged: 108 and 103 of 277, all 72 rows the same. Of 434 screens, the 23 that changed are all check results. Pictures are in `build/screenshots/opus-r31/`.
