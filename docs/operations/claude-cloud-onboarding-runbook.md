# Claude Cloud contributor — owner onboarding runbook

One-time setup so a teammate can develop Qariah v2 **exclusively from Claude
Cloud** (no Mac): make changes → build/publish their own previews via EAS →
validate on a real Android device in **BrowserStack** → PR to you. You keep all
production publishing.

The teammate's side of the contract lives in
[`CONTRIBUTING-CLAUDE-CLOUD.md`](../../CONTRIBUTING-CLAUDE-CLOUD.md). This file
is the **owner-only** checklist — the steps that touch credentials, the Expo
dashboard, GitHub settings, and the device. Do these once per teammate.

The security spine: **the teammate never holds a store/signing credential and
can never publish to production.** A leaked teammate token's worst case is
"burned some EAS build minutes / published a recoverable preview bundle."

---

## Step 1 — Create a scoped EAS robot account + token (Expo dashboard)

Do **not** hand over a personal access token (it inherits full account access
and can't be scoped). Create a dedicated **robot**:

1. Expo dashboard → your account/org → **Settings → Access → Robots** → create a
   robot, e.g. `qariah-cloud-contributor`.
2. Grant it access to the **Qariah project only**, with the **minimum role that
   allows build + publish-update** (Developer-tier). Do **not** give it Admin /
   Owner (member + billing management) and do **not** configure iOS/Apple
   credentials for it.
3. Generate an **access token** for the robot → this is the teammate's
   `EXPO_TOKEN`.

What this does and doesn't gate:
- ✅ The robot can `eas build` (Android, non-prod profiles) + `eas update`.
- ⚠️ EAS does **not** lock a token to a single `--profile`/`--platform` — that's
  a CLI argument. Production is contained by **policy + the absence of
  credentials**, not a token flag:
  - Keep the **Android production keystore, ASC API key, and Play service
    account owner-only** (they already are — `.env.example` section [4]). The
    `production` profile uses `credentialsSource: remote`, so a teammate without
    those configured can't produce a shippable production build.
  - `scripts/eas-cloud.sh` (in the repo) refuses `submit`, `production`, and the
    iOS path as a second line of defense.
- **iOS builds** stay yours: don't configure Apple credentials for the robot, so
  `eas build --platform ios` fails for them. Android-first by design.

> **CI token note:** the existing `EXPO_TOKEN` GitHub secret (used by
> `eas-update-preview.yml`) can stay a separate **update-only** robot for a
> smaller CI blast radius, or you can reuse this one robot for both. Two robots =
> cleaner separation; one robot = less setup. Your call.

**Rotation/revocation:** to off-board, delete the robot (or revoke its token) in
the Expo dashboard and clear the secret from the Claude Cloud env. No code
change, no rebuild.

---

## Step 2 — Provision the teammate's Claude Cloud environment

In the teammate's Claude Cloud environment configuration, set these as
environment secrets (sections **[1]–[3]** of `.env.example` + the robot token):

```
EXPO_TOKEN=<robot token from Step 1>
EXPO_PUBLIC_EAS_PROJECT_ID=9da1070a-0852-40df-ac56-6f97a1dce359
EXPO_PUBLIC_QF_ENV=prelive
EXPO_PUBLIC_QF_CLIENT_ID=<shared prelive client id>
EXPO_PUBLIC_QF_CLIENT_SECRET=<shared prelive secret>
EXPO_PUBLIC_CATALOG_URL=<live Qariah CDN, or omit for bundled fallback>
EXPO_PUBLIC_CATALOG_VERSION_URL=<…>
# analytics keys optional; leave blank for a dev build
BROWSERSTACK_USERNAME=<scoped BrowserStack user>
BROWSERSTACK_ACCESS_KEY=<scoped BrowserStack key>
```

Do **not** set section **[4]** (keystore, ASC, Play SA, R2, Mongo, QF prod).

> **BrowserStack creds** are the teammate's **device gate** — they run the
> `.maestro/flows/smoke/` suite on the BrowserStack fleet via
> `scripts/browserstack/run-maestro.sh` (regression-plan Stage 1). Like the EAS
> robot token, they're **scoped + revocable** and their worst-case leak is burned
> BrowserStack minutes — no signing/store reach. If you'd rather keep BrowserStack
> owner/CI-only, omit these and the teammate relies on the OTA + App Live manual
> loop; but self-serve smoke is the point of "test their own builds," so provision
> them.

The environment also needs Node ≥ 20, `eas-cli` (`npm i -g eas-cli`), and `gh`
authenticated for the teammate's GitHub account. The teammate works on **feature
branches directly in `omar-zarka/qariah-v2`** (collaborator Write access —
Step 4); `origin` is the repo itself.

> **Project skills load automatically — nothing to install.** The `qariah-*`
> skills (including `qariah-contribute`, the teammate's entry point) live in
> `.claude/skills/` in the repo, so any Claude Code / Claude Cloud session rooted
> at the repo checkout picks them up with **no install step**. Two prerequisites:
> (1) the Claude Cloud environment's working directory **is** the repo (it is —
> Step 2 clones it); (2) `qariah-contribute` is **already on `qariah-main`**
> (landed via #255) — the teammate just branches off an up-to-date `qariah-main`,
> so it's in their checkout. If the environment asks the teammate to trust/enable
> the project's `.claude` skills on first open, that's expected — approve it.

---

## Step 3 — Build + park a development dev-client on a BrowserStack device

This standing build powers the **instant OTA quick-loop** (App Live: pick a branch
in the dev launcher, eyeball it). It is **not** the gate — the teammate's device
gate is the **Maestro smoke suite on BrowserStack App Automate**, which installs
their `preview` APK fresh per run (`scripts/browserstack/run-maestro.sh`), so it
needs no parked build. Park the dev-client anyway for the fast manual loop; it has
the branch picker that loads any `eas update` branch.

```bash
# from your Mac (or any authed env):
EXPO_PUBLIC_EAS_PROJECT_ID=9da1070a-0852-40df-ac56-6f97a1dce359 \
  eas build --profile development --platform android
```

- Take the resulting APK (internal-distribution install URL) and install it on a
  real Android device in **BrowserStack**.
- Open it once to confirm it boots past splash and the dev launcher lists EAS
  Update branches.
- **`runtimeVersion` = the app's semantic version.** This dev client only
  accepts OTA updates on the **same version**. After any marketing-version bump,
  rebuild + re-park it (that's why version bumps stay owner-gated).

> **Release-class validation:** for performance sign-off (Mushaf/audio, jank),
> the teammate generates a `preview` build themselves (release-class APK) and
> installs that — the dev client above is functional-only (CLAUDE.md
> hard-rule #15).

---

## Step 4 — Grant repo Write access + protect `qariah-main`

The teammate works on branches **in this repo**, so give them access and fence
off the trunk:

- Repo → **Settings → Collaborators** → add the teammate with **Write** access.
- Repo → **Settings → Branches** → add a branch-protection rule on `qariah-main`:
  require a PR + your review, block direct pushes. (Branch protection on a
  **private** repo needs GitHub Pro/Team; if it's unavailable on your plan, the
  no-direct-push + no-merge rule is enforced by *contract* — the skill + docs —
  not mechanically. Hold the teammate to it.)
- Confirm the `EXPO_TOKEN` **Actions secret** is set (used by
  `.github/workflows/eas-update-preview.yml`). The workflow runs only when someone
  asks: Actions tab → "EAS Update Preview" → Run workflow → pick the branch, or add
  the `eas-preview` label to the PR. A push does not start it. A same-repo PR
  needs **no `TRUSTED_FORK_CONTRIBUTORS` entry** (keep that variable only for any
  future *fork* contributors). The workflow now
  publishes `--platform android`, so Android bundles publish for the BrowserStack device.

> **Trust trade-off — direct access is broader than a fork.** A repo collaborator
> with Write + Actions can, in principle, alter a workflow to read repo secrets
> (e.g. `EXPO_TOKEN`). Mitigations: the robot token is low-blast-radius +
> revocable; `.github/workflows/*` changes require your PR review per the
> contract; and you grant this only to a trusted teammate. If that ever feels
> wrong, the fork model is the tighter boundary — revert this step and re-add the
> `TRUSTED_FORK_CONTRIBUTORS` path.

---

## Step 5 — BrowserStack surfaces (and why persistence barely matters now)

BrowserStack gives you two surfaces; the teammate uses both:

- **App Automate (the gate):** `run-maestro.sh` uploads the `preview` APK and runs
  the Maestro smoke suite on a **fresh** device per run. Ephemeral-by-design is
  exactly what you want here — it's scriptable, hands-off, and needs no parked
  build. Nothing to confirm; this is the primary path.
- **App Live (the manual OTA peek):** here the parked **development dev-client**
  (Step 3) + its branch picker matter. One unknown to nail down: **does an App Live
  session persist the installed dev client, or reset each session?** Persistent →
  park it once (Step 3). Ephemeral → the teammate re-installs the dev-client APK at
  the start of a manual session (or just leans on App Automate + CI and skips the
  manual loop). Either way the gate (App Automate) is unaffected.

---

## What you (owner) still own

- All production: `eas build --profile production`, `eas submit`, TestFlight,
  Play, R2 — per the existing owner-only split.
- Merging every PR (no auto-merge; social contract).
- Native dev-client rebuilds when a teammate change needs new native code, and
  re-parking it on the BrowserStack device.
- Marketing-version bumps (which reset the OTA `runtimeVersion`).

## Recap — the teammate's loop, end to end

1. Claude Cloud edits a `feat/…` branch in the repo.
2. Quick loop: `scripts/eas-cloud.sh update … --platform android` → App Live peek
   on the parked dev client.
3. Gate: `scripts/eas-cloud.sh build --profile preview --platform android` →
   `scripts/browserstack/run-maestro.sh --set=smoke` (Maestro Stage-1 smoke on the
   BrowserStack fleet) → green = functional proof.
4. PR → you review (CI + Claude Code Review) → you merge → you publish.
