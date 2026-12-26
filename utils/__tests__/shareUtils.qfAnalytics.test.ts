// @ai-generated
import {Platform, Share} from 'react-native';
import {shareUrl} from '../shareUtils';
import {shareItemId} from '@/services/analytics/qf/shareItemId';

const mockTrack = jest.fn();
jest.mock('@/services/analytics/qf', () => ({
  qfAnalytics: {track: (...args: unknown[]) => mockTrack(...args)},
}));
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {trackShareCreated: jest.fn()},
}));

const BASE = 'https://thebayaan.com';

beforeEach(() => mockTrack.mockClear());

describe('shareItemId', () => {
  it('names verses by ayah key and other items by their path', () => {
    expect(shareItemId(`${BASE}/quran/2/255?theme=light`)).toBe('2:255');
    expect(shareItemId(`${BASE}/quran/2`)).toBe('2');
    expect(shareItemId(`${BASE}/mushaf/12?theme=light`)).toBe('12');
    expect(shareItemId(`${BASE}/reciter/abc/2?t=30`)).toBe('abc/2');
    expect(shareItemId('not a url')).toBeUndefined();
  });
});

describe('shareUrl QF events', () => {
  it('only counts opening the Android sheet', async () => {
    Platform.OS = 'android';
    jest
      .spyOn(Share, 'share')
      .mockResolvedValue({action: Share.sharedAction, activityType: undefined});
    await shareUrl(`${BASE}/quran/2`, 'msg');
    expect(mockTrack.mock.calls).toEqual([
      ['share_clicked', {content_type: 'surah', item_id: '2'}],
    ]);
  });

  it('sends share_clicked then share with the iOS activity', async () => {
    Platform.OS = 'ios';
    jest.spyOn(Share, 'share').mockResolvedValue({
      action: Share.sharedAction,
      activityType: 'com.apple.UIKit.activity.CopyToPasteboard',
    });
    await shareUrl(`${BASE}/quran/2/255`, 'msg');
    expect(mockTrack.mock.calls).toEqual([
      ['share_clicked', {content_type: 'verse', item_id: '2:255'}],
      [
        'share',
        {
          content_type: 'verse',
          item_id: '2:255',
          method: 'com.apple.UIKit.activity.CopyToPasteboard',
        },
      ],
    ]);
  });

  it('sends share_dismissed when the sheet is dismissed', async () => {
    Platform.OS = 'ios';
    jest.spyOn(Share, 'share').mockResolvedValue({
      action: Share.dismissedAction,
      activityType: undefined,
    });
    await shareUrl(`${BASE}/mushaf/12`, 'msg');
    expect(mockTrack.mock.calls.map(([name]) => name)).toEqual([
      'share_clicked',
      'share_dismissed',
    ]);
  });
});
