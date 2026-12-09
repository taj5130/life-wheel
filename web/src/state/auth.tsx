import type { Session } from '@supabase/supabase-js';
import { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from 'react';
import { DEMO, supabase } from '../lib/config';

export interface AuthUser {
  email: string;
  provider: string;
}

interface AuthState {
  ready: boolean;
  user: AuthUser | null;
  session: Session | null;
  /** True after a password-recovery link was opened (Supabase PASSWORD_RECOVERY event). */
  recovery: boolean;
  /** Changes when a different user signs in (or the demo restarts). */
  userKey: string | null;
  demoSignOut: () => void;
}

const Ctx = createContext<AuthState | null>(null);

const DEMO_USER: AuthUser = { email: 'demo@example.com', provider: 'demo' };

function userOf(s: Session | null): AuthUser | null {
  if (!s) return null;
  const meta = s.user.app_metadata as { provider?: string } | undefined;
  return { email: s.user.email || '', provider: meta?.provider || 'email' };
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<Session | null>(null);
  const [ready, setReady] = useState(DEMO || !supabase);
  const [recovery, setRecovery] = useState(false);
  const [demoTick, setDemoTick] = useState(0);

  useEffect(() => {
    if (!supabase) return;
    let alive = true;
    supabase.auth.getSession().then(({ data }) => {
      if (!alive) return;
      setSession(data.session);
      setReady(true);
    });
    const { data } = supabase.auth.onAuthStateChange((event, s) => {
      if (event === 'PASSWORD_RECOVERY') setRecovery(true);
      if (event === 'SIGNED_OUT') setRecovery(false);
      setSession(s);
      setReady(true);
    });
    return () => {
      alive = false;
      data.subscription.unsubscribe();
    };
  }, []);

  const value = useMemo<AuthState>(
    () => ({
      ready,
      session,
      recovery,
      user: DEMO ? DEMO_USER : userOf(session),
      userKey: DEMO ? `demo-${demoTick}` : session?.user.id ?? null,
      demoSignOut: () => setDemoTick(t => t + 1),
    }),
    // demoTick gives a fresh value so the data layer reloads the demo seed
    [ready, session, recovery, demoTick],
  );
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useAuth(): AuthState {
  const v = useContext(Ctx);
  if (!v) throw new Error('useAuth outside AuthProvider');
  return v;
}
