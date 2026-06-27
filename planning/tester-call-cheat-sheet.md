# Tester call cheat sheet — "the build isn't working" (Android, 15 min each)

For the 3 live calls with public-beta Android users whose build doesn't work.
Goal of each call, in priority order:

1. **Pin the failure mode** (which of A–E below) — 5 min.
2. **Capture the 6 data points** so we can pull their server-side Sentry/PostHog
   event after the call — 3 min.
3. **Run the clean-reinstall A/B live** (often fixes it AND tells us it's stale
   state) — 3 min.
4. **Get them on the diagnostic build** if the app launches at all — 2 min.
5. Thank them + next step — 2 min.

You will not fix it on the call. The win is leaving with (a) the failure class
and (b) enough identity/time to find their data. Everything else is bonus.

---

## 0. Before the call (have open)

- Sentry → Issues, filtered to `environment:production`, ready to search by
  device + time.
- Play Console → Internal/closed testing → testers list (to confirm their
  Google account email is on it).
- The diagnostic APK ready to share: `qariah-3.1.8-1310-diagnostic.apk`
  (prod-QF, env-faithful with the public beta; auto-reports `boot_step`,
  `diagnostic-js-stall`, native ANRs, device tier). On Google Drive or hand
  via WhatsApp.

---

## 1. Open (1 min)

> "Thanks so much for hopping on — your phone is exactly the kind we need to
> test on, so this is really valuable. I'm going to ask a few quick questions
> and maybe have you tap through a couple things. No wrong answers."

---

## 2. The one question that splits everything (ask first)

> **"When you open Qariah — what actually happens? Walk me through it."**

Let them describe it, then place it in ONE bucket:

| Bucket | What they say | What it likely is | On the call |
|---|---|---|---|
| **A. Can't install / can't find it** | "It won't install", "I don't see it", "it says not available" | Play **access** — wrong Google account on testers list, or didn't accept the test invite | Confirm the **exact Google account email** on their phone's Play Store. That's the fix. |
| **B. Installs, won't open / closes instantly** | "It opens then closes", "flashes and disappears" | Native crash (libc **SIGABRT #143**, or boot crash) | Get device + **time of last crash**. Try clean reinstall (§4). |
| **C. Stuck on logo / loading forever** | "Just sits on the logo", "spinning and never loads" | **slow-cold-start (our #1 issue)** / boot-not-completed / catalog stall | Network? Fresh vs update? Clean reinstall (§4). Then diagnostic build. |
| **D. Opens & works, but audio stops** | "Plays then stops when I lock the phone / switch apps" | **OEM battery kill** (Samsung/Xiaomi/OnePlus restricting the app) | Walk to battery-unrestrict (§5). |
| **E. Opens, but X is broken** | "Sign-in fails", "this button does nothing / 404" | Feature bug (e.g. #138) | Get the **exact screen + tap**. Screen-record if they can. |

> If they're vague, the disambiguator is: **"Does it ever show you the list of
> reciters, or do you never get that far?"** Never get there → A/B/C. Get there
> then fails → D/E.

---

## 3. Capture these 6 — every call (write them down)

These let us find their actual event in Sentry/PostHog afterward.

1. **Phone model** — exact (e.g. "Samsung Galaxy A15", "Xiaomi Redmi Note 12").
2. **Android version** — Settings → About phone → Android version. (Samsung:
   also the One UI version.)
3. **App build number** — in the app: Settings → About → it reads
   **`3.1.8 (NNNN)`**. The `NNNN` is what we filter on. *(If the app won't open,
   skip — bucket A/B/C is the answer instead.)*
4. **Roughly when it last failed** + their **timezone/country** — so we can
   window the Sentry search.
5. **Google account email** on their Play Store — confirms testers-list access
   AND is how we identify their session.
6. **Did an earlier version ever work?** Regression (worked before) vs
   never-worked is a big fork for us.

Bonus if natural: free storage left, wifi vs mobile data vs offline when it
fails, whether it fails *every* time or *sometimes*.

---

## 4. Live test — the clean reinstall A/B (do this on B and C)

Stale local state from repeated installs can hang the loading spinner; a clean
wipe often boots fine. This both **fixes them** and **tells us it's state, not
code**:

> 1. "Long-press the Qariah icon → App info → **Uninstall**." (or Settings →
>    Apps → Qariah → Uninstall)
> 2. "Reopen the test link / Play Store and **install fresh**."
> 3. "Open it — does it get past the logo now?"

- **Boots now** → it was stale state (a known class). Note it; they're unblocked.
- **Still stuck** → real boot bug on their device. Prime candidate for the
  diagnostic build (§6) — this is the gold case.

---

## 5. If bucket D (audio stops in background)

> "Settings → Apps → Qariah → **Battery** → set it to **Unrestricted**
> (Samsung: 'Allow background activity' on / remove from 'Sleeping apps')."

Then: lock the phone, play for ~1 min — does it keep playing? This is the OEM
battery-restriction kill we already fixed the prompt for; the call confirms
whether the prompt reached them.

---

## 6. Hand off the diagnostic build (B, C, E — if the app launches at all)

> "I'm going to send you a special version that looks identical but quietly
> records where it gets stuck. Install it over the current one — your data
> stays. Then make it fail 2–3 times like before and force-close it. It sends
> me the details automatically."

- File: `qariah-3.1.8-1310-diagnostic.apk`.
- **Downgrade trap:** if their installed build number is **higher than 1310**,
  Android blocks the install. Have them **uninstall first**, then install the
  diagnostic.
- After they repro, filter Sentry: `diagnostic_build:true` + their device +
  `boot_step` / `diagnostic-js-stall` / `ram_tier`.

---

## 7. Close (2 min)

> "This is exactly what I needed — jazakAllah khair. I can see what's happening
> on my end now and I'll follow up. If the special version I sent ever acts up,
> just force-close it; it's still sending me what I need."

---

## After all 3 calls — what we do with it

- Sort the 3 into buckets. If 2+ land in **C (stuck on logo)**, that's the
  slow-cold-start cluster — the **S34.1 init-timing probe** (`slow_init_service`
  tag) + the **`app_memory` context** shipping in build 1313+ will decompose it.
- For each, pull the Sentry event by device + time + (if known) the Google
  account; cross-check release/dist = their build number.
- Bucket A → add their email to the testers list (no code).
- Bucket B → check #143 SIGABRT recurs on their model; the `app_memory` context
  (1313+) will tell us if it's OOM-adjacent.
- File/append GitHub issues for anything net-new; the triage bot now labels
  user-impacting signals.

---

## Quick reference — failure → our known issue

| They report | Our issue | Status |
|---|---|---|
| Stuck on logo forever | slow-cold-start (QARIAHV2-G), boot-not-completed (#122) | #1 issue; decomposing via S34.1 probe + app_memory (1313+) |
| Opens then crashes | libc SIGABRT (#143) | seen on old build 1255; app_memory context shipping to classify OOM-vs-logic |
| Audio stops when backgrounded | OEM battery kill | prompt fix shipped (S33.2, 1303+) — call confirms it reached them |
| Can't install / find it | Play testers-list access | no code — confirm Google account email |
| A screen 404s / feature broken | #138-class | per-report |
