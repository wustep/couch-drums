# Opus round 23 · One page to start from

**[OPUS.md](OPUS.md) says where accuracy stands, what to try first on real devices, and what each round did.** No app change, and the real score is still 108 of 277.

## A correction

Round 14 said its new speaker check would be easy to take back because it was one commit. That is no longer true. I simulated the revert, and it conflicts with later rounds in the app, tests and renderer. If the check keeps saying **No click heard**, choose **Continue**. That keeps the default speaker values, which you can adjust under **Settings → Audio → Advanced**.

## Checked again from a clean clone

Round 18 did this at round 17. Five rounds have landed since, so I cloned round 22 (`ddb24ce`) into an empty folder and repeated it.

| | Result |
|---|---|
| Mac app, iPhone simulator app, unsigned iPhone device app | All build |
| Swift tests | 287 pass, 1 skipped |
| Python tests | All pass |
| Bundle ID, permissions, privacy manifest, export key | Verified for simulator and device |

Nothing was signed, archived or uploaded. `CFBundleVersion` is still `1`.
