// @ai-generated
import {buildWbwLanguagePicker} from '../wbwLanguagePicker';
import type {OfferedContent} from '@/services/content/contentSync';

const offer = (
  id: string,
  language: string,
  name = `${language} wbw translation`,
  bytes = 2_000_000,
): OfferedContent => ({
  key: `qf:word_by_word_translations:${id}`,
  id,
  meta: {name, language},
  bytes,
});

const OFFERED = [
  offer('59', 'english', 'English wbw translation', 900_000),
  offer('104', 'urdu'),
  offer('100', 'indonesian'),
  offer('1008', 'divehi'), // the backend normalizes QF's "divehi, dhivehi, maldivian" @ai
];

function build(input: {
  offered?: OfferedContent[] | null;
  installed?: string[];
  selectedId?: string;
  uiLanguage?: 'en' | 'ar';
}) {
  return buildWbwLanguagePicker({
    offered: input.offered === undefined ? OFFERED : input.offered,
    installed: (input.installed ?? []).map(id => ({
      id,
      name: `Edition ${id}`,
      language: id === '104' ? 'Urdu' : 'Albanian',
    })),
    selectedId: input.selectedId ?? '59',
    uiLanguage: input.uiLanguage ?? 'en',
    formatSize: bytes => `${bytes / 1_000_000} MB`,
  });
}

describe('buildWbwLanguagePicker', () => {
  it('lists the bundled English first, then the offered languages by name', () => {
    const picker = build({});
    expect(picker.rows.map(row => [row.id, row.title])).toEqual([
      ['59', 'English'],
      ['1008', 'Dhivehi'],
      ['100', 'Indonesian'],
      ['104', 'Urdu'],
    ]);
    expect(picker.activeId).toBe('59');
    expect(picker.activeTitle).toBe('English');
  });

  it('the bundled English needs no download; others show their size until installed', () => {
    const rows = build({installed: ['104']}).rows;
    expect(rows.find(row => row.id === '59')).toMatchObject({
      isAvailable: true,
      subtitle: null,
    });
    expect(rows.find(row => row.id === '104')).toMatchObject({
      isAvailable: true,
      subtitle: null,
    });
    expect(rows.find(row => row.id === '100')).toMatchObject({
      isAvailable: false,
      subtitle: '2 MB',
    });
  });

  it('shows English until the chosen edition is on the device', () => {
    expect(build({selectedId: '104'}).activeId).toBe('59');
    const picker = build({selectedId: '104', installed: ['104']});
    expect(picker.activeId).toBe('104');
    expect(picker.activeTitle).toBe('Urdu');
  });

  it('names two editions of one language apart', () => {
    const rows = build({
      offered: [offer('104', 'urdu', 'Urdu A'), offer('105', 'urdu', 'Urdu B')],
    }).rows;
    expect(
      rows.filter(row => row.title === 'Urdu').map(row => row.subtitle),
    ).toEqual(['Urdu A · 2 MB', 'Urdu B · 2 MB']);
  });

  it('without a manifest lists only the bundled English', () => {
    expect(build({offered: null}).rows.map(row => row.id)).toEqual(['59']);
  });

  it('knows an installed edition without a manifest, so label and reader agree', () => {
    const picker = build({
      offered: null,
      selectedId: '104',
      installed: ['104'],
    });
    expect(picker.activeId).toBe('104');
    expect(picker.activeTitle).toBe('Urdu');
    expect(picker.rows.map(row => [row.id, row.title])).toEqual([
      ['59', 'English'],
      ['104', 'Urdu'],
    ]);
  });

  it('shows an installed edition the stale manifest no longer offers', () => {
    const picker = build({selectedId: '1011', installed: ['1011']});
    expect(picker.activeId).toBe('1011');
    expect(picker.activeTitle).toBe('Albanian');
  });

  it('names languages in the UI language', () => {
    const picker = build({uiLanguage: 'ar'});
    expect(picker.activeTitle).not.toBe('English');
    expect(picker.rows).toHaveLength(4);
  });
});
