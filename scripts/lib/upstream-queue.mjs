// @ai
//
// scripts/lib/upstream-queue.mjs — the queue of Qariah's open PRs on thebayaan/Bayaan.
// ---------------------------------------------------------------------------
// Pure functions for scripts/upstream-queue.mjs. The rule (docs/operations/standing-rules/fork-upstream.md,
// "Fork discipline & upstream PRs"): the open queue has no limit (owner,
// 2026-11-24: "lets not have a limit on upstream patches"); group the
// maintainer pings into ONE round-up comment on the most contextual PR; ping
// again only after 7 days or more. The Steward drafts (never posts) the
// round-up text. `--limit=<n>` still sets a limit for one run.

/** No limit (null). A number sets one. */
export const QUEUE_LIMIT = null;
export const PING_DAYS = 7;

const DAY = 86400000;
const days = (from, to) =>
  Math.max(0, Math.floor((Date.parse(to) - Date.parse(from)) / DAY));

/**
 * One queue item from a PR row and its activity.
 * @param {{number:number,title:string,created_at:string,updated_at:string,draft:boolean,head:{ref:string},html_url?:string}} pr
 * @param {{lastComment?:{user:string,at:string}, lastReview?:{user:string,state:string,at:string}}} activity
 * @param {{now:string, us:string, maintainer:string}} ctx
 */
export function queueItem(pr, activity = {}, ctx) {
  const events = [activity.lastComment, activity.lastReview].filter(Boolean);
  const last =
    events.sort((a, b) => Date.parse(b.at) - Date.parse(a.at))[0] || null;
  const lastAt = last ? last.at : pr.updated_at || pr.created_at;
  const lastBy = last ? last.user : null;
  let waitsOn;
  if (pr.draft) waitsOn = 'us (draft)';
  else if (!last) waitsOn = 'maintainer (no review yet)';
  else if (last.user === ctx.us) waitsOn = 'maintainer';
  else if (last.state === 'APPROVED')
    waitsOn = 'maintainer (approved, not merged)';
  else waitsOn = 'us';
  return {
    number: pr.number,
    title: pr.title,
    branch: pr.head && pr.head.ref,
    url: pr.html_url || `https://github.com/thebayaan/Bayaan/pull/${pr.number}`,
    draft: !!pr.draft,
    ageDays: days(pr.created_at, ctx.now),
    idleDays: days(lastAt, ctx.now),
    lastAt,
    lastBy,
    waitsOn,
  };
}

/**
 * The queue summary.
 * @param {Array} items  queueItem() rows
 * @param {{limit?:number|null, pingDays?:number}} o
 */
export function summarize(items, o = {}) {
  const limit = o.limit ?? QUEUE_LIMIT;
  const pingDays = o.pingDays ?? PING_DAYS;
  const sorted = [...items].sort(
    (a, b) => b.ageDays - a.ageDays || a.number - b.number,
  );
  const onMaintainer = sorted.filter(i => i.waitsOn.startsWith('maintainer'));
  const oldestIdle = onMaintainer.reduce((m, i) => Math.max(m, i.idleDays), 0);
  return {
    open: sorted.length,
    limit,
    overLimit: limit != null && sorted.length > limit,
    canPropose: limit == null || sorted.length <= limit,
    onMaintainer: onMaintainer.length,
    onUs: sorted.length - onMaintainer.length,
    oldestIdleDays: oldestIdle,
    roundUpDue: onMaintainer.length > 0 && oldestIdle >= pingDays,
    items: sorted,
  };
}

/** The table for a report or a card. */
export function renderTable(summary) {
  const lines = [
    `Open Qariah PRs on thebayaan/Bayaan: ${summary.open} (${
      summary.limit == null ? 'no limit' : `limit ${summary.limit}`
    }${summary.overLimit ? ', OVER' : ''}); ${
      summary.onMaintainer
    } wait on the maintainer, ${summary.onUs} on us; the oldest wait is ${
      summary.oldestIdleDays
    } days.`,
    '',
    '| PR | Title | Age (d) | Idle (d) | Last by | Waits on |',
    '|---|---|---|---|---|---|',
    ...summary.items.map(
      i =>
        `| [#${i.number}](${i.url}) | ${i.title.replace(/\|/g, '\\|')}${
          i.draft ? ' (draft)' : ''
        } | ${i.ageDays} | ${i.idleDays} | ${i.lastBy || '—'} | ${i.waitsOn} |`,
    ),
  ];
  if (!summary.items.length) lines.push('| — | none open | — | — | — | — |');
  return lines.join('\n') + '\n';
}

/**
 * The round-up comment text (a draft; a person posts it). One comment, on the
 * oldest PR that waits on the maintainer. Plain, short, for Osman.
 */
export function roundUpText(
  summary,
  {maintainer = 'OKKHALIL3', pingDays = PING_DAYS} = {},
) {
  const waiting = summary.items.filter(
    i => i.waitsOn.startsWith('maintainer') && i.idleDays >= pingDays,
  );
  if (!waiting.length) return '';
  const target = waiting[0];
  const body = [
    `Hi @${maintainer}, a round-up of the open PRs from the Qariah side, so that one comment covers them all:`,
    '',
    ...waiting.map(
      i =>
        `- #${i.number} ${i.title} — open ${i.ageDays} days, no activity for ${
          i.idleDays
        } days. ${
          i.waitsOn === 'maintainer (approved, not merged)'
            ? 'Approved; it waits for a merge.'
            : 'It waits for your review.'
        }`,
    ),
    '',
    'Each one is small and stands alone. Tell me if one should wait, or be closed. Thank you.',
  ];
  return (
    [`<!-- round-up target: #${target.number} -->`, ...body].join('\n') + '\n'
  );
}

