# The "update available" card on Listen

Source: sprint 55 task 1 (update prompt). Settled by the owner on 2026-11-21 (proposal artifact RKy2BY7LiADedLHwK5gkBf, reply "1a 2n 3y 4y"):

- 1A: the app learns the newest build from a field that we set in `catalog-version.json` when a production rollout reaches 100%.
- 2N: no blocking "must update" screen. Only a card that a person can close for 7 days.
- 3Y: one local "Update available" notification for each new recommended build, from the existing background task.
- 4Y: the check goes upstream to Bayaan too.

## The decision the owner makes
How big is the card? A: a card with a title, one line of text and a filled "Update" button. B: a one-line banner with an outlined "Update" chip.

## Screens
- `components/RecitersView.tsx` (Listen): the card sits above the "Browse by" card (`components/hero/ListenTabTopGrid.tsx`), only when an update is available and the card is not hidden.
- The system notification (Android shade, iOS banner): one cell, the same for both options.

## Content
- `new string` title: "Update available"
- `new string` body (A only): "A new version of {{appName}} is ready."
- `new string` action: "Update"
- `new string` action label (a11y): "Update {{appName}} in the store"
- `new string` close label (a11y): "Hide for a week"
- `new string` notification title: "Update available"; body: "A new version of {{appName}} is ready. Tap to update."
- Existing: the Listen top card (`qariah:listenTop.*`), "Continue Listening", the reciter names Maryam Amir, Zeina Chewaf, Assiatou Jallow (catalog), the surahs Ya-Sin and Al-Kafirun.
- The Arabic of the new strings: rows 632-638 of `planning/pass-c/arabic-review/ui-strings.csv` (not reviewed; built from reviewed words: الإصدار, تحديث, تطبيق {{appName}}).

## States
Default only (an update is available). When no update is available, or the card is hidden, the screen is the current Listen screen with no change.

## Out of scope
The store pages, the Android in-app update sheet (Google's own UI), the tablet layout (the card sits in the 720 pt column like the rest of Listen), and the Settings toggle of the notification (it uses the existing "New features" toggle).
