# Opus round 18 · The branch as you will receive it

I cloned the pushed branch (`3c7a985`) into an empty folder and built and tested it there, to catch anything that only worked on this machine. **Nothing was missing.** No app or tracking change.

## Results

| In the clean clone | Result |
|---|---|
| Mac app | Builds, ad hoc signed |
| iPhone app for the simulator | Builds |
| iPhone app for a real device, unsigned | Builds, arm64, 8.8 MB |
| Swift tests | 280 pass, one study skipped by default |
| Python tests | 162 pass |

Astra's last commit (`a890d84`) is included, and the branch merges cleanly into `main`.

## What TestFlight needs

`eval/check_bundles.py` already checked the bundle ID, the privacy manifest and that the encryption key is unset. It now also checks the built iPhone app for:

- the camera, microphone and local network permission texts, and
- **a stated reason for each restricted API the app uses.** The app uses two, saved preferences and the system clock, and the manifest covers both. If a later change starts reading something like file dates or free disk space, this check names it before App Store Connect does.

Both the simulator and device builds pass.

## Before you upload

- **Raise the build number if you have already uploaded 1.0 (1).** `CFBundleVersion` is still `1` in `Apps/Info.plist`, and App Store Connect needs a new number for each upload. I left it alone in case your TestFlight checkout sets it.
- I did not sign, archive or upload anything, and did not open the TestFlight checkout.

This round also corrects the [round 17 report](OPUS-17.md): twelve new takes give at most 192 labelled taps, not more than the 277 we have.

## Checks

- Three new Python tests cover the restricted API check, including an API the manifest leaves out. 165 Python tests pass.
