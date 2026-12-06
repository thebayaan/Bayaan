/**
 * Google Play Developer API v3 (`androidpublisher`) metadata & graphics pusher.
 *
 * Uses native Node.js `crypto` (RS256 service account JWT) + `fetch` with zero
 * external runtime dependencies.
 *
 * Usage:
 *   npx tsx scripts/store/push-play-metadata.ts --dry-run
 *   npx tsx scripts/store/push-play-metadata.ts --dry-run --only-text
 *   npx tsx scripts/store/push-play-metadata.ts --locales id,ur,tr-TR,bn-BD
 *
 * Required environment for live pushes (not required for --dry-run):
 *   GOOGLE_PLAY_SERVICE_ACCOUNT_JSON  Raw JSON string or path to service account key file
 *   GOOGLE_PLAY_PACKAGE_NAME          Optional override (defaults to com.bayaan.app)
 */

import * as crypto from 'crypto';
import * as fs from 'fs';
import * as path from 'path';
import type {PlayCompiledListing} from './compile-metadata';
import {
  getAppStoreDir,
  getArgValue,
  loadLocalesMap,
  parseCsvArg,
  readJsonFile,
} from './lib';

const ANDROID_PUBLISHER_SCOPE =
  'https://www.googleapis.com/auth/androidpublisher';
const GOOGLE_OAUTH_TOKEN_URL = 'https://oauth2.googleapis.com/token';
const PLAY_API_BASE =
  'https://androidpublisher.googleapis.com/androidpublisher/v3/applications';
const PLAY_UPLOAD_BASE =
  'https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications';

export type PlayImageType =
  | 'phoneScreenshots'
  | 'tenInchScreenshots'
  | 'featureGraphic';

export interface GoogleServiceAccount {
  client_email: string;
  private_key: string;
  token_uri?: string;
}

export interface PlayImagePlanItem {
  imageType: PlayImageType;
  filePath: string;
  bytes: number;
}

export interface PlayLocaleSyncPlan {
  language: string;
  appCode: string;
  listing: {
    title: string;
    shortDescription: string;
    fullDescription: string;
  };
  releaseNotes?: string;
  images: PlayImagePlanItem[];
}

export interface PlaySyncPlan {
  packageName: string;
  onlyText: boolean;
  locales: PlayLocaleSyncPlan[];
}

export interface BuildPlanOptions {
  playDir: string;
  screenshotsDir?: string;
  packageName?: string;
  onlyText?: boolean;
  locales?: string[];
  appStoreDir?: string;
}

function base64UrlEncode(input: Buffer | string): string {
  const buf = typeof input === 'string' ? Buffer.from(input, 'utf8') : input;
  return buf.toString('base64url');
}

export function createServiceAccountJwt(
  credentials: GoogleServiceAccount,
  scope = ANDROID_PUBLISHER_SCOPE,
  nowSeconds = Math.floor(Date.now() / 1000),
): string {
  const header = base64UrlEncode(JSON.stringify({alg: 'RS256', typ: 'JWT'}));
  const payload = base64UrlEncode(
    JSON.stringify({
      iss: credentials.client_email,
      scope,
      aud: credentials.token_uri ?? GOOGLE_OAUTH_TOKEN_URL,
      iat: nowSeconds,
      exp: nowSeconds + 3600,
    }),
  );

  const signingInput = `${header}.${payload}`;
  const signer = crypto.createSign('RSA-SHA256');
  signer.update(signingInput);
  signer.end();

  const signature = signer.sign(credentials.private_key);
  return `${signingInput}.${base64UrlEncode(signature)}`;
}

export function parseServiceAccountEnv(raw: string): GoogleServiceAccount {
  const trimmed = raw.trim();
  const jsonText = trimmed.startsWith('{')
    ? trimmed
    : fs.readFileSync(path.resolve(trimmed), 'utf8');
  const parsed = JSON.parse(jsonText) as Partial<GoogleServiceAccount>;
  if (!parsed.client_email || !parsed.private_key) {
    throw new Error(
      'GOOGLE_PLAY_SERVICE_ACCOUNT_JSON must contain client_email and private_key.',
    );
  }
  return {
    client_email: parsed.client_email,
    private_key: parsed.private_key,
    token_uri: parsed.token_uri,
  };
}

function listPngsSorted(dir: string): PlayImagePlanItem[] {
  if (!fs.existsSync(dir)) {
    return [];
  }
  return fs
    .readdirSync(dir)
    .filter(name => name.endsWith('.png'))
    .sort()
    .map(name => {
      const filePath = path.join(dir, name);
      return {
        imageType: 'phoneScreenshots' as const,
        filePath,
        bytes: fs.statSync(filePath).size,
      };
    });
}

