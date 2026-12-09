import { useEffect, useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { DEMO, supabase } from '../lib/config';

/** OAuth / email-link return. supabase-js (PKCE, detectSessionInUrl) exchanges the ?code= on load. */
export function AuthCallback() {
  const nav = useNavigate();
  const [error, setError] = useState('');

  useEffect(() => {
    const q = new URLSearchParams(window.location.search);
    const h = new URLSearchParams(window.location.hash.slice(1));
    const urlErr = q.get('error_description') || h.get('error_description');
    if (urlErr) {
      setError(urlErr.replace(/\+/g, ' '));
      return;
    }
    if (DEMO || !supabase) {
      nav('/', { replace: true });
      return;
    }
    let alive = true;
    const { data } = supabase.auth.onAuthStateChange((_e, s) => {
      if (s && alive) nav('/', { replace: true });
    });
    supabase.auth.getSession().then(({ data: d, error: e }) => {
      if (!alive) return;
      if (d.session) nav('/', { replace: true });
      else if (e) setError(e.message);
      else
        window.setTimeout(() => {
          if (alive) setError('This sign-in link did not work. It may have expired or been opened in a different browser.');
        }, 4000);
    });
    return () => {
      alive = false;
      data.subscription.unsubscribe();
    };
  }, [nav]);

  return (
    <main className="auth" id="main">
      <div className="auth-card">
        {error ? (
          <>
            <h1>Could not sign you in</h1>
            <p className="err" role="alert">
              {error}
            </p>
            <Link to="/" className="btn pri">
              Back to sign in
            </Link>
          </>
        ) : (
          <p aria-busy="true">Signing you in…</p>
        )}
      </div>
    </main>
  );
}