// @ai-start
/**
 * The owner of a GitHub remote URL, for example `omar-zarka` from
 * `git@github.com:omar-zarka/qariah-v2.git` or a proxy URL that ends in
 * `/omar-zarka/qariah-v2`. The fork's owner is the author of its upstream PRs.
 * Returns '' when the URL has no owner/repo at its end.
 */
export function ownerFromRemote(url) {
  const m = /[/:]([A-Za-z0-9-]+)\/[A-Za-z0-9._-]+?(?:\.git)?\/?\s*$/.exec(
    String(url || ''),
  );
  return m ? m[1] : '';
}
// @ai-end

// @ai-start
/**
 * The inbox of one PR: what other people posted that Qariah has not answered.
 * Each review round with the maintainer starts here (owner asks on 2026-11-06,
 * -14, -15, -16, -19, -21, -22 and -23: "Osman replied, address accordingly").
 *
 * - An inline comment is open until we post later in its thread (the thread
 *   root is `in_reply_to_id`, or the comment itself).
 * - A conversation comment or a review body is open when it came after our
 *   last conversation comment or review on the PR.
 * - A review with an empty body only wraps inline comments: it is left out.
 * - A bot account (`[bot]` at the end) is left out unless `bots` is true.
 *
 * @param {{number:number,title:string,html_url?:string}} pr
 * @param {{comments?:Array, reviews?:Array, reviewComments?:Array}} raw  GitHub REST rows
 * @param {{us:string, bots?:boolean}} ctx
 * @returns {{number:number,title:string,url:string,open:Array<{kind:string,user:string,at:string,body:string,url?:string,path?:string,line?:number}>}}
 */
export function inboxItem(pr, raw = {}, ctx) {
  const login = x => (x && x.user && x.user.login) || '';
  const later = (a, b) => Date.parse(a) > Date.parse(b);
  const keepUser = u => u && u !== ctx.us && (ctx.bots || !/\[bot\]$/.test(u));
  const comments = raw.comments || [];
  const reviews = raw.reviews || [];
  const inline = raw.reviewComments || [];

  const ourTop = [
    ...comments.filter(c => login(c) === ctx.us).map(c => c.created_at),
    ...reviews.filter(r => login(r) === ctx.us).map(r => r.submitted_at),
  ]
    .filter(Boolean)
    .sort((a, b) => Date.parse(b) - Date.parse(a))[0];
  const afterOurTop = at => !ourTop || later(at, ourTop);

  const open = [];
  for (const c of comments) {
    if (keepUser(login(c)) && afterOurTop(c.created_at)) {
      open.push({
        kind: 'comment',
        user: login(c),
        at: c.created_at,
        body: c.body || '',
        url: c.html_url,
      });
    }
  }
  for (const r of reviews) {
    if (!keepUser(login(r)) || !r.submitted_at || !afterOurTop(r.submitted_at))
      continue;
    if (!String(r.body || '').trim() && r.state === 'COMMENTED') continue;
    open.push({
      kind: `review ${r.state}`,
      user: login(r),
      at: r.submitted_at,
      body: r.body || '',
      url: r.html_url,
    });
  }
  const root = c => c.in_reply_to_id || c.id;
  const ourInline = {};
  for (const c of inline) {
    if (login(c) !== ctx.us) continue;
    const k = root(c);
    if (!ourInline[k] || later(c.created_at, ourInline[k]))
      ourInline[k] = c.created_at;
  }
  for (const c of inline) {
    if (!keepUser(login(c))) continue;
    const ours = ourInline[root(c)];
    if (ours && !later(c.created_at, ours)) continue;
    open.push({
      kind: 'inline',
      user: login(c),
      at: c.created_at,
      body: c.body || '',
      url: c.html_url,
      path: c.path,
      line: c.line ?? c.original_line ?? undefined,
    });
  }
  open.sort((a, b) => Date.parse(a.at) - Date.parse(b.at));
  return {
    number: pr.number,
    title: pr.title,
    url: pr.html_url || `https://github.com/thebayaan/Bayaan/pull/${pr.number}`,
    open,
  };
}

/** The inbox as Markdown: one section for each PR with open items. */
export function renderInbox(items, {fetchedAt} = {}) {
  const withOpen = items.filter(i => i.open.length);
  const total = withOpen.reduce((n, i) => n + i.open.length, 0);
  const lines = [
    `# Upstream review inbox${fetchedAt ? ` (${fetchedAt})` : ''}`,
    '',
    `${total} open item(s) on ${withOpen.length} of ${items.length} open Qariah PR(s) on thebayaan/Bayaan.`,
  ];
  for (const i of [...withOpen].sort((a, b) => a.number - b.number)) {
    lines.push('', `## [#${i.number}](${i.url}) ${i.title}`);
    for (const e of i.open) {
      const where =
        e.kind === 'inline' && e.path
          ? ` \`${e.path}${e.line ? `:${e.line}` : ''}\``
          : '';
      lines.push(
        '',
        `### ${e.at.slice(0, 16).replace('T', ' ')}Z — ${e.user} — ${
          e.kind
        }${where}`,
        e.url ? `<${e.url}>` : '',
        '',
        e.body.trim() || '(no text)',
      );
    }
  }
  return lines.join('\n').replace(/\n{3,}/g, '\n\n') + '\n';
}
// @ai-end
