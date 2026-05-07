# Play Console — upload-key reset request (Sprint 7)

**Context:** v1 Flutter shipped Qariah on Play Store at `com.qariah.app`. The original upload key was held by whoever built v1 and isn't available locally. To ship v2 to Play Store, we need Google to reset the upload key so a fresh keystore (generated locally in Sprint 7) becomes the trusted upload key for the listing.

**App signing key** is held by Google via Play App Signing — that's separate and untouched. We only reset the **upload key** (the cert you sign the AAB with before submitting).

---

## What's already prepared (Sprint 7 engineering side)

| Artifact | Location | Notes |
|---|---|---|
| New upload keystore | `~/.android/keystores/qariah-upload-key.jks` | RSA 2048, alias `upload`, SHA-1 `52:13:B5:AD:89:C8:55:CA:82:3D:20:86:0A:83:96:12:C7:86:C5:1A`, valid 25 years |
| Public cert (PEM) | `~/.android/keystores/qariah-upload-cert.pem` | What you upload to Google in the reset request |
| Keystore passphrase | `.env.local` (`BAYAAN_UPLOAD_STORE_PASSWORD`) | Same passphrase used for keystore + key entry |
| `gradle.properties` | `~/.gradle/gradle.properties` (machine-local) | `BAYAAN_UPLOAD_STORE_FILE=/Users/omarzarka/.android/keystores/qariah-upload-key.jks` |
| Gradle signing config | `android/app/build.gradle:101-122` | Inherited from upstream Bayaan; reads BAYAAN_UPLOAD_* env + properties |
| Signed AAB | `android/app/build/outputs/bundle/release/app-release.aab` | After `./gradlew bundleRelease` succeeds |

---

## Steps for you

### Step 1 — Submit the reset request to Google (5 min)

1. Open https://play.google.com/console — select the **Qariah** app.
2. Left sidebar: **Setup → App integrity → App signing.**
3. Find the **Upload key certificate** section.
4. Click **"Request upload key reset."**
5. **Choose reason:** "Lost or compromised" (the original key is unavailable to you).
6. **Upload the public cert:** browse to `~/.android/keystores/qariah-upload-cert.pem` and upload.
7. Confirm + submit.

Google approves these requests **within 1–3 business days**. You'll get an email when approved.

### Step 2 — Once Google approves (1–3 days later)

1. Confirm in Play Console that the upload key SHA-1 matches: `52:13:B5:AD:89:C8:55:CA:82:3D:20:86:0A:83:96:12:C7:86:C5:1A`. If not, something went wrong with the upload — open a support ticket.
2. Build the signed AAB (we may have done this in Sprint 7 already; check `android/app/build/outputs/bundle/release/app-release.aab`):
   ```bash
   cd ~/claude/qariah-v2/android
   export ANDROID_HOME=~/Library/Android/sdk
   export JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home
   set -a && source ../.env.local && set +a
   ./gradlew bundleRelease
   # Output: android/app/build/outputs/bundle/release/app-release.aab
   ```
3. **Upload to Internal Testing track:**
   - Play Console → **Testing → Internal testing → Releases.**
   - **Create new release.**
   - Drag & drop `app-release.aab` to the upload area.
   - Wait for processing (~3 min). If Play Console says "Bundle wasn't signed by the expected upload key," the reset hasn't propagated yet — wait an hour, retry.
   - Fill in **Release name** (auto-suggested as the versionName + versionCode = `3.1.0 (812)`).
   - Fill in **Release notes** — copy from `planning/app-store-listing.md` "What's New" section (same copy works).
   - Click **Save → Review release → Start rollout to Internal testing.**

### Step 3 — Add internal testers

1. Play Console → **Testing → Internal testing → Testers.**
2. Create a new email list (e.g., "Qariah internal testers") — paste the same email addresses you have on TestFlight.
3. Save. Testers receive an opt-in link via email; once they click, the app is available in Play Store as part of the internal track.

---

## Common pitfalls (warning ahead of time)

- **Reset rejection.** If Google rejects the reset, common reasons:
  - The cert format is wrong (must be PEM, not DER or PKCS#12). The file we generated IS PEM (verified `head` output starts with `-----BEGIN CERTIFICATE-----`).
  - You uploaded the keystore (`.jks`) instead of the cert (`.pem`). Don't.
  - You uploaded a private key. Don't ever upload `.jks` files anywhere.
- **AAB rejected post-approval.** Sometimes the reset takes longer than 3 days. If still pending after 5 business days, escalate via Play Console support.
- **Wrong bundle ID.** Confirm `applicationId` in `android/app/build.gradle:91` is `com.qariah.app` (it should be, based on the listing). If the listing's bundle is different, the AAB won't match the listing.

---

## What we DO NOT need to do (FAQ)

- **Re-sign the v1 Flutter app's existing release with the new key.** Not needed — Play App Signing handles cross-key deployment. New AAB → new release → new APK delivered to users. Existing users on v1 stay on v1 until they update.
- **Submit cert via support form.** The Play Console UI flow under "App integrity → App signing → Request upload key reset" IS the official path. There used to be an email-based path; it's deprecated.
- **Keep the old upload key.** It's gone from the trusted set the moment Google approves the reset.

---

## Long-term: keystore backup

Once approved, the new upload keystore is **the** key for all future Play Store releases. Lose it, and we go through this whole reset dance again.

**Back it up:**
1. Copy `~/.android/keystores/qariah-upload-key.jks` to:
   - 1Password (encrypted attachment)
   - Encrypted external drive
   - Encrypted cloud storage (e.g., Tresorit, encrypted Google Drive folder)
2. Store the keystore passphrase in 1Password (separate item from the keystore file itself).
3. Document in `~/claude/qariah-v2/.env.local` where the off-machine backups live (without secrets).

The Sprint 7 generated keystore + cert + passphrase are currently ONLY on this machine. Do this backup TODAY.
