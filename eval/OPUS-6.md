# Opus round 6 · A complete test take in one recording

**No tracking change, and nothing was recorded.** This round makes it easy to record the test material that accuracy work is missing.

## Why

[Round 4](OPUS-4.md) showed that more tuning on our nine real recordings is unlikely to help. All nine have been inspected before, and four never finished their guide. The next step needs new recordings with a finished guide and normal playing, and with known pads.

## How to record one

1. Set up two pads, go live with the mic, then open **Settings → Practice → Record pair**.
2. Choose **Record slow and fast taps**.
3. Follow the prompts for six taps on each pad.
4. Play the two [fast check](OPUS-3.md) phrases. The take saves itself after the second one. It takes about 20 seconds, and 42 at most.

Then score it on a Mac:

```
couch-drums-eval session FOLDER
```

The report gives the live result, a replay with the setup as saved, and a replay that learns both pads again from the recorded guide taps. Use the last one to compare tracking changes, because a saved guide only fits the camera features it was made with.

**To keep the recordings a fair test, decide on the tracking change before replaying them.** Different surfaces, rooms and light will help more than many takes of one table.

## When a phrase gets labels

Labels come from the known order, never from the pad the app chose. A phrase is left unlabelled if:

- the mic did not hear exactly eight taps, after one retry,
- it had not ended when the recording stopped, or
- the app lost any audio events during the take.

## Limits

- It measures pad choice only. A phrase with the wrong number of taps gets no labels, so missed taps cannot be counted here. A missed tap plus an extra sound still adds up to eight and would be labelled wrongly, so look at the taps before trusting a badly scored phrase.
- It assumes you played the order shown. One missed tap and one stray sound can still cancel out. Check the saved review movie if a score looks odd.
- Takes contain camera and mic input. They stay on the device unless you share them.

## Checks

- 264 Swift tests pass, five of them new. They cover label order, retries, lost events, damaged files and older takes. 147 Python tests pass.
- A generated take goes through the recorder, the audio queues, the saved files and the replay. Its short first attempt is left out, and both block sizes score 16 of 16. This shows the path works and says nothing about real accuracy.
- An offscreen controller check covers automatic saving, **Finish**, stopping the session and the ordinary recording.
- Both apps build. No existing screen changed.
- **Not tested:** a live recording, and the dialog's appearance.
