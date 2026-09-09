/**
 * Sprint 14 (round 3) — append the 4 missing reciters surfaced in user
 * feedback that `scripts/generate-catalog.mjs` historically dropped:
 *
 *   - Maryam from Elgo Academy   (Spain,         Spanish Translation)
 *   - Ameera Al-Mutawakil        (United States, English Translation)
 *   - Hayrunnisa Yengilmes       (East Turkistan, Hafs — regular)
 *   - Elizaveta M. Skulskaia     (Russia,        Russian Translation)
 *
 * Why a one-off script instead of fixing the generator: the generator
 * skips translation-style recitations by design (the existing 63
 * reciters are all murattal/qira'at; mixing translations into the
 * regular Listen-tab list would break collection sorts). This script
 * fetches just these 4 from api-v3 by `_id`, stamps a Qariah-canonical
 * UUID via SHA-1 (deterministic, idempotent), translates the rewayat
 * shape, and merges into `assets/data/catalog.json`. Translation
 * reciters get `Reciter.translation` set to the language tag so the
 * future Translations Listen-tab row can surface them.
 *
 * Out of scope: audio migration. The 4 reciters appear in the catalog
 * with their recitation metadata but their MP3 URLs still point at the
 * legacy Wasabi CDN. A follow-up pass needs to:
 *   - Mirror their audio into R2 under `reciters/{slug}/{narration}/`
 *   - Update each rewayat's `server` to `new.qariah-storage.xyz`
 * Tracked as TECH_DEBT row.
 *
 * Usage:
 *   set -a; source .env.local; set +a
 *   node scripts/add-missing-reciters.mjs           # dry run
 *   node scripts/add-missing-reciters.mjs --apply   # writes catalog.json
 */
import * as fs from 'node:fs';
import * as path from 'node:path';
import {createHash} from 'node:crypto';

const TOKEN = process.env.QARIAH_API_TOKEN ?? 'Qariah-APP';
const APPLY = process.argv.includes('--apply');
const V3_BASE = 'https://api.v3.qariah.app/api';
const CDN_DOMAIN = process.env.CDN_DOMAIN ?? 'new.qariah-storage.xyz';
const CATALOG_PATH = path.join(process.cwd(), 'assets', 'data', 'catalog.json');

// User-curated metadata for the 4 missing reciters. `translation` mirrors
// the api-v3 recitation_style.name for the 3 translation reciters.
const TARGETS = [
  {
    apiId: '675dd66a99c8e4ff24d2a64d',
    slug: 'maryam-elgo-academy',
    name: 'Maryam from Elgo Academy',
    country: 'Spain',
    translation: 'Spanish',
    bio_en:
      'Reciter affiliated with Elgo Academy. Provides Spanish-language Quran translation recitations.',
    paradise: false,
    honored: false,
  },
  {
    apiId: '67b4b95699c8e4ff24261910',
    slug: 'ameera-al-mutawakil',
    name: 'Ameera Al-Mutawakil',
    country: 'United States of America',
    translation: 'English',
    bio_en:
      'English-translation Quran reciter using the M.A.S. Abdul Haleem translation.',
    paradise: false,
    honored: false,
  },
  {
    apiId: '697a2d125456d068749b8705',
    slug: 'hayrunnisa-yengilmes',
    name: 'Hayrunnisa Yengilmes',
    country: 'East Turkistan',
    translation: null,
    bio_en: 'Quran teacher.',
    paradise: false,
    honored: false,
  },
  {
    apiId: '6996342d17aad13eac88896f',
    slug: 'elizaveta-skulskaia',
    name: 'Elizaveta Mikhailovna Skulskaia',
    country: 'Russia',
    translation: 'Russian',
    bio_en:
      "Russian-language Quran translation reciter using Elmir Kuliev's translation.",
    paradise: false,
    honored: false,
  },
];

