import { useEffect, useState, type FormEvent } from 'react';
import { NOT_CONFIGURED, supabase } from '../lib/config';

type Step = 'start' | 'code' | 'password' | 'confirm' | 'reset-sent';

const plainError = (msg: string): string => {
  const m = msg.toLowerCase();
  if (m.includes('invalid login credentials')) return 'That email and password do not match.';
  if (m.includes('token has expired') || (m.includes('invalid') && m.includes('otp'))) return 'That code is wrong or has expired.';
  if (m.includes('email not confirmed')) return 'Confirm your email first: check your inbox for the link.';
  if (m.includes('rate limit') || m.includes('security purposes')) return 'Too many tries. Wait a minute and try again.';
  if (m.includes('already registered')) return 'There is already an account with this email. Sign in instead.';
  if (m.includes('password should be')) return 'Use a longer password (at least 8 characters).';
  if (m.includes('fetch')) return 'Could not reach the server. Check your connection.';
  return msg;
};

const origin = () => window.location.origin;

export function SignIn() {
  const [step, setStep] = useState<Step>('start');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [code, setCode] = useState('');
  const [err, setErr] = useState('');
  const [busy, setBusy] = useState(false);
  const [resendIn, setResendIn] = useState(0);

  useEffect(() => {
    if (resendIn <= 0) return;
    const t = window.setTimeout(() => setResendIn(s => s - 1), 1000);
    return () => window.clearTimeout(t);
  }, [resendIn]);

  async function go(fn: () => Promise<string | void>) {
    setErr('');
    if (!supabase) {
      setErr(NOT_CONFIGURED);
      return;
    }
    setBusy(true);
    try {
      const e = await fn();
      if (e) setErr(plainError(e));
    } catch (x) {
      setErr(plainError(x instanceof Error ? x.message : String(x)));
    } finally {
      setBusy(false);
    }
  }

  const validEmail = () => {
    if (!/^\S+@\S+\.\S+$/.test(email.trim())) {
      setErr('Enter your email address.');
      return false;
    }
    return true;
  };

  const oauth = (provider: 'google' | 'apple') =>
    go(async () => {
      const { error } = await supabase!.auth.signInWithOAuth({ provider, options: { redirectTo: `${origin()}/auth/callback` } });
      return error?.message;
    });

  const sendCode = () =>
    validEmail() &&
    go(async () => {
      const { error } = await supabase!.auth.signInWithOtp({
        email: email.trim(),
        options: { shouldCreateUser: true, emailRedirectTo: `${origin()}/auth/callback` },
      });
      if (error) return error.message;
      setStep('code');
      setCode('');
      setResendIn(60);
    });

  const verify = (e: FormEvent) => {
    e.preventDefault();
    if (!/^\d{6}$/.test(code.trim())) return setErr('Enter the 6-digit code from the email.');
    void go(async () => {
      const { error } = await supabase!.auth.verifyOtp({ email: email.trim(), token: code.trim(), type: 'email' });
      if (error) return 'That code is wrong or has expired.';
    });
  };

  const signInPw = (e: FormEvent) => {
    e.preventDefault();
    if (!validEmail()) return;
    if (!password) return setErr('Enter your password.');
    void go(async () => {
      const { error } = await supabase!.auth.signInWithPassword({ email: email.trim(), password });
      return error?.message;
    });
  };

  const createAccount = () => {
    if (!validEmail()) return;
    if (password.length < 8) return setErr('Use a password of at least 8 characters.');
    void go(async () => {
      const { data, error } = await supabase!.auth.signUp({
        email: email.trim(),
        password,
        options: { emailRedirectTo: `${origin()}/auth/callback` },
      });
      if (error) return error.message;
      if (!data.session) setStep('confirm');
    });
  };

  const forgot = () =>
    validEmail() &&
    go(async () => {
      const { error } = await supabase!.auth.resetPasswordForEmail(email.trim(), { redirectTo: `${origin()}/reset` });
      if (error) return error.message;
      setStep('reset-sent');
    });

  const errEl = err ? (
    <p className="err" id="auth-err" role="alert">
      {err}
    </p>
  ) : null;
  const described = err ? 'auth-err' : undefined;

  return (
    <main className="auth" id="main">
      <div className="auth-card">
        <div className="auth-brand">
          <svg width="56" height="56" viewBox="0 0 32 32" aria-hidden="true">
            <circle cx="16" cy="16" r="15" fill="var(--pane)" />
            <path d="M16 16V3a13 13 0 0 1 11.3 6.5Z" fill="var(--pet)" />
            <path d="M16 16l9.5 5.5A11 11 0 0 1 16 27Z" fill="var(--acc)" />
            <path d="M16 16v9A9 9 0 0 1 8.2 11.5Z" fill="var(--pet)" />
          </svg>
          <h1>Life Wheel</h1>
          <p>Rate the areas of your life and see where to focus.</p>
        </div>

        {!supabase && (
          <p className="notice" role="note">
            {NOT_CONFIGURED}
          </p>
        )}

        {step === 'start' || step === 'password' ? (
          <>
            <div className="stack">
              <button type="button" className="oauth apple" onClick={() => oauth('apple')} disabled={busy}>
                <svg width="18" height="18" viewBox="0 0 24 24" aria-hidden="true" fill="currentColor">
                  <path d="M16.4 12.6c0-2.6 2.1-3.8 2.2-3.9-1.2-1.8-3.1-2-3.7-2-1.6-.2-3.1.9-3.9.9-.8 0-2-.9-3.4-.9-1.7 0-3.3 1-4.2 2.6-1.8 3.1-.5 7.7 1.3 10.2.8 1.2 1.8 2.6 3.1 2.6 1.3-.1 1.7-.8 3.2-.8s1.9.8 3.2.8c1.3 0 2.2-1.2 3-2.5 1-1.4 1.4-2.8 1.4-2.9 0 0-2.7-1-2.7-4.1zM13.9 5c.7-.8 1.2-2 1-3.1-1 0-2.2.7-2.9 1.5-.6.7-1.2 1.9-1 3 1.1.1 2.2-.6 2.9-1.4z" />
                </svg>
                Continue with Apple
              </button>
              <button type="button" className="oauth google" onClick={() => oauth('google')} disabled={busy}>
                <svg width="18" height="18" viewBox="0 0 24 24" aria-hidden="true">
                  <path fill="#4285F4" d="M23.5 12.3c0-.8-.1-1.6-.2-2.3H12v4.4h6.5a5.6 5.6 0 0 1-2.4 3.6v3h3.9c2.2-2.1 3.5-5.1 3.5-8.7z" />
                  <path fill="#34A853" d="M12 24c3.2 0 6-1.1 7.9-2.9l-3.9-3c-1.1.7-2.4 1.2-4 1.2-3.1 0-5.7-2.1-6.6-4.9h-4v3.1A12 12 0 0 0 12 24z" />
                  <path fill="#FBBC05" d="M5.4 14.4a7.2 7.2 0 0 1 0-4.7V6.6h-4a12 12 0 0 0 0 10.8l4-3z" />
                  <path fill="#EA4335" d="M12 4.8c1.7 0 3.3.6 4.5 1.8l3.4-3.4A12 12 0 0 0 1.4 6.6l4 3.1C6.3 6.9 8.9 4.8 12 4.8z" />
                </svg>
                Continue with Google
              </button>
            </div>
            <div className="divider">
              <span>or use email</span>
            </div>
            <form
              className="stack"
              onSubmit={step === 'password' ? signInPw : e => (e.preventDefault(), void sendCode())}
              noValidate
            >
              <label className="field">
                <span>Email</span>
                <input
                  type="email"
                  autoComplete="email"
                  inputMode="email"
                  value={email}
                  onChange={e => setEmail(e.target.value)}
                  aria-invalid={!!err}
                  aria-describedby={step === 'start' ? described : undefined}
                />
              </label>
              {step === 'start' ? (
                <>
                  {errEl}
                  <button type="submit" className="pri" disabled={busy}>
                    Email me a code
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setErr('');
                      setStep('password');
                    }}
                  >
                    Use a password
                  </button>
                </>
              ) : (
                <>
                  <label className="field">
                    <span>Password</span>
                    <input
                      type="password"
                      autoComplete="current-password"
                      value={password}
                      onChange={e => setPassword(e.target.value)}
                      aria-invalid={!!err}
                      aria-describedby={described}
                    />
                  </label>
                  {errEl}
                  <button type="submit" className="pri" disabled={busy}>
                    Sign in
                  </button>
                  <button type="button" onClick={createAccount} disabled={busy}>
                    Create account
                  </button>
                  <div className="row-links">
                    <button type="button" className="link" onClick={forgot} disabled={busy}>
                      Forgot password?
                    </button>
                    <button
                      type="button"
                      className="link"
                      onClick={() => {
                        setErr('');
                        setStep('start');
                      }}
                    >
                      Email me a code instead
                    </button>
                  </div>
                </>
              )}
            </form>
          </>
        ) : step === 'code' ? (
          <form className="stack" onSubmit={verify} noValidate>
            <p>
              We sent a 6-digit code to <b>{email.trim()}</b>.
            </p>
            <label className="field">
              <span>Code</span>
              <input
                className="code"
                type="text"
                inputMode="numeric"
                autoComplete="one-time-code"
                pattern="\d{6}"
                maxLength={6}
                value={code}
                onChange={e => setCode(e.target.value.replace(/\D/g, ''))}
                aria-invalid={!!err}
                aria-describedby={described}
                autoFocus
              />
            </label>
            {errEl}
            <button type="submit" className="pri" disabled={busy}>
              Verify
            </button>
            <button type="button" onClick={sendCode} disabled={busy || resendIn > 0}>
              {resendIn > 0 ? `Resend code (${resendIn} s)` : 'Resend code'}
            </button>
            <button
              type="button"
              className="link"
              onClick={() => {
                setErr('');
                setStep('start');
              }}
            >
              Use a different email
            </button>
          </form>
        ) : (
          <div className="stack">
            <p role="status">
              {step === 'confirm'
                ? `Check your email to confirm. We sent a link to ${email.trim()}.`
                : `If there is an account for ${email.trim()}, we sent a link to set a new password.`}
            </p>
            <button
              type="button"
              onClick={() => {
                setErr('');
                setStep('password');
              }}
            >
              Back to sign in
            </button>
          </div>
        )}
      </div>
    </main>
  );
}
