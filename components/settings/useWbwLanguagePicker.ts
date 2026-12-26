// @ai-generated
import {useEffect, useMemo} from 'react';
import i18n from '@/i18n';
import {decimalSeparator} from '@/i18n/format';
import {currentLanguage} from '@/i18n/language';
import {useWbwDataVersion} from '@/services/wbw/wbwEditionController';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useWbwEditionStore} from '@/store/wbwEditionStore';
import {
  buildWbwLanguagePicker,
  type WbwLanguagePicker,
} from '@/store/wbwLanguagePicker';

// A download size in megabytes, as the downloads screens write it (without
// storageService, which loads native device modules).
function formatSize(bytes: number): string {
  const megabytes = Math.max(0.1, Math.round(bytes / 104_857.6) / 10);
  return i18n.t('content:units.mb', {
    value: String(megabytes).replace('.', decimalSeparator()),
  });
}

export interface WbwLanguagePickerState {
  picker: WbwLanguagePicker;
  // The edition being downloaded for the picker, if any.
  installingId: string | null;
  // The edition whose download failed last.
  failedId: string | null;
  choose: (id: string) => Promise<void>;
}

/**
 * The word-by-word meanings language picker model, built once for the
 * meanings row and the accordion. Loads what is offered and installed on
 * mount and whenever the word-by-word data changes (an edition installed,
 * removed or chosen), as the translations screen does.
 */
export function useWbwLanguagePicker(): WbwLanguagePickerState {
  const version = useWbwDataVersion();
  const selectedId = useMushafSettingsStore(s => s.wbwTranslationId);
  const {offered, installed, installingId, failedId, load, choose} =
    useWbwEditionStore();

  useEffect(() => {
    load().catch(() => undefined);
  }, [load, version]);

  const picker = useMemo(
    () =>
      buildWbwLanguagePicker({
        offered,
        installed,
        selectedId,
        uiLanguage: currentLanguage,
        formatSize,
      }),
    [offered, installed, selectedId],
  );
  return {picker, installingId, failedId, choose};
}
