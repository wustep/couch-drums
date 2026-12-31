# Round 19 · Which pad needs work?

On the private board-edges excerpt the default tracker at native timing sent all 29 emissions to the left side. It got 17 of 18 left-hand contacts right and none of the 21 right-hand contacts. A single hit percentage can conceal a failure that specific. A high score on isolated training taps also gives little information about alternating hands.

## Using the check

In **Settings → Practice → Check a pair**, choose any two physical zones. The suggested pair is snare and hi-hat when available. Start with the camera and microphone already active. Follow the eight visual cues, then rest for two seconds. The sequence takes 9.9 seconds. The existing Quick check still prompts twice per zone in spatial order.

Open **Details** or the list button on either result. The report separates missed prompts, wrong pads and extra notes. It names a mistaken pad only when one other pad leads the single-pad errors outright. A multi-pad first strike counts as wrong, with the remaining notes counted as extras. A rest hit is already part of the extra count. It can indicate noise, movement, ringing or another input. The app makes no automatic diagnosis.

**Relearn** runs the six-tap guide just for the selected pad. After reviewing the guide, **Check again** repeats the same sequence so the player can see whether the change helped. The two pads can share a sound and name. The check uses their physical zone IDs and numbers duplicate names in the interface.

## Evidence and limits

The first cue appears at 1.5 seconds. Consecutive targets are 800 ms apart. The first response within 300 ms either side of each target is scored once. Unfinished prompts stay out of the result. This deliberately forgiving prompt test measures whether the expected pad responded. It cannot establish fast-roll accuracy or replace the independent ±35 ms offline evaluation. The cues do not enter the classifier. No camera frames, mic samples or takes are saved by the check.

We also considered warning when motion inside another outline dominates five of six guide examples. On one real two-hand guide, the result changed from five examples to three after accounting for unequal outline areas. Another guide showed clear separation yet frequently confused the hands during rapid playing. The app leaves the guides intact and lets the player test both sides before deciding what to change.

The Swift suite checks separate identities for identical instruments, exact cue order, incomplete windows, overrun, unsorted hits, tied mistakes, simultaneous notes and preservation of the existing four-field recording score. The controller check runs without starting a device and exercises the return from relearning to the original pair. In the 320-point preview, displaying both counts and percentages had clipped both figures. Small layouts now display the counts directly. Device camera behavior and how reliably a player can follow the cues still need live evaluation.

```sh
swift test -c release
python3 -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
bash scripts/render.sh
python3 eval/check_replay.py --tag r19
```

All 144 Release Swift tests and 36 Python tests passed. A boundary test caught an early strike counted briefly as an extra when its timestamp exactly equaled the start of an open window. The scorer now holds it until the window closes and includes both endpoints. This correction affects the practice report only.

The replay comparison matched all **140/140** [Round 13 conditions](r13/scores.csv), including all eight dense couch conditions, 60 indoor, 40 synthetic and 32 private. Native correct/emitted counts remained 473/610 by default and 471/624 with Ensemble for synthetic scenes. Private real clips scored 61/108 and 62/112 respectively.

## Why the camera ranking stayed unchanged

We tried three ways to use motion in the local patch at 25–30 fps. Each variant could only exchange a learned single-pad winner for a separate learned pad. No extra voices, time shifts or changes to cold guides were permitted. The baseline reproduced all 36 default take/delay scores on these two sets. Cells show change in correctly assigned notes at 0 / 30 / 50 / 80 ms. All emission counts and complete chord counts held steady.

| Support added to the primary ranking | Private real | Synthetic |
|---|---:|---:|
| Current patch similarity | −3 / +1 / −1 / −4 | +2 / +2 / +11 / +1 |
| Patch projection scaled by current and guide strength | 0 / +4 / +2 / +1 | +4 / +5 / +8 / +1 |
| Rise above recent motion | −1 / +4 / +2 / 0 | +1 / −4 / −6 / −1 |

The middle variant at native timing corrected four private assignments and spoiled four. Only three related excerpts from one performer had both guides. The synthetic gain came mainly from the side-desk scene. These development results offer too little evidence to change the detector.
