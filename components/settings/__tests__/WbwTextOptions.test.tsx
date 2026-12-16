// @ai-generated
/**
 * The word-by-word text rows of Mushaf settings and their meanings language
 * picker: hidden while only the bundled English exists; an edition on the
 * device is chosen at once, another downloads first, and a failed download
 * keeps the choice.
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';
import {StyleSheet, Text} from 'react-native';

const mockInstallContent = jest.fn<Promise<void>, [string]>();
jest.mock('@/services/content/contentSync', () => ({
  getOfferedContent: jest.fn(async () => null),
  installContent: (key: string) => mockInstallContent(key),
  isEngineManagingWordByWord: () => true,
}));
const mockEditions: Array<{key: string; name: string; language: string}> = [];
jest.mock('@/services/wbw/WbwContentDbService', () => ({
  wbwContentDbService: {getEditions: async () => mockEditions},
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/services/wbw/WBWDataService', () => ({
  wbwDataService: {reloadSynced: async () => undefined},
}));

import {WbwTextOptions} from '../WbwTextOptions';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useWbwEditionStore} from '@/store/wbwEditionStore';
import {wordByWordDataChanged} from '@/services/wbw/wbwEditionController';
import type {Theme} from '@/utils/themeUtils';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

const styles = StyleSheet.create({
  settingRow: {},
  settingRowPressed: {},
  settingRowLabel: {},
  radioRow: {},
  radioRowPressed: {},
  radioRowDisabled: {},
  radioCircle: {},
  radioCircleSelected: {},
  radioCircleFill: {},
  radioTextContainer: {},
  divider: {},
  radioLabel: {},
  radioLabelSelected: {},
  radioDescription: {},
  accordionHeaderEyebrow: {},
  accordionHeaderTitle: {},
});
const theme = {colors: {text: '#111111'}} as unknown as Theme;

const offer = (id: string, language: string) => ({
  key: `qf:word_by_word_translations:${id}`,
  id,
  meta: {name: `${language} wbw translation`, language},
  bytes: 2_000_000,
});

let renderer: TestRenderer.ReactTestRenderer | null = null;

beforeEach(() => {
  mockInstallContent.mockReset();
  mockEditions.length = 0;
  useMushafSettingsStore.setState({wbwTranslationId: '59'});
  useWbwEditionStore.setState({
    offered: [
      offer('59', 'english'),
      offer('104', 'urdu'),
      offer('100', 'indonesian'),
    ],
    installed: [{id: '104', name: 'urdu wbw translation', language: 'Urdu'}],
    installingId: null,
    failedId: null,
    load: async () => undefined,
  });
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
});

function render(): TestRenderer.ReactTestInstance {
  act(() => {
    renderer = TestRenderer.create(
      <WbwTextOptions styles={styles} theme={theme} />,
    );
  });
  if (!renderer) throw new Error('nothing rendered');
  return renderer.root;
}

function texts(root: TestRenderer.ReactTestInstance): string[] {
  return root
    .findAll(n => (n.type as unknown) === Text)
    .flatMap(n =>
      [n.props.children]
        .flat(Infinity)
        .filter((c): c is string => typeof c === 'string'),
    );
}

const radios = (root: TestRenderer.ReactTestInstance) =>
  root.findAll(
    n =>
      n.props.accessibilityRole === 'radio' &&
      typeof n.props.onPress === 'function',
  );

async function press(node: TestRenderer.ReactTestInstance): Promise<void> {
  await act(async () => {
    node.props.onPress();
  });
}

function expand(root: TestRenderer.ReactTestInstance): Promise<void> {
  return press(
    root.find(
      n =>
        n.props.accessibilityRole === 'button' &&
        typeof n.props.onPress === 'function',
    ),
  );
}

const buttons = (root: TestRenderer.ReactTestInstance) =>
  root.findAll(
    n =>
      n.props.accessibilityRole === 'button' &&
      typeof n.props.onPress === 'function',
  );

it('is hidden while only the bundled English is offered or installed', () => {
  useWbwEditionStore.setState({offered: null, installed: []});
  const root = render();
  expect(buttons(root)).toHaveLength(0);
  expect(texts(root)).toContain('English Meanings');
});

it('names the meanings row after the edition shown', () => {
  useMushafSettingsStore.setState({wbwTranslationId: '104'});
  expect(texts(render()).join(' ')).toContain('Urdu');
});

it('lists the languages and chooses one on the device at once', async () => {
  const root = render();
  expect(texts(root)).toContain('English');
  await expand(root);
  expect(radios(root).map(row => texts(row)[0])).toEqual([
    'English',
    'Indonesian',
    'Urdu',
  ]);
  await press(radios(root)[2]);
  expect(useMushafSettingsStore.getState().wbwTranslationId).toBe('104');
  expect(mockInstallContent).not.toHaveBeenCalled();
});

it('downloads an edition first, then shows it', async () => {
  mockInstallContent.mockImplementation(async () => {
    mockEditions.push({
      key: 'qf:word_by_word_translations:100',
      name: 'indonesian wbw translation',
      language: 'Indonesian',
    });
  });
  const root = render();
  await expand(root);
  await press(radios(root)[1]);
  expect(mockInstallContent).toHaveBeenCalledWith(
    'qf:word_by_word_translations:100',
  );
  expect(useMushafSettingsStore.getState().wbwTranslationId).toBe('100');
  expect(
    useWbwEditionStore.getState().installed.map(edition => edition.id),
  ).toEqual(['100']);
});

it('relists the editions when content sync installs or withdraws one', async () => {
  const store = useWbwEditionStore;
  // The real load, as the app runs it.
  store.setState({load: store.getInitialState().load, installed: []});
  mockEditions.push({
    key: 'qf:word_by_word_translations:1011',
    name: 'albanian wbw translation',
    language: 'Albanian',
  });
  render();
  await act(async () => {
    wordByWordDataChanged(); // as the real service signals after an install
  });
  expect(store.getState().installed).toEqual([
    {id: '1011', name: 'albanian wbw translation', language: 'Albanian'},
  ]);
  mockEditions.length = 0;
  await act(async () => {
    wordByWordDataChanged(); // as the real service signals after an install
  });
  expect(store.getState().installed).toEqual([]);
});

it('a failed download keeps the choice and says so', async () => {
  mockInstallContent.mockRejectedValue(new Error('offline'));
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  const root = render();
  await expand(root);
  await press(radios(root)[1]);
  expect(useMushafSettingsStore.getState().wbwTranslationId).toBe('59');
  expect(texts(root).join(' ')).toContain("Couldn't download Indonesian");
});
