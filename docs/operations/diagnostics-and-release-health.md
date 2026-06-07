# Diagnostics, remote flag & pre-launch release health

How to drive the freeze/hang diagnostics remotely, capture replays, and gate the
full-launch decision on real health numbers. Pairs with
`services/diagnostics/diagnostics.ts` + the `Sentry.init` block in
`app/_layout.tsx`.

---

## 1. The `diagnostics_mode` PostHog feature flag (live, no rebuild)

The diagnostics have two activation paths:

| Path | Use | Control |
|---|---|---|
| Build flag `EXPO_PUBLIC_DIAGNOSTIC_MODE=true` | one-off diagnostic APK for a single tester | baked at build |
| **PostHog flag `diagnostics_mode`** | **the whole beta population** | **live dashboard toggle** |

### Create the flag (PostHog → Feature Flags → New)

- **Key:** `diagnostics_mode`
- **Type:** Boolean (release toggle).
- **Rollout:** start at a small % (e.g. **10–20%** of users) — this is the coarse population lever.
- **Payload (JSON):** the fine, per-session control surface read at runtime:

```json
{
  "sampleRate": 0.2,
  "heartbeatOverrunMs": 3000,
  "heartbeat": true,
  "network": true,
  "nav": true
}
```

`sampleRate` (0–1) is the **remote-configurable sample rate** — the fraction of *flagged* sessions that run the heavy probes (heartbeat + network wrap). Effective coverage = rollout % × sampleRate. Device-tier context + tags attach to every flagged session regardless. Edit the payload and it takes effect on the next session — no rebuild, no republish.

To dial diagnostics **off** instantly: flip the flag off (or rollout → 0%).

> Timing: PostHog flags resolve a beat *after* launch, so the **cold-start** boot watchdog is always-on (build-independent) and not gated by this flag. The flag gates the *runtime* probes (heartbeat / network / nav), which is where post-boot freezes live.

---

## 2. Session Replay (masked) — publish-time toggle

Replay is a `Sentry.init`-time setting, so it can't wait for the PostHog flag. It's gated by env at publish:

- `EXPO_PUBLIC_SENTRY_REPLAY=true` → masked **on-error** replay (records a buffer, persists it only when an error/crash fires). All text/images/vectors masked.
- `EXPO_PUBLIC_SENTRY_REPLAY_SESSION_RATE=0.05` (optional) → also capture 5% of full sessions. Default `0` = on-error only.

**Recommended:** ON for the public beta (`EXPO_PUBLIC_SENTRY_REPLAY=true`, session rate `0`). Decide per-release for prod. A diagnostic APK turns it on automatically.

---

## 3. Release-Health gate (the go/no-go for full launch)

`enableAutoSessionTracking: true` is already set, so Sentry computes **crash-free sessions** and **crash-free users** per release. Use them as an explicit gate before promoting beta → full production.

**Where:** Sentry → Releases → `com.qariah.app@<version>+<build>`.

**Suggested gate (tune to taste):**

| Metric | Threshold |
|---|---|
| Crash-free **sessions** | ≥ 99.5% |
| Crash-free **users** | ≥ 99.0% |
| New `diagnostic-js-stall` / ANR issues affecting > 1% of users | none unresolved |
| `slow-cold-start` rate | not trending up vs prior release |

If any fails, hold the promotion and triage (the daily `sentry-triage` bot files the issues).

**Separate beta noise from prod:** filter by `dist` (the build number) or `release`. Diagnostic events carry `diagnostics_enabled:true`; the heavy-sampled ones carry `diagnostics_sampled:true`.

---

## 4. Critical-path funnel (catches the silent-hang class)

A freeze that never crashes shows up as a **drop-off**, not an error. PostHog autocapture already records screen views (`autocapture={{captureScreens:true}}`), so build a funnel on the critical path:

**PostHog → Funnels →** `app_opened` → onboarding complete → first reciter opened → first audio play → mushaf opened.

A cliff between two steps on a specific device tier / OS version is a "stuck" UX even with zero crashes. Cross-reference the drop-off cohort against the Sentry `device_tier` context.

---

## 5. Sentry query cheat-sheet

| Looking for | Filter |
|---|---|
| Everything from diagnostic sessions | `diagnostics_enabled:true` |
| Heavy-probe (sampled) sessions | `diagnostics_sampled:true` |
| One-off diagnostic APK | `diagnostic_build:true` |
| Low-RAM devices | `ram_tier:low` |
| Stuck-on-logo hangs | `message:slow-cold-start` (+ `boot_step` tag) |
| JS-thread freezes | `message:diagnostic-js-stall` (+ `stall_bucket`) |
| Hung request | breadcrumb `net:start` with no `net:end` on the event |

---

## 6. Rollout sequence (recommended)

1. Create the `diagnostics_mode` flag (off, or 10–20% rollout + payload above).
2. Publish the public beta with `EXPO_PUBLIC_SENTRY_REPLAY=true`.
3. Turn the flag on for a small % → soak a day → read the dashboards.
4. Dial `sampleRate` / rollout up if signal is clean and quota is healthy; down if noisy.
5. Gate full launch on the Release-Health numbers in §3.
