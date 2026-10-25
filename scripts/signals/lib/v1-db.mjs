// @ai
//
// scripts/signals/lib/v1-db.mjs
// -----------------------------
// Read-only access to the v1 database (MongoDB) for the `v1Backend` and
// `listens` sections. Both open the database through openGuardedDb() only.
//
// THE GUARD. Before any query, openGuardedDb() runs `connectionStatus` with
// `showPrivileges: true` and gives the result to checkLogin(). A login that
// holds ANY action outside READ_ONLY_ACTIONS is refused, and no query runs.
// The list is an allow-list, so an action that MongoDB adds later counts as a
// write until somebody reads it and adds it here. `killCursors` is allowed:
// the built-in `read` role holds it, and it ends only the cursors of the login
// itself (killAnyCursor, killop and the other kill* actions count as writes).
//
// THE LOCAL-DEV OVERRIDE. V1_DB_ALLOW_WRITE_LOGIN=local-dev lets a developer
// run the queries with a login that can write (the owner's own login). It is
// honoured only when GITHUB_ACTIONS and CI are unset, so the CI job ignores it.
// Even then readOnlyDb() exposes only find, aggregate and countDocuments, each
// with maxTimeMS, and refuses a pipeline with $out or $merge.
//
// No function here prints or returns the URL. scrubDb() removes the user, the
// password and the host names from a driver error.

import {addDays, laDate, OWNER_TZ} from './rules.mjs';

/** Actions that read or monitor only. Every other action counts as a write. */
export const READ_ONLY_ACTIONS = new Set([
  // the built-in `read` and `readAnyDatabase` roles
  'changeStream',
  'collStats',
  'dbHash',
  'dbStats',
  'find',
  'killCursors',
  'listCollections',
  'listDatabases',
  'listIndexes',
  'listSearchIndexes',
  'planCacheRead',
  // the read-only part of `clusterMonitor`
  'allCollectionStats',
  'checkFreeMonitoringStatus',
  'checkMetadataConsistency',
  'connPoolStats',
  'getCmdLineOpts',
  'getClusterParameter',
  'getDatabaseVersion',
  'getDefaultRWConcern',
  'getLog',
  'getParameter',
  'getShardMap',
  'getShardVersion',
  'hostInfo',
  'indexStats',
  'inprog',
  'listClusterCatalog',
  'listSessions',
  'listShards',
  'netstat',
  'operationMetrics',
  'queryStatsRead',
  'replSetGetConfig',
  'replSetGetStatus',
  'serverStatus',
  'shardingState',
  'top',
  // read-only views of users and roles
  'viewRole',
  'viewUser',
]);

/** The data writes that a refusal names first (they are the easiest to read). */
export const CORE_WRITE_RE =
  /^(insert|update|remove|drop|create|rename|restore|applyOps|grant|revoke|setParameter|shutdown|kill|compact|reIndex|collMod|convertToCapped|anyAction)/;

/**
 * The distinct actions in `privileges` that are not read-only: insert, update
 * and remove first, then the other core data writes, then the rest; each group
 * in alphabetical order.
 */
export function writeActions(privileges) {
  const out = new Set();
  for (const p of privileges || [])
    for (const a of p?.actions || [])
      if (!READ_ONLY_ACTIONS.has(a)) out.add(String(a));
  const rank = a =>
    ['insert', 'update', 'remove'].includes(a)
      ? 0
      : CORE_WRITE_RE.test(a)
        ? 1
        : 2;
  return [...out].sort((a, b) => rank(a) - rank(b) || a.localeCompare(b));
}

/**
 * The result of `connectionStatus` (showPrivileges: true) → {ok, reason?,
 * writeActions}. Fails closed: no user or no privilege list is a refusal.
 */
export function checkLogin(status) {
  const info = status?.authInfo;
  if (!info?.authenticatedUsers?.length)
    return {
      ok: false,
      writeActions: [],
      reason: 'refused: the login is not authenticated',
    };
  if (!Array.isArray(info.authenticatedUserPrivileges))
    return {
      ok: false,
      writeActions: [],
      reason: 'refused: the server did not return the privileges of the login',
    };
  const w = writeActions(info.authenticatedUserPrivileges);
  if (w.length)
    return {
      ok: false,
      writeActions: w,
      reason: `refused: the login can write (${w.length} write actions)`,
    };
  return {ok: true, writeActions: []};
}

