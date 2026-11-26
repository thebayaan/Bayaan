# Graph v2 — W2, the Owner Inbox

Status: in progress (2026-11-26). Contract: `docs/operations/graph-v2.md`, "Owner Inbox".

## The parts

| Part | Where | State |
|---|---|---|
| A session asks through the queue | `owner-queue.mjs ask --session=<local_…>`; label `from:session`; a P0 or P1 escalates at once, so `owner-push.yml` pushes it | built |
| The Dispatcher | `scripts/dispatcher.mjs` (reads, marker) and the Mac task `qariah-dispatcher` (delivery) | built; end-to-end test 2026-11-26: `delivered` PASS (#1159), `owner-item` PASS (#1167 → #1180), `resumed` not run |
| Maintainer comments | `upstream-queue.mjs inbox` (PR #1157) and the Steward step 1b | built |
| The Duet digest | `scripts/dispatcher-digest.mjs` and steps 4–5 of the Dispatcher task; the mock: https://claude.ai/artifact/BCVPdQMKJiWzADEpyKCV1E | built; owner choice "Duet digest: A" (2026-11-26) |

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
of the owner (`owner-queue.mjs answer --by=owner`; a `--by=steward` answer is never delivered,
because it also closes a test or a finished item), an `owner-reply:` comment, or a comment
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

## The Duet digest (owner choice A)

- The sender is the Mac: the Dispatcher task sends it from tech@qariah.org through the
  google-qariah connector, at its first firing at or after 9:00 PT, once a PT day, and only
  when an owner item is open. The record is a `<!-- duet-digest date=… thread=… message=…
  items=… -->` comment on the Daily card.
- The digest lists the open `decision` and `action` items, the escalated items, and the
  `upstream-review-<n>` items of the Steward (maintainer comments with a proposed answer).
- A reply is read from the digest threads of the last 7 days. Claude Duet reads tech@qariah.org
  (owner, 2026-11-26), so the digest goes from tech@qariah.org to tech@qariah.org, and the
  owner's answer from Duet also comes from tech@qariah.org. The sender proves nothing. A message
  counts only when its In-Reply-To or References names the Message-ID of a recorded digest, it
  is not a digest of ours (Gmail id and Message-ID recorded on the Daily card), and it is not a
  forward (`replyRefusal`). Each line `#<n> <text>` becomes `owner-reply: <text>` on issue n, with a
  `<!-- duet-reply message=… line=… -->` marker, once. The text after "On … wrote:", a `>`
  line or `--` is the quote, and is not read. A release approval (`go public-beta|prod`) is
  refused. A reply with no line gets a `duet-reply-seen` marker on the Daily card.
- The owner address is `QARIAH_OWNER_EMAIL` in `<main checkout>/.env.local` (git-ignored):
  tech@qariah.org, the mailbox that Duet reads (owner, 2026-11-26).
- The trial numbers (for W5): the time from a `duet-digest` marker to each `duet-reply`
  comment, and the items that are in two digests with no reply.

## The end-to-end test (2026-11-26)

- The owner started the test task `qariah-dispatcher-test` (run `local_65300ab1-…`, 20:32Z).
  It read `pending`, found #1159 and #1167, and delivered #1159 to the W2 session with
  `send_message` (`delivery: delivered`). The W2 session got the message; the marker
  `mode=delivered` is on #1159. **PASS.**
- #1167 (a session id that does not exist): `get_session` said "not found", as it should. Then
  `ToolSearch` found no `start_session`: **a scheduled run has no `start_session` tool.** The run
  did not mark the item, as the task says. So the mode `owner-item` exists now: the brief goes
  to the owner as one P1 `action` item, and the marker stops a repeat. The W2 session ran that
  path on #1167 by hand: item #1180, marker `mode=owner-item to=#1180`. **PASS.**
- Not run: `resumed` (an archived session). The tool `unarchive_session` is in the same server
  as `send_message`; the unit tests cover the marker and the target.
- The caps (coordinator, 2026-11-26): never a second start or owner item for one answer, and at
  most one start in each firing. A GitHub error stops the run with one line.
