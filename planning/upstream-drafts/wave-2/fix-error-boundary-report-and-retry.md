<!-- PR title: fix: report a root render crash and let the user retry -->
<!-- Branch: fix/error-boundary-report-and-retry, base: develop -->

## Summary

A render crash below the root `ErrorBoundary` never reaches Sentry, and the user sees one unstyled line of text with no way out but a force quit. This PR reports the crash, flushes the report, and shows a readable screen with "Try again".

## The bug

- `components/ErrorBoundary.tsx:25-27`: `componentDidCatch` only calls `console.error`. The boundary catches the error, so the global handler never sees it, and `console.error` is not a Sentry event. Sentry is set up in `app/_layout.tsx:123`, but it never hears about these crashes.
- `ErrorBoundary.tsx:29-36`: the fallback is a bare `<View><Text>` with no style, under the status bar, and no action.

## The fix

- `componentDidCatch` calls `Sentry.captureException(error, {tags: {scope: 'error-boundary'}, contexts: {react: {componentStack}}})`, then `Sentry.flush()`. The user's next action on this screen is often a force quit, so the flush keeps the report from racing the kill. When Sentry is not initialised (analytics off, or no DSN), both calls do nothing.
- The screen shows `common:status.error` as the title, a message with `{{appName}}` from `branding`, and a "Try again" button (`common:actions.tryAgain`). It has a top inset, and its colours follow the system scheme (the same two background colours that `app/_layout.tsx` gives `SystemUI`). It uses no theme, safe-area or icon provider, because one of them may be what failed.
- "Try again" re-renders the children. A render throw is usually deterministic, so after two failed retries the button goes and the message asks the user to restart the app. The budget is per incident: it resets once the children render without a throw.
- Text: `home:errorBoundary.message` gets new wording with `{{appName}}`, and `home:errorBoundary.repeat` is new, in English and Arabic. Each string has an English fallback in code, in case the i18n layer is what failed.

## Tests

New `components/__tests__/ErrorBoundary.test.tsx`, 7 tests. 6 fail on `develop`: the Sentry report with its tag and component stack, the flush, the message with the app name, recovery on retry, no retry after two attempts, and the budget reset after a recovery. The seventh (children render when nothing throws) passes on both.

## Verification

- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`): no errors
- Jest: the new suite and `i18n/__tests__/locales.test.ts` (key parity and placeholders in Arabic): 63 tests pass. I did not run the full suite.
- `npm run i18n:check` steps (`i18next-cli extract --ci --dry-run`, `i18next-cli lint`): clean
- `prettier --check` (3.8.1): clean on all four files. ESLint: clean.
- No Bayaan build and no device run. A downstream fork ships a version of this boundary (report, flush, retry budget) with its own wording.

Please check the Arabic strings; I based them on the existing Arabic style in `home.json`.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written blocks are marked with `// @ai`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
