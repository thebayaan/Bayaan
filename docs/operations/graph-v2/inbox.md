# Graph v2 — W2, the Owner Inbox

Status: in progress (2026-11-26). Contract: `docs/operations/graph-v2.md`, "Owner Inbox".

## The parts

| Part | Where | State |
|---|---|---|
| A session asks through the queue | `owner-queue.mjs ask --session=<local_…>`; label `from:session`; a P0 or P1 escalates at once, so `owner-push.yml` pushes it | built |
| The Dispatcher | `scripts/dispatcher.mjs` (reads, marker) and the Mac task `qariah-dispatcher` (delivery) | built; end-to-end test waits for one "Run now" |
| Maintainer comments | `upstream-queue.mjs inbox` (PR #1157) and the Steward step 1b | built |
| The Duet digest | a mock for the owner: https://claude.ai/artifact/BCVPdQMKJiWzADEpyKCV1E | waits for the owner's choice of sender |

## How the Dispatcher delivers (the mechanism, 2026-11-26)

The cloud Steward cannot reach a session on the Mac, so the Dispatcher runs on the Mac.
Three mechanisms were checked:

1. **A desktop scheduled task (chosen).** A scheduled run is a session in the desktop app, so it
   has the app's session tools: `get_session`, `unarchive_session`, `send_message` and
   `start_session`. The Promoter already uses `archive_session` in each no-op firing (97 runs,
   each archived). `send_message` puts the answer into the session that asked, as a user turn
   that the owner sees in that session. An archived session is unarchived first, so it keeps
   all its context.
2. **`claude --resume <id> -p`.** Rejected. A desktop session id (`local_…`) is not a CLI
   session id. A headless resume writes a turn that the desktop session does not show, so the
   owner does not see that the answer arrived.
3. **launchd.** Rejected. A launchd job can run the reads (no model), but it has no app session
   tools, so it cannot deliver.

The task fires every 30 minutes from 07:00 to 23:00 local time. An empty firing costs one
`pending` read and archives its own session, as the Promoter does. The marker
`<!-- dispatched answers=<comment ids> session=… mode=… to=… -->` names the answer comments,
so a second firing never sends the same answer, and a later answer on the same item goes in a
new round.

What counts as an answer (`classifyAnswer` in `scripts/lib/owner-queue.mjs`): a recorded answer
(`owner-queue.mjs answer`, by the owner or the Steward), an `owner-reply:` comment, or a comment
by the owner's login with no HTML marker and no machine prefix. Every agent on the Mac posts as
the owner's login, so an agent marks its own comments on a `from:session` item
(`<!-- agent -->`); `process-agents.md` says so.

## Findings

- **The Steward's Gmail connector cannot send.** It is Google's Gmail MCP server
  (`gmailmcp.googleapis.com`, Developer Preview). Its 10 tools are `create_draft`,
  `get_message`, `get_thread`, `label_message`, `label_thread`, `list_drafts`, `list_labels`,
  `search_threads`, `unlabel_message`, `unlabel_thread`. None sends. The backup email of step 3d
  is a draft; the step now says `draft made`. The comment "Escalated: assigned, email sent
  2026-11-10T17:04Z" on #834 was most likely a draft: no such email is in tech@qariah.org. The
  owner's own mailbox was not checked.
- The connector can read threads, so the cloud can read a reply. It cannot send the digest.
  The mock gives the two senders that can: the Mac (tech@qariah.org through the google-qariah
  connector) and a GitHub Action with an SMTP app password.
- The app refused `run_scheduled_task` from an interactive session in auto mode (the
  classifier). A scheduled run, not a session, does the deliveries, so this does not touch the
  design; it only means that a test run needs the owner's "Run now".
