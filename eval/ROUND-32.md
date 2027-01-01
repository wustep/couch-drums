# Round 32 · Try the pair before playing

After learning both microphone pads, **Check pair** starts eight alternating prompts and a short rest. The first prompt is the pad just reviewed. The invitation is available even when the six guide taps look clear. Existing overlap, posture, sound and weak-guide advice stays visible. **Done** still goes straight back to playing. Relearning from a previous check keeps **Check again** and returns to the original order.

The results bar could also show an old score after a new guide was saved. Saving or forgetting a surface now clears that score. Cancelling a fresh guide before saving leaves the existing result available. Relearning from the results view keeps a copy of the previous prompts separately.

## Why offer a check after a clear guide?

The first pad in a fresh setup has no learned rival to compare against. The second pad's guide tests one hand at a time. Fast returns and simultaneous movement later in a performance can look quite different.

The [offline comparison](r32/pair-offer.csv) replays nine private takes and the fifteen original generated pairs at 64 and 32 frames, each with 0, 30, 50 and 80 ms of additional camera delay. The evaluator withholds each example from its own guide review. The table below uses the simulated initial learning order and the second pad's review. It counts only exercises where two usable profiles were learned without a majority conflict or a weak-pair warning. Some can still have other setup advice.

### Private recordings at native timing

| Take | Second pad guide, both sizes | Later correct, 64 | Later correct, 32 |
|---|---:|---:|---:|
| Board center | 5/6 | 22/44 | 22/44 |
| Desk paper | 6/6 | 15/35 | 14/35 |
| Tile | 5/6 | 3/10 | 3/10 |
| Wood | 6/6 | 26/40 | 26/40 |
| **Total** | | **66/129** | **65/129** |

The four takes had 107 timed matches at each size. Of those, 41 and 42 went to the wrong pad. Tile's second pad went from five out of six guide examples to zero out of five later targets at both sizes. Board edges already received a weak-pair warning. The other four real exercises did not complete two usable profiles. They remain in the ledger.

### Generated pairs at native timing

Eleven of fifteen exercises qualified for the new invitation. They had 435 correct assignments out of 490 targets at each size, with 475 timed matches. The other four exercises already received a warning. These are repeated measurements of the same exercises at two block sizes.

### Scope and checks

Each original and updated executable produced identical guide diagnostics and post-guide performance traces across all 192 conditions. The reference event digests agree with [Round 31](ROUND-31.md). The guide review uses only setup taps. The later targets measure the original performance. Whether the invitation helps a player adjust the setup still needs live testing. Detection is unchanged.

The offscreen controller test starts with a completed eight-tap result, cancels an attempted guide, saves two new profiles from synthetic motion and microphone windows, and checks that the old score goes away. It tests a direct return to playing, camera-only fallback, the first cue and a relearn that must preserve the previous prompt order. It also checks that forgetting a guide clears the result. The controller runs without opening audio devices. The preview layouts cover a narrow phone, landscape phone and Mac.

All 190 release Swift tests and 100 Python tests passed. The Mac and simulator builds and unsigned device archive passed the bundle checks. This round did not include a physical iPhone session.

## Reproduction

Use the fingerprinted generated folder from [Round 31](ROUND-31.md#reproduction). To repeat both runs, pass the archived Round 31 executable with `--exe` and choose a separate `--out` path. The real takes stay in their ignored local directories. The ledger audit requires no recordings.

```sh
swift test -c release
swift build -c release --product couch-drums-eval
VECLIB_MAXIMUM_THREADS=1 python3 -B eval/pair_offer.py --inputs build/r31/standard/two
cmp build/r32/pair-offer.csv eval/r32/pair-offer.csv
python3 -B -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
bash scripts/render.sh
```
