import {Alert} from 'react-native';
import NetInfo from '@react-native-community/netinfo';
import i18n from '@/i18n';
import {formatNumber} from '@/i18n/format';

/** Downloads above 15 MB ask before using cellular data. */
export const CELLULAR_PROMPT_THRESHOLD_BYTES = 15 * 1024 * 1024;

/**
 * Checks whether the device is on a metered / cellular connection before a
 * large (>15 MB) recitation model download. Resolves `true` to proceed or
 * `false` if the user chooses to wait for Wi-Fi.
 */
export async function confirmDownloadIfCellular(
  bytes: number,
): Promise<boolean> {
  if (bytes <= CELLULAR_PROMPT_THRESHOLD_BYTES) return true;

  let expensive = false;
  try {
    const state = await NetInfo.fetch();
    const details = state.details as {isConnectionExpensive?: boolean} | null;
    expensive =
      state.type === 'cellular' || details?.isConnectionExpensive === true;
  } catch {
    return true;
  }

  if (!expensive) return true;

  const size = formatNumber(Math.max(1, Math.round(bytes / 1e6)));
  return new Promise<boolean>(resolve => {
    Alert.alert(
      i18n.t('settings:mushafSettings.recitation.cellularTitle'),
      i18n.t('settings:mushafSettings.recitation.cellularMessage', {size}),
      [
        {
          text: i18n.t('settings:mushafSettings.recitation.waitForWifi'),
          style: 'cancel',
          onPress: () => resolve(false),
        },
        {
          text: i18n.t('settings:mushafSettings.recitation.downloadAnyway'),
          onPress: () => resolve(true),
        },
      ],
      {
        cancelable: true,
        onDismiss: () => resolve(false),
      },
    );
  });
}