function discoverImagesForAppCode(
  screenshotsDir: string,
  appCode: string,
): PlayImagePlanItem[] {
  const localeDir = path.join(screenshotsDir, appCode);
  if (!fs.existsSync(localeDir)) {
    return [];
  }

  const images: PlayImagePlanItem[] = [];

  for (const item of listPngsSorted(path.join(localeDir, 'play-phone'))) {
    images.push({...item, imageType: 'phoneScreenshots'});
  }

  for (const item of listPngsSorted(path.join(localeDir, 'play-tablet'))) {
    images.push({...item, imageType: 'tenInchScreenshots'});
  }

  const featurePath = path.join(localeDir, 'feature', 'feature-graphic.png');
  if (fs.existsSync(featurePath)) {
    images.push({
      imageType: 'featureGraphic',
      filePath: featurePath,
      bytes: fs.statSync(featurePath).size,
    });
  }

  return images;
}

export function buildPlaySyncPlan(options: BuildPlanOptions): PlaySyncPlan {
  const appStoreDir = options.appStoreDir ?? getAppStoreDir();
  const localesMap = loadLocalesMap(appStoreDir);
  const packageName =
    options.packageName ??
    process.env.GOOGLE_PLAY_PACKAGE_NAME ??
    localesMap.app.androidPackage;
  const listingsRoot = path.join(options.playDir, 'listings');

  if (!fs.existsSync(listingsRoot)) {
    throw new Error(
      `Compiled Play listings not found at ${listingsRoot}. Run scripts/store/compile-metadata.ts first.`,
    );
  }

  const availableLanguages = fs
    .readdirSync(listingsRoot, {withFileTypes: true})
    .filter(entry => entry.isDirectory())
    .map(entry => entry.name)
    .sort();

  const filterSet = options.locales ? new Set(options.locales) : undefined;
  const selectedLanguages = filterSet
    ? availableLanguages.filter(lang => filterSet.has(lang))
    : availableLanguages;

  if (selectedLanguages.length === 0) {
    throw new Error('No matching compiled Play listings found.');
  }

  const onlyText = Boolean(options.onlyText);
  const screenshotsDir =
    options.screenshotsDir ?? path.join(appStoreDir, 'screenshots', 'dist');

  const locales: PlayLocaleSyncPlan[] = selectedLanguages.map(language => {
    const langDir = path.join(listingsRoot, language);
    const listingJson = readJsonFile<PlayCompiledListing>(
      path.join(langDir, 'listing.json'),
    );
    const notesPath = path.join(langDir, 'release-notes.txt');
    const releaseNotes = fs.existsSync(notesPath)
      ? fs.readFileSync(notesPath, 'utf8').trim()
      : undefined;

    const images = onlyText
      ? []
      : discoverImagesForAppCode(screenshotsDir, listingJson.appCode);

    return {
      language,
      appCode: listingJson.appCode,
      listing: {
        title: listingJson.title,
        shortDescription: listingJson.shortDescription,
        fullDescription: listingJson.fullDescription,
      },
      releaseNotes,
      images,
    };
  });

  return {
    packageName,
    onlyText,
    locales,
  };
}

async function exchangeJwtForAccessToken(
  jwt: string,
  tokenUri = GOOGLE_OAUTH_TOKEN_URL,
): Promise<string> {
  const body = new URLSearchParams({
    grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
    assertion: jwt,
  });

  const response = await fetch(tokenUri, {
    method: 'POST',
    headers: {'Content-Type': 'application/x-www-form-urlencoded'},
    body: body.toString(),
  });

  if (!response.ok) {
    const detail = await response.text();
    throw new Error(
      `Google OAuth2 token exchange failed (${response.status}): ${detail}`,
    );
  }

  const payload = (await response.json()) as {access_token?: string};
  if (!payload.access_token) {
    throw new Error('Google OAuth2 response did not include access_token.');
  }
  return payload.access_token;
}

async function playApiRequest<T>(
  url: string,
  accessToken: string,
  init: RequestInit,
): Promise<T> {
  const response = await fetch(url, {
    ...init,
    headers: {
      Authorization: `Bearer ${accessToken}`,
      ...(init.headers ?? {}),
    },
  });

  if (!response.ok) {
    const detail = await response.text();
    throw new Error(
      `Play API ${init.method ?? 'GET'} ${url} failed (${response.status}): ${detail}`,
    );
  }

  const text = await response.text();
  return text ? (JSON.parse(text) as T) : ({} as T);
}

