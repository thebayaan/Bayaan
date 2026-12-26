// @ai-generated
jest.mock('@/services/analytics/qf/qfAction', () => ({
  ...jest.requireActual('@/services/analytics/qf/qfAction'),
  qfAction: jest.fn(),
}));
jest.mock('@/utils/mushafAudioUtils', () => ({
  findReciterForRewayat: (id: string) =>
    id === 'rw-1' ? {reciter: {id: 'reciter-1'}} : undefined,
}));
jest.mock('@/services/analytics/qf/qfListening', () => ({
  formatPlaybackSpeed: (rate: number) => rate.toFixed(2),
}));

import {qfAction} from '@/services/analytics/qf/qfAction';
import {
  mushafAudioAction,
  mushafReciterSelected,
  mushafRepeatSet,
  mushafSpeedChanged,
} from '../mushafActions';

const sent = () =>
  (qfAction as jest.Mock).mock.calls.map(([name, props]) => ({name, props}));

beforeEach(() => (qfAction as jest.Mock).mockClear());

const NOW = {
  surah_number: 36,
  recitation_id: 'reciter-1',
  rewayah_id: 'rw-1',
  ayah_key: '36:4',
};

describe('mushaf audio bar actions', () => {
  it('sends an action with the recitation and verse now', () => {
    mushafAudioAction('mushaf_audio_ayah_skipped', {direction: 'next'}, NOW);
    expect(sent()).toEqual([
      {name: 'mushaf_audio_ayah_skipped', props: {...NOW, direction: 'next'}},
    ]);
  });

  it('sends nothing without a recitation', () => {
    mushafAudioAction('mushaf_audio_paused', {}, null);
    mushafReciterSelected('unknown');
    mushafRepeatSet('unknown', '36:1', '36:5', 2, 1);
    expect(sent()).toEqual([]);
  });

  it('sends a repeat range with Hafs keys', () => {
    mushafRepeatSet('rw-1', '1:7:1', '2:5', 3, 0);
    expect(sent()).toEqual([
      {
        name: 'mushaf_audio_repeat_set',
        props: {
          surah_number: 1,
          recitation_id: 'reciter-1',
          rewayah_id: 'rw-1',
          ayah_key: '1:7',
          end_ayah_key: '2:5',
          verse_repeat_count: 3,
          range_repeat_count: 0,
        },
      },
    ]);
  });

  it('sends a speed change only when the speed changed', () => {
    mushafSpeedChanged(1, 1);
    mushafSpeedChanged(1, 1.25);
    expect(sent()).toEqual([
      {
        name: 'audio_speed_changed',
        props: {
          playback_speed: '1.25',
          previous_speed: '1.00',
          player: 'mushaf',
        },
      },
    ]);
  });
});
