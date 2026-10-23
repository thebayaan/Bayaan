# Sprint 50 — iPhone driver probe (TECH_DEBT #299)

**Date:** 2026-10-21. **Device:** the test iPhone (iPhone 15 Pro, iOS 27.0, udid
`00008130-001675D43E98001C`, USB). **Mac:** Xcode 26.6 (17F113).
**Evidence:** `~/claude/.scratch/sprint-50/probe/`.

## Result

**Route (a), WebDriverAgent, works. It is the choice.**

| Step | Result |
|---|---|
| Get the runner | `npm pack appium-webdriveragent@16.14.0` (published 2026-10-04) into `~/Library/Caches/qariah-iphone-driver/wda-16.14.0/`. Not in the app's `package.json`. |
| Bundle id | The project ships `com.facebook.WebDriverAgentRunner`. A text replace in the cached `project.pbxproj` gives `com.qariah.WebDriverAgentRunner` (6 places), the way Appium's `updatedWDABundleId` does it. |
| Build and sign | `xcodebuild build-for-testing -scheme WebDriverAgentRunner -destination id=<udid> -allowProvisioningUpdates DEVELOPMENT_TEAM=<team> CODE_SIGN_STYLE=Automatic`: `** TEST BUILD SUCCEEDED **`. Xcode used the owner's Xcode account (signed in on 2026-10-18) for the development profile. No owner action. |
| Start | `xcodebuild test-without-building -xctestrun …iphoneos26.5-arm64.xctestrun -destination id=<udid>` runs the runner as a UI test. It logs `ServerURLHere->http://<wifi ip>:8100`. |
| Reach it | No port forward is necessary. `xcrun devicectl device info details` gives the CoreDevice USB tunnel address (`tunnelIPAddress`, an IPv6 ULA). `GET http://[<tunnel ip>]:8100/status` answers: WDA 16.14.0, iOS 27.0. The address changes when the tunnel reconnects, so the client reads it again after a network error. |
| Session | `POST /session` in 0.5 s, with `waitForIdleTimeout: 0` and `animationCoolOffTimeout: 0` (a React Native app animates all the time). |
| Screen tree | `GET /source?format=json`: 179 elements on the Listen tab in 1.9 s. React Native `testID`s show as identifiers (`recitation-card`, `newly-added-recitations-row`); the visible text shows as labels. |
| Tap by text | `tap("Reciters")` (a full-match regex on the label, as in Maestro) found `Link "Reciters"` and opened "Browse All" (`after-tap-reciters.png`). 2.8 s for the tree read and the tap. |

## Why not route (b)

Route (a) meets every rule of the brief: no owner action beyond the existing Xcode sign-in; one
generic runner, so the `.maestro` flows translate mechanically; no change to the app project or to
an upstream Bayaan file. Route (b) (a `QariahUITests` target) needs a config plugin, a change to
the app's Xcode project and a Swift copy of each flow, so it loses on two of the three rules. A
probe of (b) cannot change the choice, so it did not run.

## Route (c)

Not needed. Maestro 2.6.1 and 2.11.0 do not support a physical iPhone (TECH_DEBT #299).

## Design that follows

- `scripts/iphone/lib/device.mjs`: `devicectl` JSON (the udid, the tunnel address, install,
  uninstall, launch, crash logs).
- `scripts/iphone/lib/wda.mjs`: the WebDriverAgent HTTP client (Node built-ins only).
- `scripts/iphone/lib/hierarchy.mjs`: the Maestro selector rules on the screen tree (pure, tested).
- A Maestro flow runner, a command line and a setup command on top of these.
