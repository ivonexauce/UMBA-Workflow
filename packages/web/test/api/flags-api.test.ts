import { describe, expect, it, vi } from 'vitest';

vi.mock('@/lib/api', () => ({
  api: {
    get: vi.fn(),
  },
}));

import { normalizeFlags } from '@/api/flags-api';
import { BRAND } from '@/lib/brand';

describe('normalizeFlags', () => {
  it('replaces upstream Activepieces legal URLs with UMBA URLs', () => {
    const normalized = normalizeFlags({
      PRIVACY_POLICY_URL: 'https://www.activepieces.com/privacy',
      TERMS_OF_SERVICE_URL: 'https://www.activepieces.com/terms',
      OTHER_FLAG: 'unchanged',
    });

    expect(normalized.PRIVACY_POLICY_URL).toBe(BRAND.privacyUrl);
    expect(normalized.TERMS_OF_SERVICE_URL).toBe(BRAND.termsUrl);
    expect(normalized.OTHER_FLAG).toBe('unchanged');
  });

  it('leaves custom legal URLs and missing flags untouched', () => {
    const normalized = normalizeFlags({
      PRIVACY_POLICY_URL: 'https://example.org/privacy',
      TERMS_OF_SERVICE_URL: 'https://example.org/terms',
    });

    expect(normalized.PRIVACY_POLICY_URL).toBe('https://example.org/privacy');
    expect(normalized.TERMS_OF_SERVICE_URL).toBe('https://example.org/terms');
  });

  it('does not add legal flags when the server omits them', () => {
    const normalized = normalizeFlags({ EDITION: 'ce' });

    expect(normalized).not.toHaveProperty('PRIVACY_POLICY_URL');
    expect(normalized).not.toHaveProperty('TERMS_OF_SERVICE_URL');
  });
});
