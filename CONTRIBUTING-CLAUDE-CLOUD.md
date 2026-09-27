# CONTRIBUTING-CLAUDE-CLOUD.md

Operating manual for a **Claude Cloud** contributor — a teammate (or an
autonomous Claude agent) developing Qariah v2 from a cloud environment with
**no Mac**. You make changes, build + publish your own previews via EAS, and
validate them on real Android devices through **BrowserStack** — running the
project's Maestro smoke suite. The owner reviews and merges; the owner owns all
production publishing.

> **Naming:** the real-device cloud is **BrowserStack** (the harness lives at
> `scripts/browserstack/` + `.maestro/`). If you've heard it called
> "BetterBrowser," that's the same thing — this doc uses **BrowserStack**.

Read these first, in order: [`CLAUDE.md`](./CLAUDE.md) (the canonical project
map), then this file. For contribution *rules* (Prettier/ESLint/TS-strict,
AI-assist marking) see [`CONTRIBUTING-QARIAH.md`](./CONTRIBUTING-QARIAH.md).
This is the **single** operating manual for cloud contributors (it replaces the
older Replit-specific doc). Two things set it apart from a local-Mac setup:
**(a)** you may run a scoped set of EAS commands yourself (no Mac needed to
build), and **(b)** you validate on **Android via BrowserStack** — the project's
[`.maestro`](./.maestro/README.md) smoke suite on the cloud device fleet
([`regression-test-plan.md`](./docs/operations/regression-test-plan.md) Stage 1),
not a local simulator.

> **What Qariah is:** a fork-and-rebrand of
> [`thebayaan/Bayaan`](https://github.com/thebayaan/Bayaan) (an Expo /
> React-Native Quran app). We inherit Bayaan's UI/feature surface verbatim and
> override only at well-defined seams: branding, feature flags, the reciter
> catalog, QF OAuth, and user-state sync.

---

## Start here: run `/qariah-contribute`

Don't freehand the workflow — **invoke the `/qariah-contribute` skill.** It walks
your change through the whole loop with the project's best practices baked in:
understand the area → implement (one fresh isolated subagent per task + a
two-stage code review) → verify (the cloud profile: `tsc`/Jest/lint, then the
Maestro smoke suite on a BrowserStack device) → open a PR to `qariah-main`. It
reads **your** idea/bug — it does **not** pull scope from the maintainer's sprint
plans, `TECH_DEBT`, or issue backlog. The numbered sections below are the
reference detail the skill relies on.

> **Loading the skill — nothing to install.** `/qariah-contribute` (and the other
> `qariah-*` skills) are **project skills** committed to `.claude/skills/` in this
> repo. Your Claude Cloud session picks them up **automatically** whenever the repo
> is your working directory and the skill is present on your checked-out branch.
> So before you start: be at the **repo root** on an up-to-date `qariah-main`
> (`git checkout qariah-main && git pull`), then branch. If it's not offered,
> you're likely on a branch predating the skill — pull `qariah-main`. If the
> environment prompts you to trust/enable the project's `.claude` skills on first
> open, approve it. There is no marketplace, install, or per-user step.

> **How this stays in sync with the maintainer's workflow** (you don't maintain
> it — just don't fight it): `/qariah-contribute` and the maintainer's
> `/qariah-sprint-run` are two thin front-ends over **one** engine
> (`qariah-sprint-execute`) and **one** verification doc
> (`docs/operations/verification-tiers.md`). If you ever edit the skill, change a
> shared rule in that canonical source — **not** in the skill body. The
> `qariah-hygiene-sweep` audit flags any skill that grows its own duplicate copy.

---

## 1. The system you operate within

- You work on a **feature branch directly in `omar-zarka/qariah-v2`** (private) —
  you have collaborator **Write** access to the repo. You **never push to
  `qariah-main`** and you **never merge**; every change lands via a PR the owner merges.
