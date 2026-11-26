// @ai
//
// scripts/lib/lessons-metric.mjs — the pure filters of the lesson metrics.
// ---------------------------------------------------------------------------
// Each lesson in docs/operations/lessons.ndjson has a `metric`: a command that
// counts the recurrences since a date and prints the count on its last line.
// Most metrics are one call of scripts/lessons-metric.mjs. The filters live
// here, with no I/O, so scripts/__tests__/lessons.test.mjs tests them.

const inWindow = (iso, since, until) =>
  !!iso && iso >= since && (!until || iso < until);

/** Issues (not PRs) created in the window whose title or body matches `re`. */
export function countIssues(issues, {since, until, re, label}) {
  const rx = new RegExp(re, 'i');
  return issues.filter(
    i =>
      !i.pull_request &&
      inWindow(i.created_at, since, until) &&
      (!label || (i.labels || []).some(l => (l.name || l) === label)) &&
      rx.test(`${i.title || ''}\n${i.body || ''}`),
  );
}

/** Comments created in the window whose body matches `re`. */
export function countComments(comments, {since, until, re}) {
  const rx = new RegExp(re, 'i');
  return comments.filter(
    c => inWindow(c.created_at, since, until) && rx.test(c.body || ''),
  );
}

/**
 * PRs merged in the window. `re` matches the title, the body or the head
 * branch. `missing`: keep only the PRs whose body does NOT match it.
 */
export function countMergedPrs(prs, {since, until, re, missing}) {
  const rx = re ? new RegExp(re, 'i') : null;
  const mx = missing ? new RegExp(missing, 'i') : null;
  return prs.filter(
    p =>
      inWindow(p.merged_at, since, until) &&
      (!rx ||
        rx.test(`${p.title || ''}\n${p.body || ''}\n${p.head?.ref || ''}`)) &&
      (!mx || !mx.test(p.body || '')),
  );
}

/** Open PRs whose head branch matches `headRe`, opened `olderHours` or more before `now`. */
export function countOldOpenPrs(prs, {headRe, olderHours, now}) {
  const rx = new RegExp(headRe, 'i');
  const limit = now - olderHours * 3600000;
  return prs.filter(
    p =>
      p.state === 'open' &&
      rx.test(p.head?.ref || '') &&
      Date.parse(p.created_at) <= limit,
  );
}

/**
 * The owner's typed messages in Claude Code session logs (JSONL lines).
 * A typed message is a `user` line whose content is a string, or a text part
 * that is not a tool result. Lines of scheduled-task sessions are skipped:
 * nobody typed them. Returns the matching {timestamp, text} rows.
 */
export function ownerMessages(lines, {since, until, re}) {
  const rx = new RegExp(re, 'i');
  const out = [];
  for (const raw of lines) {
    if (!raw.includes('"user"')) continue;
    let d;
    try {
      d = JSON.parse(raw);
    } catch {
      continue;
    }
    if (d.type !== 'user' || d.isMeta || d.isSidechain || d.isCompactSummary)
      continue;
    const ts = d.timestamp || '';
    if (!inWindow(ts, since, until)) continue;
    const c = d.message?.content;
    let text = '';
    if (typeof c === 'string') text = c;
    else if (Array.isArray(c))
      text = c
        .filter(p => p && p.type === 'text')
        .map(p => p.text)
        .join('\n');
    if (
      !text ||
      text.startsWith('<') ||
      /scheduled-task name=/.test(text) ||
      /^This session is being continued/.test(text)
    )
      continue;
    if (rx.test(text)) out.push({timestamp: ts, text: text.slice(0, 200)});
  }
  return out;
}

/** Distinct sessions (files) whose Bash tool_use commands match `re` in the window. */
export function sessionCommands(files, {since, until, re}) {
  const rx = new RegExp(re, 'i');
  const hit = new Set();
  for (const {name, lines} of files) {
    for (const raw of lines) {
      if (!raw.includes('"tool_use"')) continue;
      let d;
      try {
        d = JSON.parse(raw);
      } catch {
        continue;
      }
      if (!inWindow(d.timestamp || '', since, until)) continue;
      const parts = Array.isArray(d.message?.content) ? d.message.content : [];
      if (
        parts.some(
          p =>
            p.type === 'tool_use' &&
            p.name === 'Bash' &&
            rx.test(p.input?.command || ''),
        )
      ) {
        hit.add(name);
        break;
      }
    }
  }
  return [...hit];
}
