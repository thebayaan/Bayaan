// @ai-start
import React, {ReactNode, useCallback, useState} from 'react';
import * as Sentry from '@sentry/react-native';
import AppErrorScreen, {safeText} from '@/components/AppErrorScreen';
import branding from '@/config/branding';
import i18n from '@/i18n';

interface Props {
  children: ReactNode;
}

// Two retries, then stop offering one. The budget lasts for the session: a throw
// in a child's effect comes after the commit, so nothing can show that a retry
// worked. After two failed retries, a restart is the right advice for any later
// crash too.
const MAX_RETRIES = 2;

function flushReport() {
  // The user's next action on this screen is often a force quit. Flush so the
  // report does not race the kill. This runs a few times per process at most.
  Sentry.flush().catch(() => undefined);
}

// @ai Qariah (TECH_DEBT #405): "Reference <first 8 characters of the Sentry
// event id>", when the branding seam `errorScreenShowsReference` is on.
// Undefined (no line, upstream's screen) when the seam is off or Sentry gave
// no event id.
function referenceLine(eventId: string | undefined): string | undefined {
  if (branding.errorScreenShowsReference !== true || !eventId) return undefined;
  const id = eventId.slice(0, 8);
  return safeText(
    () => i18n.t('qariah:errorBoundary.reference', {id}),
    `Reference ${id}`,
  );
}

function ErrorBoundary({children}: Props) {
  const [retries, setRetries] = useState(0);

  const renderFallback = useCallback(
    (fallback: {resetError: () => void; eventId?: string}) =>
      retries < MAX_RETRIES ? (
        <AppErrorScreen
          message={safeText(
            () =>
              i18n.t('home:errorBoundary.message', {
                appName: branding.appName,
              }),
            'The app hit an unexpected error on this screen.',
          )}
          reference={referenceLine(fallback.eventId)} // @ai
          onRetry={() => {
            setRetries(count => count + 1);
            fallback.resetError();
          }}
        />
      ) : (
        <AppErrorScreen
          message={safeText(
            () =>
              i18n.t('home:errorBoundary.repeat', {
                appName: branding.appName,
              }),
            'The app keeps hitting errors. Close it fully and open it again.',
          )}
          reference={referenceLine(fallback.eventId)} // @ai
        />
      ),
    [retries],
  );

  return (
    <Sentry.ErrorBoundary
      fallback={renderFallback}
      beforeCapture={scope => scope.setTag('scope', 'error-boundary')}
      onError={flushReport}>
      {children}
    </Sentry.ErrorBoundary>
  );
}
// @ai-end

export default ErrorBoundary;
