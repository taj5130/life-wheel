// Build-time settings. There is no server or account: data stays in this browser (spec section 2).

/** VITE_DEMO=1: in-memory sample data, nothing is saved. */
export const DEMO = import.meta.env.VITE_DEMO === '1' || import.meta.env.VITE_DEMO === 'true';

/** From package.json, injected by vite.config.ts. */
export const APP_VERSION: string = __APP_VERSION__;
