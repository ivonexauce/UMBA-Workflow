import { useEffect } from 'react';

import { DefaultRoute } from '@/app/guards/default-route';
import { useEmbedding } from '@/components/providers/embed-provider';

import { LandingPage } from './landing-page';

/**
 * Public homepage. Embedded deployments (iframe SDK) keep the upstream
 * behaviour and go straight to the application default route.
 */
export function LandingRoute() {
  const { embedState } = useEmbedding();

  useEffect(() => {
    if (embedState.isEmbedded) {
      return;
    }
    document.title =
      'UMBA Workflow — Build and automate office workflows with a visual editor.';
  }, [embedState.isEmbedded]);

  if (embedState.isEmbedded) {
    return <DefaultRoute />;
  }

  return <LandingPage />;
}
