/**
 * scripts/apply-sprint-13-curation.ts
 *
 * Reads `planning/sprint-13-reciter-curation.csv` (filled by the user)
 * and applies the results:
 *
 *   1. `country` column → writes `Reciter.country` into `assets/data/catalog.json`
 *      so the "Explore by Country" Listen-tab row populates.
 *   2. `honored=true` rows → fills `HONORED_RECITER_NAMES` in
 *      `data/reciterCollections.ts` (writes a generated section between
 *      sentinel comments — preserves all surrounding code).
 *   3. `paradise=true` rows → fills `PARADISE_RECITER_NAMES` likewise.
 *
 * Idempotent: re-running with the same CSV is a no-op.
 *
 * Sprint 13 (S13.5).
 *
 * Usage: `npx tsx scripts/apply-sprint-13-curation.ts`
 */

import * as fs from 'fs';
import * as path from 'path';

const REPO_ROOT = path.resolve(__dirname, '..');
const CSV_PATH = path.join(REPO_ROOT, 'planning/sprint-13-reciter-curation.csv');
const CATALOG_PATH = path.join(REPO_ROOT, 'assets/data/catalog.json');
const COLLECTIONS_PATH = path.join(REPO_ROOT, 'data/reciterCollections.ts');

interface Row {
  slug: string;
  name: string;
  date: string;
  country: string;
  honored: boolean;
  paradise: boolean;
  notes: string;
}

function parseCSV(text: string): Row[] {
  const lines = text.split('\n').filter(l => l.length > 0 && !l.startsWith('#'));
  const [header, ...body] = lines;
  if (!header) throw new Error('CSV is empty');
  const cols = header.split(',').map(s => s.trim());
  const ix = (name: string) => {
    const i = cols.indexOf(name);
    if (i < 0) throw new Error(`CSV missing column "${name}"`);
    return i;
  };
  const iSlug = ix('slug');
  const iName = ix('name');
  const iDate = ix('date');
  const iCountry = ix('country');
  const iHonored = ix('honored');
  const iParadise = ix('paradise');
  const iNotes = ix('notes');
  return body
    .map(line => {
      // simple CSV parser — fields are comma-separated; quoted fields handle embedded commas
      const fields: string[] = [];
      let i = 0;
      let cur = '';
      let inQuotes = false;
      while (i < line.length) {
        const c = line[i];
        if (inQuotes) {
          if (c === '"' && line[i + 1] === '"') {
            cur += '"';
            i += 2;
            continue;
          }
          if (c === '"') {
            inQuotes = false;
            i++;
            continue;
          }
          cur += c;
          i++;
          continue;
        }
        if (c === '"') {
          inQuotes = true;
          i++;
          continue;
        }
        if (c === ',') {
          fields.push(cur);
          cur = '';
          i++;
          continue;
        }
        cur += c;
        i++;
      }
      fields.push(cur);
      return {
        slug: (fields[iSlug] ?? '').trim(),
        name: (fields[iName] ?? '').trim(),
        date: (fields[iDate] ?? '').trim(),
        country: (fields[iCountry] ?? '').trim(),
        honored: ['true', '1', 'yes', 'y'].includes(
          (fields[iHonored] ?? '').trim().toLowerCase(),
        ),
        paradise: ['true', '1', 'yes', 'y'].includes(
          (fields[iParadise] ?? '').trim().toLowerCase(),
        ),
        notes: (fields[iNotes] ?? '').trim(),
      };
    })
    .filter(r => r.name.length > 0);
}

function applyCountryToCatalog(rows: Row[]): {updated: number; total: number} {
  const catalog = JSON.parse(fs.readFileSync(CATALOG_PATH, 'utf8'));
  const reciters: any[] = Array.isArray(catalog)
    ? catalog
    : Object.values(catalog);
  const byName = new Map(reciters.map(r => [normalize(r.name), r]));
  let updated = 0;
  for (const row of rows) {
    if (!row.country) continue;
    const r = byName.get(normalize(row.name));
    if (!r) {
      console.warn(`  ! No catalog match for "${row.name}" — skipping country`);
      continue;
    }
    if (r.country !== row.country) {
      r.country = row.country;
      updated++;
    }
  }
  // catalog.json was originally written as an array; preserve that shape.
  const out = Array.isArray(catalog) ? reciters : catalog;
  fs.writeFileSync(CATALOG_PATH, JSON.stringify(out, null, 2) + '\n');
  return {updated, total: reciters.length};
}

function applyCollectionNames(rows: Row[]): {honored: number; paradise: number} {
  const honored = rows.filter(r => r.honored).map(r => r.name);
  const paradise = rows.filter(r => r.paradise).map(r => r.name);
  const file = fs.readFileSync(COLLECTIONS_PATH, 'utf8');
  const writeList = (arrName: string, names: string[]) => {
    const fmt =
      names.length === 0
        ? `const ${arrName}: string[] = [];`
        : `const ${arrName}: string[] = [\n${names.map(n => `  '${n.replace(/'/g, "\\'")}',`).join('\n')}\n];`;
    return fmt;
  };
  let next = file;
  // Replace HONORED_RECITER_NAMES block (single-line or array form).
  next = next.replace(
    /const HONORED_RECITER_NAMES:\s*string\[\]\s*=\s*\[[\s\S]*?\];/,
    writeList('HONORED_RECITER_NAMES', honored),
  );
  next = next.replace(
    /const PARADISE_RECITER_NAMES:\s*string\[\]\s*=\s*\[[\s\S]*?\];/,
    writeList('PARADISE_RECITER_NAMES', paradise),
  );
  fs.writeFileSync(COLLECTIONS_PATH, next);
  return {honored: honored.length, paradise: paradise.length};
}

function normalize(name: string): string {
  return name.toLowerCase().replace(/[^a-z0-9]/g, '');
}

function main() {
  if (!fs.existsSync(CSV_PATH)) {
    console.error(`CSV not found at ${CSV_PATH}`);
    process.exit(1);
  }
  const csv = fs.readFileSync(CSV_PATH, 'utf8');
  const rows = parseCSV(csv);
  console.log(`Parsed ${rows.length} rows from CSV.`);

  const country = applyCountryToCatalog(rows);
  console.log(
    `Catalog: wrote country on ${country.updated}/${country.total} reciters.`,
  );

  const tags = applyCollectionNames(rows);
  console.log(
    `Collections: honored=${tags.honored}, paradise=${tags.paradise}.`,
  );

  console.log('Done. Re-run `npm run typecheck` and verify the Listen tab.');
}

main();
