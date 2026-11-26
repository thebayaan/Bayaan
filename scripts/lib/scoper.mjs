// @ai
//
// scripts/lib/scoper.mjs
// ----------------------
// The pure parts of the Scoper (docs/operations/feedback-graph.md, "The
// Scoper"; the skill .claude/skills/qariah-scoper/SKILL.md). No I/O here, so
// scripts/__tests__/scoper.test.mjs covers every rule with fixtures.
//
// The Scoper is the weekly step that turns evidence into at most two feature
// briefs. A brief is a GitHub issue with the label `brief`. The owner answers
// each brief with one reply, on the Daily card or on the brief's owner-queue
// item `brief-<n>` (scoper.mjs file files it; replies closes it):
//
//   owner-reply: go feature <issue>      → label brief:approved
//   owner-reply: later feature <issue>   → label brief:later
//   owner-reply: drop feature <issue>    → closed, not planned
//
// After the feature reaches production (prod-close.mjs closes the brief and
// says since when), the Scoper reads the brief's success metric in the signals
// snapshot at 7 and 28 days, comments each reading, and at 28 days labels the
// brief brief:met or brief:not-met.
//
// Deterministic on purpose: the candidate list, the brief form, the reply
// phrases and the metric reading are rules here. Only the prose of a brief is
// written by a session.

export const BRIEF_LABEL = 'brief';
export const APPROVED_LABEL = 'brief:approved';
export const LATER_LABEL = 'brief:later';
export const MET_LABEL = 'brief:met';
export const NOT_MET_LABEL = 'brief:not-met';
export const BRIEF_LABELS = {
  [BRIEF_LABEL]: [
    '5319e7',
    'A feature brief; the owner replies go, later or drop feature <n>',
  ],
  [APPROVED_LABEL]: [
    '0e8a16',
    'The owner replied go feature <n>: sprint scope',
  ],
  [LATER_LABEL]: ['ededed', 'The owner replied later feature <n>: held'],
  [MET_LABEL]: ['0e8a16', 'The success metric was met at 28 days'],
  [NOT_MET_LABEL]: ['d93f0b', 'The success metric was not met at 28 days'],
};

/** At most this many briefs in one week (owner decision 2026-11-04). */
export const MAX_BRIEFS_PER_WEEK = 2;
export const READING_DAYS = [7, 28];

// --- dates -------------------------------------------------------------------

export function addDays(date, n) {
  const [y, m, d] = String(date).split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d + n)).toISOString().slice(0, 10);
}