export async function executePlaySync(
  plan: PlaySyncPlan,
  credentials: GoogleServiceAccount,
): Promise<{editId: string; updatedLocales: string[]; uploadedImages: number}> {
  const jwt = createServiceAccountJwt(credentials);
  const accessToken = await exchangeJwtForAccessToken(
    jwt,
    credentials.token_uri,
  );

  const pkg = encodeURIComponent(plan.packageName);
  const edit = await playApiRequest<{id: string}>(
    `${PLAY_API_BASE}/${pkg}/edits`,
    accessToken,
    {
      method: 'POST',
      headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({}),
    },
  );

  const editId = edit.id;
  let uploadedImages = 0;

  try {
    for (const locale of plan.locales) {
      const lang = encodeURIComponent(locale.language);
      await playApiRequest(
        `${PLAY_API_BASE}/${pkg}/edits/${editId}/listings/${lang}`,
        accessToken,
        {
          method: 'PUT',
          headers: {'Content-Type': 'application/json'},
          body: JSON.stringify({
            language: locale.language,
            title: locale.listing.title,
            shortDescription: locale.listing.shortDescription,
            fullDescription: locale.listing.fullDescription,
          }),
        },
      );

      if (!plan.onlyText && locale.images.length > 0) {
        const grouped = new Map<PlayImageType, PlayImagePlanItem[]>();
        for (const img of locale.images) {
          const list = grouped.get(img.imageType) ?? [];
          list.push(img);
          grouped.set(img.imageType, list);
        }

        for (const [imageType, items] of grouped.entries()) {
          // Replace existing set cleanly to keep screenshot ordering deterministic
          await playApiRequest(
            `${PLAY_API_BASE}/${pkg}/edits/${editId}/listings/${lang}/${imageType}`,
            accessToken,
            {method: 'DELETE'},
          );

          for (const item of items) {
            const pngBytes = fs.readFileSync(item.filePath);
            await playApiRequest(
              `${PLAY_UPLOAD_BASE}/${pkg}/edits/${editId}/listings/${lang}/${imageType}?uploadType=media`,
              accessToken,
              {
                method: 'POST',
                headers: {'Content-Type': 'image/png'},
                body: pngBytes,
              },
            );
            uploadedImages += 1;
          }
        }
      }
    }

    await playApiRequest(
      `${PLAY_API_BASE}/${pkg}/edits/${editId}:commit`,
      accessToken,
      {method: 'POST'},
    );
  } catch (err) {
    // Best-effort cleanup of uncommitted edit
    await fetch(`${PLAY_API_BASE}/${pkg}/edits/${editId}`, {
      method: 'DELETE',
      headers: {Authorization: `Bearer ${accessToken}`},
    }).catch(() => undefined);
    throw err;
  }

  return {
    editId,
    updatedLocales: plan.locales.map(l => l.language),
    uploadedImages,
  };
}

function printPlan(plan: PlaySyncPlan, dryRun: boolean): void {
  console.log(
    `Google Play Developer API v3 Sync ${dryRun ? '[DRY RUN]' : '[LIVE]'}`,
  );
  console.log(`  Package:   ${plan.packageName}`);
  console.log(
    `  Mode:      ${plan.onlyText ? 'text-only' : 'text + graphics'}`,
  );
  console.log(`  Locales:   ${plan.locales.length}`);
  console.log('');

  for (const locale of plan.locales) {
    const imgSummary = plan.onlyText
      ? 'skipped (--only-text)'
      : `${locale.images.length} image(s)`;
    console.log(
      `  • ${locale.language.padEnd(6)} (${locale.appCode})  title="${locale.listing.title}"  short=${[...locale.listing.shortDescription].length}c  full=${[...locale.listing.fullDescription].length}c  images=${imgSummary}`,
    );
  }
}

async function main(): Promise<void> {
  const argv = process.argv.slice(2);
  const dryRun = argv.includes('--dry-run');
  const onlyText = argv.includes('--only-text');
  const appStoreDir = getAppStoreDir();
  const playDirArg = getArgValue(argv, '--dir');
  const screenshotsDirArg = getArgValue(argv, '--screenshots-dir');
  const packageName = getArgValue(argv, '--package');
  const locales = parseCsvArg(argv, '--locales');

  const plan = buildPlaySyncPlan({
    appStoreDir,
    playDir: playDirArg
      ? path.resolve(playDirArg)
      : path.join(appStoreDir, 'generated', 'play'),
    screenshotsDir: screenshotsDirArg
      ? path.resolve(screenshotsDirArg)
      : path.join(appStoreDir, 'screenshots', 'dist'),
    packageName,
    onlyText,
    locales,
  });

  printPlan(plan, dryRun);

  if (dryRun) {
    console.log('\nDry run complete. No API requests were sent.');
    return;
  }

  const rawCreds = process.env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON;
  if (!rawCreds) {
    throw new Error(
      'Missing GOOGLE_PLAY_SERVICE_ACCOUNT_JSON environment variable. Pass --dry-run to preview without credentials.',
    );
  }

  const credentials = parseServiceAccountEnv(rawCreds);
  const result = await executePlaySync(plan, credentials);
  console.log(
    `\nCommitted Play edit ${result.editId}: updated ${result.updatedLocales.length} locale(s), uploaded ${result.uploadedImages} image(s).`,
  );
}

if (require.main === module) {
  main().catch(err => {
    console.error(err instanceof Error ? err.message : err);
    process.exit(1);
  });
}