// Deterministic UUID v5-ish from slug (matches Sprint 5 generator pattern
// so re-runs don't churn IDs).
function uuidFromSlug(slug) {
  const h = createHash('sha1')
    .update('qariah:' + slug)
    .digest('hex');
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-5${h.slice(13, 16)}-${((parseInt(h.slice(16, 17), 16) & 0x3) | 0x8).toString(16)}${h.slice(17, 20)}-${h.slice(20, 32)}`;
}

async function v3Fetch(pathSegment) {
  const res = await fetch(V3_BASE + pathSegment, {
    headers: {Authorization: 'Token ' + TOKEN},
  });
  if (!res.ok) {
    throw new Error(`api-v3 ${pathSegment} → HTTP ${res.status}`);
  }
  return res.json();
}

async function fetchReciterRecitations(reciterApiId) {
  const all = [];
  for (let page = 1; page < 20; page++) {
    const j = await v3Fetch(
      `/reciters/${reciterApiId}/recitations?limit=100&page=${page}`,
    );
    // The recitations endpoint returns `data: []` directly (not the
    // `data.items` wrapper that /reciters returns).
    const data = j?.success?.data;
    const items = Array.isArray(data) ? data : (data?.items ?? []);
    if (!items.length) break;
    all.push(...items);
    if (items.length < 100) break;
  }
  return all;
}

// Pick the first style as the rewayat label for translation reciters
// (they typically only have one style).
function buildRewayatGroups(reciterId, recitations) {
  // Group by recitation_style._id → build one rewayat per group.
  const byStyle = new Map();
  for (const r of recitations) {
    const style = r.recitation_style;
    if (!style) continue;
    // api-v3 surfaces the surah index at `surah_info.index`; fall back
    // to a few alternates for resilience to schema drift.
    const surahId =
      r.surah_info?.index ??
      r.surah_no ??
      r.surahNo ??
      r.surah?.no ??
      r.surah?.number ??
      null;
    if (!surahId) continue;
    if (!byStyle.has(style._id)) {
      byStyle.set(style._id, {
        styleName: style.name,
        styleId: style._id,
        surahs: new Set(),
        firstUrl: r.file ?? null,
        createdAt: style.created_at ?? r.created_at,
      });
    }
    byStyle.get(style._id).surahs.add(surahId);
  }
  return Array.from(byStyle.values()).map((g, i) => {
    const surahList = Array.from(g.surahs).sort((a, b) => a - b);
    return {
      id: uuidFromSlug(`${reciterId}:rewayat:${g.styleId}:${i}`),
      reciter_id: reciterId,
      name: g.styleName,
      style: 'murattal',
      // NOTE: server URL points at the legacy Wasabi origin via api-v3.
      // Audio migration to R2 is TECH_DEBT — see script header.
      server: `https://qariahaudio.s3.us-east-1.wasabisys.com/${g.styleName.toLowerCase().replace(/\s+/g, '-')}`,
      surah_total: surahList.length,
      surah_list: surahList,
      source_type: 'api-v3-direct',
      created_at: g.createdAt,
    };
  });
}

async function main() {
  const catalog = JSON.parse(fs.readFileSync(CATALOG_PATH, 'utf8'));
  console.log(`Loaded catalog with ${catalog.length} reciters.`);

  const existingByName = new Set(catalog.map(r => r.name));
  let added = 0;
  let updated = 0;

  for (const t of TARGETS) {
    if (existingByName.has(t.name)) {
      console.log(`  ~ ${t.name}: already in catalog, skipping`);
      continue;
    }
    console.log(`  · Fetching api-v3 recitations for ${t.name} …`);
    const recitations = await fetchReciterRecitations(t.apiId);
    console.log(`    ${recitations.length} recitations`);

    const apiReciter = await v3Fetch(`/reciters/${t.apiId}`);
    const apiData = apiReciter?.success?.data;
    const image = apiData?.image ?? null;
    const id = uuidFromSlug(t.slug);
    const rewayat = buildRewayatGroups(id, recitations);
    const totalRecitations = rewayat.reduce(
      (sum, rw) => sum + rw.surah_total,
      0,
    );

    const entry = {
      id,
      name: t.name,
      slug: t.slug,
      date: apiData?.created_at ?? new Date().toISOString(),
      image_url: image,
      recitationsCount: totalRecitations,
      rewayat,
      country: t.country,
      bio_en: t.bio_en,
    };
    if (t.translation) entry.translation = t.translation;

    catalog.push(entry);
    added++;
    console.log(
      `    ✓ added (${rewayat.length} rewayat, ${totalRecitations} recitations${t.translation ? ', translation=' + t.translation : ''})`,
    );
  }

  console.log(
    `\nSummary: added ${added}, updated ${updated}, total ${catalog.length}.`,
  );

  if (APPLY) {
    fs.writeFileSync(CATALOG_PATH, JSON.stringify(catalog, null, 2) + '\n');
    console.log(`Wrote ${CATALOG_PATH}`);
  } else {
    console.log('(dry run — pass --apply to write)');
  }
}

main().catch(e => {
  console.error(e);
  process.exit(1);
});
