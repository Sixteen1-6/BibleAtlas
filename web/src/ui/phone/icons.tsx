// The phone layout's icons, drawn like the app's other small icons.

import type { ComponentChildren } from 'preact';

const icon = (children: ComponentChildren, size = 22) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
    {children}
  </svg>
);

export const READ = icon(<path d="M4 6.5h16M4 12h16M4 17.5h10" />);
/** The upright map: a line with arcs leaning out of it. */
export const LINKS = icon(<path d="M7 3.5v17M7 5c13 1.500 13 12.500 0 14M7 9c6 .8 6 5.200 0 6" />);
export const PLACE = icon(
  <>
    <path d="M12 20.500s6-5.600 6-10.300a6 6 0 0 0-12 0c0 4.700 6 10.300 6 10.300z" />
    <circle cx="12" cy="10" r="2.100" />
  </>,
);
export const WRITERS = icon(<path d="M5 19.500c.8-6.500 5-12.500 14-15-1 8-5.500 12-11.500 12.300M5 19.500c2-3.700 4.700-6.500 8.500-9" />);
export const WORDS = icon(<path d="M3.500 18 8 6l4.500 12M5 14.200h6M20.500 11v7M20.500 14.500a3 3.300 0 1 1-6 0 3 3.300 0 1 1 6 0z" />);
export const LOOK = icon(
  <>
    <circle cx="10.500" cy="10.500" r="6" />
    <path d="m15 15 5 5" />
  </>,
);
/** One line running through the whole Bible. */
export const THEMES = icon(
  <>
    <path d="M4 16.500c3.500-9 6 3 9-3.500 1.700-3.700 4-5 7-5.500" />
    <circle cx="4" cy="16.500" r="1.300" fill="currentColor" />
    <circle cx="20" cy="7.500" r="1.300" fill="currentColor" />
  </>,
);
export const MORE = icon(
  <g fill="currentColor" stroke="none">
    <circle cx="5.500" cy="12" r="1.700" />
    <circle cx="12" cy="12" r="1.700" />
    <circle cx="18.500" cy="12" r="1.700" />
  </g>,
);
export const LEFT = icon(<path d="m14.500 5-7 7 7 7" />);
export const RIGHT = icon(<path d="m9.500 5 7 7-7 7" />);
export const UP = icon(<path d="m6 14.500 6-6 6 6" />);
export const DOWNWARD = icon(<path d="m6 9.500 6 6 6-6" />);
export const DOWN = icon(<path d="m7 10 5 5 5-5" />, 18);
export const CLOSE = icon(<path d="M6 6l12 12M18 6 6 18" />, 20);
export const TUNE = icon(<path d="M4 8h9M17 8h3M4 16h3M11 16h9M15 5.800v4.400M9 13.800v4.400" />);
