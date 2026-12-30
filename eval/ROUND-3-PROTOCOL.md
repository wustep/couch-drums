# Round 3 evaluation protocol

The comparison starts at `f04223e`. Keep the couch template, camera crop, fixture labels, ±35 ms assignment and zero look-ahead unchanged. The chronological midpoint between the groups containing strikes 314 and 315 is 38.766667 s. Treat frames and strikes strictly before that boundary as development data. Score predictions on their own side of the boundary, including extras. During test, carry forward only causal tracker and detector state. This is a within-performance split. Earlier rounds used this whole recording.

The dev decoder stops at the boundary. The training command skips audio and exports motion only. Fit the shared network on the 235 dev groups plus off-beat negatives. The six synthetic scenes are regression checks, including the irregular pairs. They are available during development. Never train on their test scores or read the last 210 strikes to change the network, polygons or thresholds.

Compare the following candidates at 64 frames, with prediction disabled and enabled at 0, 30, 50 and 80 ms of injected frame delay.

- **regional** uses the original Round 2 visual proposal before microphone disambiguation. All candidates share the same onset and velocity path.
- **flow** adds limb separation and a causal compact-tip repetition predictor.
- **temporal** replaces the ambiguous-frame rule with shared spatial and temporal inference. Direct contacts and the visual repetition predictor stay in place. Its second output scores camera-only strike peaks.

Use **mean zoned F1** over the three delayed conditions with prediction enabled. Choose temporal if it beats flow on the held-out split by at least 0.02 and loses at most 0.01 averaged equally over the six synthetic scenes and three delays. Otherwise use flow. Report both, including regressions. Freeze the candidates before computing the held-out results. Keep 32 frames, camera-only mode, separate pad counts and the zero-lag full fixture as diagnostics.

Rebuild the weights with Python 3 and NumPy 2.5.1 after a release build.

```sh
mkdir -p build/r3
.build/release/couch-drums-eval training fixtures/couch-drums.mp4 build/r3/train.json
python3 eval/train.py build/r3/train.json
swift build -c release
```
