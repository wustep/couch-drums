# Opus round 19 · Recordings, mic and check results

Round 16 only skimmed the code for recording, MIDI export and check results. I read it closely this time and fixed five problems. No tracking change: the real recordings still give **108 of 277** taps on the right pad at 64 frames and **103** at 32, with no row different.

## Fixed

1. **A stopped mic went unnoticed.** The app already stops with a message when the camera goes quiet, but had nothing for the mic. If sound stopped arriving without a notice from the system, play just went silent. Now **The mic stopped sending sound. Tap Go live to reconnect.** appears after two seconds.
2. **A pair check could praise a rest it never heard.** With the mic gone, it still showed "0 during the 2.0s rest" in green. It now asks you to check again. Trial and scrape checks already did this.
3. **One odd camera frame could make a take unreadable.** A frame without a usable camera time gets its arrival time, which is later, so the next frame seems to go back in time. The take saved normally and then could not be opened. Such a frame is now skipped.
4. **A failed or very short recording left a broken folder** in Couch Drums, with camera data and nothing to open it with. Every take is now built out of sight and appears only when complete, as pair takes already were. The message also says what happened instead of calling the file corrupt.
5. **A partial pair take had a green check.** It now has the same warning sign as partial MIDI, and so does a take without a complete fast phrase.

MIDI export had nothing to fix.

## Limits

- I can't say how often 1 and 3 happen on real devices. I found them by reading, and the tests feed in made-up input. **The mic message needs a device check:** play for a few minutes on Mac and iPhone, with a wireless mic if you use one, and make sure it never appears by mistake.
- A take is still lost if the disk fills up while recording.
- A fast phrase with one missed tap and one extra sound still counts as eight taps and gets wrong labels. The reports for rounds 6 and 17 said a missed tap never gets labels. I corrected both.

## Checks

- Both apps build. 286 Swift tests pass and one study is skipped by default. 165 Python tests pass.
- Six new Swift tests cover stopping before the first frame, abandoned takes, out-of-order frames, the mic clock, ten sample rates and a finished take. A new controller check covers the mic message and the unheard rest.
- I confirmed that the tests for broken folders, out-of-order frames and the unheard rest fail without their fixes.
- Of the standard screens, only the small iPhone's partial pair take changed. The pair is in `build/screenshots/opus-r19/`. I did not redraw the large-text screens.
