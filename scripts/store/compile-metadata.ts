/**
 * Compiles canonical store metadata from app-store/strings/ and
 * app-store/aso/keywords.json into platform-ready artifacts:
 *
 *   app-store/generated/asc/      -> Canonical `asc` CLI metadata format
 *   app-store/generated/play/     -> Google Play Developer API v3 listings
 *   app-store/generated/native/   -> iOS InfoPlist JSON + Android strings.xml
 *   app-store/generated/compile-manifest.json
 *
 * Usage:
 *   npx tsx scripts/store/compile-metadata.ts
 *   npx tsx scripts/store/compile-metadata.ts --version 2.3.0
 *   npx tsx scripts/store/compile-metadata.ts --locales en,ar,ur,bn
 *   npx tsx scripts/store/compile-metadata.ts --asc-legacy-only
 */

import * as crypto from 'crypto';
import * as fs from 'fs';
import * as path from 'path';
import {
  getAppStoreDir,
  getArgValue,
  getRepoRoot,
  listStringLocales,
  loadKeywordsFile,
  loadLocaleMetadata,
  loadLocaleNativePlist,
  loadLocalesMap,
  parseCsvArg,
  readJsonFile,
} from './lib';
import {validateAppStoreDirectory} from './validate-metadata';

export interface CompileOptions {
  appStoreDir?: string;
  outDir?: string;
  version?: string;
  locales?: string[];
  skipValidate?: boolean;
  /**
   * Exclude locales added in Apple's March 31, 2026 ASC expansion (ur-PK,
   * bn-BD, ml-IN, ta-IN) for compatibility with older `asc` CLI allowlists.
   */
  ascLegacyOnly?: boolean;
}

export interface CompiledFileRecord {
  relativePath: string;
  sha256: string;
  bytes: number;
}

export interface CompileResult {
  version: string;
  outDir: string;
  ascLocales: string[];
  playLocales: string[];
  nativeLocales: string[];
  files: CompiledFileRecord[];
}

interface AscAppInfoLocalization {
  name: string;
  subtitle: string;
  privacyPolicyUrl: string;
}

interface AscVersionLocalization {
  description: string;
  keywords: string;
  promotionalText: string;
  whatsNew: string;
  supportUrl: string;
  marketingUrl: string;
}

export interface PlayCompiledListing {
  language: string;
  appCode: string;
  title: string;
  shortDescription: string;
  fullDescription: string;
}

function defaultAppVersion(repoRoot: string): string {
  const pkgPath = path.join(repoRoot, 'package.json');
  if (fs.existsSync(pkgPath)) {
    const pkg = readJsonFile<{version?: string}>(pkgPath);
    if (pkg.version) {
      return pkg.version;
    }
  }
  return '1.0.0';
}

function escapeAndroidXml(value: string): string {
  return value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '\\"')
    .replace(/'/g, "\\'");
}

function writeArtifact(
  outDir: string,
  relativePath: string,
  content: string,
  records: CompiledFileRecord[],
): void {
  const fullPath = path.join(outDir, relativePath);
  fs.mkdirSync(path.dirname(fullPath), {recursive: true});
  fs.writeFileSync(fullPath, content, 'utf8');
  const buf = Buffer.from(content, 'utf8');
  records.push({
    relativePath,
    sha256: crypto.createHash('sha256').update(buf).digest('hex'),
    bytes: buf.byteLength,
  });
}

function formatJson(data: unknown): string {
  return `${JSON.stringify(data, null, 2)}\n`;
}

