import { useEffect, useRef, useState, type ReactElement } from 'react';
import { Confirm } from '../components/Confirm';
import { IconDown, IconUp } from '../components/Icons';
import { plural } from '../lib/format';
import type { Area } from '../lib/types';
import { descendants, useApp } from '../state/app';
import { useToast } from '../state/toast';

export function AreasScreen() {
  const app = useApp();
  const toast = useToast();
  const { tree } = app;
  const [editing, setEditing] = useState<string | null>(null);
  const [confirm, setConfirm] = useState<{ a: Area; n: number } | null>(null);
  const [busy, setBusy] = useState(false);

  async function run<T>(fn: () => Promise<T>, fail: string): Promise<T | undefined> {
    setBusy(true);
    try {
      return await fn();
    } catch {
      toast(fail);
      return undefined;
    } finally {
      setBusy(false);
    }
  }

  const siblings = (a: Area) => (tree.parentOf(a) ? tree.kidsOf(tree.parentOf(a)!.id) : tree.tops);

  async function add(parentId: string | null, name: string) {
    const sibs = parentId ? tree.kidsOf(parentId) : tree.tops;
    const sortOrder = Math.max(-1, ...sibs.map(s => s.sortOrder)) + 1;
    const created = await run(() => app.mutate(s => s.addArea({ name, parentId, sortOrder })), 'Could not add the area. Try again.');
    if (created) setEditing(created.id);
  }

  async function move(a: Area, dir: -1 | 1) {
    const sibs = siblings(a);
    const i = sibs.indexOf(a);
    const j = i + dir;
    if (j < 0 || j >= sibs.length) return;
    const b = sibs[j];
    let updates: { id: string; sortOrder: number }[];
    if (a.sortOrder !== b.sortOrder) {
      updates = [
        { id: a.id, sortOrder: b.sortOrder },
        { id: b.id, sortOrder: a.sortOrder },
      ];
    } else {
      // Siblings share a sort order: renumber them all in the new order.
      const order = sibs.slice();
      [order[i], order[j]] = [order[j], order[i]];
      updates = order.map((x, k) => ({ id: x.id, sortOrder: k })).filter((u, k) => order[k].sortOrder !== u.sortOrder);
    }
    await run(() => app.mutate(s => s.setSortOrders(updates)), 'Could not move the area. Try again.');
    // Keep keyboard focus on the moved area's button.
    requestAnimationFrame(() => {
      const btn = document.querySelector<HTMLButtonElement>(`[data-move="${a.id}:${dir}"]`);
      (btn && !btn.disabled ? btn : document.querySelector<HTMLButtonElement>(`[data-move="${a.id}:${-dir}"]`))?.focus();
    });
  }

  async function remove(a: Area) {
    setConfirm(null);
    const n = descendants(tree, a).length;
    const ok = await run(async () => {
      await app.mutate(s => s.setAreaArchived(a.id, true));
      return true;
    }, 'Could not remove the area. Try again.');
    if (!ok) return;
    toast(`${a.name} removed${n ? ` with ${plural(n, 'sub-area')}` : ''}`, async () => {
      try {
        await app.mutate(s => s.setAreaArchived(a.id, false));
      } catch {
        toast('Could not bring it back. Try again.');
      }
    });
  }

  async function rename(a: Area, name: string) {
    setEditing(null);
    const v = name.trim().slice(0, 60);
    if (!v || v === a.name) return;
    await run(() => app.mutate(s => s.renameArea(a.id, v)), 'Could not rename the area. Try again.');
  }

  const row = (a: Area, depth: number): ReactElement => {
    const kids = tree.kidsOf(a.id);
    const sibs = siblings(a);
    const i = sibs.indexOf(a);
    return (
      <li key={a.id} className={depth ? 'ar-item kid' : 'ar-item'}>
        <div className="ar">
          <div className="ar-name">
            {editing === a.id ? (
              <RenameField area={a} onDone={v => rename(a, v)} onCancel={() => setEditing(null)} />
            ) : (
              <button type="button" className="name-btn" onClick={() => setEditing(a.id)} aria-label={`Rename ${a.name}`}>
                <span>{a.name}</span>
              </button>
            )}
            {kids.length > 0 && <span className="meta">{plural(kids.length, 'sub-area')}</span>}
          </div>
          <div className="ar-acts">
            <button type="button" className="sm" onClick={() => add(a.id, 'New sub-area')} disabled={busy}>
              Add sub-area
            </button>
            <button
              type="button"
              className="sm icon"
              data-move={`${a.id}:-1`}
              onClick={() => move(a, -1)}
              disabled={busy || i === 0}
              aria-label={`Move ${a.name} up`}
            >
              <IconUp />
            </button>
            <button
              type="button"
              className="sm icon"
              data-move={`${a.id}:1`}
              onClick={() => move(a, 1)}
              disabled={busy || i === sibs.length - 1}
              aria-label={`Move ${a.name} down`}
            >
              <IconDown />
            </button>
            <button
              type="button"
              className="sm danger-ghost"
              onClick={() => {
                const n = descendants(tree, a).length;
                if (n) setConfirm({ a, n });
                else void remove(a);
              }}
              disabled={busy}
              aria-label={`Remove ${a.name}`}
            >
              Remove
            </button>
          </div>
        </div>
        {kids.length > 0 && <ul className="ar-kids">{kids.map(k => row(k, depth + 1))}</ul>}
      </li>
    );
  };

  return (
    <div className="screen narrow-screen">
      <div className="screen-head">
        <h1 className="title">Areas</h1>
      </div>
      <p className="hint">
        Importance is rated at each check-in. Add sub-areas, as deep as you like, to rate an area in more detail; its score
        becomes their importance-weighted average. Tap a name to rename it.
      </p>
      {tree.tops.length ? <ul className="ar-tree">{tree.tops.map(a => row(a, 0))}</ul> : <p className="empty">No areas yet. Add one to begin.</p>}
      <div className="acts">
        <button type="button" className="pri" onClick={() => add(null, 'New area')} disabled={busy}>
          Add area
        </button>
        {!tree.tops.length && (
          <button type="button" onClick={() => run(() => app.mutate(s => s.seedStarterAreas()), 'Could not add the areas.')}>
            Start with suggested areas
          </button>
        )}
      </div>
      {confirm && (
        <Confirm
          title={`Remove ${confirm.a.name}?`}
          confirmLabel="Remove"
          danger
          onConfirm={() => remove(confirm.a)}
          onCancel={() => setConfirm(null)}
        >
          <p>
            Remove {confirm.a.name} and its {plural(confirm.n, 'sub-area')}? Past check-ins keep their history.
          </p>
        </Confirm>
      )}
    </div>
  );
}

function RenameField({ area, onDone, onCancel }: { area: Area; onDone: (v: string) => void; onCancel: () => void }) {
  const [v, setV] = useState(area.name);
  const ref = useRef<HTMLInputElement>(null);
  const done = useRef(false);
  useEffect(() => {
    ref.current?.focus();
    ref.current?.select();
  }, []);
  const finish = (save: boolean) => {
    if (done.current) return;
    done.current = true;
    if (save) onDone(v);
    else onCancel();
  };
  return (
    <form
      className="rename"
      onSubmit={e => {
        e.preventDefault();
        finish(true);
      }}
    >
      <label className="sr-only" htmlFor={`rn-${area.id}`}>
        Name
      </label>
      <input
        id={`rn-${area.id}`}
        ref={ref}
        type="text"
        value={v}
        maxLength={60}
        onChange={e => setV(e.target.value)}
        onBlur={() => finish(true)}
        onKeyDown={e => {
          if (e.key === 'Escape') {
            e.preventDefault();
            finish(false);
          }
        }}
      />
    </form>
  );
}
