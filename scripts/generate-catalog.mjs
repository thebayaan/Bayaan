/**
 * Sprint 6: regenerate `assets/data/catalog.json` from the live api.v3.qariah.app
 * backend, covering ALL active reciters and recitations (the prior catalog was
 * a 4-reciter slice from a stale snapshot).
 *
 * Schema matches the existing catalog (top-level array of reciters), used by
 * the Bayaan upstream catalog loader. Per-rewayat `server` URL points at
 * `https://${CDN_DOMAIN}/reciters/<slug>/<narration>`. The companion
 * `migrate-v3-to-r2.ts` script then pulls per-recitation source bytes into R2.
 *
 * Style → narration-slug mapping (aligned with the upstream Bayaan convention):
 *   "Hafs 'an 'Asim"                    → hafs
 *   "Warsh 'an Nafi'"                   → warsh
 *   "Qaloon 'an Nafi'" /
 *   "Qaloon Biqasr ..."                 → qaloon
 *   "Susi `an Abi `Amr"                 → susi
 *   "Shu'bah 'an 'Aasim"                → shuba   (new — adopt this convention)
 *   "Al-Doori 'an Abi 'Amr"             → duri    (new — adopt this convention)
 *   "Khalaf 'an Hamza"                  → khalaf  (new — adopt this convention)
 *   "English/Spanish/Russian Translation" → SKIP
 *   "Combination of Qira'at ..."        → SKIP   (mixed; can't disambiguate)
 *
 * Naming for upstream-canonical `name` field on each rewayat: where Sprint 1
 * catalog used "Hafs A'n Assem" / "Warsh A'n Nafi'" / "Qalon A'n Nafi'" /
 * "Assosi A'n Abi Amr", we keep that convention for the four already shipped;
 * for the new narrations we adopt cleaner upstream-style labels.
 *
 * Usage:
 *   set -a; source .env.local; set +a
 *   node scripts/generate-catalog.mjs            # dry run, prints summary + diff
 *   node scripts/generate-catalog.mjs --apply    # writes assets/data/catalog.json
 */
import * as fs from 'node:fs';
import * as path from 'node:path';

const QARIAH_API_TOKEN = process.env.QARIAH_API_TOKEN ?? 'Qariah-APP';
const CDN_DOMAIN = process.env.CDN_DOMAIN ?? 'new.qariah-storage.xyz';
const APPLY = process.argv.includes('--apply');

const V3_BASE = 'https://api.v3.qariah.app/api';
const CATALOG_PATH = path.join(process.cwd(), 'assets', 'data', 'catalog.json');

// ── Style mapping ───────────────────────────────────────────────────────────

/**
 * Map a v3 recitation_style.name to:
 *   - narration:  short slug used in R2 keys + catalog `server`.
 *   - canonName:  human label for catalog `rewayat[].name`. Preserves the
 *                 already-shipped Sprint 1 spellings for the 4 narrations
 *                 that had them; new narrations adopt cleaner labels.
 *   - skip:       true if this style is a translation or mixed.
 */
function mapStyle(styleName) {
  const s = (styleName ?? '').toLowerCase();
  // Translations: skip — Qariah ships recitations, not translations.
  if (s.includes('translation')) return {skip: true, reason: 'translation'};
  // Mixed: can't be served as a single narration in the catalog format.
  if (s.includes('combination')) return {skip: true, reason: 'mixed-qiraat'};

  if (s.includes('hafs')) {
    return {narration: 'hafs', canonName: "Hafs A'n Assem"};
  }
  if (s.includes('warsh')) {
    return {narration: 'warsh', canonName: "Warsh A'n Nafi'"};
  }
  if (s.includes('qaloon') || s.includes('qalon')) {
    return {narration: 'qaloon', canonName: "Qalon A'n Nafi'"};
  }
  if (s.includes('susi') || s.includes('sūsī') || s.includes('sosi')) {
    return {narration: 'susi', canonName: "Assosi A'n Abi Amr"};
  }
  if (s.includes("shu'bah") || s.includes('shuba') || s.includes('shu’bah')) {
    return {narration: 'shuba', canonName: "Shu'bah A'n Assem"};
  }
  if (s.includes('doori') || s.includes('duri') || s.includes('dūrī')) {
    return {narration: 'duri', canonName: "Al-Doori A'n Abi Amr"};
  }
  if (s.includes('khalaf')) {
    return {narration: 'khalaf', canonName: "Khalaf A'n Hamza"};
  }
  if (s.includes('kisa')) {
    return {narration: 'kisai', canonName: "Al-Kisa'i"};
  }
  if (s.includes('bazzi')) {
    return {narration: 'bazzi', canonName: "Bazzi A'n Ibn Kathir"};
  }

  return {skip: true, reason: `unknown style: ${styleName}`};
}

