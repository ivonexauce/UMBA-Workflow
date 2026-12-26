import { ApFlagId, StatusColors } from '@activepieces/shared';
import { useSuspenseQuery } from '@tanstack/react-query';
import { useMemo, useSyncExternalStore } from 'react';

import {
  normalizeWebsiteBranding,
  ResolvedTheme,
  WebsiteBrandTheme,
} from '../lib/brand';

import { flagsApi, FlagsMap } from '../api/flags-api';

type WebsiteBrand = WebsiteBrandTheme & {
  colors: WebsiteBrandTheme['colors'] & {
    avatar: string;
    'blue-link': string;
    danger: string;
    selection: string;
    primary: {
      default: string;
      dark: string;
      light: string;
      medium: string;
    };
    warn: {
      default: string;
      light: string;
      dark: string;
    };
    success: {
      default: string;
      light: string;
    };
  };
  statusColors?: StatusColors;
};
const queryKey = ['flags'];

const subscribeToTheme = (onStoreChange: () => void) => {
  if (typeof MutationObserver === 'undefined') {
    return () => undefined;
  }
  const observer = new MutationObserver(onStoreChange);
  observer.observe(document.documentElement, {
    attributes: true,
    attributeFilter: ['data-theme'],
  });
  return () => observer.disconnect();
};

const getResolvedThemeSnapshot = (): ResolvedTheme =>
  typeof document !== 'undefined' &&
  document.documentElement.getAttribute('data-theme') === 'dark'
    ? 'dark'
    : 'light';

export const flagsHooks = {
  queryKey,
  useFlags: () => {
    return useSuspenseQuery<FlagsMap, Error>({
      queryKey,
      queryFn: flagsApi.getAll,
      staleTime: Infinity,
    });
  },
  useWebsiteBranding: (): WebsiteBrand => {
    const { data: theme } = flagsHooks.useFlag<WebsiteBrand>(ApFlagId.THEME);
    const resolvedTheme = useSyncExternalStore<ResolvedTheme>(
      subscribeToTheme,
      getResolvedThemeSnapshot,
      () => 'light',
    );
    return useMemo(
      () => normalizeWebsiteBranding(theme!, resolvedTheme) as WebsiteBrand,
      [theme, resolvedTheme],
    );
  },
  useFlag: <T>(flagId: ApFlagId) => {
    const data = useSuspenseQuery<FlagsMap, Error>({
      queryKey: ['flags'],
      queryFn: flagsApi.getAll,
      staleTime: Infinity,
    }).data?.[flagId] as T | null;
    return {
      data,
    };
  },
};
