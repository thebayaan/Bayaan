// @ai
//
// Signals snapshot section `v1Backend`: how much the v1 app (Flutter, before
// 3.1.0) still uses its own backend, from the v1 database (MongoDB, database
// qariah-prod). Counts only; the section never reads a name, an email or an IP
// address into the file.
//
// For the 7 and the 30 LA days that end at dataThrough:
//   playEvents       documents in `recitationstatistics` (one per play report
//                    from a v1 app) with created_at in the window
//   estDevices       distinct non-empty clientIp of those documents. An IP is
//                    not a device (NAT, mobile networks), so this is an estimate.
//   accountsUpdated  `users` with updatedAt OR updated_at in the window (both
//                    spellings exist; 91.5% of documents use updated_at)
//   favouritesAdded  `favourites` with createdAt OR created_at in the window;
//                    favouriteUsers = the distinct users who added them
// And newestSignup / newestFavourite: the LA date of the newest created_at OR
// createdAt in `users` / `favourites` before the end of dataThrough.
//
// daily (since 2026-10-25): playEvents and estDevices for each LA day, from the
// first dated play report (on or after DAILY_START) to dataThrough, for the
// chart on the Engagement page. A day's estDevices counts the distinct IPs of
// that day only, so the days of a window do not add up to its estDevices; the
// play reports do.
//
// Env:
//   V1_DB_RO_URL               a read-only login (mongodb+srv://…). Without it:
//                              not_configured.
//   V1_DB_NAME                 the database when the URL names none (default qariah-prod)
//   V1_DB_ALLOW_WRITE_LOGIN    =local-dev lets a developer use a login that can
//                              write; ignored when GITHUB_ACTIONS or CI is set.
//                              See scripts/signals/lib/v1-db.mjs.
//
// THE GUARD (scripts/signals/lib/v1-db.mjs openGuardedDb, checkLogin): the
// section first runs `connectionStatus` with `showPrivileges: true` on admin.
// When the login holds any write action, the section returns
// {status: 'error', error: 'refused: the login can write (<n> write actions)'}
// and runs no query.

import {scrub} from '../lib/context.mjs';
import {addDays, cell, eventCell} from '../lib/rules.mjs';
import {
  accountsFilter,
  connectV1,
  dailyPlayPipeline,
  favouritesPipeline,
  laMidnightUtc,
  laWindow,
  newestLaDate,
  openGuardedDb,
  playPipeline,
  scrubDb,
} from '../lib/v1-db.mjs';

export const name = 'v1Backend';
export const required = false;
export const SOURCE = 'v1 database (MongoDB qariah-prod), read-only login';
export const MAX_TIME_MS = 60_000;
// The first dated play reports are from 2026-03-10; listens.mjs START is the same.
export const DAILY_START = '2026-03-01';

export const DEFINITION =
  'v1 backend, for the 7 and 30 LA days ending at dataThrough: playEvents = recitationstatistics documents (one per v1 play report) created in the window; ' +
  'estDevices = their distinct non-empty client IPs (an estimate: an IP is not a device); accountsUpdated = users with updatedAt or updated_at in the window; ' +
  'favouritesAdded = favourites with createdAt or created_at in the window, favouriteUsers = the distinct users who added them. ' +
  'newestSignup / newestFavourite = LA date of the newest users / favourites document created before the end of dataThrough. ' +
  'daily = playEvents and estDevices for each LA day from the first dated play report (on or after 2026-03-01) to dataThrough; ' +
  "a day's estDevices are the distinct IPs of that day, so they do not add up to a window. Counts only.";

const laDate = {$ref: '#/$defs/laDate'};
const windowSchema = days => ({
  type: 'object',
  required: [
    'days',
    'from',
    'to',
    'playEvents',
    'estDevices',
    'accountsUpdated',
    'favouritesAdded',
    'favouriteUsers',
  ],
  additionalProperties: false,
  properties: {
    days: {const: days},
    from: laDate,
    to: laDate,
    playEvents: {$ref: '#/$defs/eventCell'},
    estDevices: {$ref: '#/$defs/cell'},
    accountsUpdated: {$ref: '#/$defs/cell'},
    favouritesAdded: {$ref: '#/$defs/eventCell'},
    favouriteUsers: {$ref: '#/$defs/cell'},
  },
});

const series = item => ({type: 'array', items: item});
const dailySchema = {
  type: 'object',
  required: ['from', 'to', 'days', 'playEvents', 'estDevices'],
  additionalProperties: false,
  properties: {
    from: laDate,
    to: laDate,
    days: series(laDate),
    playEvents: series({$ref: '#/$defs/eventCell'}),
    estDevices: series({$ref: '#/$defs/cell'}),
  },
};

