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

vi.mock('@/app/guards/default-route', () => ({
  DefaultRoute: () =>
    React.createElement('div', { 'data-testid': 'app-default-route' }),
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

  it('sends signed-in visitors to the application default route', () => {
    localStorage.setItem('token', 'test-session-token');
    try {
      render(
        React.createElement(MemoryRouter, null, React.createElement(LandingRoute)),
      );
      expect(screen.getByTestId('app-default-route')).not.toBeNull();
      expect(document.getElementById('top')).toBeNull();
    } finally {
      localStorage.removeItem('token');
    }
  });

  it('sets descriptive document title on public landing', () => {
    render(
      React.createElement(MemoryRouter, null, React.createElement(LandingRoute)),
    );
    expect(document.title).toBe('UMBA Workflow — Build and automate office workflows with a visual editor.');
  });

  it('links navigation anchors and CTAs to real in-page destinations', () => {
    const { container } = render(
      React.createElement(MemoryRouter, null, React.createElement(LandingRoute)),
    );

    expect(screen.getByTestId('landing-open-workflow').getAttribute('href')).toBe('/flows');
    expect(screen.getByTestId('landing-run-locally').getAttribute('href')).toBe('#run-locally');

    for (const link of screen.getAllByRole('link', { name: /Open Workflow/i })) {
      expect(link.getAttribute('href')).toBe('/flows');
    }

    for (const [label, id] of [
      ['Example', 'example'],
      ['Capabilities', 'capabilities'],
      ['Get started', 'get-started'],
    ] as const) {
      const links = screen.getAllByRole('link', { name: label });
      expect(links.length).toBeGreaterThan(0);
      for (const link of links) {
        expect(link.getAttribute('href')).toBe(`#${id}`);
      }
      expect(document.getElementById(id)).not.toBeNull();
    }

    expect(document.getElementById('run-locally')).not.toBeNull();
    expect(document.getElementById('main-content')).not.toBeNull();

    // The reimbursement workflow is clearly labelled as an illustrative example.
    expect(screen.getAllByText(/not a live demo/i).length).toBeGreaterThan(0);
    expect(container.textContent).toContain('docker compose up -d --build');
    expect(container.textContent).toContain('docker compose down -v');
  });

  it('links to the company, repository, upstream project and docs paths', () => {
    render(
      React.createElement(MemoryRouter, null, React.createElement(LandingRoute)),
    );

    const company = screen.getAllByRole('link', {
      name: BRAND.companyName,
    });
    expect(company.length).toBeGreaterThan(0);
    expect(company.some((link) => link.getAttribute('href') === BRAND.companyUrl)).toBe(true);

    const repo = screen.getAllByRole('link', {
      name: /GitHub repository/i,
    });
    expect(repo.length).toBeGreaterThan(0);
    expect(repo.some((link) => link.getAttribute('href') === BRAND.repoUrl)).toBe(true);

    const upstream = screen.getAllByRole('link', {
      name: /Built on Activepieces/i,
    });
    expect(upstream.length).toBeGreaterThan(0);
    expect(upstream[0]?.getAttribute('href')).toBe(BRAND.upstreamUrl);
  });
});
