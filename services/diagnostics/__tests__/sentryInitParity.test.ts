// @ai TECH_DEBT #370: the car root (initSentryForCarRoot) must send every
// option of upstream's phone `Sentry.init({...})` block in app/_layout.tsx.
// The phone block spreads `...qariahSentryOptions()` last; a key that upstream
// adds above that spread reaches the phone process only. This test parses the
// phone block with the TypeScript API, so a new upstream key fails it.

import * as fs from 'fs';
import * as path from 'path';
import * as ts from 'typescript';

let mockClient: object | undefined;
const mockInit = jest.fn((_options: unknown) => {
  mockClient = {};
});
jest.mock('@sentry/react-native', () => ({
  init: (options: unknown) => mockInit(options),
  getClient: () => mockClient,
  setTag: jest.fn(),
  setContext: jest.fn(),
  setUser: jest.fn(),
  addBreadcrumb: jest.fn(),
  mobileReplayIntegration: jest.fn(() => ({})),
  hermesProfilingIntegration: jest.fn(() => ({})),
}));

jest.mock('@/services/diagnostics/debugId', () => ({
  readVersionInfo: () => ({semanticVersion: '3.2.5', buildNumber: 4600}),
  getDebugId: () => 'debug-id',
  DEBUG_ID_UNKNOWN: 'unknown',
}));
// qariahSentryOptions() runs for real (its keys count); its native-backed
// imports are stubs.
jest.mock('@/services/diagnostics/diagnostics', () => ({
  enableDiagnostics: jest.fn(),
  DIAGNOSTIC_BUILD_FLAG: false,
  SENTRY_REPLAY_ENABLED: false,
}));
jest.mock('@/services/diagnostics/memoryWatch', () => ({
  startMemoryWatch: jest.fn(),
}));
jest.mock('@/services/diagnostics/sentryEventBudget', () => ({
  applyPerProcessEventBudget: (e: unknown) => e,
}));

import {initSentryForCarRoot} from '../sentryInit';
import {qariahSentryOptions} from '../qariahSentryOptions';

const LAYOUT = path.join(__dirname, '..', '..', '..', 'app', '_layout.tsx');

interface PhoneInitKeys {
  /** The keys before `...qariahSentryOptions()`. */
  keys: string[];
  /** True when the block spreads `qariahSentryOptions()`. */
  hasQariahSpread: boolean;
}

function propertyName(name: ts.PropertyName): string {
  if (
    ts.isIdentifier(name) ||
    ts.isStringLiteral(name) ||
    ts.isNumericLiteral(name)
  ) {
    return name.text;
  }
  return name.getText();
}

/** Lists the keys of each `Sentry.init({...})` object literal in `source`. */
function phoneSentryInitKeys(source: string): PhoneInitKeys[] {
  const file = ts.createSourceFile(
    'layout.tsx',
    source,
    ts.ScriptTarget.Latest,
    true,
    ts.ScriptKind.TSX,
  );
  const found: PhoneInitKeys[] = [];
  const visit = (node: ts.Node): void => {
    if (
      ts.isCallExpression(node) &&
      ts.isPropertyAccessExpression(node.expression) &&
      node.expression.getText() === 'Sentry.init' &&
      node.arguments.length > 0 &&
      ts.isObjectLiteralExpression(node.arguments[0])
    ) {
      const keys: string[] = [];
      let hasQariahSpread = false;
      for (const prop of node.arguments[0].properties) {
        if (ts.isSpreadAssignment(prop)) {
          if (
            /^qariahSentryOptions\s*\(\s*\)$/.test(prop.expression.getText())
          ) {
            hasQariahSpread = true;
            break;
          }
          continue;
        }
        if (prop.name) keys.push(propertyName(prop.name));
      }
      found.push({keys, hasQariahSpread});
    }
    ts.forEachChild(node, visit);
  };
  visit(file);
  return found;
}

/** The phone keys that neither the car init call nor qariahSentryOptions() sets. */
function missingCarKeys(
  phoneKeys: string[],
  carOptions: Record<string, unknown>,
  qariahOptions: Record<string, unknown>,
): string[] {
  return phoneKeys.filter(k => !(k in carOptions) && !(k in qariahOptions));
}

function carInitOptions(): Record<string, unknown> {
  mockClient = undefined;
  mockInit.mockClear();
  initSentryForCarRoot();
  expect(mockInit).toHaveBeenCalledTimes(1);
  return mockInit.mock.calls[0][0] as Record<string, unknown>;
}

describe('Sentry init parity: phone root and car root (TECH_DEBT #370)', () => {
  const saved = process.env.EXPO_PUBLIC_ANALYTICS_ENABLED;
  beforeEach(() => {
    delete process.env.EXPO_PUBLIC_ANALYTICS_ENABLED;
  });
  afterAll(() => {
    if (saved === undefined) delete process.env.EXPO_PUBLIC_ANALYTICS_ENABLED;
    else process.env.EXPO_PUBLIC_ANALYTICS_ENABLED = saved;
  });

  it('finds exactly one Sentry.init block in app/_layout.tsx, with the Qariah spread', () => {
    const blocks = phoneSentryInitKeys(fs.readFileSync(LAYOUT, 'utf8'));
    expect(blocks).toHaveLength(1);
    expect(blocks[0].hasQariahSpread).toBe(true);
    expect(blocks[0].keys.length).toBeGreaterThan(0);
  });

  it('the car root sends every option of the phone block', () => {
    const [{keys}] = phoneSentryInitKeys(fs.readFileSync(LAYOUT, 'utf8'));
    const missing = missingCarKeys(
      keys,
      carInitOptions(),
      qariahSentryOptions() as Record<string, unknown>,
    );
    expect(missing).toEqual([]);
  });

  it('fails when upstream adds a new key to the phone block', () => {
    const source = fs
      .readFileSync(LAYOUT, 'utf8')
      .replace(
        'enableAutoSessionTracking: true,',
        'enableAutoSessionTracking: true,\n    attachScreenshot: true,',
      );
    const [{keys}] = phoneSentryInitKeys(source);
    expect(keys).toContain('attachScreenshot');
    expect(
      missingCarKeys(
        keys,
        carInitOptions(),
        qariahSentryOptions() as Record<string, unknown>,
      ),
    ).toEqual(['attachScreenshot']);
  });
});
