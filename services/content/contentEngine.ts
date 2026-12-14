import type {ContentApi} from './contentApi';
import {keyFor, kindForKey} from './contentKeys';
import {emptyRow, type ContentRegistry} from './contentRegistry';
import type {
  ContentEnvelope,
  ContentInstaller,
  ContentKind,
  ContentMeta,
  LocalContentRow,
  Manifest,
  ManifestEntry,
  WithdrawalNotice,
} from '@/types/content';

export const DAY_MS = 86_400_000;
export const WIFI_THRESHOLD_BYTES = 5_000_000;
// Accepted: unforced checks run daily, so the 1h and 6h steps only shorten retries for forced checks and user installs.
export const BACKOFF_MS = [3_600_000, 21_600_000, 86_400_000];
const KINDS: ContentKind[] = [
  'tafsir',
  'translation',
  'wbw_translation', // @ai
  'wbw_transliteration', // @ai
];
// @ai-start
// Kinds a backend may not know yet. One without them answers 400 for the
// whole manifest request; the check then asks again without them and skips
// them for the rest of the session, so tafsir and translations keep syncing.
const OPTIONAL_KINDS: readonly ContentKind[] = [
  'wbw_translation',
  'wbw_transliteration',
];
let refusedKinds = new Set<ContentKind>();

export function resetRefusedKindsForTesting(): void {
  refusedKinds = new Set();
}
// @ai-end
// The tafsir installed once on first launch (Ibn Kathir, abridged).
export const AUTO_INSTALL_KEY = keyFor('tafsir', '169');

export interface EngineDeps {
  api: ContentApi;
  registry: ContentRegistry;
  installers: Partial<Record<ContentKind, ContentInstaller>>;
  isOnWifi: () => Promise<boolean>;
  sha256: (text: string) => Promise<string>;
  now: () => number;
  notify: (notice: WithdrawalNotice) => void;
  track: (
    event: 'applied' | 'withdrawn' | 'failed',
    props: {key: string; version: number; reason?: string},
  ) => void;
}

export type CheckOutcome =
  | 'skipped_recent'
  | 'not_modified'
  | 'error'
  | 'paused'
  | 'applied';

function isEnvelope(value: unknown): value is ContentEnvelope {
  if (typeof value !== 'object' || value === null) return false;
  const candidate = value as Record<string, unknown>;
  return (
    candidate.envelope === 1 &&
    typeof candidate.key === 'string' &&
    typeof candidate.version === 'number' &&
    typeof candidate.snapshot === 'object' &&
    candidate.snapshot !== null
  );
}

function backoffFor(failures: number): number {
  return BACKOFF_MS[Math.min(failures, BACKOFF_MS.length) - 1];
}

function checkIsDue(lastCheckedAt: number | null, now: number): boolean {
  if (lastCheckedAt === null) return true;
  const gap = now - lastCheckedAt;
  // A negative gap means the clock moved backwards; treat the last check as stale.
  return gap < 0 || gap >= DAY_MS;
}

export function retryIsDue(nextRetryAt: number | null, now: number): boolean {
  if (nextRetryAt === null || nextRetryAt <= now) return true;
  // Further out than the longest backoff means the clock moved backwards.
  return nextRetryAt - now > BACKOFF_MS[BACKOFF_MS.length - 1];
}

async function recordFailure(
  deps: EngineDeps,
  key: string,
  kind: ContentKind,
  reason: string,
): Promise<void> {
  const row = (await deps.registry.get(key)) ?? emptyRow(key, kind);
  const failures = row.failures + 1;
  await deps.registry.upsert({
    ...row,
    failures,
    next_retry_at: deps.now() + backoffFor(failures),
  });
  deps.track('failed', {key, version: row.version, reason});
}

async function cachedMeta(
  deps: EngineDeps,
  key: string,
): Promise<ContentMeta | undefined> {
  const {manifest} = await deps.registry.getState();
  return manifest?.resources.find(entry => entry.key === key)?.meta;
}

