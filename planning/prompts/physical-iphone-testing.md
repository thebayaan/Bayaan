# Prompt: let agents test on the physical test iPhone (TECH_DEBT #299)

Paste the text below into a new Claude Code session in `~/claude/qariah-v2`.

---

Make the agent test iPhone testable by an agent with no person (TECH_DEBT #299). Today an agent can install, launch, take screenshots and rotate on the phone, but it cannot tap. So the iOS owner test cases need the owner's hands.

## Read first

- `CLAUDE.md` (the hard rules, and "iOS build & toolchain" → the agent test iPhone).
- `.claude/skills/qariah-boot-gate-verify/SKILL.md` → "iOS — physical test iPhone" (the Release build for the phone, with no production telemetry).
- `TECH_DEBT.md` row #299 (what was tried and why it failed).
- `docs/operations/regression-test-plan.md` → the case catalog (the owner cases this work moves to agents).

## Facts

- **Device:** iPhone 15 Pro, iOS 27.0, USB, udid `00008130-001675D43E98001C`. Developer Mode is on. `xcrun devicectl` works: install, launch, screenshots, rotation. Lock the device for each run with `scripts/with-device-lock.sh --serial=<udid>`.
- **Maestro does not work on it.** Maestro 2.6.1 signs its driver, and then the build fails with "Build input file cannot be found: …/MaestroDriverLib/Info.plist" (Maestro issues #3218 and #3608). The Maestro maintainers do not support physical iOS devices, so a newer Maestro does not help.
- **Signing:** the owner signed in to Xcode → Settings → Accounts on 2026-10-18, so Xcode can make new App IDs and development profiles. The App Store Connect API key in `.env.local` works with `xcodebuild -allowProvisioningUpdates -authenticationKeyID … -authenticationKeyIssuerID … -authenticationKeyPath …`, but it cannot register a new App ID.
- **The app build for the phone:** `com.qariah.app`, Release, with empty `EXPO_PUBLIC_SENTRY_DSN` and `EXPO_PUBLIC_POSTHOG_API_KEY`. The app's `testID`s are the accessibility ids that a test can tap.
- **Never** install a local build on the owner's own iPhone. It gets TestFlight builds only.

## Goal

With one command and no person, an agent can:

1. install a Release build on the test iPhone;
2. tap by accessibility id and by text, type text, swipe, and go back;
3. check that an element or a text is on screen;
4. take screenshots;
5. run these cases on the phone: the Stage 1 smoke cases (QP-01, QP-03, QP-04, QP-05, QP-09), and NTF-08 (play Al-Kawthar to its end; then the notification card shows).

## Routes

Spend about 30 minutes on a probe of each route before you build anything large. Then choose one.

- **(a) WebDriverAgent** (the runner of Appium's XCUITest driver). Build it with `xcodebuild build-for-testing` and the team id, install it on the phone, and drive it over HTTP. It is one generic runner, so a small script can translate the `.maestro` flows mechanically.
- **(b) A `QariahUITests` XCUITest target.** A config plugin adds it, so `expo prebuild --no-clean` keeps it. It needs a shared scheme with a test action, an App ID `<bundle id>.xctrunner` with a development profile, and Swift tests that tap by `accessibilityIdentifier`. Run it with `xcodebuild test -destination id=<udid> -allowProvisioningUpdates`. Run `upstream-first-refactor-check` first, because it changes the app project.
- **(c) Another route** that you find works on iOS 27 with a physical device.

Choose the route that:
- needs no owner action beyond the existing Xcode sign-in;
- reuses the `.maestro` flows, or translates them mechanically;
- changes no upstream Bayaan file.

## Done when

- One script (for example `scripts/iphone-device-test.sh <case or flow>`) runs on the test iPhone. It writes PASS or FAIL and screenshots to `~/claude/.scratch/<task>/`.
- The smoke cases and NTF-08 pass on the phone, with evidence.
- These files are updated: `qariah-boot-gate-verify` ("iOS — physical test iPhone"), `docs/operations/regression-test-plan.md` (each case that moves from owner to agent), `.maestro/README.md`, and TECH_DEBT #299.
- A PR to `qariah-main`, merged with a merge commit (never a squash). The PR body holds the device evidence.

## Rules

- Follow the hard rules in `CLAUDE.md`: no force-push, no `--no-verify`, no amend, one worktree for each agent.
- Do not write to `/tmp`. Keep 15 GB or more of free disk before a Release build.
- Ask the owner only for:
  - a new interactive login;
  - a trust prompt on the phone;
  - a paid account or plan.
