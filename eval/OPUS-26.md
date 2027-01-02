# Opus round 26 · Setups you can manage

**You can now delete, rename, duplicate and export any setup from its own menu.** Sounds, detection and the saved file format are unchanged, so the real score is still 108 of 277.

## The problem

Every template, copy and import added a setup to the list, and **nothing could remove one**. Two Starters looked identical. Copying meant typing into a second name field, and only the setup in use could be renamed or exported.

## What changed

- **A picture of each setup's pads**, so you can tell them apart at a glance.
- **A … menu on each row:** Rename, Duplicate, Export, Delete.
- **Delete asks first** and names the setup. The last one can't be deleted. Deleting the one in use switches to its neighbor.
- **New names are always free.** A second Starter is "Starter 2".
- **New layouts are pictures too.** Tapping one adds it, switches to it and closes the sheet.
- Importing the wrong kind of file now says "That file isn't a Couch Drums setup."

The sheet now has the same look as Settings. It uses shared parts from `Apps/SheetParts.swift`, which the next sheet can use too.

## Checks

- Both apps build. 289 Swift tests pass and 1 is skipped. 165 Python tests pass.
- New tests cover free names, and which setup comes next after a delete. The offscreen controller check adds, copies, renames and deletes setups, and confirms the last one stays.
- No other screen changed. I looked at the new sheet on Mac, iPhone, the smallest iPhone, sideways, and with large text.
- **Not tested:** the menus, dialogs and file pickers by touch, and VoiceOver.
