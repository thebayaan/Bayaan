// @ai-generated
/**
 * File names and integrity metadata of bundled SQLite databases shared across
 * more than one part of the app (and Node-only build scripts, so keep this
 * file free of Expo/React Native imports).
 *
 * The i'rab database is delivered via the shared content-addressed importer
 * (services/sqlite/bundledDb.ts): on device it is copied to
 * `irab.<sha8>.db` (`IRAB_ON_DEVICE_DB_NAME`), so any rebuilt asset lands
 * under a new name and stale copies (including `irab-v1.db` and `irab-v2.db`)
 * are swept before import. `services/irab/__tests__/irabDatabase.test.ts` and
 * `services/search/__tests__/bundledDatabases.test.ts` fail when the hashes
 * here drift from `assets/data/irab-v2.db`.
 */
import {contentAddressedDbName} from '@/services/sqlite/bundledDbNames';

/** Bundled i'rab database asset filename under `assets/data/`. */
export const IRAB_DB_NAME = 'irab-v2.db';

/** Expected `meta.version` value inside `assets/data/irab-v2.db`. */
export const IRAB_DB_VERSION = 2;

/** SHA-256 of `assets/data/irab-v2.db` (drives the content-addressed copy name). */
export const IRAB_DB_SHA256 =
  '422b55baf02da11fe588b57ed08a0e8a44ec9116fe31affae005893730b72812';

/** MD5 of `assets/data/irab-v2.db` (checked once per session against torn copies). */
export const IRAB_DB_MD5 = 'f4a7fda3968cdee9ae46e9fac5ddfd7d';

/** Content-addressed on-device copy name: `irab.<sha8>.db`. */
export const IRAB_ON_DEVICE_DB_NAME = contentAddressedDbName(
  'irab.db',
  IRAB_DB_SHA256,
);
