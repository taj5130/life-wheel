import { useState, type FormEvent } from 'react';
import { useNavigate } from 'react-router-dom';
import { DEMO, supabase } from '../lib/config';
import { useApp } from '../state/app';
import { useAuth } from '../state/auth';
import { useToast } from '../state/toast';

const PROVIDERS: Record<string, string> = { email: 'Email', google: 'Google', apple: 'Apple', demo: 'Demo mode' };

export function AccountScreen() {
  const auth = useAuth();
  const app = useApp();
  const toast = useToast();
  const nav = useNavigate();
  const user = auth.user!;
  const [pw, setPw] = useState('');
  const [pwErr, setPwErr] = useState('');
  const [pwBusy, setPwBusy] = useState(false);
  const [confirmText, setConfirmText] = useState('');
  const [delErr, setDelErr] = useState('');
  const [delBusy, setDelBusy] = useState(false);

  async function changePassword(e: FormEvent) {
    e.preventDefault();
    setPwErr('');
    if (pw.length < 8) return setPwErr('Use at least 8 characters.');
    if (!supabase) return setPwErr('Passwords cannot be changed in demo mode.');
    setPwBusy(true);
    const { error } = await supabase.auth.updateUser({ password: pw });
    setPwBusy(false);
    if (error) return setPwErr(error.message);
    setPw('');
    toast('Password changed');
  }

  async function signOut() {
    if (DEMO) {
      auth.demoSignOut();
      nav('/');
      toast('Demo data reset');
      return;
    }
    await supabase?.auth.signOut();
    nav('/');
  }

  async function deleteAccount(e: FormEvent) {
    e.preventDefault();
    if (confirmText !== 'DELETE') return setDelErr('Type DELETE in capitals to confirm.');
    setDelBusy(true);
    setDelErr('');
    try {
      await app.store.deleteAccount();
      if (DEMO) {
        await app.reload();
        nav('/');
        toast('Demo data deleted');
      } else nav('/');
    } catch (err) {
      setDelErr(err instanceof Error ? err.message : 'Could not delete the account. Try again.');
    } finally {
      setDelBusy(false);
    }
  }

  return (
    <div className="screen narrow-screen">
      <div className="screen-head">
        <h1 className="title">Account</h1>
      </div>
      <section className="panel">
        <dl className="kv">
          <div>
            <dt>Signed in as</dt>
            <dd>{user.email || '–'}</dd>
          </div>
          <div>
            <dt>Sign-in method</dt>
            <dd>{PROVIDERS[user.provider] ?? user.provider}</dd>
          </div>
        </dl>
        {DEMO && <p className="hint">Demo mode uses sample data in this browser tab. Nothing is saved; reloading starts over.</p>}
        <div className="acts">
          <button type="button" onClick={signOut}>
            {DEMO ? 'Reset demo data' : 'Sign out'}
          </button>
        </div>
      </section>

      {user.provider === 'email' && (
        <section className="panel">
          <h2>Change password</h2>
          <form onSubmit={changePassword} className="stack">
            <label className="field">
              <span>New password</span>
              <input
                type="password"
                autoComplete="new-password"
                value={pw}
                onChange={e => setPw(e.target.value)}
                aria-invalid={!!pwErr}
                aria-describedby={pwErr ? 'pw-err' : undefined}
              />
            </label>
            {pwErr && (
              <p className="err" id="pw-err" role="alert">
                {pwErr}
              </p>
            )}
            <div className="acts">
              <button type="submit" className="pri" disabled={pwBusy}>
                {pwBusy ? 'Saving…' : 'Change password'}
              </button>
            </div>
          </form>
        </section>
      )}

      <section className="panel danger-zone">
        <h2>Delete account</h2>
        <p className="hint">
          This permanently deletes your account and all your areas and check-ins. It cannot be undone.
        </p>
        <form onSubmit={deleteAccount} className="stack">
          <label className="field">
            <span>Type DELETE to confirm</span>
            <input
              type="text"
              autoComplete="off"
              value={confirmText}
              onChange={e => setConfirmText(e.target.value)}
              aria-invalid={!!delErr}
              aria-describedby={delErr ? 'del-err' : undefined}
            />
          </label>
          {delErr && (
            <p className="err" id="del-err" role="alert">
              {delErr}
            </p>
          )}
          <div className="acts">
            <button type="submit" className="danger" disabled={delBusy || confirmText !== 'DELETE'}>
              {delBusy ? 'Deleting…' : 'Delete account'}
            </button>
          </div>
        </form>
      </section>
    </div>
  );
}
