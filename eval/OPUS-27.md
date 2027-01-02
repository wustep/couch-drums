# Opus round 27 · Tap a pad to hear it and change it

**Mix is now Sounds, and it only has what you hear.** On iPhone it fits one screen. No drum sounds different, no saved value changed, and the real score is still 108 of 277.

## The problem

- One sheet had three names: **Mix** on the button, **Sound & feel** in its title, **Level, pitch & samples** in Settings.
- To change a pad you picked it from a list, edited it, then scrolled to **Audition** to hear it.
- Readings were raw numbers, such as `0.850` for volume and `0.000` for the center.
- You could duplicate a kit but never delete one.
- Half the sheet was about how taps are sensed, which Settings also covers.

## What changed

- **Tap a pad to pick it and hear it.** Its drum and sliders are right below.
- **Plain readings:** 85%, Center, 30% left, +2.5. Left/right and pitch fill from the middle and land on zero easily. Pitch moves in half semitones and left/right in steps of 5%. Older in-between values stay until you move the slider.
- **Kits can be renamed, duplicated and deleted.** The last one stays, and the kit list offers any built-in kit that's missing.
- **One home for sensing.** Soft, hard, curve and **Camera only for this pad** are in **Settings → Playing**. The two exact levels are under Advanced.
- One word, **kit**, replaces sound, sound setting and setting.

## A bug fixed on the way

**Audio you replaced or removed stayed in the setup for good**, and went out with every export. It is now dropped when no pad uses it. Setups saved earlier are cleaned when you export them or next change their audio.

## Checks

- Both apps build. 292 Swift tests pass and 1 is skipped. 165 Python tests pass. The offscreen controller checks pass.
- Three new tests cover copying and deleting kits, kit names, and dropping unused audio.
- Of 414 pictures compared, only the renamed button on Mac and the **Settings → Playing** page changed. My comparison script had been pointed at the wrong folder in round 26, so I also repeated that round's check: 408 compared, none changed.
- **Not tested:** hearing it, dragging by touch, the menus, dialogs and file picker, and VoiceOver.
