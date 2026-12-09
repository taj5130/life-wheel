import { createClient, type SupabaseClient } from '@supabase/supabase-js';

export const DEMO = import.meta.env.VITE_DEMO === '1' || import.meta.env.VITE_DEMO === 'true';

const url = (import.meta.env.VITE_SUPABASE_URL as string | undefined)?.trim();
const key = (import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined)?.trim();

/** Null in demo mode or when .env is missing; the sign-in screen then explains what to set. */
export const supabase: SupabaseClient | null =
  !DEMO && url && key
    ? createClient(url, key, {
        auth: { flowType: 'pkce', detectSessionInUrl: true, persistSession: true, autoRefreshToken: true },
      })
    : null;

export const NOT_CONFIGURED =
  'This copy of Life Wheel is not connected to a database yet. Set VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY in web/.env.';
