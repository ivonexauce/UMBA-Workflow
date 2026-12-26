/**
 * @vitest-environment jsdom
 */
import { describe, it, expect, vi } from 'vitest';
import { render, screen } from '@testing-library/react';
import React from 'react';

vi.mock('i18next', () => ({
  default: { language: 'en' },
  t: (key: string) => key,
}));

vi.mock(import('@activepieces/shared'), async (importOriginal) => {
  const actual = await importOriginal();
  return {
    ...actual,
    DEFAULT_BRAND_LOGOS: {
      fullLogoUrl: 'https://cdn.activepieces.com/brand/full-logo.png',
      favIconUrl: 'https://cdn.activepieces.com/brand/logo.svg',
      logoIconUrl: 'https://cdn.activepieces.com/brand/logo.svg',
    },
    brandColors: {
      ...actual.brandColors,
      defaultPrimaryColor: () => '#6e41e2',
    },
    t: (key: string) => key,
  };
});

vi.mock('@/components/providers/embed-provider', () => ({
  useEmbedding: () => ({
    embedState: { isEmbedded: false },
  }),
}));

import { normalizeWebsiteBranding, lightSurfaceLogoSrc, BRAND } from '@/lib/brand';
import { LandingRoute } from '@/features/landing/landing-route';
import { MemoryRouter } from 'react-router-dom';

describe('normalizeWebsiteBranding', () => {
  it('replaces upstream Activepieces theme with UMBA Workflow', () => {
    const raw = {
      websiteName: 'Activepieces',
      logos: {
        fullLogoUrl: 'https://cdn.activepieces.com/brand/full-logo.png',
        favIconUrl: 'https://cdn.activepieces.com/brand/logo.svg',
        logoIconUrl: 'https://cdn.activepieces.com/brand/logo.svg',
      },
      colors: {
        primary: { default: '#6e41e2', dark: '#5a31c4', light: '#a872ff', medium: '#8b5cf6' },
      },
    };

    const normalized = normalizeWebsiteBranding(raw as any, 'light');
    expect(normalized.websiteName).toBe('UMBA Workflow');
    expect(normalized.logos.logoIconUrl).toBe('/logo.svg');
    expect(normalized.logos.fullLogoUrl).toBe('/logo-full.svg');
    expect(normalized.colors.primary.default).toBe('#8142E3');
  });

  it('uses dark logos when resolved theme is dark', () => {
    const raw = {
      websiteName: 'Activepieces',
      logos: {
        fullLogoUrl: 'https://cdn.activepieces.com/brand/full-logo.png',
        favIconUrl: 'https://cdn.activepieces.com/brand/logo.svg',
        logoIconUrl: 'https://cdn.activepieces.com/brand/logo.svg',
      },
      colors: { primary: { default: '#6e41e2', dark: '#5a31c4', light: '#a872ff', medium: '#8b5cf6' } },
    };

    const normalized = normalizeWebsiteBranding(raw as any, 'dark');
    expect(normalized.logos.logoIconUrl).toBe('/logo-dark.svg');
    expect(normalized.logos.fullLogoUrl).toBe('/logo-full-dark.svg');
  });

  it('preserves admin-customised website name', () => {
    const raw = {
      websiteName: 'My Custom Platform',
      logos: {
        fullLogoUrl: 'https://custom-cdn.example.com/full.png',
        favIconUrl: 'https://custom-cdn.example.com/favicon.svg',
        logoIconUrl: 'https://custom-cdn.example.com/icon.svg',
      },
      colors: { primary: { default: '#111111', dark: '#000000', light: '#333333', medium: '#222222' } },
    };

    const normalized = normalizeWebsiteBranding(raw as any, 'light');
    expect(normalized.websiteName).toBe('My Custom Platform');
    expect(normalized.logos.fullLogoUrl).toBe('https://custom-cdn.example.com/full.png');
    expect(normalized.colors.primary.default).toBe('#111111');
  });

  it('treats empty theme as upstream and normalises it', () => {
    const normalized = normalizeWebsiteBranding(
      { websiteName: '', logos: {}, colors: { primary: { default: '#6e41e2', dark: '#5a31c4', light: '#a872ff', medium: '#8b5cf6' } } } as any,
      'light',
    );
    expect(normalized.websiteName).toBe('UMBA Workflow');
    expect(normalized.colors.primary.default).toBe('#8142E3');
  });

  it('lightSurfaceLogoSrc swaps dark mark to light', () => {
    expect(lightSurfaceLogoSrc(BRAND.logos.dark)).toBe('/logo.svg');
    expect(lightSurfaceLogoSrc('/logo-dark.svg')).toBe('/logo.svg');
    expect(lightSurfaceLogoSrc('/custom.png')).toBe('/custom.png');
    expect(lightSurfaceLogoSrc(null)).toBe('/logo.svg');
  });
});

describe('LandingRoute public vs embedded', () => {
  it('renders landing page when not embedded', async () => {
    render(
      React.createElement(MemoryRouter, null, React.createElement(LandingRoute)),
    );
    expect(document.getElementById('top')).not.toBeNull();
    expect(screen.getAllByText(/Build and automate office workflows with a visual editor\./).length).toBeGreaterThan(0);
    expect(screen.getAllByRole('link', { name: /Open Workflow/i }).length).toBeGreaterThan(0);
  });

  it('sets descriptive document title on public landing', () => {
    render(
      React.createElement(MemoryRouter, null, React.createElement(LandingRoute)),
    );
    expect(document.title).toBe('UMBA Workflow — Build and automate office workflows with a visual editor.');
  });
});