/** True only for V1_DB_ALLOW_WRITE_LOGIN=local-dev outside CI. */
export const allowWriteLogin = (env = process.env) =>
  env.V1_DB_ALLOW_WRITE_LOGIN === 'local-dev' && !env.GITHUB_ACTIONS && !env.CI;

/** The database name: the URL path, else V1_DB_NAME, else qariah-prod. */
export function dbName(url, env = process.env) {
  const m = /^mongodb(?:\+srv)?:\/\/[^/]+\/([^?/]+)/.exec(String(url || ''));
  return (m && decodeURIComponent(m[1])) || env.V1_DB_NAME || 'qariah-prod';
}

const escapeRe = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** Remove the user, the password, the hosts and IP addresses from a text. */
export function scrubDb(text, url) {
  let s = String(text ?? '');
  const m = /^mongodb(?:\+srv)?:\/\/(?:([^:@/]*)(?::([^@/]*))?@)?([^/?]+)/.exec(
    String(url || ''),
  );
  if (m) {
    const hosts = (m[3] || '')
      .split(',')
      .map(h => h.split(':')[0])
      .filter(Boolean);
    const secrets = [m[1], m[2], ...hosts].filter(x => x && x.length >= 3);
    for (const x of secrets) {
      s = s.split(x).join('***');
      try {
        s = s.split(decodeURIComponent(x)).join('***');
      } catch {
        /* not URI-encoded */
      }
    }
    // Replica members have other names under the same domain.
    for (const h of hosts) {
      const tail = h.split('.').slice(-3).join('.');
      if (tail.split('.').length === 3)
        s = s.replace(new RegExp(`[\\w.-]+\\.${escapeRe(tail)}`, 'g'), '***');
    }
  }
  s = s.replace(/mongodb(?:\+srv)?:\/\/\S+/gi, 'mongodb://***');
  s = s.replace(/\b\d{1,3}(?:\.\d{1,3}){3}\b/g, '***');
  return s.slice(0, 300);
}

/** The UTC instant of 00:00 in Los Angeles on the date d. */
export function laMidnightUtc(d) {
  const base = Date.parse(`${d}T00:00:00Z`);
  // 08:00 UTC is 00:00 or 01:00 in LA: before the 02:00 daylight-saving change.
  const probe = base + 8 * 3_600_000;
  const parts = Object.fromEntries(
    new Intl.DateTimeFormat('en-US', {
      timeZone: OWNER_TZ,
      hourCycle: 'h23',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
    })
      .formatToParts(new Date(probe))
      .map(p => [p.type, p.value]),
  );
  const wall = Date.UTC(
    +parts.year,
    +parts.month - 1,
    +parts.day,
    +parts.hour,
    +parts.minute,
  );
  return new Date(base - (wall - probe));
}

/** The window of `days` LA days that ends on `to`: {from, to, start, end} (end exclusive). */
export function laWindow(to, days) {
  const from = addDays(to, -(days - 1));
  return {
    days,
    from,
    to,
    start: laMidnightUtc(from),
    end: laMidnightUtc(addDays(to, 1)),
  };
}

const range = w => ({$gte: w.start, $lt: w.end});

/** Play rows (recitationstatistics) in the window: events and distinct non-empty client IPs. */
export const playPipeline = w => [
  {$match: {created_at: range(w)}},
  {$group: {_id: '$clientIp', n: {$sum: 1}}},
  {
    $group: {
      _id: null,
      events: {$sum: '$n'},
      ips: {
        $sum: {
          $cond: [{$or: [{$eq: ['$_id', null]}, {$eq: ['$_id', '']}]}, 0, 1],
        },
      },
    },
  },
];

/**
 * Play rows (recitationstatistics) from `start` to `end` (UTC instants, end
 * exclusive), by the LA day of created_at: events, and distinct non-empty
 * client IPs on that day. Only created_at and clientIp are read.
 */