export async function installResource(
  deps: EngineDeps,
  key: string,
  kind: ContentKind,
  reason: 'user' | 'auto',
  expectedVersion?: number,
  meta?: ContentMeta,
): Promise<void> {
  const installer = deps.installers[kind];
  if (!installer) throw new Error(`no_installer_${kind}`);
  try {
    const ticket = await deps.api.getDownloadTicket(key);
    const text = await deps.api.fetchText(ticket.url);
    if ((await deps.sha256(text)) !== ticket.sha256)
      throw new Error('sha_mismatch');
    const parsed: unknown = JSON.parse(text);
    if (!isEnvelope(parsed) || parsed.key !== key)
      throw new Error('envelope_mismatch');
    if (
      parsed.version !== ticket.version ||
      (expectedVersion !== undefined && ticket.version !== expectedVersion)
    )
      throw new Error('version_mismatch');
    if (!installer.supportsSchemaVersion(parsed.snapshot.schema_version))
      throw new Error('unsupported_schema');
    const previous = (await deps.registry.get(key)) ?? emptyRow(key, kind);
    // User and first-launch installs have no entry at hand: use the last manifest.
    const resolvedMeta = meta ?? (await cachedMeta(deps, key));
    const outcome = await installer.install(key, parsed, resolvedMeta);
    await deps.registry.upsert({
      ...previous,
      name: outcome?.name ?? resolvedMeta?.name ?? previous.name,
      version: ticket.version,
      sha256: ticket.sha256,
      upstream_schema_version: parsed.snapshot.schema_version,
      installed_at: deps.now(),
      legacy: false,
      user_removed: false,
      failures: 0,
      next_retry_at: null,
      // A fresh install must be able to notify again if it is withdrawn later.
      withdrawal_notified: false,
    });
    deps.track('applied', {key, version: ticket.version});
  } catch (error) {
    await recordFailure(
      deps,
      key,
      kind,
      error instanceof Error ? error.message : 'unknown',
    );
    if (reason === 'user') throw error;
  }
}

export async function removeResource(
  deps: Pick<EngineDeps, 'registry' | 'installers'>,
  key: string,
): Promise<void> {
  const row = await deps.registry.get(key);
  const kind = row?.kind ?? kindForKey(key);
  if (kind === null) throw new Error('unsupported_content_key');
  await deps.installers[kind]?.remove(key);
  await deps.registry.upsert({
    ...(row ?? emptyRow(key, kind)),
    version: 0,
    sha256: null,
    user_removed: true,
    legacy: false,
  });
}

function isPlaceholder(row: LocalContentRow): boolean {
  // A failure placeholder: no install ever succeeded (installResource always sets
  // upstream_schema_version). Legacy rows and half-purged rows are real copies.
  return (
    !row.legacy &&
    row.installed_at === null &&
    row.version === 0 &&
    row.upstream_schema_version === null
  );
}

async function purge(
  deps: EngineDeps,
  installer: ContentInstaller,
  row: LocalContentRow,
  entry: ManifestEntry | undefined,
): Promise<void> {
  if (isPlaceholder(row)) {
    await deps.registry.delete(row.key);
    return;
  }
  await installer.remove(row.key);
  // Data is gone: never let a later failure leave the row claiming an installed copy.
  const removed: LocalContentRow = {
    ...row,
    version: 0,
    sha256: null,
    installed_at: null,
  };
  await deps.registry.upsert(removed);
  await installer.onWithdrawn(row.key);
  // A legacy copy the catalog no longer lists was never withdrawn by its
  // publisher, so it is removed without the withdrawal notice.
  const silent = row.legacy && entry?.status !== 'withdrawn';
  if (!silent && !row.withdrawal_notified) {
    deps.notify({
      key: row.key,
      name:
        row.name ??
        entry?.meta?.name ??
        installer.fallbackName?.(row.key) ??
        row.key,
    });
    // Persisted before the delete so a failed delete cannot repeat the notice.
    await deps.registry.upsert({...removed, withdrawal_notified: true});
  }
  // Removed by the catalog, not the user: the first-launch install may run
  // again once the manifest offers it. Set before the delete so a kill in
  // between cannot lose it; user_removed rows never reach purge.
  if (row.key === AUTO_INSTALL_KEY && !row.user_removed)
    await deps.registry.setState({autoInstallDone: false});
  await deps.registry.delete(row.key);
  deps.track('withdrawn', {
    key: row.key,
    version: row.version,
    reason: entry?.withdrawn_reason ?? 'absent',
  });
}

async function applyRow(
  deps: EngineDeps,
  installer: ContentInstaller,
  row: LocalContentRow,
  entry: ManifestEntry | undefined,
  onWifi: () => Promise<boolean>,
): Promise<void> {
  if (!entry || entry.status === 'withdrawn') {
    // Withdrawals are retried on every check, ignoring backoff, so removal is never delayed.
    await purge(deps, installer, row, entry);
    return;
  }
  const needsUpdate = row.legacy || entry.version > row.version;
  // A missing schema version is unknown, so treat it as unsupported.
  const schemaOk =
    entry.upstream_schema_version !== undefined &&
    installer.supportsSchemaVersion(entry.upstream_schema_version);
  const backoffOver = retryIsDue(row.next_retry_at, deps.now());
  if (!needsUpdate || !backoffOver) return;
  if (!schemaOk) {
    // Spec 7.4: the copy stays, and the skipped update is visible in analytics.
    deps.track('failed', {
      key: row.key,
      version: row.version,
      reason: 'unsupported_schema',
    });
    return;
  }
  const networkOk =
    (entry.bytes ?? 0) <= WIFI_THRESHOLD_BYTES || (await onWifi());
  if (!networkOk) return;
  await deps.registry.upsert({...row, name: entry.meta?.name ?? row.name});
  await installResource(
    deps,
    row.key,
    row.kind,
    'auto',
    entry.version,
    entry.meta,
  );
}

