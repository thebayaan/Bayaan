// @ai-generated
/**
 * Quran Foundation share events shared by the link shares (utils/shareUtils)
 * and the verse sheet's image and text shares. Sent through qfAction, so a
 * screen that shares loads no analytics client until it sends.
 */
import {Platform, Share} from 'react-native';
import {qfAction} from './qfAction';
import type {QfEventProps} from './qfEventCatalog';

export type QfShare = QfEventProps['share_clicked'];

/** The share sheet's result. */
type ShareAction = Awaited<ReturnType<typeof Share.share>>;

/**
 * The outcome of a share sheet. Android always reports sharedAction once its
 * sheet closes, whatever the person chose; only iOS reports a dismissal.
 */
export function trackShareOutcome(qfShare: QfShare, result: ShareAction): void {
  if (Platform.OS === 'android') return;
  if (result.action === Share.dismissedAction) {
    qfAction('share_dismissed', qfShare);
  } else if (result.action === Share.sharedAction) {
    qfAction('share', {
      ...qfShare,
      ...(result.activityType ? {method: result.activityType} : {}),
    });
  }
}

/** A verse shared as an image or as text from the verse sheet. */
export function trackVerseShareClicked(
  verseKey: string,
  format: 'image' | 'text',
): QfShare {
  const qfShare: QfShare = {content_type: 'verse', item_id: verseKey, format};
  qfAction('share_clicked', qfShare);
  return qfShare;
}