export const dailyPlayPipeline = (start, end) => [
  {$match: {created_at: {$gte: start, $lt: end}}},
  {
    $group: {
      _id: {
        day: {
          $dateToString: {
            format: '%Y-%m-%d',
            date: '$created_at',
            timezone: OWNER_TZ,
          },
        },
        ip: '$clientIp',
      },
      n: {$sum: 1},
    },
  },
  {
    $group: {
      _id: '$_id.day',
      events: {$sum: '$n'},
      ips: {
        $sum: {
          $cond: [
            {$or: [{$eq: ['$_id.ip', null]}, {$eq: ['$_id.ip', '']}]},
            0,
            1,
          ],
        },
      },
    },
  },
];

/** Accounts (users) with updatedAt OR updated_at in the window. */
export const accountsFilter = w => ({
  $or: [{updatedAt: range(w)}, {updated_at: range(w)}],
});

/** Favourites with createdAt OR created_at in the window: added, and distinct users. */
export const favouritesPipeline = w => [
  {$match: {$or: [{createdAt: range(w)}, {created_at: range(w)}]}},
  {$group: {_id: '$user', n: {$sum: 1}}},
  {$group: {_id: null, added: {$sum: '$n'}, users: {$sum: 1}}},
];

const FORBIDDEN_STAGES = new Set(['$out', '$merge']);

/** Throw when a pipeline holds a stage that writes. */
export function assertReadPipeline(pipeline) {
  for (const stage of pipeline)
    for (const k of Object.keys(stage))
      if (FORBIDDEN_STAGES.has(k))
        throw new Error(`refused: pipeline stage ${k} writes`);
  return pipeline;
}

/**
 * The only door to the database: count, aggregate and the newest value of a
 * date field (find with a projection of that field only). Each has maxTimeMS.
 */
export function readOnlyDb(db, {maxTimeMS = 60_000} = {}) {
  return {
    count: (coll, filter) =>
      db.collection(coll).countDocuments(filter, {maxTimeMS}),
    aggregate: (coll, pipeline) =>
      db
        .collection(coll)
        .aggregate(assertReadPipeline(pipeline), {maxTimeMS})
        .toArray(),
    async newest(coll, field, before) {
      const [doc] = await db
        .collection(coll)
        .find(
          {[field]: {$lt: before}},
          {
            projection: {_id: 0, [field]: 1},
            sort: {[field]: -1},
            limit: 1,
            maxTimeMS,
          },
        )
        .toArray();
      return doc?.[field] ?? null;
    },
  };
}

/** Connect to the v1 database with the driver (read preference secondary). */
export async function connectV1(url) {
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
 * Connect, run the guard, and give the read-only door (readOnlyDb).
 * → {ok: true, db, notes, close} when the login reads only (or the local-dev
 *   override applies; a note says so), else {ok: false, error, notes} after
 *   the connection is closed: no query runs. A driver error throws; the
 *   caller scrubs it (scrubDb). The caller calls close() when it is done.
 * @param o {url, env, connect = connectV1, maxTimeMS = 60_000}
 */
export async function openGuardedDb({
  url,
  env = process.env,
  connect = connectV1,
  maxTimeMS = 60_000,
}) {
  const client = await connect(url);
  // Closing is best effort.
  const close = () =>
    Promise.resolve()
      .then(() => client.close())
      .catch(() => undefined);
  try {
    const status = await client
      .db('admin')
      .command({connectionStatus: 1, showPrivileges: true});
    const check = checkLogin(status);
    const notes = [];
    if (!check.ok) {
      const n = check.writeActions.length;
      if (!(n && allowWriteLogin(env))) {
        await close();
        return {
          ok: false,
          error: check.reason,
          notes: n
            ? [
                `write actions include: ${check.writeActions.slice(0, 10).join(', ')}`,
              ]
            : [],
        };
      }
      notes.push(
        `local-dev override (V1_DB_ALLOW_WRITE_LOGIN=local-dev): the login can write (${n} write actions); the section ran find, aggregate and countDocuments only`,
      );
    }
    return {
      ok: true,
      db: readOnlyDb(client.db(dbName(url, env)), {maxTimeMS}),
      notes,
      close,
    };
  } catch (e) {
    await close();
    throw e;
  }
}

/** The newest of several date values, as an LA date; null when there is none. */
export function newestLaDate(values) {
  const ms = values
    .map(v => (v ? new Date(v).getTime() : NaN))
    .filter(Number.isFinite);
  return ms.length ? laDate(new Date(Math.max(...ms))) : null;
}