- You run inside a **Claude Cloud** Linux environment. It **cannot build iOS**
  (no macOS/Xcode) and does not need to — all native builds run on **EAS**
  (Expo's cloud), which builds on Apple/Android hardware for you.
- **Most changes ship as OTA updates** (`eas update`) — a JS bundle delivered
  to a dev client with no native rebuild. That is your fast loop.
- You validate on **real Android devices in BrowserStack** (a browser-accessible
  device cloud) by running the project's **Maestro** flows there — not a simulator.

The contract:

1. Make changes on a feature branch in the repo.
2. Build your own preview via EAS (§4) and run the Maestro smoke suite on BrowserStack.
3. Open a PR from your branch → `qariah-main` (same repo).
4. CI runs (lint, test, branding-conformance, Claude Code Review). **A push does
   not publish a preview bundle.** To publish one, open the Actions tab → "EAS Update
   Preview" → Run workflow → pick your branch, or ask the owner to add the
   `eas-preview` label to your PR (the bundle then goes to EAS branch `pr-<number>`).
5. The owner reviews + merges. **You do not merge.**

---

## 2. Your environment (provisioned by the owner)

Your Claude Cloud env is set up with: the repo cloned, Node ≥ 20, `eas-cli`,
`gh` auth, and these **environment secrets** — you are given sections **[1]–[3]**
of [`.env.example`](./.env.example), never section **[4]** (signing/store/R2):

| Secret | Purpose |
|---|---|
| `EXPO_TOKEN` | **scoped robot token** — lets you `eas build`/`eas update` on *this project only*, non-production. Not a personal token. |
| `EXPO_PUBLIC_EAS_PROJECT_ID` | `9da1070a-0852-40df-ac56-6f97a1dce359` — gates OTA on in `app.config.ts` and tells eas-cli which project. |
| `EXPO_PUBLIC_QF_*` | shared QF **prelive** dev client (sign-in / sync). |
| `EXPO_PUBLIC_CATALOG_*`, `TOP_RECITERS`, `TIMESTAMP_CDN_BASE` | Qariah CDN URLs (or leave blank → bundled fallback catalog). |
| `BROWSERSTACK_USERNAME`, `BROWSERSTACK_ACCESS_KEY` | **scoped, revocable** device-cloud creds so you can self-run the Maestro smoke suite (§4). Worst case if leaked = burned BrowserStack minutes — no signing/store reach. Not a `.env.example` section; provisioned separately by the owner. |

You will **never** be given: the Android upload keystore, the App Store Connect
key, the Google Play service account, Cloudflare R2 keys, the Mongo URL, or QF
**prod** credentials. A leaked signing/R2 key is a serious incident.

---

## 3. Day-to-day git workflow

Start of every task — get current on `qariah-main`, branch off it:

```bash
git fetch origin
git checkout qariah-main
git pull --ff-only origin qariah-main
git checkout -b <type>/<short-name>     # feat/… fix/… chore/… docs/…
```

Before each commit:

```bash
npx tsc --noEmit                        # PRs with TS errors are blocked
npm run lint                            # ESLint is a merge gate
```

Commit (Conventional Commits, small + focused). **Never** `--no-verify`,
**never** `--force`/`--force-with-lease`, **never** `git commit --amend` on a
pushed commit, **never** push to `qariah-main` directly. Open the PR with `gh pr
create --base qariah-main --head "$(git branch --show-current)"` (same-repo PR).

---

## 4. Build + test loop (the part that's yours)

You build and test your **own** Android previews. Because eas-cli can't load our
TypeScript `app.config.ts`, **always go through the wrapper**
[`scripts/eas-cloud.sh`](./scripts/eas-cloud.sh) — it compiles the config first,
runs the eas command, then restores. (It also refuses the owner-only commands.)

### 4a. JS/TS-only change → OTA update (instant, no native build)

This covers the large majority of Qariah work.

```bash
scripts/eas-cloud.sh update \
  --branch "$(git branch --show-current)" \
  --message "wip: <what changed>" \
  --platform android
```

Then, for a quick manual peek, open a **BrowserStack App Live** session on the
**development dev-client** (a standing build the owner parked): the **dev launcher
lists EAS Update branches** → pick your branch → it loads your bundle. This is the
fast eyeball loop; the smoke suite in §4c is the actual gate.

> **runtimeVersion gotcha:** an OTA update only loads on a dev client built with
> the **same `runtimeVersion`** — which here is the app's **semantic version**
> (e.g. `3.1.8`). As long as your branch hasn't bumped the version (version
> bumps are owner-gated), the standing dev client will accept your update. If
> your update "doesn't show up," check the dev client's version matches.

### 4b. Native change OR release-class validation → build your own APK

When you've touched native-adjacent code, or you want a **release-class** build
to judge real performance, generate an installable Android build on EAS:

```bash
# release-class, standalone (best signal for "does it actually work + perform"):
scripts/eas-cloud.sh build --profile preview --platform android

# dev-client (branch-switchable, for the OTA loop above) — rarely needed; the
# owner usually parks one already:
scripts/eas-cloud.sh build --profile development --platform android
```

