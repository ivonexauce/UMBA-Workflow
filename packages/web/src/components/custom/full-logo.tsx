import { t } from 'i18next';

import { flagsHooks } from '@/hooks/flags-hooks';
import { cn } from '@/lib/utils';

const FullLogo = ({ className }: { className?: string }) => {
  const branding = flagsHooks.useWebsiteBranding();
  const logoUrl = branding?.logos?.fullLogoUrl;

  return (
    <div className={cn('flex h-[60px] items-center', className)}>
      {logoUrl && (
        <img
          className="h-full w-auto max-w-full object-contain"
          src={logoUrl}
          alt={branding.websiteName || t('logo')}
        />
      )}
    </div>
  );
};
FullLogo.displayName = 'FullLogo';
export { FullLogo };
