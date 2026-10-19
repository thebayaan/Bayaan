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
// Env:
//   V1_DB_RO_URL               a read-only login (mongodb+srv://…). Without it:
//                              not_configured.
//   V1_DB_NAME                 the database when the URL names none (default qariah-prod)
//   V1_DB_ALLOW_WRITE_LOGIN    =local-dev lets a developer use a login that can
//                              write; ignored when GITHUB_ACTIONS or CI is set.
//                              See scripts/signals/lib/v1-db.mjs.
//
// THE GUARD (scripts/signals/lib/v1-db.mjs checkLogin): the section first runs
// `connectionStatus` with `showPrivileges: true` on admin. When the login
// holds any write action, the section returns
// {status: 'error', error: 'refused: the login can write (<n> write actions)'}
// and runs no query.

import {scrub} from '../lib/context.mjs';
import {addDays, cell, eventCell} from '../lib/rules.mjs';
import {
  accountsFilter,
  allowWriteLogin,
  checkLogin,
  dbName,
  favouritesPipeline,
  laMidnightUtc,
  laWindow,
  newestLaDate,
  playPipeline,
  readOnlyDb,
  scrubDb,
} from '../lib/v1-db.mjs';

export const name = 'v1Backend';
export const required = false;
export const SOURCE = 'v1 database (MongoDB qariah-prod), read-only login';
export const MAX_TIME_MS = 60_000;

export const DEFINITION =
  'v1 backend, for the 7 and 30 LA days ending at dataThrough: playEvents = recitationstatistics documents (one per v1 play report) created in the window; ' +
  'estDevices = their distinct non-empty client IPs (an estimate: an IP is not a device); accountsUpdated = users with updatedAt or updated_at in the window; ' +
  'favouritesAdded = favourites with createdAt or created_at in the window, favouriteUsers = the distinct users who added them. ' +
  'newestSignup / newestFavourite = LA date of the newest users / favourites document created before the end of dataThrough. Counts only.';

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
  return out;
}

async function defaultConnect(url) {
  const {MongoClient} = await import('mongodb');
  const client = new MongoClient(url, {
    appName: 'qariah-signals-snapshot',
    readPreference: 'secondaryPreferred',
    retryWrites: false,
    maxPoolSize: 2,
    serverSelectionTimeoutMS: 20_000,
    connectTimeoutMS: 20_000,
    socketTimeoutMS: 90_000,
  });
  await client.connect();
  return client;
}

/**
 * @param ctx  the snapshot context
 * @param deps {connect(url) → MongoClient-like}; tests pass a fake
 */
export async function collect(ctx, {connect = defaultConnect} = {}) {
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
  let client;
  try {
    client = await connect(url);
    const status = await client
      .db('admin')
      .command({connectionStatus: 1, showPrivileges: true});
    const check = checkLogin(status);
    const notes = [];
    if (!check.ok) {
      const n = check.writeActions.length;
      if (!(n && allowWriteLogin(ctx.env)))
        return {
          status: 'error',
          source: SOURCE,
          data: null,
          error: check.reason,
          ...(n
            ? {
                notes: [
                  `write actions include: ${check.writeActions.slice(0, 10).join(', ')}`,
                ],
              }
            : {}),
        };
      notes.push(
        `local-dev override (V1_DB_ALLOW_WRITE_LOGIN=local-dev): the login can write (${n} write actions); the section ran find, aggregate and countDocuments only`,
      );
    }
    const db = readOnlyDb(client.db(dbName(url, ctx.env)), {
      maxTimeMS: MAX_TIME_MS,
    });
    const data = await measure(db, ctx.dataThrough);
    return {status: 'ok', source: SOURCE, data, notes};
  } catch (e) {
    return {
      status: 'error',
      source: SOURCE,
      data: null,
      error: clean(e?.message || e),
    };
  } finally {
    if (client)
      await Promise.resolve()
        .then(() => client.close())
        .catch(() => undefined); // closing is best effort
  }
}