// ── Slug generation ─────────────────────────────────────────────────────────

/**
 * Reciter-name → kebab-case slug used in R2 keys + catalog `server`.
 * Strips diacritics, Arabic glyphs, parenthetical Arabic phrases, punctuation.
 */
function slugify(name) {
  // Remove parenthetical content (years, Arabic notes like "رحمها الله (~1920s)")
  let s = name.replace(/\([^)]*\)/g, ' ');
  // Drop Arabic block (U+0600..U+06FF) — covers all Arabic notes/honorifics.
  s = s.replace(/[؀-ۿ]+/g, ' ');
  // Strip diacritics
  s = s.normalize('NFKD').replace(/[̀-ͯ]/g, '');
  // Apostrophes / quotes / backticks → drop (so "A'tii" → "atii")
  s = s.replace(/['’`ʿʾ‘’"]/g, '');
  // Anything not [A-Za-z0-9] becomes a hyphen
  s = s.replace(/[^A-Za-z0-9]+/g, '-');
  // Collapse + trim hyphens
  s = s.replace(/-+/g, '-').replace(/^-|-$/g, '');
  return s.toLowerCase();
}

// Pre-existing slugs from the Sprint 1 catalog. Pin these so that already-uploaded
// R2 keys are not re-generated under different paths.
const PINNED_SLUGS = {
  'Zaynab Talha': 'zaynab-talha',
  'Muna Abdifatar Abdifarah': 'muna-abdifatar', // Sprint 1 used a shortened form
  'Hajar Boussaq': 'hajar-boussaq',
  'Safa Ghoulem': 'safa-ghoulem',
};

function reciterSlug(name) {
  if (PINNED_SLUGS[name]) return PINNED_SLUGS[name];
  return slugify(name);
}

// ── v3 client ───────────────────────────────────────────────────────────────

// Sprint 6 (S6.7) — defensive token redaction. api-v3 leaks
// `qf_access_token` per-reciter in `GET /reciters` (TECH_DEBT.md inherited
// bug #18). The script's catalog construction at line ~260 only reads the
// safe fields (_id, name, image, created_at, is_active, recitationsCount),
// so leaked tokens never reach catalog.json today. This redaction guarantees
// future code changes can't accidentally serialize a token via JSON.stringify
// of a raw v3 reciter object — every leaked field is stripped at the API
// boundary instead of being trusted not to flow through.
const SENSITIVE_KEYS = new Set([
  'qf_access_token',
  'qf_refresh_token',
  'access_token',
  'refresh_token',
  'api_key',
  'apiKey',
  'secret',
  'password',
]);

function redactSensitive(value) {
  if (Array.isArray(value)) return value.map(redactSensitive);
  if (value && typeof value === 'object') {
    const out = {};
    for (const [k, v] of Object.entries(value)) {
      if (SENSITIVE_KEYS.has(k)) continue; // strip
      out[k] = redactSensitive(v);
    }
    return out;
  }
  return value;
}

async function v3Fetch(path) {
  const res = await fetch(`${V3_BASE}${path}`, {
    headers: {'Api-Access-Token': QARIAH_API_TOKEN},
  });
  if (!res.ok) throw new Error(`v3 ${res.status} ${res.statusText} — ${path}`);
  const body = await res.json();
  if (body.error)
    throw new Error(`v3 error ${path}: ${JSON.stringify(body.error)}`);
  return redactSensitive(body.success?.data);
}

async function listAllReciters() {
  const all = [];
  for (let page = 1; page <= 20; page++) {
    const data = await v3Fetch(`/reciters?limit=100&page=${page}`);
    const items = Array.isArray(data) ? data : (data.items ?? []);
    all.push(...items);
    if (items.length < 100) break;
  }
  return all;
}

async function listRecitations(reciterId) {
  const all = [];
  for (let page = 1; page <= 20; page++) {
    const data = await v3Fetch(
      `/reciters/${reciterId}/recitations?limit=100&page=${page}`,
    );
    const items = Array.isArray(data) ? data : (data.items ?? []);
    all.push(...items);
    if (items.length < 100) break;
  }
  return all;
}

// ── UUID v5-style stable id (deterministic) ─────────────────────────────────
//
// The legacy catalog has UUIDs for `id` and `rewayat[].id`. They look like
// v5 (deterministic). For new entries we synthesize stable ids by hashing
// "{kind}:{key}" with SHA-1 and reformatting into UUID layout. Bayaan's
// catalog loader uses these only as React keys; uniqueness is what matters.

import {createHash} from 'node:crypto';

function stableUuid(input) {
  const h = createHash('sha1').update(input).digest('hex');
  // 8-4-4-4-12 with version=5, variant=10
  const v5 =
    h.slice(0, 8) +
    '-' +
    h.slice(8, 12) +
    '-' +
    '5' +
    h.slice(13, 16) +
    '-' +
    ((parseInt(h.slice(16, 17), 16) & 0x3) | 0x8).toString(16) +
    h.slice(17, 20) +
    '-' +
    h.slice(20, 32);
  return v5;
}

// ── Main ────────────────────────────────────────────────────────────────────

async function main() {
  if (!QARIAH_API_TOKEN) throw new Error('QARIAH_API_TOKEN not set');

  console.log(`Mode: ${APPLY ? 'APPLY' : 'DRY-RUN (use --apply to write)'}`);
  console.log(`CDN_DOMAIN: ${CDN_DOMAIN}`);
  console.log(`Catalog target: ${CATALOG_PATH}\n`);

  const reciters = await listAllReciters();
  console.log(`Fetched ${reciters.length} reciters from api.v3`);

  const catalog = [];
  const skipReport = []; // [reciterName, styleName, reason]
  let totalRecitations = 0;
  let totalRewayat = 0;

  for (const r of reciters) {
    if (!r.is_active) {
      skipReport.push([r.name, '(reciter)', 'is_active=false']);
      continue;
    }
    if ((r.recitationsCount ?? 0) === 0) {
      skipReport.push([r.name, '(reciter)', 'recitationsCount=0']);
      continue;
    }

    const recs = await listRecitations(r._id);
    if (recs.length === 0) {
      skipReport.push([r.name, '(reciter)', 'no recitations returned']);
      continue;
    }

    // Group by style → list of {surahIndex, file, _id}
    const byStyle = new Map();
    for (const rec of recs) {
      const styleName = rec.recitation_style?.name ?? '';
      const idx = rec.surah_info?.index;
      if (!idx) continue;
      const key = styleName;
      if (!byStyle.has(key)) byStyle.set(key, []);
      byStyle.get(key).push({surah: idx, file: rec.file, _id: rec._id});
    }

    const slug = reciterSlug(r.name);
    const reciterId = stableUuid(`reciter:${r._id}`);
    const rewayat = [];
    let perReciterRecitations = 0;

    for (const [styleName, items] of byStyle) {
      const m = mapStyle(styleName);
      if (m.skip) {
        skipReport.push([r.name, styleName, m.reason]);
        continue;
      }
      // Dedup surahs (v3 has been observed returning the same surah twice).
      const uniqSurahs = Array.from(new Set(items.map(it => it.surah))).sort(
        (a, b) => a - b,
      );
      if (uniqSurahs.length === 0) continue;

      const rewayatId = stableUuid(`rewayat:${r._id}:${m.narration}`);
      rewayat.push({
        id: rewayatId,
        reciter_id: reciterId,
        name: m.canonName,
        style: 'murattal',
        server: `https://${CDN_DOMAIN}/reciters/${slug}/${m.narration}`,
        surah_total: uniqSurahs.length,
        surah_list: uniqSurahs,
        source_type: 'wasabi',
        created_at: r.created_at ?? new Date().toISOString(),
      });
      perReciterRecitations += uniqSurahs.length;
      totalRecitations += uniqSurahs.length;
      totalRewayat++;
    }

    if (rewayat.length === 0) {
      skipReport.push([
        r.name,
        '(reciter)',
        'no usable narrations after style filter',
      ]);
      continue;
    }

    catalog.push({
      id: reciterId,
      name: r.name,
      date: r.created_at ?? new Date().toISOString(),
      image_url: r.image ?? null,
      // Sprint 6: post-filter actual recitations count (sum of surah_total
      // across all kept rewayat). More honest than api-v3's r.recitationsCount,
      // which counts translations + mixed-qiraat entries we filter out.
      recitationsCount: perReciterRecitations,
      rewayat,
    });
  }

  // Sort by date asc to roughly match the Sprint 1 ordering pattern.
  catalog.sort((a, b) => (a.date ?? '').localeCompare(b.date ?? ''));

  console.log(`\nGenerated catalog:`);
  console.log(`  Reciters:     ${catalog.length}`);
  console.log(`  Rewayat:      ${totalRewayat}`);
  console.log(`  Recitations:  ${totalRecitations}`);

  console.log(`\nSkipped (${skipReport.length}):`);
  for (const [reciter, style, reason] of skipReport) {
    console.log(`  - ${reciter} :: ${style} :: ${reason}`);
  }

  if (!APPLY) {
    console.log('\nDry run. Re-run with --apply to write catalog.json');
    return;
  }

  fs.writeFileSync(CATALOG_PATH, JSON.stringify(catalog, null, 2) + '\n');
  console.log(
    `\nWrote ${CATALOG_PATH} (${fs.statSync(CATALOG_PATH).size} bytes)`,
  );
}

main().catch(e => {
  console.error('Fatal:', e);
  process.exit(1);
});