type ManifestSource =
  | {status: 'error'; reason: string} // @ai
  | {status: 'not_modified'; manifest: Manifest | null}
  | {status: 'ok'; manifest: Manifest};

async function loadManifest(
  deps: EngineDeps,
  kinds: ContentKind[],
  etag: string | null,
  cached: Manifest | null,
): Promise<ManifestSource> {
  const result = await deps.api.fetchManifest(kinds, etag);
  if (result.status === 'error')
    return {status: 'error', reason: result.reason}; // @ai
  if (result.status === 'ok') {
    await deps.registry.setState({
      manifestEtag: result.etag,
      manifest: result.manifest,
      manifestKinds: kindsSignature(kinds),
      lastCheckedAt: deps.now(),
    });
    return {status: 'ok', manifest: result.manifest};
  }
  // A 304 without a cached body: refetch once without If-None-Match.
  if (!cached && etag !== null) return loadManifest(deps, kinds, null, null);
  await deps.registry.setState({lastCheckedAt: deps.now()});
  return {status: 'not_modified', manifest: cached};
}

// How the requested kinds are recorded next to the cached manifest.
export function kindsSignature(kinds: readonly ContentKind[]): string {
  return [...kinds].sort().join(',');
}

export async function runContentCheck(
  deps: EngineDeps,
  opts: {force?: boolean; onManifest?: (manifest: Manifest) => void} = {},
): Promise<CheckOutcome> {
  const state = await deps.registry.getState();
  let kinds = KINDS.filter(
    kind => deps.installers[kind] && !refusedKinds.has(kind), // @ai
  );
  // A manifest cached for other kinds (a build before translations requested
  // tafsir only) lacks entries for the new ones and would purge their rows:
  // refetch now, without the ETag that names the old body.
  let kindsChanged = state.manifestKinds !== kindsSignature(kinds); // @ai
  if (
    !opts.force &&
    !kindsChanged &&
    !checkIsDue(state.lastCheckedAt, deps.now())
  )
    return 'skipped_recent';

  let source = await loadManifest(
    deps,
    kinds,
    kindsChanged ? null : state.manifestEtag,
    kindsChanged ? null : state.manifest,
  );
  // @ai-start
  if (
    source.status === 'error' &&
    source.reason === 'http_400' &&
    kinds.some(kind => OPTIONAL_KINDS.includes(kind))
  ) {
    OPTIONAL_KINDS.forEach(kind => refusedKinds.add(kind));
    kinds = kinds.filter(kind => !refusedKinds.has(kind));
    kindsChanged = state.manifestKinds !== kindsSignature(kinds);
    source = await loadManifest(
      deps,
      kinds,
      kindsChanged ? null : state.manifestEtag,
      kindsChanged ? null : state.manifest,
    );
  }
  // @ai-end
  if (source.status === 'error') return 'error';
  const manifest = source.manifest;
  if (!manifest) return 'not_modified';
  opts.onManifest?.(manifest);
  if (manifest.paused) return 'paused';

  // On a 304 the cached manifest drives the same row processing, so deferred,
  // failed and legacy rows are retried while the catalog is unchanged.
  const entries = new Map(manifest.resources.map(entry => [entry.key, entry]));
  let wifi: Promise<boolean> | null = null;
  function onWifi(): Promise<boolean> {
    wifi ??= deps.isOnWifi();
    return wifi;
  }
  for (const row of await deps.registry.list()) {
    const installer = deps.installers[row.kind];
    if (!installer || row.user_removed) continue;
    // Not asked for (a backend that refused the kind): absent from this
    // manifest without being withdrawn, so keep the copy as it is. @ai
    if (!kinds.includes(row.kind)) continue; // @ai
    try {
      await applyRow(deps, installer, row, entries.get(row.key), onWifi);
    } catch (error) {
      // One failing row must not block the others; it retries via its backoff.
      await recordFailure(
        deps,
        row.key,
        row.kind,
        error instanceof Error ? error.message : 'unknown',
      ).catch(() => undefined);
    }
  }
  return source.status === 'ok' ? 'applied' : 'not_modified';
}