export const schema = {
  type: 'object',
  required: [
    'definition',
    'dataThrough',
    'd7',
    'd30',
    'newestSignup',
    'newestFavourite',
  ],
  additionalProperties: false,
  properties: {
    definition: {type: 'string'},
    dataThrough: laDate,
    d7: windowSchema(7),
    d30: windowSchema(30),
    newestSignup: {anyOf: [laDate, {type: 'null'}]},
    newestFavourite: {anyOf: [laDate, {type: 'null'}]},
    // `daily` arrived on 2026-10-25: optional, so older files stay valid.
    daily: dailySchema,
  },
};

/** Raw query results → one window of the section data. */
export function shapeWindow(w, {play, accounts, favourites}) {
  const ips = play?.ips ?? 0;
  const favUsers = favourites?.users ?? 0;
  return {
    days: w.days,
    from: w.from,
    to: w.to,
    playEvents: eventCell(play?.events ?? 0, ips),
    estDevices: cell(ips),
    accountsUpdated: cell(accounts ?? 0),
    favouritesAdded: eventCell(favourites?.added ?? 0, favUsers),
    favouriteUsers: cell(favUsers),
  };
}

/**
 * Daily pipeline rows ({_id: day, events, ips}) → the `daily` series: one entry
 * for each LA day from the first day with a row to `to`; a day with no row is
 * 0. Rows after `to` are ignored. No row → null (no series).
 */
export function shapeDaily(rows, to) {
  const byDay = new Map();
  for (const r of rows ?? []) {
    const day = String(r?._id ?? '');
    if (!/^\d{4}-\d{2}-\d{2}$/.test(day) || day > to) continue;
    byDay.set(day, {events: Number(r.events) || 0, ips: Number(r.ips) || 0});
  }
  if (!byDay.size) return null;
  const from = [...byDay.keys()].sort()[0];
  const days = [];
  for (let d = from; d <= to; d = addDays(d, 1)) days.push(d);
  const at = d => byDay.get(d) ?? {events: 0, ips: 0};
  return {
    from,
    to,
    days,
    playEvents: days.map(d => eventCell(at(d).events, at(d).ips)),
    estDevices: days.map(d => cell(at(d).ips)),
  };
}

/** Run the read-only queries through `db` (readOnlyDb) → the section data. */
export async function measure(db, dataThrough) {
  const out = {definition: DEFINITION, dataThrough};
  for (const days of [7, 30]) {
    const w = laWindow(dataThrough, days);
    const [play] = await db.aggregate('recitationstatistics', playPipeline(w));
    const accounts = await db.count('users', accountsFilter(w));
    const [favourites] = await db.aggregate(
      'favourites',
      favouritesPipeline(w),
    );
    out[`d${days}`] = shapeWindow(w, {play, accounts, favourites});
  }
  const end = laMidnightUtc(addDays(dataThrough, 1));
  out.newestSignup = newestLaDate([
    await db.newest('users', 'created_at', end),
    await db.newest('users', 'createdAt', end),
  ]);
  out.newestFavourite = newestLaDate([
    await db.newest('favourites', 'createdAt', end),
    await db.newest('favourites', 'created_at', end),
  ]);
  const daily = shapeDaily(
    await db.aggregate(
      'recitationstatistics',
      dailyPlayPipeline(laMidnightUtc(DAILY_START), end),
    ),
    dataThrough,
  );
  if (daily) out.daily = daily;
  return out;
}

/**
 * @param ctx  the snapshot context
 * @param deps {connect(url) → MongoClient-like}; tests pass a fake
 */
export async function collect(ctx, {connect = connectV1} = {}) {
  const url = ctx.env?.V1_DB_RO_URL;
  if (!url)
    return {
      status: 'not_configured',
      source: SOURCE,
      data: null,
      notes: [
        'set V1_DB_RO_URL (a read-only login to the v1 database) to measure the v1 backend',
      ],
    };
  const clean = t => scrub(scrubDb(t, url), ctx.env);
  let opened;
  try {
    // The guard (lib/v1-db.mjs): a login that can write runs no query.
    opened = await openGuardedDb({
      url,
      env: ctx.env,
      connect,
      maxTimeMS: MAX_TIME_MS,
    });
    if (!opened.ok)
      return {
        status: 'error',
        source: SOURCE,
        data: null,
        error: opened.error,
        ...(opened.notes.length ? {notes: opened.notes} : {}),
      };
    const data = await measure(opened.db, ctx.dataThrough);
    return {status: 'ok', source: SOURCE, data, notes: opened.notes};
  } catch (e) {
    return {
      status: 'error',
      source: SOURCE,
      data: null,
      error: clean(e?.message || e),
    };
  } finally {
    if (opened?.close) await opened.close();
  }
}
