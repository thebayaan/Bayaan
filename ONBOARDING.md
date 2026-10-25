# Onboarding — Qariah v2

Zero → running dev build → oriented, for a new collaborator. Read this first.
For contribution *rules* (Prettier/ESLint/TS-strict, AI-assist marking) see
[`CONTRIBUTING-QARIAH.md`](./CONTRIBUTING-QARIAH.md) + Bayaan's `CONTRIBUTING.md`.
For deep architectural context, skim [`CLAUDE.md`](./CLAUDE.md) (written for AI
sessions, but it's the single best map of the repo) + `planning/`.

> **What Qariah is:** a fork-and-rebrand of [`thebayaan/Bayaan`](https://github.com/thebayaan/Bayaan)
> (an Expo / React-Native Quran app). We inherit Bayaan's UI/feature surface
> verbatim and override only at well-defined seams: branding, feature flags,
> the reciter catalog, QF OAuth, and user-state sync. See
> `planning/adr-qariah-0001-fork-and-rebrand.md`.

---

## 1. Prerequisites (macOS)

| Tool | Version | Notes |
|---|---|---|
| Node | ≥ 20 LTS | `nvm` recommended |
| Java (JDK) | **21** (NOT 24/25) | Runs Gradle itself. Android builds fail on Java 24+. `brew install openjdk@21`. The `npm run android` script pins it via `/usr/libexec/java_home -v 21`. |
| Java (JDK) | **17, as well as 21** | The Android build TOOLCHAIN, a separate requirement from the JDK that launches Gradle — react-native and expo-modules-core declare `jvmToolchain(17)`, and **21 does not satisfy it**. `brew install --cask temurin@17`. Miss it and Gradle tries to auto-provision one, then dies with ``JvmVendorSpec does not have member field 'IBM_SEMERU'`` — a message naming neither Java nor the toolchain (TECH_DEBT #206). `npm run bootstrap` warns you before you hit it. |
| Xcode | latest stable | iOS builds + CocoaPods. After a major Xcode update, purge `~/Library/Developer/Xcode/DerivedData/Qariah-*` (CLAUDE.md hard-rule #13). |
| CocoaPods | bundled w/ Xcode toolchain | `pod install` runs on first `npm run ios` |
| Android Studio + SDK | latest | set `ANDROID_HOME`. Emulator + `adb`. |
| `gh` CLI | latest | GitHub auth (`gh auth login`, SSH protocol) |
| Watchman | latest | `brew install watchman` (Metro file-watching) |

## 2. Repos

| Repo | Purpose | Access |
|---|---|---|
| [`omar-zarka/qariah-v2`](https://github.com/omar-zarka/qariah-v2) | the app | required |
| [`omar-zarka/qariah-ops-console`](https://github.com/omar-zarka/qariah-ops-console) | catalog admin (CF Pages + R2) | only if you touch the catalog |
| `omar-zarka/qariah-media-proxy` | CF Worker fronting the private audio bucket | only if you touch asset gating |

Ask the maintainer (omarzarka@gmail.com) for collaborator access to the repos you need.

## 3. Clone + bootstrap

```bash
git clone git@github.com:omar-zarka/qariah-v2.git
cd qariah-v2
npm install            # also runs the postinstall bootstrap (android/local.properties)
npm run bootstrap      # idempotent re-run if local.properties / SDK path is missing
cp .env.example .env.local   # then fill in — see §4
```

## 4. Secrets — what you get vs what you don't

`.env.example` has upstream Bayaan's lines first, then a Qariah block. The
Qariah block groups every key into four sections (upstream's sections belong to
[2] and [3]). **As a collaborator you fill in sections [1]–[3]; you do NOT
receive section [4] (maintainer/publishing).**

| You need | Where it comes from |
|---|---|
| `EXPO_PUBLIC_QF_*` (sign-in) | **shared dev secret** — maintainer shares the prelive client id + secret from the 1Password vault |
| `EXPO_PUBLIC_CATALOG_*` / `TOP_RECITERS` / `TIMESTAMP_CDN_BASE` | shared — the live Qariah CDN URLs (vault, or just use the bundled fallback by leaving blank) |
| `EXPO_PUBLIC_POSTHOG_API_KEY` / `SENTRY_DSN` | optional — leave blank for a dev build (analytics no-op) |
| `APPLE_TEAM_ID` | **your own** Apple Developer team (for your own iOS sim/device builds), or leave blank to use the bundled fallback path |

**You will NOT be given** (section [4], maintainer-only): the Android upload
keystore + its passwords, the App Store Connect API key, the Google Play
service account, the Cloudflare R2 admin keys, the Mongo URL, or the QF *prod*
credentials. Publishing to TestFlight / Play / R2 is done by the maintainer.
This split is deliberate — a leaked signing key or R2 key is a serious incident.

> The fastest path to a running app with zero shared secrets: leave the catalog
> URLs blank (the app seeds from the **bundled** catalog) and skip analytics.
> You only need the shared QF dev secret if you're testing sign-in / sync.

## 5. Run it

```bash
npm run ios        # builds + boots the iOS sim (first run: ~5 min pod install)
npm run android    # builds + boots a running Android emulator (Java 21 auto-pinned)
```

**Android + Metro gotcha (CLAUDE.md hard-rule #11):** if the app loads a stale
bundle, run `adb reverse tcp:8081 tcp:8081` then relaunch the dev client at the
`localhost` URL. A fresh worktree also needs `.env.local` copied in + `npm run
bootstrap` (the signing config + SDK path don't carry over a `git worktree add`).

## 6. How we work

- **Branch model:** `qariah-main` is the primary branch (tracks `origin/qariah-main`,
  periodically merges `upstream/develop`). Feature work happens on
  `qariah/<feature>` branches → PR into `qariah-main`. Sprints run in dedicated
  `~/claude/qariah-v2-sprint-N` git worktrees.
- **One worktree per concurrent agent** (hard-rule #10) — if you run parallel
  automated agents that touch shared files (`config/featureFlags.ts`,
  `components/RecitersView.tsx`, etc.), give each its own `git worktree`.
- **Fork discipline (hard-rules):** prefer multi-tenant config in upstream Bayaan
  over a Qariah divergence; hide upstream features via `config/featureFlags.ts`
  rather than deleting code; log every divergence in `DIVERGENCE_LEDGER.md`; no
  hardcoded "Bayaan"/"thebayaan.com" outside `config/branding.*` (CI gate).
- **Never** `--no-verify`, never force-push, never amend commits.
- **Boot-gate:** a change isn't done until both `npm run ios` and `npm run
  android` build + launch past splash (hard-rule #5).

## 7. Where to find things

| Need | File |
|---|---|
| Repo map, hard-rules, latest sprint state | [`CLAUDE.md`](./CLAUDE.md) |
| Contribution rules | [`CONTRIBUTING-QARIAH.md`](./CONTRIBUTING-QARIAH.md) + Bayaan `CONTRIBUTING.md` |
| Fork-divergence ledger | [`DIVERGENCE_LEDGER.md`](./DIVERGENCE_LEDGER.md) |
| Tech-debt register | [`TECH_DEBT.md`](./TECH_DEBT.md) |
| Strategy / ADRs / backend plan | `planning/` |
| Operations (versioning, releases, automation) | `docs/operations/` |
| Disaster recovery / machine restore | [`DISASTER_RECOVERY.md`](./DISASTER_RECOVERY.md) (maintainer) |

Questions → omarzarka@gmail.com.
