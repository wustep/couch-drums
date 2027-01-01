# Opus round 5 · One question when a tap moved

**No tracking change.** This round finishes the follow-ups from my review of [Round 45](ROUND-45.md).

A sensitivity trial sometimes hears a tap at a different time than the usual setting does. The new setting may be hearing the real tap, or a different sound. Only the player can tell, so the app asks.

| | Before | After |
|---|---|---|
| Saving | Tap **Review timing**, read a dialog, then save | Tap **Yes, save for all pads** in the card |
| Trying again | Not possible from this screen | The main button, **Try again**, repeats the taps with the trial setting |
| Several taps moved | Named only the first | Says how many |
| Size of the change | "Over 5 ms" | The measured time, such as "80 ms later" |
| Words on this step, buttons included | 81 | 26 |

- **Done** still keeps the previous sensitivity. Nothing is saved without the explicit yes.
- The scrape check still refuses a moved tap. It uses the same shorter sentence.
- On an iPhone in landscape, the yes button starts just below the visible area and needs a short scroll.

## Checks

- 259 Swift tests pass. One existing test now also covers the count.
- The offscreen controller check covers repeating the trial. The trial setting stays active, the saved setting does not change, and the player can still say yes afterwards.
- The Mac app and the iPhone simulator app build from the combined branch, which includes Astra's Rounds 45 to 47.
- I rendered every offscreen screen again. Only this result and the scrape result changed in this round.
- **Not tested:** a live mic, VoiceOver and large text.