EAS returns an **install URL / QR** for the internal-distribution APK.

### 4c. Validate: the Maestro smoke suite on BrowserStack (your device gate)

This is the **functional proof for your PR** — the same `.maestro/flows/smoke/`
suite the owner runs on a local device (regression-plan **Stage 1**), run on the
BrowserStack Android fleet against your `preview` APK:

```bash
scripts/browserstack/run-maestro.sh --set=smoke        # uploads the latest ~/qariah-releases APK, or pass --app=bs://<hash>
```

Green across the fleet = your functional gate is met. If your change **adds or
changes a user-facing feature**, add or update its Maestro flow too — see
[`.maestro/README.md`](./.maestro/README.md) (selector gotchas) and the
[`regression-test-plan.md`](./docs/operations/regression-test-plan.md) coverage
matrix. A flow your change makes stale is a coverage gap, not a green suite. For a
touched area with an existing flow, also run `--set=regression`.

> You own **Stage 1** (Android smoke). **Stage 2** (full-fleet regression) and
> **Stage 3** (internal beta + soak) are the owner's at publish. iOS is the
> owner's via TestFlight — you validate Android.

### 4d. Which build proves what (from CLAUDE.md hard-rule #15)

- **Development dev-client** (debug, over the dev launcher): valid for
  **functional** checks only — does the feature work, render, complete the flow.
  It is **not** valid for responsiveness/jank/scroll-smoothness judgments (debug
  JS runs 5–10× slower, memory balloons).
- **Preview build** (release-class): the only build that proves
  **performance**. Use it before asking for merge, and for anything touching the
  Mushaf (Skia) or audio.

Report results on the PR with the EAS branch / build URL and what you verified.

---

## 5. What you MAY and MAY NOT do with EAS

| ✅ You may | ❌ Owner-only |
|---|---|
| `eas update` to your branch / `pr-*` | `eas update` to a **production** channel |
| `eas build --profile preview --platform android` | `eas build --profile production` (store signing) |
| `eas build --profile development --platform android` | `eas build --platform ios` (needs Apple credentials) |
| Read build/update status (`eas build:list`, `eas update:list`) | `eas submit` (ships to App Store / Play) |

`scripts/eas-cloud.sh` hard-blocks `submit`, `production`, and won't be your
path to iOS. **Never** publish to a channel a production build subscribes to —
that is the one way an OTA reaches real users. Stick to your branch / `pr-*`.

---

## 6. The native-vs-JS boundary (what needs the owner)

OTA can ship JS/TS only. These **cannot** be an OTA update — they need a native
dev-client rebuild, and several are owner-curated. **Stop and ask the owner**
(via the PR) before touching:

- `config/branding.{js,d.ts}` — brand palette/name/URLs (owner-only; CI-gated)
- `config/featureFlags.ts` — production UX flips (ask before flipping)
- `package.json` / `package-lock.json` — new deps need a dev-client rebuild
- `ios/`, `android/`, `Podfile`, `app.config.ts` plugins, `eas.json` — native config
- `.github/workflows/*`, `DIVERGENCE_LEDGER.md`, `CLAUDE.md` — owner-curated

If your change needs a new native dev client, say so in the PR — the owner
rebuilds it (~20 min) and re-parks it on the BrowserStack device.

---

## 7. Hard rules (zero tolerance)

1. Never merge — owner-only.
2. Never `eas submit`, `eas build --profile production`, or `eas build --platform ios`.
3. Never publish OTA to a production channel — only your branch / `pr-*`.
4. Never force-push, `--no-verify`, or amend a pushed commit.
5. Never push to `qariah-main` directly — every change lands via a PR the owner merges.
6. Never commit `.env*`, `*.keystore`, `*.p8`, `*.p12`, or any credential.
7. Never delete files that exist in upstream Bayaan — hide via `config/featureFlags.ts`.

---

## 8. Quick reference

```bash
# fast loop (JS change) — quick manual peek:
scripts/eas-cloud.sh update --branch "$(git branch --show-current)" --message "wip" --platform android
#   → BrowserStack App Live → dev client → pick branch → eyeball

# release-class Android build + the device gate (Maestro smoke on BrowserStack):
scripts/eas-cloud.sh build --profile preview --platform android
scripts/browserstack/run-maestro.sh --set=smoke        # = regression-plan Stage 1

# open the PR (owner reviews + merges):
gh pr create --base qariah-main --head "$(git branch --show-current)"
```

Questions / escalations → the repo owner (omarzarka@gmail.com).
