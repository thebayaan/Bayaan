# Contributing to Qariah — Replit + iPad workflow

Welcome! This guide is for contributing to Qariah from Replit on an iPad using
the Expo dev client. It is intentionally short. The deeper rules live in
`CLAUDE.md` and `CONTRIBUTING-QARIAH.md` — read those if you need more depth.

---

## Your setup (one-time)

1. **Fork the repo on GitHub.** Go to `https://github.com/omar-zarka/qariah-v2`
   and click "Fork". You'll work in your fork; PRs flow back to the upstream.
2. **Open the fork in Replit.** Use Replit's GitHub import — it gives you a
   full shell + git in the browser.
3. **Install the dev client on your iPad.** The repo owner will send you an
   install link (an ad-hoc `.ipa`). Tap it on the iPad, allow the profile in
   Settings → General → VPN & Device Management, and you're set. This is a
   one-time install — your JS changes will flow over the air after this.

---

## Your day-to-day loop

1. **Make a branch.** Never commit to `qariah-main` directly.
   ```
   git checkout -b feat/short-description
   ```
2. **Edit code in Replit.** Save, commit, push.
   ```
   git add -p
   git commit -m "short description of what changed"
   git push -u origin feat/short-description
   ```
3. **See your changes on the iPad.** ~60 seconds after `git push`, GitHub
   Actions publishes your branch's JS bundle to EAS Update. On the iPad,
   open the dev client, shake to open the menu → "Extensions" → pick your
   branch. The app reloads with your changes.
4. **When you're ready for review, open a PR.** Go to your fork on GitHub,
   click "Compare & pull request", target the upstream `qariah-main` branch.
   Claude will auto-review within a few minutes; the owner will then review
   and merge.

---

## What you can change freely

- **Copy and text** — any user-facing strings, except inside
  `config/branding.{js,d.ts}` (those need owner review).
- **Playlists and curation data** — `data/reciterCollections.ts`,
  `data/availableTafaseer.ts`, `assets/data/catalog.json`.
- **Styling, colors, layout** — anywhere except `config/branding.js`.
- **New images / assets** — drop into `assets/`. Keep file sizes reasonable
  (compress before adding; aim for <500 KB per image).
- **New JS/TS components and screens** — go for it.

---

## What needs to ask first (don't touch without checking)

- **`config/branding.js` or `config/branding.d.ts`** — owner-only.
- **`config/featureFlags.ts`** — these affect what users see; ask before
  flipping a flag.
- **`package.json` or `package-lock.json`** — new npm deps mean a dev client
  rebuild. Ask first.
- **`ios/`, `android/`, `Podfile`, `app.config.ts` plugins** — native code.
  Same deal — dev client rebuild needed; ask first.
- **`DIVERGENCE_LEDGER.md`** — if you're touching anything that diverges
  from upstream Bayaan, the divergence has to be logged here. The owner will
  help with the entry.

---

## Hard rules (do not break these)

1. **No force-pushes.** Ever. If you mess up a branch, ask for help.
2. **No `--no-verify`.** Pre-commit hooks exist for a reason.
3. **Never amend commits that have already been pushed.** Make a new commit
   instead.
4. **No hardcoded "Bayaan" or "thebayaan.com" strings** anywhere outside
   `config/branding.{js,d.ts}`. CI will fail your PR if you do.
5. **One PR per logical change.** Don't bundle unrelated changes — it makes
   review hard.

---

## When something breaks

- **Dev client crashes on launch:** open it again — usually a transient
  bundle issue. If it persists, switch back to the `qariah-main` branch in
  the dev client menu to confirm it's something in your branch.
- **CI fails on your PR:** read the failing check's logs. Most often it's
  TypeScript (`tsc --noEmit`) or branding-conformance. Fix and push again
  on the same branch — the PR updates automatically.
- **Stuck:** comment on your PR with `@omar-zarka` and describe what's
  happening. Don't force-push to "clean up" — push fixes as new commits.

---

## Glossary

- **EAS Update** — the OTA system that ships your JS bundle to the dev
  client on the iPad.
- **Dev client** — the custom build of Qariah that can load any branch's JS
  bundle, instead of being locked to a specific release.
- **Ad-hoc** — Apple's distribution method for installing iOS apps on
  registered devices without TestFlight or the App Store.
- **`qariah-main`** — the upstream branch all PRs target. Never commit to
  this directly.
