/**
 * scripts/backfill-catalog-slugs.ts
 *
 * Sprint 19 (S19.5a, TECH_DEBT #68) — one-shot backfill for empty `slug`
 * fields on `assets/data/catalog.json`.
 *
 * Sprint 17 user-test (omarzarka@gmail.com) exposed that ~63/67 catalog
 * reciter rows had empty slugs — the ops-console rewrite drift. The
 * v1-restore name-fallback in `services/userState/v1Restore.ts` patches
 * the runtime, but the catalog itself is the long-term source of truth.
 *
 * For every row where `slug` is missing, empty, or whitespace-only, this
 * script sets `slug = nameToSlug(name)`. Existing non-empty slugs are
 * preserved verbatim — re-running is a no-op.
 *
 * IMPORTANT: after running this script, you MUST:
 *   1. Bump `DATA_VERSION` in `services/dataService.ts` to invalidate
 *      AsyncStorage catalog caches on existing installs. (Per the
 *      Sprint-14 release-checklist rule.)
 *   2. Run `scripts/upload-catalog.mjs` to publish to R2.
 *
 * Usage: `npx tsx scripts/backfill-catalog-slugs.ts`
 */

import * as fs from 'fs';
import * as path from 'path';

const REPO_ROOT = path.resolve(__dirname, '..');
const CATALOG_PATH = path.join(REPO_ROOT, 'assets/data/catalog.json');

/**
 * Slug derivation must match `services/userState/v1Restore.ts:nameToSlug`
 * verbatim. Duplicated here (rather than imported) to keep this script
 * self-contained — it's a one-shot data-fill, not a runtime path.
 */
function nameToSlug(name: string): string {
  return name
    .toLowerCase()
    .trim()
    .replace(/['’]/g, '')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
}

interface Reciter {
  id: string | number;
  name: string;
  slug?: string;
  [key: string]: unknown;
}

function main() {
  if (!fs.existsSync(CATALOG_PATH)) {
    console.error(`Catalog not found at ${CATALOG_PATH}`);
    process.exit(1);
  }

  const raw = fs.readFileSync(CATALOG_PATH, 'utf8');
  const reciters: Reciter[] = JSON.parse(raw);
  if (!Array.isArray(reciters)) {
    console.error('Expected catalog.json to be a top-level array of reciters.');
    process.exit(1);
  }

  let filled = 0;
  let preserved = 0;
  let derivedCollision = 0;
  const seen = new Set<string>();
  // Seed `seen` with already-populated slugs so the new derivations
  // don't accidentally collide with an existing row's slug.
  for (const r of reciters) {
    if (typeof r.slug === 'string' && r.slug.trim() !== '') {
      seen.add(r.slug);
    }
  }

  for (const r of reciters) {
    if (typeof r.slug === 'string' && r.slug.trim() !== '') {
      preserved++;
      continue;
    }
    if (typeof r.name !== 'string' || r.name.trim() === '') {
      console.warn(`  ⚠ row id=${r.id} has no name — skipping.`);
      continue;
    }
    let derived = nameToSlug(r.name);
    if (!derived) {
      console.warn(`  ⚠ ${r.name} (id=${r.id}) → empty slug — skipping.`);
      continue;
    }
    if (seen.has(derived)) {
      // Collision: append id to disambiguate. Vanishingly unlikely for
      // today's data, but defensive.
      derivedCollision++;
      const disambig = `${derived}-${String(r.id)}`;
      console.warn(
        `  ⚠ collision: ${r.name} → ${derived} already taken; using ${disambig}.`,
      );
      derived = disambig;
    }
    r.slug = derived;
    seen.add(derived);
    filled++;
  }

  // Preserve trailing-newline + 2-space indent matching upstream Bayaan's
  // `scripts/generate-catalog.mjs` output convention.
  const out = JSON.stringify(reciters, null, 2) + '\n';
  fs.writeFileSync(CATALOG_PATH, out);

  console.log(`Catalog: ${reciters.length} reciters total.`);
  console.log(`  filled    : ${filled}`);
  console.log(`  preserved : ${preserved}`);
  console.log(`  collisions: ${derivedCollision}`);
  console.log('');
  console.log('Next steps:');
  console.log(
    '  1. Bump DATA_VERSION in services/dataService.ts (AsyncStorage cache).',
  );
  console.log(
    '  2. node scripts/upload-catalog.mjs  (publish to R2 qariah-storage).',
  );
}

main();
