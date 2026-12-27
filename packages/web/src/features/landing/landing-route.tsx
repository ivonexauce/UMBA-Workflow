import { useEffect } from 'react';

import { DefaultRoute } from '@/app/guards/default-route';
import { useEmbedding } from '@/components/providers/embed-provider';
import { authenticationSession } from '@/lib/authentication-session';

import { LandingPage } from './landing-page';

/**
 * Public homepage. Embedded deployments (iframe SDK) and signed-in users keep
 * the upstream application default route, so finishing sign-up or visiting the
 * root after login lands in the app rather than back on the marketing page.
 */
export function LandingRoute() {
  const { embedState } = useEmbedding();
  const hasSession = Boolean(authenticationSession.getToken());
  const showAppRoute = embedState.isEmbedded || hasSession;

  useEffect(() => {
    if (showAppRoute) {
      return;
    }
    document.title =
      'UMBA Workflow — Build and automate office workflows with a visual editor.';
  }, [showAppRoute]);

  if (showAppRoute) {
    return <DefaultRoute />;
  }

  return <LandingPage />;
}
