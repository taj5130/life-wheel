// Small inline icons (stroke = currentColor).
const base = { width: 22, height: 22, viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', strokeWidth: 1.8, strokeLinecap: 'round' as const, strokeLinejoin: 'round' as const, 'aria-hidden': true };

export const IconWheel = () => (
  <svg {...base}>
    <circle cx="12" cy="12" r="9" />
    <path d="M12 12V3M12 12l7.8 4.5M12 12l-7.8 4.5" />
  </svg>
);
export const IconCheck = () => (
  <svg {...base}>
    <rect x="4" y="3.5" width="16" height="17" rx="3" />
    <path d="M8.5 12l2.5 2.5 4.5-5" />
  </svg>
);
export const IconHistory = () => (
  <svg {...base}>
    <path d="M3.5 12a8.5 8.5 0 1 0 2.6-6.1" />
    <path d="M3.5 4v4h4M12 7.5V12l3 2" />
  </svg>
);
export const IconAreas = () => (
  <svg {...base}>
    <path d="M5 5h6M5 12h6M5 19h6M14 5h5M14 12h5M14 19h5" />
  </svg>
);
export const IconData = () => (
  <svg {...base}>
    <ellipse cx="12" cy="6" rx="7.5" ry="2.8" />
    <path d="M4.5 6v12c0 1.5 3.4 2.8 7.5 2.8s7.5-1.3 7.5-2.8V6M4.5 12c0 1.5 3.4 2.8 7.5 2.8s7.5-1.3 7.5-2.8" />
  </svg>
);
export const IconChevron = ({ open }: { open: boolean }) => (
  <svg {...base} width={18} height={18} style={{ transform: open ? 'rotate(90deg)' : undefined, transition: 'transform .15s' }}>
    <path d="M9 6l6 6-6 6" />
  </svg>
);
export const IconUp = () => (
  <svg {...base} width={18} height={18}>
    <path d="M12 19V5M6 11l6-6 6 6" />
  </svg>
);
export const IconDown = () => (
  <svg {...base} width={18} height={18}>
    <path d="M12 5v14M6 13l6 6 6-6" />
  </svg>
);
export const IconBack = () => (
  <svg {...base} width={18} height={18}>
    <path d="M15 6l-6 6 6 6" />
  </svg>
);
