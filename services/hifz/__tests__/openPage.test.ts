// @ai-generated
import {endMemoryVisit, openPageFromMemory} from '../openPage';
import {useHifzStore} from '@/store/hifzStore';

const mockSettings = {
  state: {rewayah: 'hafs', recitationHideText: false, viewMode: 'list'},
};
jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: {
    getState: () => mockSettings.state,
    setState: (patch: object) => Object.assign(mockSettings.state, patch),
  },
}));
const mockToast = jest.fn();
jest.mock('@/utils/toastUtils', () => ({
  showToast: (...args: unknown[]) => mockToast(...args),
}));
jest.mock('../quranIndex', () => ({
  quranIndex: () => ({ayatOn: () => [{surah: 2, ayah: 6}]}),
}));

const router = {push: jest.fn()};
const open = (from?: {surah: number; ayah: number}) =>
  openPageFromMemory(router as never, 3, from);

beforeEach(() => {
  jest.clearAllMocks();
  useHifzStore.setState({memoryVisit: null});
  mockSettings.state = {
    rewayah: 'hafs',
    recitationHideText: false,
    viewMode: 'list',
  };
});

describe('reciting a page from memory', () => {
  it('hides the text on the page view for this visit only', () => {
    open();
    // A second open before the Mushaf closes keeps what was there first.
    open();
    expect(mockSettings.state).toMatchObject({
      recitationHideText: true,
      viewMode: 'mushaf',
    });
    endMemoryVisit();
    expect(mockSettings.state).toMatchObject({
      recitationHideText: false,
      viewMode: 'list',
    });
  });

  it('leaves the settings alone when nothing was opened from memory', () => {
    mockSettings.state.recitationHideText = true;
    endMemoryVisit();
    expect(mockSettings.state.recitationHideText).toBe(true);
  });

  it('names the verse, so another page edition opens the right page', () => {
    open();
    expect(router.push).toHaveBeenLastCalledWith({
      pathname: '/mushaf',
      params: {page: '3', surah: '2', ayah: '6'},
    });
    open({surah: 2, ayah: 10});
    expect(router.push).toHaveBeenLastCalledWith({
      pathname: '/mushaf',
      params: {page: '3', surah: '2', ayah: '10'},
    });
  });

  it('over another rewayah, opens the page and says it cannot follow', () => {
    mockSettings.state.rewayah = 'warsh';
    open();
    expect(mockToast).toHaveBeenCalledTimes(1);
    expect(mockSettings.state.recitationHideText).toBe(false);
    expect(router.push).toHaveBeenCalledTimes(1);
  });
});
