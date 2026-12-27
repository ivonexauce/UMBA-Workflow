import { DEFAULT_BRAND_LOGOS } from '@activepieces/shared';

/**
 * Central brand definition for UMBA Workflow.
 *
 * The upstream Community Edition server seeds its `THEME` flag with
 * Activepieces branding. We keep the server image unmodified and normalise
 * those upstream defaults in the browser instead, while preserving any custom
 * branding an administrator explicitly configures.
 */
export const BRAND = {
  productName: 'UMBA Workflow',
  companyName: 'UMBA Consulting Engineers',
  companyUrl: 'https://umbaconsulting.com',
  privacyUrl: 'https://umbaconsulting.com/privacy',
  termsUrl: 'https://umbaconsulting.com/terms',
  repoUrl: 'https://github.com/ivonexauce/UMBA-Workflow',
  // The rebrand lives on the feature branch until it is merged into main.
  docsUrl:
    'https://github.com/ivonexauce/UMBA-Workflow/tree/feature/umba-workflow-rebrand/docs',
  issuesUrl: 'https://github.com/ivonexauce/UMBA-Workflow/issues',
  upstreamUrl: 'https://github.com/activepieces/activepieces',
  colors: {
    purple: '#8142E3',
    ink: '#020618',
    white: '#FFFFFF',
    darkAccent: '#B99AFF',
  },
  logos: {
    light: '/logo.svg',
    dark: '/logo-dark.svg',
    fullLight: '/logo-full.svg',
    fullDark: '/logo-full-dark.svg',
    favicon: '/favicon.ico',
    touchIcon: '/logo-192.png',
  },
} as const;

/** Default accent colour shipped by the upstream Activepieces theme flag. */
const UPSTREAM_PRIMARY_COLORS = new Set(['#6e41e2', '#6e41e2ff']);

const UPSTREAM_WEBSITE_NAMES = new Set(['activepieces']);

export type ResolvedTheme = 'light' | 'dark';

export type WebsiteBrandTheme = {
  websiteName: string;
  logos: {
    fullLogoUrl: string;
    favIconUrl: string;
    logoIconUrl: string;
  };
  colors: {
    primary: {
      default: string;
      dark: string;
      light: string;
      medium: string;
    };
    [key: string]: unknown;
  };
  statusColors?: unknown;
};

/**
 * True when the URL points at Activepieces-hosted infrastructure (their CDN or
 * marketing site) or is empty. Custom URLs (e.g. an S3 bucket configured by a
 * platform admin) are left untouched.
 */
export function isUpstreamBrandUrl(url: string | null | undefined): boolean {
  if (!url) {
    return true;
  }
  if (
    url === DEFAULT_BRAND_LOGOS.fullLogoUrl ||
    url === DEFAULT_BRAND_LOGOS.favIconUrl ||
    url === DEFAULT_BRAND_LOGOS.logoIconUrl
  ) {
    return true;
  }
  return /^(https?:)?\/\/([a-z0-9-]+\.)*activepieces\.com(\/|$)/i.test(url);
}

/** Our own shipped brand assets (as opposed to admin-uploaded logos). */
export function isUmbaBrandAsset(url: string | null | undefined): boolean {
  if (!url) {
    return false;
  }
  return (
    url === BRAND.logos.light ||
    url === BRAND.logos.dark ||
    url === BRAND.logos.fullLight ||
    url === BRAND.logos.fullDark ||
    url === BRAND.logos.favicon ||
    url === BRAND.logos.touchIcon ||
    url.startsWith('/logo') ||
    url.startsWith('/favicon')
  );
}

/**
 * Returns the light-surface variant of a shipped UMBA logo. Used on plates and
 * cards that are always light, even while the application is in dark mode.
 */
export function lightSurfaceLogoSrc(src: string | null | undefined): string {
  if (src === BRAND.logos.dark || src === '/logo-dark.svg') {
    return BRAND.logos.light;
  }
  return src ?? BRAND.logos.light;
}

/**
 * Maps the raw upstream `THEME` flag into UMBA Workflow branding.
 * - Upstream "Activepieces" names/logos/colours are replaced.
 * - Admin-customised names, logos and colours are preserved.
 * - The icon follows the resolved app theme: light SVG on light surfaces,
 *   dark SVG on dark surfaces.
 */
export function normalizeWebsiteBranding(
  rawTheme: WebsiteBrandTheme,
  resolvedTheme: ResolvedTheme,
): WebsiteBrandTheme {
  const rawName = rawTheme.websiteName?.trim();
  const isUpstreamName =
    !rawName || UPSTREAM_WEBSITE_NAMES.has(rawName.toLowerCase());

  const rawPrimary = rawTheme.colors?.primary?.default?.trim() ?? '';
  const isUpstreamPrimary = UPSTREAM_PRIMARY_COLORS.has(
    rawPrimary.toLowerCase(),
  );

  return {
    ...rawTheme,
    websiteName: isUpstreamName ? BRAND.productName : rawName,
    logos: {
      fullLogoUrl: isUpstreamBrandUrl(rawTheme.logos?.fullLogoUrl)
        ? resolvedTheme === 'dark'
          ? BRAND.logos.fullDark
          : BRAND.logos.fullLight
        : rawTheme.logos.fullLogoUrl,
      favIconUrl: isUpstreamBrandUrl(rawTheme.logos?.favIconUrl)
        ? BRAND.logos.favicon
        : rawTheme.logos.favIconUrl,
      logoIconUrl: isUpstreamBrandUrl(rawTheme.logos?.logoIconUrl)
        ? resolvedTheme === 'dark'
          ? BRAND.logos.dark
          : BRAND.logos.light
        : rawTheme.logos.logoIconUrl,
    },
    colors: {
      ...rawTheme.colors,
      primary: {
        ...rawTheme.colors.primary,
        default: isUpstreamPrimary ? BRAND.colors.purple : rawPrimary,
      },
    },
  };
}
