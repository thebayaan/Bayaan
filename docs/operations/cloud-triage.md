# Cloud triage — the routine `qariah-daily-triage`

Phase 1 of `planning/claude-cloud-migration-plan.md`: the daily triage runs in Claude Cloud,
not on the Mac. It finds, sorts and reports problems. It writes no code and has read-only
keys, so it cannot publish.

| Thing | Where |
|---|---|
| Routine prompt | `.claude/routines/qariah-daily-triage.md` |
| Session setup script | `scripts/cloud/setup-triage-env.sh` (the routine runs it) |
| What runs in the cloud | `.claude/skills/qariah-triage-loop/SKILL.md` → "Cloud mode" |
| Cutover switch | `triageRunsInCloud` in `docs/operations/auto-sprint-policy.json` |
| Card and run-health lines | pinned issues `Daily card` and `Daily card (shadow)` (label `ops`) |
| Watchdog | `.github/workflows/run-health.yml` → `scripts/run-health.mjs` (23:30 UTC) |
| Omar's next steps (the card's `NEEDS YOU`) | `docs/operations/owner-actions.json` → `scripts/owner-actions.mjs` |
| Omar's replies to a run (kept for the next run) | `owner-reply: <text>` comments on `Daily card` → `scripts/owner-reply.mjs` (`list`, `post`), `scripts/lib/owner-replies.mjs` |

