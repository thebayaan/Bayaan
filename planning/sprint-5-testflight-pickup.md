# Sprint 5 — TestFlight pickup note (S5.6)

**Paused:** 2026-05-05.
**Reason:** Apple Team ID + bundle-id-registration check + App Store Connect API key acquisition needs ~1-2 days of user time.
**Resume:** when user has the items below ready.

This file is the resume sheet. When you come back, follow it top-to-bottom and S5.6 should land in 30-90 min depending on Apple signing friction.

---

## What's already prepped (don't redo)

- ✅ `scripts/ios-archive.sh` rewritten to auto-detect workspace + scheme from `ios/*.xcworkspace` (no more hardcoded "Bayaan" — drop-in for any fork).
- ✅ `ios/ExportOptions.example.plist` committed (template). Real `ios/ExportOptions.plist` is gitignored per upstream convention.
- ✅ Sentry plugin verified-wired via `npx expo prebuild`:
  - iOS pbxproj has `sentry-xcode.sh` wrapping the bundle phase (uploads source maps + dSYMs on every release archive).
  - Android `app/build.gradle:84` applies `sentry.gradle` (Hermes source-maps + ProGuard mapping upload).
- ✅ `EXPO_PUBLIC_SENTRY_DSN`, `SENTRY_ORG`, `SENTRY_PROJECT`, `SENTRY_AUTH_TOKEN` in `.env.local`. `sentry-cli info` confirmed auth token has `project:releases` + `project:write` scopes.
- ✅ `EXPO_PUBLIC_POSTHOG_API_KEY` in `.env.local` (`phc_qDAzgnY2bqJ2…`).
- ✅ Catalog audio + JSON live at `https://new.qariah-storage.xyz/...` (245/245 magic-byte-verified post-cache-purge).
- ✅ Auth fixes (confidential client, scopes, tokenStore v2 prefix) committed in `82701c5`.

## What you need to bring (the three blockers)

### 1. Apple Team ID

Find at https://developer.apple.com/account → **Membership Details** → "Team ID" — a 10-char alphanumeric (e.g. `ABC1234567`).

Add to `~/claude/qariah-v2-sprint-5/.env.local`:

```
APPLE_TEAM_ID=<your-team-id>
```

### 2. Bundle ID registration check

Confirm `com.qariah.app` is registered as an App ID under that team:

- App Store Connect → **Apps** → look for "Qariah". If the existing v1 Flutter Qariah lives under the same bundle id `com.qariah.app`, perfect — v2 archives upload to the same App Store record (creates a new build under the existing app).
- If not registered: https://developer.apple.com/account → **Identifiers** → Add → App IDs → `com.qariah.app`. 5-min step.

### 3. App Store Connect API key (optional but easier than Transporter.app)

Skip if you'd rather drag-and-drop the .ipa into Transporter.app each time. If you want script-driven upload:

- App Store Connect → **Users and Access** → **Integrations** → **App Store Connect API** → **Generate API Key** with "Developer" or higher role.
- Download the `.p8` private key file (one chance to download — keep it safe).
- Note the **Key ID** (10-char) and **Issuer ID** (UUID).
- Add to `~/claude/qariah-v2-sprint-5/.env.local`:

```
APP_STORE_CONNECT_API_KEY_ID=<10-char>
APP_STORE_CONNECT_ISSUER_ID=<uuid>
```

