import { useState, type FormEvent } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { supabase } from '../lib/config';
import { useAuth } from '../state/auth';
import { useToast } from '../state/toast';

/** Opened from the password-reset email. supabase-js exchanges the link's code for a recovery session. */
export function ResetPassword() {
  const auth = useAuth();
  const nav = useNavigate();
  const toast = useToast();
  const [pw, setPw] = useState('');
  const [pw2, setPw2] = useState('');
  const [err, setErr] = useState('');
  const [busy, setBusy] = useState(false);
  const linkError = new URLSearchParams(window.location.search).get('error_description');

  async function submit(e: FormEvent) {
    e.preventDefault();
    setErr('');
    if (pw.length < 8) return setErr('Use at least 8 characters.');
    if (pw !== pw2) return setErr('The two passwords are different.');
    if (!supabase) return setErr('Not connected to a database.');
    setBusy(true);
    const { error } = await supabase.auth.updateUser({ password: pw });
    setBusy(false);
    if (error) return setErr(error.message);
    toast('Password updated');
    nav('/', { replace: true });
  }

  let body;
  if (!auth.ready) body = <p aria-busy="true">Checking your link…</p>;
  else if (linkError || !auth.session)
    body = (
      <>
        <p className="err" role="alert">
          {linkError ? linkError.replace(/\+/g, ' ') : 'This reset link has expired or was opened in a different browser.'}
        </p>
        <p className="hint">Request a new one from the sign-in screen (Use a password › Forgot password?).</p>
        <Link to="/" className="btn pri">
          Back to sign in
        </Link>
      </>
    );
  else
    body = (
      <form className="stack" onSubmit={submit} noValidate>
        <p>
          Set a new password for <b>{auth.user?.email}</b>.
        </p>
        <label className="field">
          <span>New password</span>
          <input type="password" autoComplete="new-password" value={pw} onChange={e => setPw(e.target.value)} autoFocus />
        </label>
        <label className="field">
          <span>Repeat new password</span>
          <input
            type="password"
            autoComplete="new-password"
            value={pw2}
            onChange={e => setPw2(e.target.value)}
            aria-invalid={!!err}
            aria-describedby={err ? 'rp-err' : undefined}
          />
        </label>
        {err && (
          <p className="err" id="rp-err" role="alert">
            {err}
          </p>
        )}
        <button type="submit" className="pri" disabled={busy}>
          {busy ? 'Saving…' : 'Set new password'}
        </button>
      </form>
    );

  return (
    <main className="auth" id="main">
      <div className="auth-card">
        <h1>New password</h1>
        {body}
      </div>
    </main>
  );
}