export function compileStoreMetadata(
  options: CompileOptions = {},
): CompileResult {
  const repoRoot = getRepoRoot();
  const appStoreDir = options.appStoreDir ?? getAppStoreDir(repoRoot);
  const outDir = options.outDir ?? path.join(appStoreDir, 'generated');
  const version = options.version ?? defaultAppVersion(repoRoot);

  if (!options.skipValidate) {
    const report = validateAppStoreDirectory(appStoreDir);
    if (!report.ok) {
      const summary = report.errors
        .map(e => `[${e.scope}] (${e.locale}) ${e.field}: ${e.message}`)
        .join('\n  ');
      throw new Error(
        `Store metadata validation failed with ${report.errors.length} error(s):\n  ${summary}`,
      );
    }
  }

  const localesMap = loadLocalesMap(appStoreDir);
  const keywordsFile = loadKeywordsFile(appStoreDir);
  const availableLocales = listStringLocales(appStoreDir);
  const requestedSet = options.locales
    ? new Set(options.locales)
    : new Set(availableLocales);

  const selectedLocales = availableLocales.filter(l => requestedSet.has(l));
  if (selectedLocales.length === 0) {
    throw new Error('No matching locales found to compile.');
  }

  // Clean previous outputs so stale locale files are never left behind
  for (const sub of ['asc', 'play', 'native']) {
    fs.rmSync(path.join(outDir, sub), {recursive: true, force: true});
  }

  const localeMapByCode = new Map(
    localesMap.locales.map(entry => [entry.appCode, entry]),
  );

  const records: CompiledFileRecord[] = [];
  const ascLocales: string[] = [];
  const playLocales: string[] = [];
  const nativeLocales: string[] = [];

  for (const appCode of selectedLocales) {
    const localeEntry = localeMapByCode.get(appCode);
    if (!localeEntry) {
      throw new Error(`Locale "${appCode}" is missing from locales.map.json.`);
    }

    const metaPath = path.join(
      appStoreDir,
      'strings',
      appCode,
      'metadata.json',
    );
    const nativePlist = loadLocaleNativePlist(appCode, appStoreDir);

    if (fs.existsSync(metaPath)) {
      const metadata = loadLocaleMetadata(appCode, appStoreDir);

      // 1. Apple App Store Connect (`asc` CLI canonical directory layout)
      const allAscSlots = [
        ...(localeEntry.asc ? [localeEntry.asc] : []),
        ...localeEntry.ascExtraLocales,
      ];
      for (const ascLocale of allAscSlots) {
        if (options.ascLegacyOnly && localeEntry.ascRequiresMar2026Expansion) {
          continue;
        }

        const kwEntry = keywordsFile.ios[ascLocale];
        if (!kwEntry) {
          throw new Error(
            `Missing iOS keywords entry for ASC locale "${ascLocale}".`,
          );
        }

        const appInfo: AscAppInfoLocalization = {
          name: kwEntry.titleOverride ?? metadata.title,
          subtitle: kwEntry.subtitleOverride ?? metadata.subtitle,
          privacyPolicyUrl:
            metadata.privacy_policy_url ?? localesMap.app.privacyPolicyUrl,
        };

        const versionLoc: AscVersionLocalization = {
          description: metadata.full_desc,
          keywords: kwEntry.keywords,
          promotionalText: metadata.promo_text,
          whatsNew: metadata.whats_new_ios,
          supportUrl: metadata.support_url ?? localesMap.app.supportUrl,
          marketingUrl: metadata.marketing_url ?? localesMap.app.marketingUrl,
        };

        writeArtifact(
          outDir,
          path.join('asc', 'app-info', `${ascLocale}.json`),
          formatJson(appInfo),
          records,
        );
        writeArtifact(
          outDir,
          path.join('asc', 'version', version, `${ascLocale}.json`),
          formatJson(versionLoc),
          records,
        );
        ascLocales.push(ascLocale);
      }

      // 2. Google Play Developer API v3 listings
      const allPlaySlots = [
        ...(localeEntry.play ? [localeEntry.play] : []),
        ...localeEntry.playExtraLocales,
      ];
      for (const playLocale of allPlaySlots) {
        const matchingIosOverride = keywordsFile.ios[playLocale]?.titleOverride;
        const playListing: PlayCompiledListing = {
          language: playLocale,
          appCode,
          title: matchingIosOverride ?? metadata.title,
          shortDescription: metadata.short_desc,
          fullDescription: metadata.full_desc,
        };

        writeArtifact(
          outDir,
          path.join('play', 'listings', playLocale, 'listing.json'),
          formatJson(playListing),
          records,
        );
        writeArtifact(
          outDir,
          path.join('play', 'listings', playLocale, 'release-notes.txt'),
          `${metadata.whats_new_play.trim()}\n`,
          records,
        );
        playLocales.push(playLocale);
      }
    }

    // 3. Native iOS InfoPlist & Android strings.xml
    writeArtifact(
      outDir,
      path.join('native', 'ios', `${localeEntry.iosBundle}.json`),
      formatJson(nativePlist.ios),
      records,
    );

    const androidEntries = Object.entries(nativePlist.android)
      .map(
        ([key, val]) =>
          `  <string name="${key}">${escapeAndroidXml(val)}</string>`,
      )
      .join('\n');
    const stringsXml = `<?xml version="1.0" encoding="utf-8"?>\n<resources>\n${androidEntries}\n</resources>\n`;
    writeArtifact(
      outDir,
      path.join('native', 'android', localeEntry.androidRes, 'strings.xml'),
      stringsXml,
      records,
    );
    nativeLocales.push(appCode);
  }

  // Write manifest outside asc/ so `asc metadata validate --dir .../asc` only sees canonical files
  const manifest = {
    schemaVersion: 1,
    version,
    iosAppId: localesMap.app.iosAppId,
    androidPackage: localesMap.app.androidPackage,
    ascLegacyOnly: Boolean(options.ascLegacyOnly),
    ascLocales,
    playLocales,
    nativeLocales,
    files: records,
  };
  fs.mkdirSync(outDir, {recursive: true});
  fs.writeFileSync(
    path.join(outDir, 'compile-manifest.json'),
    formatJson(manifest),
    'utf8',
  );

  return {
    version,
    outDir,
    ascLocales,
    playLocales,
    nativeLocales,
    files: records,
  };
}

if (require.main === module) {
  const argv = process.argv.slice(2);
  const version = getArgValue(argv, '--version');
  const outDir = getArgValue(argv, '--out');
  const customAppStoreDir = getArgValue(argv, '--app-store-dir');
  const locales = parseCsvArg(argv, '--locales');
  const skipValidate = argv.includes('--skip-validate');
  const ascLegacyOnly = argv.includes('--asc-legacy-only');

  const result = compileStoreMetadata({
    appStoreDir: customAppStoreDir
      ? path.resolve(customAppStoreDir)
      : undefined,
    outDir: outDir ? path.resolve(outDir) : undefined,
    version,
    locales,
    skipValidate,
    ascLegacyOnly,
  });

  console.log(
    `Compiled store metadata (v${result.version}) -> ${result.outDir}`,
  );
  console.log(
    `  ASC locales (${result.ascLocales.length}): ${result.ascLocales.join(', ')}`,
  );
  console.log(
    `  Play locales (${result.playLocales.length}): ${result.playLocales.join(', ')}`,
  );
  console.log(
    `  Native locales (${result.nativeLocales.length}): ${result.nativeLocales.join(', ')}`,
  );
  console.log(`  Total artifacts written: ${result.files.length}`);
}
