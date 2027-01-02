# Opus round 12 · iPhone screenshots at real sizes

**Every earlier iPhone screenshot drew the app smaller than a phone does.** They are made on a Mac, where standard text is smaller: 11 points where an iPhone uses 15, and 13 where it uses 17. The canvas also ignored the space an iPhone keeps free around its edges. Screens that looked fine were too tight, mostly on the smallest iPhone size and in landscape.

Tracking is unchanged, so **the real score is still 108 of 277.**

## The screenshots

`scripts/render.sh` now draws phone screens with iPhone text sizes, and with the space left inside the safe areas:

| Screen | Before | Now |
| --- | --- | --- |
| Upright, 393 × 852 iPhone | 393 × 789 | 393 × 759 |
| The same iPhone on its side | 844 × 390 | 734 × 372 |
| Smallest, zoomed 320 × 568 | 320 × 550 | 320 × 548 |

`scripts/PhoneText.swift` holds the sizes. It is used only for screenshots and is not part of either app.

## What did not fit, and now does

- **Retry, Next, Done and Again were cut to one letter** on the smallest screen. The buttons now keep their words, and "Pad 3 of 9" shortens to "3/9" or goes away.
- **The camera rate in landscape showed "…".** It now reads "30 fps", and the hit bars beside it are narrower.
- **Quick check wrapped** on the smallest screen. The two buttons there now say **Learn** and **Check**.
- **The first screen needed scrolling** on the smallest screen. It now fits.
- **Sound names had uneven sizes** in landscape and on the smallest screen. They now share one size.
- "Take saved · 14/16 fast taps right" is now "Saved · 14/16 fast taps right", which fits on one line on a regular iPhone. This also changes the Mac.

## Limits

- **This is still not an iPhone.** No iPhone simulator is installed here. Button padding is my estimate, and sliders, switches and menus are still drawn as Mac controls. Check the small and landscape layouts on a device before release.
- Only the default text size is covered. Larger text set in iOS Settings is untested.
- On the smallest screen the sound names are small, and the speaker step takes three lines.
- With nine pads, the pad buttons show names without drawings while learning on a regular iPhone. Earlier screenshots showed drawings there.

## Checks

- "Before" and "after" images use the same new renderer, so they show only the app's changes. 66 iPhone screens and two Mac screens changed.
- I looked at contact sheets of nearly all the iPhone screens with the new text sizes, and at the affected ones again after the fixes.
- 271 Swift tests pass and one study is skipped by default. 153 Python tests pass. Both apps build, and the offscreen controller checks pass.
