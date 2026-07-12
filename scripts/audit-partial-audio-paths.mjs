/**
 * Audit live catalog partial-audio paths (Sprint 20, TECH_DEBT #69 / #70).
 *
 * For every `surah_metadata` entry with `is_full === false && range`, probe
 * both the legacy unsuffixed path (`{server}/{surah-padded}.mp3`) and the
 * Sprint-19 ops-console suffixed path (`{server}/{surah-padded}-{from}-{to}.mp3`).
 * Bucket into four outcomes:
 *
 *   - bothExist: file exists at both paths (e.g. re-uploaded to suffixed
 *     during a migration). Catalog will play unsuffixed (current builder)
 *     until the URL builder learns the path-convention branch.
 *   - unsuffixedOnly: legacy v1 convention. Today's expected default.
 *   - suffixedOnly: net-new ops-console partial upload. As soon as ANY row
 *     lands in this bucket, time to add the `audio_path?: 'suffixed'` flag
 *     to `SurahMetadata` + extend `services/dataService.ts:fetchAudioUrl` to
 *     branch on it. See TECH_DEBT #70.
 *   - neither: broken — file missing at both paths. Surfaces partial rows
 *     whose audio bytes weren't migrated to R2 at all. Re-upload candidates.
 *
 * Usage:
 *   node scripts/audit-partial-audio-paths.mjs            # human-readable summary
 *   node scripts/audit-partial-audio-paths.mjs --json     # full JSON to stdout
 */

const url = 'https://new.qariah-storage.xyz/catalog/catalog-v1.json';
const reciters = await (await fetch(url)).json();

const partials = [];
for (const reciter of reciters) {
  for (const rewayat of reciter.rewayat || []) {
    for (const sm of rewayat.surah_metadata || []) {
      if (sm.is_full === false && sm.range) {
        partials.push({
          reciter: reciter.name,
          slug: reciter.slug,
          rewayatName: rewayat.name,
          rewayatId: rewayat.id,
          server: rewayat.server,
          surah: sm.surah,
          range: sm.range,
        });
      }
    }
  }
}

const RESULTS = {
  bothExist: [],
  unsuffixedOnly: [],
  suffixedOnly: [],
  neither: [],
};
const LIMIT = 20;
let idx = 0;

async function probe(p) {
  const surahStr = p.surah.toString().padStart(3, '0');
  const unsuffixed = `${p.server}/${surahStr}.mp3`;
  const suffixed = `${p.server}/${surahStr}-${p.range.from}-${p.range.to}.mp3`;
  const [u, s] = await Promise.all([
    fetch(unsuffixed, {method: 'HEAD'})
      .then(r => r.status)
      .catch(() => 0),
    fetch(suffixed, {method: 'HEAD'})
      .then(r => r.status)
      .catch(() => 0),
  ]);
  const row = {...p, statusUnsuffixed: u, statusSuffixed: s};
  if (u === 200 && s === 200) RESULTS.bothExist.push(row);
  else if (u === 200 && s !== 200) RESULTS.unsuffixedOnly.push(row);
  else if (u !== 200 && s === 200) RESULTS.suffixedOnly.push(row);
  else RESULTS.neither.push(row);
}

async function worker() {
  while (idx < partials.length) {
    await probe(partials[idx++]);
  }
}

await Promise.all(Array.from({length: LIMIT}, worker));

const wantsJson = process.argv.includes('--json');

if (wantsJson) {
  console.log(
    JSON.stringify(
      {
        total: partials.length,
        bothExist: RESULTS.bothExist.length,
        unsuffixedOnly: RESULTS.unsuffixedOnly.length,
        suffixedOnly: RESULTS.suffixedOnly.length,
        neither: RESULTS.neither.length,
        rows: RESULTS,
      },
      null,
      2,
    ),
  );
} else {
  console.log(`Audit run: ${new Date().toISOString()}`);
  console.log(`Live catalog source: ${url}`);
  console.log(`Total partial rows (is_full=false + range): ${partials.length}`);
  console.log('');
  console.log(`  Both paths exist:                ${RESULTS.bothExist.length}`);
  console.log(
    `  Unsuffixed only (legacy):        ${RESULTS.unsuffixedOnly.length}`,
  );
  console.log(
    `  Suffixed only (Sprint-19+ ops):  ${RESULTS.suffixedOnly.length}`,
  );
  console.log(`  NEITHER (broken):                ${RESULTS.neither.length}`);
  console.log('');
  if (RESULTS.suffixedOnly.length > 0) {
    console.log('TECH_DEBT #70 actionable: first suffixed-only rows detected.');
    console.log('Add `audio_path: "suffixed"` to those rows + extend builder.');
    console.log('');
    for (const r of RESULTS.suffixedOnly.slice(0, 20)) {
      console.log(
        `  ${r.reciter}/${r.rewayatName}/${r.surah} (${r.range.from}-${r.range.to})`,
      );
    }
  }
  if (RESULTS.neither.length > 0) {
    console.log('Broken rows (re-upload candidates):');
    for (const r of RESULTS.neither.slice(0, 30)) {
      console.log(
        `  ${r.reciter}/${r.rewayatName}/${r.surah} (${r.range.from}-${r.range.to}) [u=${r.statusUnsuffixed} s=${r.statusSuffixed}]`,
      );
    }
  }
}
