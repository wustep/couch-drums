# Round 39 · Record a pair for local review

None of the [83 earlier passages](r35/order-support.csv) matched both the requested order and the timing of a complete pair check. The app can now save that exact exercise for review. **Start pair check**, **Check again** and the sensitivity, timing and surface trials continue to run without making a recording.

## On Mac or iPhone

1. Go live with the mic and camera. Open **Settings → Practice** and pick two different physical pads.
2. Choose **Record pair** and confirm **Record camera and mic**. The click pauses, the four-beat count-in is skipped and any session-only earlier motion setting turns off. The recording uses the saved setup.
3. Alternate for four taps, then double the first pad and double the second. Leave the surfaces still for the final two seconds. The first cue is at 1.5 seconds. Subsequent cues are 800 ms apart. Rest runs from 7.9 to 9.9 seconds.
4. Wait for **Pair saved** and the movie export. Use **Show in Finder** on Mac or Files on iPhone. **Finish** ends the take early. A partial take preserves the prompts whose response windows closed, even if only one pad has been prompted.

The `Pair-*.drumsession` folder contains private camera frames, microphone audio, the speaker reference, setup and events. It stays on the device unless you choose to share it. Keep the folder together. The camera and mic are synchronized in `Review.mov`. The cue timeline and recorded notes are in `session.json`.

## What the score means

The saved score uses the input times of played notes. Each prompt allows 300 ms on either side. It counts a wrong first reply as wrong, even if the correct pad plays next. A second reply counts as an extra. Extra notes include those during the two-second rest. A missed cue can also be a timing or playing mistake.

The requested pad, the independently suggested mic label and the live instrument that sounded are distinct. The mic labeller looks for an attack in each prompt window. A silent window can have no label. A scrape can get a label. Check the raw recording before using those labels to assess accuracy.

```sh
.build/release/couch-drums-eval session "$HOME/Documents/Couch Drums/Pair-EXAMPLE.drumsession" --compare
```

The CLI prints the saved input score separately. It then compares recorded output and offline replay to the suggested labels. Both include the rest. Replay uses recorded callback times by default, without reproducing main-thread scheduling. Surface-assisted live choices are preserved in the events. The session evaluator uses camera choices.

## Capture boundaries

A later input block must reach the control thread after the last possible 5 ms surface window and one input buffer. The control thread waits for surface decisions and output commands, then collects the played notes before finishing. A stale impact from a prior guide is discarded using its generation. Audio, reference and slope streams stop at the exercise boundary. A note accepted just before the end keeps its actual later scheduled output time.

A queue drop, an input gap of more than one sample after the first window opens, manual finish or a half-second timeout prevents a full score. A pair needs both audio and a camera frame to be saved. Its streams are staged on the destination volume. A successful move publishes the complete folder before movie export. An early failure leaves no incomplete destination and a name collision preserves the existing file.

## Offline checks

The new generated example uses two separated pads and a simple moving target at 60 fps with 12 ms of simulated camera delay. It tests recording and compatibility. It is an easy case with no real-world scrape labels or learned room. It supplies no evidence of improved tabletop accuracy.

- At 64 and 32 frames, the generated exercise answered 8/8 prompts with zero extra notes. Omitting a tap gave 7/8 with seven independent labels. Both replays kept the omission. The review movie retained 9.9 seconds of audio.
- [The compatibility check](pair_recording.py) generates its own inputs. The previous evaluator opened both new folders. All eight reports per input size matched after excluding runtime costs and the new explanatory header. The legacy 24-tap example produced identical streams and identical metadata except for generated setup and kit UUIDs.
- Other tests cover two pads with the same display name, a wrong reply, a silent window, an input just before the end, an extra during rest, partial audio, abandoned drafts and save collisions. The offscreen controller checked normal check privacy, invalid selections, count-in, partial results and recovery.

To reproduce, supply a release evaluator built at `1e8c059` as the first argument. The compatibility check uses only generated inputs. The default replay comparisons also require the ignored local recordings.

```sh
swift test -c release
swift build -c release --product couch-drums-eval
python3 -B -m unittest discover -s eval -p 'test_*.py'
python3 -B eval/pair_recording.py /path/to/round38/couch-drums-eval .build/release/couch-drums-eval
for q in 64 32; do
  VECLIB_MAXIMUM_THREADS=1 python3 -B eval/check_replay.py --tag r39 --quantum "$q" --skip-build \
    --modes default --parts couch all confirm synthetic private holdout tile
done
bash scripts/build.sh
bash scripts/render.sh
```

All 223 Swift and 125 Python tests passed, including both callback sizes with a leftover impact from a previous guide. Both final grids matched all 78 saved conditions and event fingerprints at 64 and 32 frames. The four private tabletop excerpts stayed at 68/160 and 63/160. The separate six-pad generated rooms stayed at 480/573 and 478/573. The indoor control score stayed at 200/242 and the edited couch score at 171/210. No new real performance at the exact pair cadence was recorded.

The offscreen controls, Mac, simulator and unsigned device archive passed verification. The simulator build needed a retry with a five-second destination lookup timeout. The installed Mac executable matched the release build and reopened. No physical camera or microphone capture, live audio probes or phone share sheet were exercised.
