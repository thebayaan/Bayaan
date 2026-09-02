# Disaster Recovery — Qariah v2 (maintainer-only)

How to restore the full Qariah build + publish setup on a **clean Mac**. This is
the recovery side of `scripts/backup-secrets.sh`. Owner-only — it deals with
signing keys and production credentials.

> **TL;DR backup posture:** code lives in GitHub (recoverable anywhere); the
> machine-only secrets live in the **1Password "Qariah — Infra Secrets" vault**
> (1Password's cloud sync *is* the off-machine backup). Run
> `scripts/backup-secrets.sh` after any secret rotation to refresh the vault.

---

## 1. Inventory — what backs up where

| Asset | Source of truth | Backup location | Loss impact |
|---|---|---|---|
| App source (`qariah-v2`) | `git@github.com:omar-zarka/qariah-v2` | GitHub | none (cloned) |
| Ops console (`qariah-ops-console`) | `git@github.com:omar-zarka/qariah-ops-console` | GitHub | none |
| Media proxy (`qariah-media-proxy`) | `git@github.com:omar-zarka/qariah-media-proxy` (push it — S31.A1) | GitHub | **HIGH if not pushed** (was local-only) |
| `.env.local` (37 secrets) | the Mac | 1Password vault | re-issue every credential |
| Android upload keystore `.jks` + `.pem` | the Mac | 1Password vault | 🔴 Play upload-key reset (TECH_DEBT #29) |
| Android keystore passwords (`QARIAH_UPLOAD_*`) | `.env.local` | 1Password (text fields) | can't unlock the keystore |
| Google Play SA JSON | the Mac | 1Password vault | re-issue (blocked by GCP org policy #94) |
| App Store Connect API key `.p8` | the Mac (download-once) | 1Password vault | re-issue from ASC |
| iOS Apple Distribution cert + **private key** | macOS login Keychain | 1Password vault **as `.p12`** | 🔴 not re-downloadable → revoke + reissue + regen profiles |
| Cloudflare R2 keys (`CF_*` / `R2_*`) | `.env.local` + CF dashboard | 1Password + CF dashboard | re-issue R2 S3 tokens |
| Mongo URL (v1 migration) | `.env.local` | 1Password | re-derive from api host |
| QF prod credentials (`QF_PROD_*`) | `.env.local` | 1Password | re-request from developers@quran.com |
| Claude Qariah memory + plans | `~/.claude/...` | 1Password (zip) | working context only |
| GitHub auth | `gh` keyring token + `~/.ssh` key | re-creatable | `gh auth login` again |

## 2. Backup — keeping the vault fresh

```bash
scripts/backup-secrets.sh --dry-run  # check every CRITICAL source is present; copies nothing
scripts/backup-secrets.sh            # stages into ~/qariah-secrets-backup-<ts> (NOT /tmp — macOS purges it)
# → follow the printed checklist to drag files into the 1Password vault item
# → then: rm -rf ~/qariah-secrets-backup-<ts>
```

**Read the last line, and the exit code.** The script ends with an explicit
`✅ BACKUP COMPLETE` or `❌ BACKUP INCOMPLETE`, and `$?` agrees with it. A non-zero
exit means a CRITICAL source was missing or a staged copy failed verification —
that run is NOT a backup, however many ✓ lines scrolled past. Never judge it
through `| head` or `| tail`, which discard the exit code.

Start with `--dry-run`: it answers "would a real run succeed?" without putting
secrets on disk, so it is safe to run often.

**Run it:** after rotating any secret, after registering a new signing key/cert,
and on a quarterly cadence. The one thing the script can't fully automate is the
**iOS `.p12` export** (Keychain requires interactive authorization) — it prints
the exact `security export` command + the Keychain Access GUI fallback. Store the
`.p12` **and its passphrase** together in the vault; the passphrase is required to
re-import on a new Mac.

## 3. Restore on a clean Mac

```bash
# 3.1 Prereqs (see ONBOARDING.md §1 for versions)
#     Xcode + CLT, Android Studio + SDK, Node ≥20, openjdk@21, watchman, gh, cocoapods
#     PLUS Temurin 17 (`brew install --cask temurin@17`) — the Android build
#     toolchain, separate from the JDK 21 that launches Gradle. Without it the
#     first Android build fails with "JvmVendorSpec ... IBM_SEMERU", which
#     names neither Java nor the toolchain (TECH_DEBT #206).
#     No Android Studio? The SDK alone is enough:
#       curl -sSL -o clt.zip https://dl.google.com/android/repository/commandlinetools-mac-13114758_latest.zip
#       mkdir -p ~/Library/Android/sdk/cmdline-tools && unzip -q clt.zip -d ~/Library/Android/sdk/cmdline-tools
#       mv ~/Library/Android/sdk/cmdline-tools/cmdline-tools ~/Library/Android/sdk/cmdline-tools/latest
#       yes | ~/Library/Android/sdk/cmdline-tools/latest/bin/sdkmanager --licenses
#       ~/Library/Android/sdk/cmdline-tools/latest/bin/sdkmanager --install \
#         "platform-tools" "platforms;android-36" "build-tools;36.0.0" \
#         "ndk;27.1.12297006" "cmake;3.22.1"
#     (`brew install --cask android-commandlinetools` fails if Homebrew's
#      directories are not owned by the current user.)

# 3.2 Auth GitHub
ssh-keygen -t ed25519 -C "omarzarka@…"      # or restore ~/.ssh from the vault
gh auth login                                # SSH protocol; add the key to github.com

# 3.3 Clone the repos
mkdir -p ~/claude && cd ~/claude
git clone git@github.com:omar-zarka/qariah-v2.git
git clone git@github.com:omar-zarka/qariah-ops-console.git
git clone git@github.com:omar-zarka/qariah-media-proxy.git

# 3.4 Restore secrets from the 1Password vault to their paths:
#     ~/claude/qariah-v2/.env.local            ← vault: env/qariah-v2.env.local
mkdir -p ~/.android/keystores ~/.appstoreconnect/private_keys
#     ~/.android/keystores/qariah-upload-key.jks   ← vault: android/
#     ~/.android/keystores/qariah-upload-cert.pem  ← vault: android/
#     ~/.android/play-service-account.json         ← vault: android/
#     ~/.appstoreconnect/private_keys/AuthKey_C8VJLN2BMG.p8  ← vault: ios/
chmod 600 ~/.android/keystores/* ~/.android/play-service-account.json ~/.appstoreconnect/private_keys/*

# 3.5 Re-import the iOS Distribution identity (cert + private key)
#     double-click the .p12 from the vault → enter its passphrase → adds to login keychain
#     verify: security find-identity -v -p codesigning | grep "Apple Distribution"

# 3.6 Build deps
cd ~/claude/qariah-v2 && npm install && npm run bootstrap

# 3.7 Restore Claude working context (optional)
#     unzip the vault's claude/memory.zip → ~/.claude/projects/<slug>/memory/
#     where <slug> is derived from the NEW machine's $HOME, e.g. for /Users/agents:
#       -Users-agents-claude-qariah-v2
#     Do NOT copy the slug from an old machine — it encodes the account name and
#     silently points at a dead directory (this is exactly what broke the backup
#     after the 2026-08-30 migration). Derive it:
#       echo "-$(printf '%s' "${HOME#/}" | tr '/' '-')-claude-qariah-v2"
```

## 4. Verify the restore

```bash
cd ~/claude/qariah-v2
npm run ios       # boots the sim past splash
npm run android   # boots the emulator past splash (Java 21 auto-pinned)
# iOS publish path (proves signing identity + ASC key restored):
#   ./scripts/ios-archive.sh           (archive only, no --upload) — should reach export with no signing error
# Android publish path (proves keystore + passwords restored):
#   ./scripts/android-archive.sh --bundle   — should produce a signed AAB
```

If `ios-archive.sh` errors with "No signing certificate found" → the `.p12`
re-import (3.5) didn't take. If `android-archive.sh` errors at `storePassword` →
`.env.local` `QARIAH_UPLOAD_*` values are wrong/missing.

## 5. Ops-console / media-proxy — secrets NOT in a local file

The ops-console's production secrets live in the **Cloudflare Pages dashboard**
(Direct-Upload project — TECH_DEBT #97), not a local file. On restore you re-add
them via the CF dashboard (or `wrangler`): the 11 vars listed in
`qariah-ops-console/README.md` (`R2_*`, `CATALOG_KEY`, `AUDIT_KEY`, `VERSION_KEY`,
`OPS_DEV_USER`, `PUBLIC_R2_HOST`, `ALLOW_DEV_AUTH`) + the 2 R2 bindings
(`ASSETS_R2 → <your-audio-bucket>`, `BACKUPS_R2 → <your-backups-bucket>`; the real
bucket names are in the restored `.env.local` / the CF R2 dashboard) + the CF Access
`*@<your-org>` policy. Keep a copy of those values in the 1Password vault too —
record them as text fields when you run the backup. The media-proxy Worker reads
its R2 binding from `wrangler.toml` (in the repo) + the `ASSETS` binding
configured on the deployed Worker (re-deploy with `wrangler deploy`).

---

**Cadence reminder:** the only thing that drifts is the secret set. Re-run
`scripts/backup-secrets.sh` → refresh the vault whenever a credential changes.
Everything else recovers from `git clone`.
