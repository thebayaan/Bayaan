/**
 * @jest-environment node
 */
// @ai TECH_DEBT #405: the error screen shows "Reference <first 8 characters of
// the Sentry event id>", so a tester can quote the exact event. The node
// environment loads the CommonJS build of @sentry/react (see
// ErrorBoundary.test.tsx). The real Sentry.ErrorBoundary runs. The Sentry
// scope makes the event id and hands it to the fake client in the hint; the
// fake client records it.

import React from 'react';
import TestRenderer, {act, ReactTestRenderer} from 'react-test-renderer';
import branding from '@/config/branding';
import i18n from '@/i18n';
import arQariah from '@/i18n/locales/ar/qariah.json';
import enQariah from '@/i18n/locales/en/qariah.json';
import ErrorBoundary from '../ErrorBoundary';

jest.mock('@sentry/react-native', () => ({
  ErrorBoundary: jest.requireActual('@sentry/react').ErrorBoundary,
  flush: () => Promise.resolve(true),
}));

const {getCurrentScope} = jest.requireActual('@sentry/react');

const REFERENCE_ID = 'app-error-screen-reference';

function Boom(): React.ReactElement {
  throw new Error('kaboom');
}

function mount(): ReactTestRenderer {
  let renderer: ReactTestRenderer | undefined;
  act(() => {
    renderer = TestRenderer.create(
      <ErrorBoundary>
        <Boom />
      </ErrorBoundary>,
    );
  });
  return renderer as ReactTestRenderer;
}

function referenceText(renderer: ReactTestRenderer): string | undefined {
  const nodes = renderer.root.findAll(
    node => node.props.testID === REFERENCE_ID && typeof node.type === 'string',
  );
  if (nodes.length === 0) return undefined;
  const children = nodes[0].props.children;
  return Array.isArray(children) ? children.join('') : String(children);
}

/** The expected line, from the locale file (no Arabic typed by hand). */
function expected(template: string, id: string): string {
  return template.replace('{{id}}', id);
}

describe('ErrorBoundary reference line (TECH_DEBT #405)', () => {
  let eventId = '';
  const captureException = jest.fn(
    (_error: unknown, hint?: {event_id?: string}) => {
      eventId = hint?.event_id ?? '';
      return eventId;
    },
  );
  const saved = branding.errorScreenShowsReference;
  let consoleError: jest.SpyInstance;

  beforeEach(() => {
    captureException.mockClear();
    eventId = '';
    getCurrentScope().setClient({captureException});
    // React logs the caught error.
    consoleError = jest
      .spyOn(console, 'error')
      .mockImplementation(() => undefined);
  });

  afterEach(async () => {
    getCurrentScope().setClient(undefined);
    consoleError.mockRestore();
    branding.errorScreenShowsReference = saved;
    await i18n.changeLanguage('en');
  });

  it('shows "Reference" and the first 8 characters of the event id, in English', async () => {
    await i18n.changeLanguage('en');
    const renderer = mount();

    expect(captureException).toHaveBeenCalled();
    expect(eventId).toMatch(/^[0-9a-f]{32}$/);
    const line = referenceText(renderer);
    expect(line).toBe(
      expected(enQariah.errorBoundary.reference, eventId.slice(0, 8)),
    );
    expect(line).toMatch(/^Reference [0-9a-f]{8}$/);
  });

  it('shows the Arabic line with the same 8 characters', async () => {
    await i18n.changeLanguage('ar');
    const renderer = mount();

    const line = referenceText(renderer);
    expect(line).toBe(
      expected(arQariah.errorBoundary.reference, eventId.slice(0, 8)),
    );
    expect(line).toContain(eventId.slice(0, 8));
    expect(line).not.toContain(eventId.slice(0, 9));
  });

  it('makes the line selectable, so a tester can copy it', async () => {
    await i18n.changeLanguage('en');
    const renderer = mount();
    const [node] = renderer.root.findAll(
      n => n.props.testID === REFERENCE_ID && typeof n.type === 'string',
    );
    expect(node.props.selectable).toBe(true);
  });

  it("shows upstream's screen, with no reference line, when the seam is off", async () => {
    await i18n.changeLanguage('en');
    const withLine = JSON.stringify(mount().toJSON());

    branding.errorScreenShowsReference = false;
    const renderer = mount();

    expect(referenceText(renderer)).toBeUndefined();
    expect(JSON.stringify(renderer.toJSON())).not.toContain('Reference');
    expect(withLine).toContain('Reference');
    // Upstream's spacing under the message (24) comes back.
    const message = renderer.root.findAll(
      n =>
        typeof n.type === 'string' &&
        n.props.children ===
          i18n.t('home:errorBoundary.message', {appName: branding.appName}),
    );
    expect(message).toHaveLength(1);
    const style = Object.assign(
      {},
      ...(message[0].props.style as object[]).filter(Boolean),
    );
    expect(style.marginBottom).toBe(24);
  });
});