The `.p8` file goes to `~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8` (Apple's expected location for `xcrun altool`).

## Kickoff sequence (run when you have the three items above)

```bash
cd ~/claude/qariah-v2-sprint-5

# 1. Verify .env.local has APPLE_TEAM_ID + the four Sentry vars
sed -E 's/(=.{4}).+/=\1<...>/' .env.local

# 2. Materialize the local ExportOptions.plist from the example, fill in
#    YOUR Apple Team ID (replace the S4W5Q2L53W default)
cp ios/ExportOptions.example.plist ios/ExportOptions.plist
# Open ios/ExportOptions.plist in any editor; change <string>S4W5Q2L53W</string>
# to your team id; save.

# 3. Re-prebuild iOS so withIOSTeam.js picks up your APPLE_TEAM_ID
LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 npx expo prebuild --platform ios --clean

# 4. Archive + upload (script auto-detects workspace/scheme/IPA names)
set -a; source .env.local; set +a
npm run ios:archive:upload
```

Expected output during the archive step:
- `[Sentry] Uploading source maps for release com.qariah.app@<version>` — confirms the build-time plugin fired.
- `Archive complete` after the `xcodebuild archive` step (~3-5 min).
- `IPA exported to build/export/Qariah.ipa` after the `xcodebuild exportArchive` step.
- Upload step: either `xcrun altool` succeeds (if API key configured) OR you get manual instructions for Transporter.app.

After upload: 5-30 min for App Store Connect to process the build (you'll get an email when it's ready). Then **TestFlight** tab → invite yourself as an internal tester → install from TestFlight on a real device → first sign-in test against prelive QF.

## Common pitfalls (sorted by likelihood)

### Signing failure: "No profiles for 'com.qariah.app' were found"

- Open `ios/Qariah.xcworkspace` in Xcode → Signing & Capabilities → confirm Team is set to your dev team and "Automatically manage signing" is checked. Xcode will provision a new profile on the spot.
- Verify your Apple ID is logged into Xcode → Settings → Accounts.

### Signing failure: "Provisioning profile doesn't include the … entitlement"

- The Sprint 0 inherited app has a few entitlements (associated domains, push, etc.) that need to be in your provisioning profile. Either remove from the project for the first TestFlight build, or add them to your App ID's capabilities in Apple Developer.

### Build success but altool upload fails: "ITMS-90065 Invalid Signature"

- Usually means the signing identity is in the keychain but doesn't match the embedded provisioning profile. Trash `~/Library/MobileDevice/Provisioning Profiles/` and rebuild — Xcode regenerates.

### Build hangs in "Bundle React Native code and images" phase

- `EXPO_PUBLIC_SENTRY_DSN` must be set in the env that Xcode invokes the script from. Xcode doesn't automatically inherit your terminal env. Workaround: `source ~/claude/qariah-v2-sprint-5/.env.local` in `~/.zshrc` (only the public vars; never source secrets in shell rc), OR run the archive from the command line via `npm run ios:archive` which inherits the script's env.

### App Store Connect rejects the build: "Privacy Policy URL is not accessible"

- The listing references `https://qariah.app/privacy`. Apple's pre-submission scanner hits this URL. Make sure it's live before the first store-distribution build (TestFlight builds don't need it). For TestFlight-internal-only, you can leave it — the field is required only at App Store submission.

## What good looks like at end of S5.6

- A build appears in App Store Connect → My Apps → Qariah → TestFlight tab.
- The build status flips from "Processing" to "Ready to Test" in 5-30 min.
- TestFlight invitation lands in your email.
- Install on iPhone → app boots past splash → onboarding → "Sign in with Quran Foundation" → Hydra prelive flow → app authenticates → home tabs.
- Sentry → Releases → confirm a new release appears with source-maps attached.
- (A 4xx on user-state API calls is expected — that's the deferred S5.1 issue tracked in ADR-0003.)

## Notes for the agent that picks this up

- The branch `sprint-5-qariah-prod-readiness` in worktree `~/claude/qariah-v2-sprint-5/` is where work continues. Don't merge to qariah-main until S5.7 close.
- After S5.6 succeeds, S5.7 is: boot-gate iOS + Android (we only verified iOS during the session), write `planning/retro-sprint-5.md`, run the `qariah-post-sprint` skill.
- ADR-0003 (`planning/adr-qariah-0003-user-state-backend.md`) and `planning/sprint-5-user-state-options.md` (the deeper investigation requested 2026-05-05) inform the Sprint 6 plan.
