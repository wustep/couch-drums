# Start here: the overnight Opus rounds

Thirty-two rounds on `feat/opus-iterate`. The branch contains Astra's Round 47 and merges cleanly into `main`.

**Camera accuracy still blocks release.** The real score is 108 of 277 taps on the right pad, the same as when I started. I tried several ways to raise it, and none passed the rule I set beforehand. The app is easier to set up and use, and it can now record the new takes that accuracy work needs.

**Nothing here has run on a live camera, mic or speaker.** All testing was silent and offline.

## Try these first

About 20 minutes with a Mac and an iPhone, most important first.

1. **Speaker check.** Set up live play with the speaker on. It should play 3 to 12 clicks and move on. If it keeps saying **No click heard** at normal volume, choose **Continue** to keep the default values, and note which device it was. This check [missed the rule I set for it](OPUS-14.md#the-rule-i-missed). I shipped it because the old one accepted any sound. Later rounds build on it, so it can't be undone with a plain revert.
2. **Learn every pad.** The guide should move to the next pad by itself. If it stops hearing you, it offers **Hear softer taps** after six seconds.
3. **Play for a few minutes.** If "The mic stopped sending sound" appears while the mic is fine, that is a bug in [round 19](OPUS-19.md). Try a wireless mic if you use one.
4. **Knock the camera** a little while playing. The outlines should return to their pads in about a second. Then turn it far away. A **Camera moved** card should appear in a few seconds, and go away when you turn it back. Turn it away again, choose **Outlines** on the card and drag everything back into place at once. If the outlines ever wander while the camera is still, turn off **Settings → Camera → Follow camera shifts** and tell me.
5. **iPhone.** Look at setup, a check and Settings, then repeat with larger text. Scroll Settings with a finger starting on a slider, which should change nothing. Set Auto-Lock to 30 seconds, start a loop and leave it alone. The screen should stay on.
6. **Camera lag.** If you did the three claps in an older build, open **Settings → Camera** and choose **Use automatic lag**. I removed the clap step because it [often made playing worse](OPUS-9.md). There was no rule set in advance for that.
7. **Record new takes.** This is the step that can move accuracy. [Six surfaces, two takes each](OPUS-17.md#what-to-record), and put two surfaces aside in **Kept back** before scoring.

Before uploading to TestFlight, raise the build number if 1.0 (1) was already sent.

## What each round did

| | Changed in the app |
|---|---|
| [2](OPUS-2.md), [8](OPUS-8.md), [9](OPUS-9.md) | Setup says what to do next, resumes where you left off, and is three steps |
| [3](OPUS-3.md) | **Fast check**: two pads at playing speed |
| [7](OPUS-7.md), [11](OPUS-11.md) | The guide offers help when it can't hear you, and moves on by itself |
| [13](OPUS-13.md) | Check prompts large enough to read from the couch |
| [14](OPUS-14.md) | The speaker check recognizes its own click |
| [12](OPUS-12.md), [15](OPUS-15.md) | iPhone screens at real sizes and with large text |
| [22](OPUS-22.md), [24](OPUS-24.md) | Simpler Settings, one score format for every check, and **pad** and **outline** instead of zone |
| [26](OPUS-26.md), [27](OPUS-27.md) | Setups and kits can be renamed, copied and deleted. **Mix** is now **Sounds**: tap a pad to hear and change it |
| [28](OPUS-28.md) | Changing a pad while live no longer undoes **Follow camera shifts**, plus seven smaller fixes |
| [29](OPUS-29.md) | Outlines find their pads again after the camera is knocked. Before, this never worked on a plain table |
| [30](OPUS-30.md) | A **Camera moved** card when it went too far to follow, and seven fixes to following |
| [31](OPUS-31.md) | The big button on a check result is the next step, not always **Check again** |
| [32](OPUS-32.md) | **Move all** in Outlines: one drag after the camera moved, and the pads keep what they learned |
| [16](OPUS-16.md), [19](OPUS-19.md) | Bug fixes: audio engine, recordings, mic that stops, check results |
| [1](OPUS-1.md), [5](OPUS-5.md) | The guide can offer a camera-timing test, and sensitivity trials ask one clear question |

| | For accuracy work |
|---|---|
| [6](OPUS-6.md), [17](OPUS-17.md), [20](OPUS-20.md) | Record a full test take, score a folder of them, keep every fast phrase |
| [4](OPUS-4.md), [10](OPUS-10.md), [21](OPUS-21.md) | Ideas tested and not shipped |
| [18](OPUS-18.md), [23](OPUS-23.md) | The branch builds and passes its tests from a clean clone |
| [25](OPUS-25.md) | One command checks the audio engine for threading and memory bugs (none found) |

Reports, pictures and scores: `eval/OPUS-<n>.md` and `build/screenshots/opus-r<n>/` (pictures are local only).
