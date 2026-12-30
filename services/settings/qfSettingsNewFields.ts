// @ai-generated
import {DEFAULT_WBW_TRANSLATION_ID} from '@/services/wbw/wbwEditions';
import {
  DEFAULT_SHOW_COMMUNITY_REFLECTIONS,
  RECITATION_PRACTICE_DEFAULTS,
} from '@/store/mushafSettingsStore';
import {REMINDER_DEFAULTS} from '@/store/remindersStore';
import type {SettingsDocumentKey} from './bayaanSettingsApiClient';
import type {SettingsChange} from './qfSettingsMerge';
import type {SettingsDocuments} from './qfSettingsSnapshot';

/**
 * Fields a later version added to an existing synced document's allowlist
 * (qfSettingsSnapshot.ts), with their store defaults. A baseline saved by an
 * older version lacks them, so the sync coordinator needs these rules to
 * tell an untouched default from a real choice. Register every new field on
 * an existing document here (see "Adding or changing synced data" in
 * docs/architecture/sync-registry.md).
 */
export const NEWLY_SYNCED_DEFAULTS: Partial<
  Record<SettingsDocumentKey, Readonly<Record<string, unknown>>>
> = {
  mushaf: {
    showCommunityReflections: DEFAULT_SHOW_COMMUNITY_REFLECTIONS,
    ...RECITATION_PRACTICE_DEFAULTS,
    wbwTranslationId: DEFAULT_WBW_TRANSLATION_ID,
  },
  // A whole document added later: an account synced before it has no
  // baseline for it, and untouched defaults must not overwrite the choices
  // another device already uploaded.
  reminders: REMINDER_DEFAULTS,
};

/**
 * A newly synced field the baseline lacks, still at its default, is not a
 * change: the pull applies the account's value, if any. A non-default device
 * value uploads, so on upgrade it wins over the account's value. That is
 * acceptable for these settings.
 */
// Accepted: switching one back to its default before the first pull (only
// offline, on upgrade) is replaced by the account's value.
export function isUntouchedNewField(
  key: SettingsDocumentKey,
  baseline: Record<string, unknown>,
  change: SettingsChange,
): boolean {
  const defaults = NEWLY_SYNCED_DEFAULTS[key];
  const field = change.path[0];
  return (
    defaults !== undefined &&
    change.path.length === 1 &&
    Object.hasOwn(defaults, field) &&
    !Object.hasOwn(baseline, field) &&
    !change.remove &&
    change.value === defaults[field]
  );
}

/**
 * A whole field the baseline has and this version doesn't capture: one an
 * earlier version synced and this one retired (showThemes, the thematic
 * highlighting switch). It is not a change. The account's value stays in the
 * document for the devices that still use it.
 */
export function isRetiredField(change: SettingsChange): boolean {
  return change.remove === true && change.path.length === 1;
}

/**
 * A baseline after a pull or upload, leaving out a newly synced field the
 * document lacks while the device holds a non-default value, so that value
 * is still a change and uploads.
 */
export function baselineWithoutUnsyncedNewFields(
  key: SettingsDocumentKey,
  baseline: Record<string, unknown>,
  synced: Record<string, unknown>,
): Record<string, unknown> {
  const defaults = NEWLY_SYNCED_DEFAULTS[key];
  if (!defaults) return baseline;
  const result = {...baseline};
  for (const [field, value] of Object.entries(defaults)) {
    if (!Object.hasOwn(synced, field) && result[field] !== value) {
      delete result[field];
    }
  }
  return result;
}

/**
 * Documents to restore when the shared stores switch to another account's
 * snapshot or the account-neutral baseline. Restoring applies only the fields
 * a document has, so a newly synced field it lacks gets its default: the
 * previous account's value must not stay in the stores, where it would read
 * as this account's choice and upload. Only the account that made a choice
 * keeps it on upgrade.
 */
export function withNewFieldDefaults(
  documents: Partial<SettingsDocuments>,
): Partial<SettingsDocuments> {
  const result = {...documents};
  for (const [key, defaults] of Object.entries(NEWLY_SYNCED_DEFAULTS) as [
    SettingsDocumentKey,
    Readonly<Record<string, unknown>>,
  ][]) {
    const document = result[key];
    if (document) result[key] = {...defaults, ...document};
  }
  return result;
}
