# Reply draft: Bayaan #315

**Status:** a draft only. Nothing is posted. Omar reads it first.

| Item | Value |
|---|---|
| Target | https://github.com/thebayaan/Bayaan/pull/315 (merged 2026-10-05) |
| Answers | Osman's approval comment of 2026-10-05, which flagged the `removeFromQueue` loading-state bug |
| Leak check | `rfc-leak-check.sh` with this text as an extra file: `CLEAN` (exit 0) |

## Before you post

1. Open drafts A, B and C first.
2. Replace `#TBD-A`, `#TBD-B` and `#TBD-C` with the PR numbers of draft A (`237-remove-from-queue.md`), draft B (`235-clear-cache.md`) and draft C (`218-early-play.md`).

## Reply

Paste everything below the line.

---

Thanks for the approval, and for the repro on the race guard. The follow-up is up as #TBD-A: when `removeFromQueue()` supersedes a load, it now clears `trackLoading` and the `'loading'` state itself (the winning op clears the flags, as you suggested), and the replacement track autoplays when the superseded op was going to play. It also pauses first when a removal empties the queue.

Two more player fixes from the same pass, each in its own PR:

- #TBD-B: Settings → Clear cache now stops the audio, clears the lock-screen controls, and keeps the player (before, nothing played after a clear until a restart). Please merge it after the `removeFromQueue` one.
- #TBD-C: a play tap before `setPlayer()` on a cold start waits for the player, instead of showing Pause with no audio.

On the optional nits: the new tests have no `as unknown as` casts. `accessibilityState={{busy}}` and a supersede check in the `catch` paths are not in these PRs; I can send both as one small follow-up.
