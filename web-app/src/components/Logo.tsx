interface LogoProps {
  size?: number;
  withWordmark?: boolean;
  className?: string;
}

export function Logo({ size = 38, withWordmark = true, className = '' }: LogoProps) {
  return (
    <span className={`inline-flex items-center gap-2.5 select-none ${className}`}>
      <span
        className="relative inline-flex items-center justify-center shrink-0 rounded-full"
        style={{ width: size, height: size }}
      >
        <img
          src="/revolvix-planet.png"
          alt="REVOLVIX"
          width={size}
          height={size}
          className="w-full h-full object-contain pointer-events-none"
          style={{
            // Transparent cutout PNG blended naturally with subtle soft shadow—
            // zero separated square background on dark, glass, or cream themes.
            filter: 'drop-shadow(0 2px 6px rgba(0, 0, 0, 0.35))',
          }}
        />
      </span>
      {withWordmark && (
        <span
          className="font-extrabold tracking-[0.22em] text-base leading-none"
          style={{ color: 'var(--rx-text)' }}
        >
          REVOLVIX
        </span>
      )}
    </span>
  );
}
