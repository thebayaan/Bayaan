// @ai-generated
/**
 * The word-by-word meanings language picker in Mushaf settings: hidden while
 * only the bundled English exists; an edition on the device is chosen at
 * once, another downloads first, and a failed download keeps the choice.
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
const mockEditions: Array<{key: string}> = [];
jest.mock('@/services/wbw/WbwContentDbService', () => ({
  wbwContentDbService: {getEditions: async () => mockEditions},
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));

import {WbwLanguageAccordion} from '../WbwLanguageAccordion';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useWbwEditionStore} from '@/store/wbwEditionStore';
import type {Theme} from '@/utils/themeUtils';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

const styles = StyleSheet.create({
  settingRow: {},
  settingRowPressed: {},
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
    installedIds: new Set(['104']),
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
      <WbwLanguageAccordion styles={styles} theme={theme} />,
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

it('is hidden while only the bundled English is offered', () => {
  useWbwEditionStore.setState({offered: null});
  expect(render().children).toHaveLength(0);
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
    mockEditions.push({key: 'qf:word_by_word_translations:100'});
  });
  const root = render();
  await expand(root);
  await press(radios(root)[1]);
  expect(mockInstallContent).toHaveBeenCalledWith(
    'qf:word_by_word_translations:100',
  );
  expect(useMushafSettingsStore.getState().wbwTranslationId).toBe('100');
  expect(useWbwEditionStore.getState().installedIds.has('100')).toBe(true);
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