export function daysBetween(a, b) {
  return Math.round(
    (Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / 864e5,
  );
}

// --- the candidate list --------------------------------------------------------

// Labels that say where an issue came from or how bad it is, not what it is
// about. A theme is any other label.
const NOT_A_THEME = new Set([
  'android',
  'ios',
  'bug',
  'crash',
  'feedback',
  'feature-request',
  'enhancement',
  'needs-decision',
  'testflight',
  'app-store',
  'play-store',
  'user-review',
  'user-feedback',
  'posthog',
  'sentry',
  'anr',
  'investigate',
  'monitoring',
  'replied',
  'reply-draft',
  'question',
  'deferred',
  'wontfix',
  'invalid',
  'duplicate',
  'upstream',
  'legacy-v1',
  'v1',
  'ops',
  'run-health',
  'triage-digest',
  'loop-actionable',
  'remediation-drafted',
  'blocked',
  'brief',
]);

export const USER_VOICE_LABELS = [
  'testflight',
  'app-store',
  'play-store',
  'user-review',
  'feedback',
  'feature-request',
  'enhancement',
];

// A machine lane (a collector or a fix-loop state) is not a person's voice,
// even when the lane label is `play-store` (the Play ANR lane carries it).
export const MACHINE_LABELS = [
  'anr',
  'sentry',
  'posthog',
  'crash',
  'investigate',
  'release-health',
  'loop-actionable',
  'remediation-drafted',
  'run-health',
  'ops',
];

const labelNames = issue =>
  (issue.labels || []).map(l => (typeof l === 'string' ? l : l.name));

export const isUserVoice = issue => {
  const names = labelNames(issue);
  return (
    names.some(l => USER_VOICE_LABELS.includes(l)) &&
    !names.some(l => MACHINE_LABELS.includes(l) || l.startsWith('incident:'))
  );
};

export function themesOf(issue) {
  return labelNames(issue).filter(
    l =>
      !NOT_A_THEME.has(l) &&
      !/^(severity|incident|fixed-in|behind-flag|brief):/.test(l),
  );
}

/**
 * The feedback themes of the week: the user-voice issues created in the
 * window, grouped by theme label. An issue with no theme label counts under
 * `(no theme)`.
 * @param {{number:number, title:string, labels:any[], createdAt:string}[]} issues
 * @param {{since:string}} o since = ISO date; issues created before it are out
 * → [{theme, count, issues:number[]}] most first, then by name
 */
export function feedbackThemes(issues, {since}) {
  const by = new Map();
  for (const i of issues || []) {
    if ((i.createdAt || '').slice(0, 10) < since) continue;
    if (!isUserVoice(i)) continue;
    const themes = themesOf(i);
    for (const t of themes.length ? themes : ['(no theme)']) {
      if (!by.has(t)) by.set(t, {theme: t, count: 0, issues: []});
      const e = by.get(t);
      e.count++;
      e.issues.push(i.number);
    }
  }
  return [...by.values()].sort(
    (a, b) => b.count - a.count || a.theme.localeCompare(b.theme),
  );
}

// A TECH_DEBT row reaches users when its text names one of these. The list is
// a rule, not a judgment; a session may still leave a row out of a brief.
const PRODUCT_WORDS =
  /\b(user|users|tester|testers|reciter|reciters|mushaf|player|widget|widgets|notification|notifications|ipad|voiceover|arabic|privacy|sign-in|signed-in|onboarding|screen|ux|copy|listen tab|lock screen|carplay|android auto|offline|download|downloads)\b/i;

/**
 * The open TECH_DEBT rows whose item text names a user-facing thing, the
 * newest id first (a new row is the one that a brief is most likely to cite).
 * @param {string} md the text of TECH_DEBT.md
 * → [{id, item, status}] (item cut to 160 chars), at most `max`
 */
export function techDebtRows(md, {max = 15} = {}) {
  const out = [];
  for (const line of String(md || '').split('\n')) {
    const m = line.match(/^\|\s*#?(\d+)\s*\|(.+)$/);
    if (!m) continue;
    const cells = m[2].split('|').map(c => c.trim());
    if (cells.length < 4) continue;
    const item = cells[0];
    // The sections of TECH_DEBT.md do not share one column order, so the
    // status is the first cell that starts with a status word.
    const status =
      cells.find(c =>
        /^\*{0,2}(OPEN|PLANNED|IN PROGRESS|REPORTED|RESOLVED|PARTIAL|RE-OPENED)\b/i.test(
          c,
        ),
      ) || '';
    if (/^\*{0,2}RESOLVED/i.test(status)) continue;
    if (!PRODUCT_WORDS.test(item)) continue;
    out.push({
      id: Number(m[1]),
      item: item.replace(/\*\*/g, '').slice(0, 160),
      status: status.replace(/\*\*/g, '').slice(0, 60),
    });
  }
  return out.sort((a, b) => b.id - a.id).slice(0, max);
}

/**
 * The open upstream RFC pull requests by the owner.
 * @param {{number:number, title:string, user:{login:string}, created_at:string, draft:boolean}[]} pulls
 */
export function openRfcs(pulls, {owner}) {
  return (pulls || [])
    .filter(
      p =>
        ((p.user && p.user.login) || '').toLowerCase() ===
          String(owner).toLowerCase() && /\bRFC[- ]?\d+/i.test(p.title || ''),
    )
    .map(p => ({
      number: p.number,
      title: p.title,
      createdAt: (p.created_at || '').slice(0, 10),
      draft: !!p.draft,
    }));
}

// The weight of each source. A feature request is the owner's or a tester's
// own ask; a decision item waits on the owner; a theme shows that more than
// one person hit the same area; a debt row and an RFC are our own findings.
export const SOURCE_WEIGHT = {
  'feature-request': 3,
  'needs-decision': 2,
  enhancement: 2,
  theme: 2,
  'tech-debt': 1,
  rfc: 1,
};

/**
 * One ranked list from every input. The score is the source weight, plus 1
 * at 14 days of age and 1 more at 28 days (an old ask is not a forgotten
 * ask), plus 1 when a feedback theme of the week names one of the issue's
 * labels. Ties: the older first, then the lower number.
 * @param {object} o
 * @param {object[]} o.issues  open issues with feature-request, enhancement or needs-decision
 * @param {object[]} o.themes  feedbackThemes()
 * @param {object[]} o.debt    techDebtRows()
 * @param {object[]} o.rfcs    openRfcs()
 * @param {string} o.today     YYYY-MM-DD
 * @param {Set<number>} [o.covered] issue numbers that an open brief already names
 */
export function rankCandidates({issues, themes, debt, rfcs, today, covered}) {
  const skip = covered || new Set();
  const themeNames = new Set(
    (themes || [])
      .filter(t => t.count >= 2 && t.theme !== '(no theme)')
      .map(t => t.theme),
  );
  const out = [];
  for (const i of issues || []) {
    if (skip.has(i.number)) continue;
    const names = labelNames(i);
    const kinds = ['feature-request', 'needs-decision', 'enhancement'].filter(
      k => names.includes(k),
    );
    if (!kinds.length) continue;
    const kind = kinds[0];
    const age = daysBetween((i.createdAt || today).slice(0, 10), today);
    const why = [`${kind}`];
    let score = SOURCE_WEIGHT[kind];
    if (age >= 14) {
      score += 1;
      why.push(`${age} days old`);
    }
    if (age >= 28) score += 1;
    const hit = themesOf(i).filter(t => themeNames.has(t));
    if (hit.length) {
      score += 1;
      why.push(`theme of the week: ${hit.join(', ')}`);
    }
    out.push({
      kind: 'issue',
      ref: `#${i.number}`,
      number: i.number,
      title: i.title,
      score,
      ageDays: age,
      why: why.join('; '),
    });
  }
  for (const t of themes || []) {
    if (t.count < 2 || t.theme === '(no theme)') continue;
    out.push({
      kind: 'theme',
      ref: t.theme,
      title: `${t.count} user-voice issues this week: ${t.issues.map(n => `#${n}`).join(' ')}`,
      score: SOURCE_WEIGHT.theme + Math.min(t.count - 2, 2),
      ageDays: 0,
      why: 'feedback theme',
    });
  }
  for (const d of debt || []) {
    out.push({
      kind: 'tech-debt',
      ref: `TECH_DEBT #${d.id}`,
      title: d.item,
      score: SOURCE_WEIGHT['tech-debt'],
      ageDays: 0,
      why: `product impact; ${d.status || 'OPEN'}`,
    });
  }
  for (const r of rfcs || []) {
    out.push({
      kind: 'rfc',
      ref: `thebayaan/Bayaan#${r.number}`,
      title: r.title,
      score: SOURCE_WEIGHT.rfc,
      ageDays: daysBetween(r.createdAt || today, today),
      why: r.draft ? 'open RFC (draft)' : 'open RFC',
    });
  }
  return out.sort(
    (a, b) =>
      b.score - a.score ||
      b.ageDays - a.ageDays ||
      String(a.ref).localeCompare(String(b.ref), undefined, {numeric: true}),
  );
}

/** The ranked list as text lines, one candidate a line. */
export function candidateLines(ranked, {max = 12} = {}) {
  if (!ranked.length) return ['none'];
  return ranked
    .slice(0, max)
    .map(
      (c, i) =>
        `${String(i + 1).padStart(2)}. [${c.score}] ${c.ref} ${String(c.title).slice(0, 70)} — ${c.why}`,
    );
}

// --- the Daily card numbers -----------------------------------------------------

const CARD_BLOCKS = ['JOURNEY', 'ACTIVE', 'USE'];

/**
 * The JOURNEY, ACTIVE and USE blocks of a Daily card comment, as text. The
 * card is the `card` section of the signals snapshot, so these are the
 * snapshot numbers that a cloud session can read (it has no bucket key).
 * → {date, blocks:{JOURNEY:[lines], ...}} or null when the body is not a card
 */
export function cardNumbers(body) {
  const m = String(body || '').match(
    /<!-- daily-card date=(\d{4}-\d{2}-\d{2})/,
  );
  if (!m) return null;
  const blocks = {};
  let cur = null;
  for (const raw of String(body).split('\n')) {
    const line = raw.replace(/\r$/, '');
    const head = CARD_BLOCKS.find(b => line.startsWith(b));
    if (head) {
      cur = head;
      blocks[cur] = [line];
      continue;
    }
    if (cur) {
      if (!line.trim()) {
        cur = null;
        continue;
      }
      blocks[cur].push(line);
    }
  }
  return {date: m[1], blocks};
}

// --- the brief form ---------------------------------------------------------------

export const BRIEF_SECTIONS = [
  'Problem',
  'Users',
  'Success metric',
  'Smallest scope',
  'Non-goals',
  'Flag plan',
  'Upstream check',
  'Risk',
  'Cost',
];

export const briefMarker = sources =>
  `<!-- brief v1 sources=${[...new Set(sources)].sort((a, b) => a - b).join(',')} -->`;

/** The issue numbers that a brief body's marker names, or []. */
export function parseBriefMarker(body) {
  const m = String(body || '').match(/<!-- brief v1 sources=([\d,]*) -->/);
  return m && m[1] ? m[1].split(',').filter(Boolean).map(Number) : [];
}

/**
 * The success-metric lines of a brief:
 *   path: sections.use.data.last30d.events.meaningful_listen.events
 *   baseline: 69249 (snapshot 2026-11-04)
 *   target: >= 75000
 * The path is a dotted path in the signals snapshot file. `baseline` is a
 * number, or a snapshot date in brackets, or both. `target` is an operator
 * (>=, >, <=, <) and a number.
 * → {path, baseline:?number, baselineDate:?string, target:?{op, value}}
 */
export function parseMetric(text) {
  const s = String(text || '');
  const path =
    (s.match(/^\s*(?:[-*]\s*)?path:\s*`?([\w.$[\]-]+)`?\s*$/m) || [])[1] ||
    null;
  const bl = s.match(/^\s*(?:[-*]\s*)?baseline:\s*([^\n]*)$/m);
  let baseline = null;
  let baselineDate = null;
  if (bl) {
    const num = bl[1].match(/-?\d+(?:\.\d+)?/);
    if (num) baseline = Number(num[0]);
    const date = bl[1].match(/(\d{4}-\d{2}-\d{2})/);
    if (date) baselineDate = date[1];
  }
  const tg = s.match(
    /^\s*(?:[-*]\s*)?target:\s*(>=|<=|>|<)\s*(-?\d+(?:\.\d+)?)/m,
  );
  const target = tg ? {op: tg[1], value: Number(tg[2])} : null;
  return {path, baseline, baselineDate, target};
}

/**
 * A brief body → its parts. The title is the first `# ` heading. Each
 * `## <section>` of BRIEF_SECTIONS is read up to the next `## `.
 */
export function parseBrief(body) {
  const text = String(body || '').replace(/\r\n/g, '\n');
  const title = (text.match(/^#\s+(.+)$/m) || [])[1] || '';
  const sections = {};
  const re = /^##\s+(.+?)\s*$/gm;
  const heads = [];
  let m;
  while ((m = re.exec(text)))
    heads.push({name: m[1], at: m.index, end: m.index + m[0].length});
  heads.forEach((h, i) => {
    const stop = i + 1 < heads.length ? heads[i + 1].at : text.length;
    sections[h.name] = text.slice(h.end, stop).trim();
  });
  const sources = [
    ...new Set(
      [...(sections.Problem || '').matchAll(/#(\d+)\b/g)].map(x =>
        Number(x[1]),
      ),
    ),
  ].sort((a, b) => a - b);
  const cost = (sections.Cost || '').match(
    /(\d+(?:\.\d+)?)\s*sprint[- ]days?/i,
  );
  return {
    title: title.trim(),
    sections,
    sources,
    metric: parseMetric(sections['Success metric'] || ''),
    costDays: cost ? Number(cost[1]) : null,
  };
}

/** The faults of a brief body. [] = the brief may be filed. */
export function briefProblems(parsed) {
  const p = [];
  if (!parsed.title) p.push('no title (a `# ` heading)');
  for (const s of BRIEF_SECTIONS)
    if (!parsed.sections[s] || !parsed.sections[s].trim())
      p.push(`section "## ${s}" is missing or empty`);
  if (!parsed.sources.length) p.push('the Problem names no issue number (#n)');
  if (!parsed.metric.path)
    p.push(
      'Success metric has no `path:` line (a dotted path in the snapshot)',
    );
  if (!parsed.metric.target)
    p.push(
      'Success metric has no `target:` line (>=, >, <= or < and a number)',
    );
  if (parsed.costDays === null) p.push('Cost has no "<n> sprint days"');
  const up = parsed.sections['Upstream check'] || '';
  if (!/\b(RFC|seam)\b/i.test(up))
    p.push(
      'Upstream check must say "RFC" (to Bayaan) or "seam" (stays in Qariah)',
    );
  return p;
}

/**
 * How many more briefs may be filed this week. `briefs` are the issues with
 * the `brief` label (open or closed). A week is the 7 days that end today.
 */
export function briefsLeftThisWeek(briefs, {today}) {
  const since = addDays(today, -6);
  const n = (briefs || []).filter(
    b => (b.createdAt || '').slice(0, 10) >= since,
  ).length;
  return Math.max(0, MAX_BRIEFS_PER_WEEK - n);
}

// --- the owner's replies -------------------------------------------------------------

export const REPLY_VERBS = ['go', 'later', 'drop'];

/** `go feature 740` → {verb:'go', issue:740}; else null. */
export function parseFeatureReply(text) {
  const m = String(text || '')
    .split('\n')[0]
    .trim()
    .match(/^(go|later|drop)\s+feature\s+#?(\d+)\b/i);
  return m ? {verb: m[1].toLowerCase(), issue: Number(m[2])} : null;
}

export const replyMarker = (verb, at) =>
  `<!-- scoper-reply ${verb} at=${at} -->`;

/** The `at` values of the replies already applied to a brief (its comments). */
export function appliedReplies(comments) {
  const out = new Set();
  for (const c of comments || []) {
    const m = String(c.body || '').match(
      /<!-- scoper-reply (?:go|later|drop) at=(\S+) -->/,
    );
    if (m) out.add(m[1]);
  }
  return out;
}

/**
 * The label and state changes for one reply on one brief.
 * → {add:string[], remove:string[], close:boolean, comment:string}
 */
export function replyEffect({verb, at, date}) {
  const marker = replyMarker(verb, at);
  if (verb === 'go')
    return {
      add: [APPROVED_LABEL],
      remove: [LATER_LABEL],
      close: false,
      comment: `${marker}\nThe owner replied \`go feature\` on ${date}. This brief is sprint scope: the next sprint kickoff (Step 3.5) may take it, and the auto-sprint takes a part of it only as a \`scoped\` issue with a \`### Scope\` block (\`scopedPickup\`). The fix PR must carry \`Refs #<this issue>\`, so that the build is stamped and the Scoper can read the metric.`,
    };
  if (verb === 'later')
    return {
      add: [LATER_LABEL],
      remove: [APPROVED_LABEL],
      close: false,
      comment: `${marker}\nThe owner replied \`later feature\` on ${date}. The brief is held; the Daily card keeps it under BRIEFS as later.`,
    };
  return {
    add: [],
    remove: [APPROVED_LABEL, LATER_LABEL],
    close: true,
    comment: `${marker}\nThe owner replied \`drop feature\` on ${date}. Closed as not planned.`,
  };
}

// --- the owner queue ------------------------------------------------------------------
//
// The owner queue is how an unattended run asks the owner (2026-11-04,
// scripts/owner-queue.mjs). So each filed brief also gets one `decision` item
// with the key `brief-<n>`: the card's NEEDS YOU, the daily note and the
// Pipeline page show it, and the Steward escalates it in its 9am PT batch (P1;
// the label `escalated` sends the phone push of owner-push.yml).
// `scoper.mjs replies` applies the owner's reply (on the Daily card, or a
// comment on the item) and closes the item.

export const QUEUE_KEY_PREFIX = 'brief-';

/** The owner-queue key of a brief. */
export const briefQueueKey = n => `${QUEUE_KEY_PREFIX}${n}`;

/** `brief-740` → 740; else null. */
export function briefOfQueueKey(key) {
  const m = String(key || '').match(/^brief-(\d+)$/);
  return m ? Number(m[1]) : null;
}

/**
 * The fields of the owner-queue item for a filed brief, in the shape of
 * scripts/lib/owner-queue.mjs validateAsk.
 */
export function briefQueueItem({number, title, url}) {
  const name = String(title || '')
    .replace(/^\[brief\]\s*/i, '')
    .trim();
  return {
    kind: 'decision',
    priority: 'P1',
    key: briefQueueKey(number),
    run: 'triage',
    title: `Feature brief #${number}: ${name}`,
    do: `Read brief #${number}, then reply go, later or drop`,
    body: [
      `The Scoper filed the feature brief #${number}${url ? ` (${url})` : ''}. It waits for your decision.`,
      '',
      `- \`go feature ${number}\`: sprint scope (label \`brief:approved\`).`,
      `- \`later feature ${number}\`: held (label \`brief:later\`).`,
      `- \`drop feature ${number}\`: the brief closes as not planned.`,
      '',
      `Reply on the Daily card (\`owner-reply: go feature ${number}\`), or comment here with the same words. \`node scripts/scoper.mjs replies\` applies the reply in the next daily triage run and closes this item. The Steward does not answer it.`,
    ].join('\n'),
    reply: `go feature ${number} | later feature ${number} | drop feature ${number}`,
  };
}

/**
 * The owner's feature replies in the comments of a brief's queue item: a
 * comment by `owner` whose first line, with or without `owner-reply:`, is
 * `go|later|drop feature <brief>`. A reply for another issue is not taken.
 * Comments: the REST shape or the getIssue shape of triage-common.
 * → [{date, at, text, url}], oldest first
 */
export function queueItemReplies(comments, {owner, brief}) {
  const out = [];
  for (const c of comments || []) {
    const login =
      (c.user && c.user.login) || (c.author && c.author.login) || '';
    if (!owner || login.toLowerCase() !== String(owner).toLowerCase()) continue;
    const text = String(c.body || '')
      .trim()
      .replace(/^owner-reply:\s*/i, '');
    const parsed = parseFeatureReply(text);
    if (!parsed || parsed.issue !== brief) continue;
    const at = c.created_at || c.createdAt || '';
    out.push({
      date: at.slice(0, 10),
      at,
      text: text.split('\n')[0].trim(),
      url: c.html_url || c.url || '',
    });
  }
  return out.sort((a, b) => (a.at < b.at ? -1 : a.at > b.at ? 1 : 0));
}

/**
 * Whether the owner decided a brief: a reply was applied to it, or it is
 * closed. Its queue item can close then.
 */
export function briefDecided(issue) {
  if (!issue) return false;
  if (issue.state === 'closed') return true;
  return appliedReplies(issue.comments).size > 0;
}

// --- shipped, and the readings ------------------------------------------------------

/**
 * The date the brief's build reached production, from the prod-close comment
 * ("Live in production ... since YYYY-MM-DD. Closed by `scripts/prod-close.mjs`").
 * → YYYY-MM-DD or null
 */
export function shippedAt(comments) {
  for (const c of comments || []) {
    const b = String(c.body || '');
    if (!b.includes('scripts/prod-close.mjs')) continue;
    const m = b.match(/since (\d{4}-\d{2}-\d{2})/);
    if (m) return m[1];
  }
  return null;
}

export const readingMarker = day => `<!-- scoper-reading day=${day} -->`;

/** The reading days already posted on a brief. */
export function readingsDone(comments) {
  const out = new Set();
  for (const c of comments || []) {
    const m = String(c.body || '').match(/<!-- scoper-reading day=(\d+) -->/);
    if (m) out.add(Number(m[1]));
  }
  return out;
}

/** The reading days that are due today and not yet posted. */
export function dueReadings({shipped, today, done}) {
  if (!shipped) return [];
  return READING_DAYS.filter(d => !done.has(d) && today >= addDays(shipped, d));
}

/** Read a dotted path (`a.b[0].c` or `a.b.0.c`) in an object. undefined = absent. */
export function readPath(obj, path) {
  let cur = obj;
  for (const k of String(path || '')
    .replace(/\[(\d+)\]/g, '.$1')
    .split('.')
    .filter(Boolean)) {
    if (cur === null || cur === undefined) return undefined;
    cur = cur[k];
  }
  return cur;
}

/** A snapshot cell → a number, or null for "<5", null, a rate with no value, or text. */
export function numberOf(v) {
  if (typeof v === 'number') return v;
  if (v && typeof v === 'object' && 'value' in v)
    return typeof v.value === 'number' ? v.value : null;
  return null;
}

/** Is `value` on the right side of `target`? null when value is not a number. */
export function metTarget(value, target) {
  if (typeof value !== 'number' || !target) return null;
  const t = target.value;
  if (target.op === '>=') return value >= t;
  if (target.op === '>') return value > t;
  if (target.op === '<=') return value <= t;
  return value < t;
}

const show = v =>
  typeof v === 'number'
    ? String(v)
    : v === undefined
      ? 'absent'
      : JSON.stringify(v);

/**
 * The comment for one reading.
 * @param {{day:number, path:string, baseline:?number, value:any, target:?{op,value}, snapshotDate:string, shipped:string}} r
 * → {body, verdict:'met'|'not-met'|'unreadable'|null} verdict only at day 28
 */
export function readingComment(r) {
  const n = numberOf(r.value);
  const lines = [readingMarker(r.day)];
  lines.push(
    `Reading at ${r.day} days (production since ${r.shipped}; snapshot ${r.snapshotDate}).`,
  );
  lines.push('');
  lines.push(`- metric: \`${r.path}\``);
  lines.push(
    `- baseline: ${r.baseline === null || r.baseline === undefined ? 'none recorded' : r.baseline}`,
  );
  lines.push(`- value: ${show(n === null ? r.value : n)}`);
  if (typeof n === 'number' && typeof r.baseline === 'number') {
    const d = n - r.baseline;
    const pct = r.baseline
      ? ` (${d >= 0 ? '+' : ''}${((d / r.baseline) * 100).toFixed(1)}%)`
      : '';
    lines.push(`- change: ${d >= 0 ? '+' : ''}${d}${pct}`);
  }
  if (r.target) lines.push(`- target: ${r.target.op} ${r.target.value}`);
  let verdict = null;
  if (r.day >= 28) {
    const met = metTarget(n, r.target);
    verdict = met === null ? 'unreadable' : met ? 'met' : 'not-met';
    lines.push('');
    lines.push(
      verdict === 'unreadable'
        ? 'Verdict: the metric could not be read (a small cell, a missing section or a wrong path). The brief is labelled not met.'
        : `Verdict: the success metric was ${verdict === 'met' ? 'met' : 'not met'}.`,
    );
  } else {
    lines.push('');
    lines.push('No verdict at 7 days. The 28-day reading decides.');
  }
  lines.push('', '_Written by `scripts/scoper.mjs read`._');
  return {body: lines.join('\n'), verdict};
}

// --- the Daily card ----------------------------------------------------------------

/** The state word of a brief, from its labels and state. */
export function briefState(issue, {shipped, done} = {}) {
  const names = labelNames(issue);
  if (names.includes(MET_LABEL)) return 'met';
  if (names.includes(NOT_MET_LABEL)) return 'not met';
  if (shipped) {
    const next = READING_DAYS.find(d => !(done || new Set()).has(d));
    return next ? `in production, reading at ${next} days` : 'read';
  }
  if (issue.state === 'closed') return 'closed';
  if (names.includes(APPROVED_LABEL))
    return names.some(l => l.startsWith('fixed-in:'))
      ? 'built, waits for production'
      : 'approved';
  if (names.includes(LATER_LABEL)) return 'later';
  return 'awaits your reply';
}

/**
 * The BRIEFS lines of the Daily card. `briefs` = [{issue, shipped, done}].
 * The first lines are the briefs that wait for a reply, with the reply form.
 */
export function briefLines(briefs) {
  const rows = (briefs || []).filter(
    b => b.issue.state !== 'closed' || b.shipped,
  );
  if (!rows.length) return ['none'];
  const L = [];
  let waiting = 0;
  for (const b of rows) {
    const state = briefState(b.issue, b);
    if (state === 'awaits your reply') waiting++;
    L.push(
      `#${b.issue.number} ${String(b.issue.title).slice(0, 48)} · ${state}`,
    );
  }
  if (waiting)
    L.push(
      'to decide, comment here: owner-reply: go feature <n> | later feature <n> | drop feature <n>',
    );
  return L;
}
