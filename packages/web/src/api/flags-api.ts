import { BRAND, isUpstreamBrandUrl } from '@/lib/brand';
import { api } from '@/lib/api';

export type FlagsMap = Record<string, boolean | string | object | undefined>;

/**
 * The upstream CE server hardcodes Activepieces' own legal URLs in the flags
 * response. Replace only those upstream URLs; custom values are preserved.
 */
export function normalizeFlags(flags: FlagsMap): FlagsMap {
  return {
    ...flags,
    ...(typeof flags.PRIVACY_POLICY_URL === 'string' &&
    isUpstreamBrandUrl(flags.PRIVACY_POLICY_URL)
      ? { PRIVACY_POLICY_URL: BRAND.privacyUrl }
      : {}),
    ...(typeof flags.TERMS_OF_SERVICE_URL === 'string' &&
    isUpstreamBrandUrl(flags.TERMS_OF_SERVICE_URL)
      ? { TERMS_OF_SERVICE_URL: BRAND.termsUrl }
      : {}),
  };
}

export const flagsApi = {
  getAll() {
    return api.get<FlagsMap>(`/v1/flags`).then(normalizeFlags);
  },
};