Cloud facts used here: [cloud environments](https://code.claude.com/docs/en/cloud-environments),
[routines](https://code.claude.com/docs/en/routines).

## 1. Environment `qariah-triage`

Create it at <https://claude.ai/code> → environment settings.

**Network access: Custom.** Check "Also include default list of common package managers".
Add these hosts:

| Host | Used by |
|---|---|
| `de.sentry.io` | Sentry API (the `qariah` org is in the EU region) |
| `sentry.io` | Sentry API, when `SENTRY_REGION_HOST` is not set (it forwards to `de.sentry.io`) |
| `us.posthog.com` | PostHog queries and feature flags (`POSTHOG_HOST`) |
| `api.appstoreconnect.apple.com` | App Store Connect: phased release, reviews, hang metrics |
| The catalog CDN host (the host of the `url` constant in `scripts/audit-partial-audio-paths.mjs`) | The live catalog and the audio files: triage Step 4c. Added 2026-10-08. |
| `app.qariah.app` | The owner-actions check `share-redirect` (does the old share host redirect to qariah.org?). Without it the proxy refuses the request with a 403 and the card prints `could not check: share-redirect`, not a NEEDS YOU step. |

Already in the default list (`*.googleapis.com`): `oauth2.googleapis.com` (Google token),
`androidpublisher.googleapis.com` (Play tracks, reviews), `playdeveloperreporting.googleapis.com`
(Play vitals). `api.github.com` goes through the GitHub proxy, not the allowlist.

**Setup script field: leave it empty.** Node 22 is on the VM, and the triage scripts need
Node 20 or later and no `npm ci` (they import Node built-in modules, files under `scripts/`,
and `config/branding.js`, which has no top-level import). The routine runs
`scripts/cloud/setup-triage-env.sh` at the start of each session instead, because a setup
script result is cached for about 7 days and the repository may not be present when the
field runs.

**Connectors: none.**

**Environment variables** (`.env` format, one `KEY=value` a line). Anyone who uses the
environment can read them, so every key here must be read-only.

| Variable | What it is | Where to create it | Permission |
|---|---|---|---|
| `APP_STORE_CONNECT_API_KEY_ID` | App Store Connect API key ID | App Store Connect → Users and Access → Integrations → App Store Connect API → Team Keys → Generate API Key | The narrowest role that reads builds, phased release, reviews and TestFlight feedback. Expected: **Developer**. Not Admin, not App Manager. Test it in the first shadow run (plan appendix item 9). |
| `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID of that key | Same page, above the key list | — |
| `APP_STORE_CONNECT_API_KEY_P8_B64` | The `.p8` file, base64 on one line | Download the `.p8` once when you create the key. Then `base64 -i AuthKey_<ID>.p8 \| tr -d '\n'` | — |
| `GOOGLE_PLAY_SA_JSON_B64` | A Google service-account key (JSON), base64 on one line | Google Cloud console → IAM → Service accounts → create one → Keys → Add key → JSON. Then Play Console → Users and permissions → invite its e-mail. `base64 -i key.json \| tr -d '\n'` | Play: **View app information (read-only)** and **View app quality information** only. No release, no reply. |
| `SENTRY_READ_TOKEN` | Sentry token | Sentry → Settings → Auth Tokens (or an internal integration) | `org:read`, `project:read`, `event:read`, `event:write` |
| `SENTRY_WRITE_TOKEN` | The same token again | — | `prod-close.mjs` resolves the Sentry issue of an issue it closes; that needs `event:write`. Sentry has no resolve-only scope; `event:write` changes issue status only. Leave it out and prod-close closes GitHub issues but resolves nothing in Sentry (it says so). |
| `SENTRY_ORG` | `qariah` | — | — |
| `SENTRY_PROJECT` | `qariahv2` | — | — |
| `SENTRY_REGION_HOST` | `https://de.sentry.io` | — | — |
| `POSTHOG_PERSONAL_API_TOKEN` | PostHog personal API key | PostHog → Settings → Personal API keys → Create, limited to this project | Read only: `query:read`, `feature_flag:read` |
| `POSTHOG_PROJECT_ID` | The project number | PostHog → Settings → Project | — |
| `POSTHOG_HOST` | `https://us.posthog.com` | — | — |
| `BASH_DEFAULT_TIMEOUT_MS` | `600000` | — | Lets one Bash call run 10 minutes |

Do **not** set these:
- `GH_TOKEN`, `GITHUB_TOKEN`: the GitHub proxy authenticates `gh` for the session.
- `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON`: the scripts would read that path instead of the file
  the setup script writes.

API credentials (Pro and Max plans) are not used yet: the scripts skip Sentry and PostHog
when their token variable is empty, and it is not verified that the proxy replaces an
`Authorization` header that a script already sends (plan appendix item 7).

## 2. Routine `qariah-daily-triage`

At <https://claude.ai/code/routines>: repository `omar-zarka/qariah-v2`, environment
`qariah-triage`, daily at 13:07 Pacific Time, no connectors. The prompt is two lines:

```text
SHADOW=1
Follow .claude/routines/qariah-daily-triage.md in the repository exactly.
```

## 3. Shadow week, then cutover

1. **Shadow (7 days).** Keep `SHADOW=1`. The routine posts its card and its run-health line
   on `Daily card (shadow)` and writes nothing else. The local 1pm task still does the real
   work. Each day, compare the shadow card with the local card (same population and funnel
   numbers), and check the transcript for a 403.
2. **Cutover.** Change the routine's first line to `SHADOW=0`. In the same hour, merge a PR
   that sets `"triageRunsInCloud": true` in `docs/operations/auto-sprint-policy.json`. The
   local task then runs only Steps 3 and 3.5 (drafts). The routine posts on `Daily card`.
3. **Rollback.** Pause the routine, and set `triageRunsInCloud` back to `false`.

## 4. How a failure shows

- `setup-triage-env.sh` probes each key once (Sentry, PostHog, the Play reporting API) and
  prints `probe <service>: OK` or `probe FAIL <service>: HTTP <code> <reason>`. A failed
  probe does not stop the run. The report then names the key to replace. A `401` from Sentry
  or PostHog means the token is wrong or expired; a Play `403` ("The caller does not have
  permission") means the service account lacks the Play Console permission in the table above.
- The Play key cannot open an edit (it is view-only on purpose), so
  `asc-phased-release.mjs status` prints `Android: rollout not readable with this key ...`
  and the production state that `docs/operations/active-rollout.json` records. This is the
  expected cloud output, not a fault. Do not give the key more permissions.
- Every run ends with `bash scripts/run-end.sh triage <status>`, which posts
  `run-health task=triage date=... status=...` on the card issue.
- `run-health.yml` checks at 23:30 UTC that the card came by 22:00 UTC and that each run
  line says `DONE` or `SKIPPED`. If not, it opens or updates one issue labelled
  `run-health`, assigned to Omar.
- The card's `INTAKE` line says `flowing`, `quiet` or `starved`. `starved` means the
  collectors (Diagnostics Watch) did not run: an empty queue then means nothing.

## 5. How a reply reaches the next run

Each run is a new session, so a reply that Omar types in a run's session is gone the next
day. The routine therefore records each answer as a comment `owner-reply: <his words>` on the
`Daily card` issue (`scripts/owner-reply.mjs post`, routine step 7). Omar can also post one
himself, from the GitHub app. Every run reads them first (`scripts/owner-reply.mjs list`,
routine step 2b). A reply that starts with a phrase from `owner-actions.json` → `replies`
and has an `effect` changes the item at once (`scripts/owner-actions.mjs`). A reply that asks
for a change in the repository stays under `OPEN REQUESTS` in the report until the change is
on `qariah-main`. Only comments by the repository owner count.

## 6. Test it on the Mac (no cloud needed)

Run the triage scripts with `CLAUDE_CODE_REMOTE=true`, the variables of `.env.local` exported
in a subshell, `HOME` set to a scratch directory, a shallow clone (`git clone --depth 1`), and a
`gh` wrapper that refuses what the cloud proxy refuses: GraphQL, `--paginate`, any
`repositories/{id}/...` path and any path that does not start with `repos/`.
All reads work and no write reaches GitHub. The PR that added this file shows the output.

## 7. Routine `qariah-steward` (the owner queue, added 2026-11-04)

The Steward works the owner queue (`docs/operations/feedback-graph.md` → "Owner queue and the
Steward"). Same repository and environment as the triage routine (`qariah-triage`, read-only
keys), every 4 hours, with the Gmail connector attached (the backup email: the Steward sends it only when the phone push of `.github/workflows/owner-push.yml` is not delivered). The prompt is
one line:

```text
Follow .claude/routines/qariah-steward.md in the repository exactly.
```

The routine exists: `trig_012WMBJR31bgy6XDdGjHxUsb`
(<https://claude.ai/code/routines/trig_012WMBJR31bgy6XDdGjHxUsb>), created 2026-11-05 with
`RemoteTrigger create` and the body below, **disabled** until the prompt file is on
`qariah-main`. Enable it after the merge: `RemoteTrigger update` with `{"enabled": true}`, or
the switch on the routine page. Its connectors are Gmail only (`RemoteTrigger update` with
`mcp_connections` holding the Gmail entry; the server attaches every account connector when
none is named).

```json
{
  "name": "qariah-steward",
  "cron_expression": "0 1-23/4 * * *",
  "enabled": false,
  "job_config": {
    "ccr": {
      "environment_id": "env_01Nkw7qmKjwyy5ZmDapvxujA",
      "session_context": {
        "model": "claude-opus-5-5",
        "sources": [{"git_repository": {"url": "https://github.com/omar-zarka/qariah-v2"}}],
        "allowed_tools": ["Bash", "Read", "Write", "Edit", "Glob", "Grep"]
      },
      "events": [{"data": {"uuid": "<a v4 uuid>", "session_id": "", "type": "user",
        "parent_tool_use_id": null,
        "message": {"content": "Follow .claude/routines/qariah-steward.md in the repository exactly.", "role": "user"}}}]
    }
  }
}
```

If `RemoteTrigger` refuses the body, create it at <https://claude.ai/code/routines> with the
same values, and attach Gmail under connectors. Rollback: pause the routine. The queue then
waits; nothing else breaks. The Steward posts `run-health task=steward` on the `Daily card`
only for a run with items.

How a failure shows: a `run-health task=steward ... status=FAILED` line, or no Steward
answer on an `owner-queue` issue for more than 4 hours. The Mac hooks
(`scripts/notify-owner-queue.sh`) file a stalled or failed Mac run into the same queue.
