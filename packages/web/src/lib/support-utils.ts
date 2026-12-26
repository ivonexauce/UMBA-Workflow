import { BRAND } from '@/lib/brand';

function supportHref({ subject }: { subject: string }): string {
  const url = new URL(`${BRAND.issuesUrl}/new`);
  url.searchParams.set('title', `[Support] ${subject}`);
  return url.toString();
}

export const supportUtils = { supportHref };
