import { useCallback, useEffect, useRef, useState, type ReactElement } from 'react';
import { Confirm } from '../components/Confirm';
import { IconChevron } from '../components/Icons';
import { useDismiss } from '../components/useDismiss';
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
  const [expanded, setExpanded] = useState<Set<string>>(() => new Set());
  const [menu, setMenu] = useState<string | null>(null);
  const expand = (id: string, on?: boolean) =>
    setExpanded(s => {
      const n = new Set(s);
      if (on ?? !n.has(id)) n.add(id);
      else n.delete(id);
      return n;
    });
  const focusMore = (id: string) =>
    requestAnimationFrame(() => document.querySelector<HTMLButtonElement>(`[data-more="${id}"]`)?.focus());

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
    if (parentId) expand(parentId, true);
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
    // Keep keyboard focus on the moved area's menu button.
    focusMore(a.id);
  }

  async function remove(a: Area) {
    setConfirm(null);
    const n = descendants(tree, a).length;
    const ids = await run(() => app.mutate(s => s.archiveArea(a.id)), 'Could not remove the area. Try again.');
    if (!ids) return;
    toast(`${a.name} removed${n ? ` with ${plural(n, 'sub-area')}` : ''}`, async () => {
      try {
        // Clears archivedAt on exactly the set it was set on.
        await app.mutate(s => s.unarchiveAreas(ids));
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
    const open = kids.length > 0 && expanded.has(a.id);
    const kid = `ak-${a.id}`;
    return (
      <li key={a.id} className={depth ? 'ar-item kid' : 'ar-item'}>
        <div className="ar">
          {kids.length > 0 ? (
            <button
              type="button"
              className="ar-chev"
              aria-expanded={open}
              aria-controls={kid}
              aria-label={`${a.name}: ${open ? 'hide' : 'show'} sub-areas`}
              onClick={() => expand(a.id)}
            >
              <IconChevron open={open} />
            </button>
          ) : (
            <span className="ar-chev" aria-hidden="true" />
          )}
          <div className="ar-name">
            {editing === a.id ? (
              <RenameField area={a} onDone={v => rename(a, v)} onCancel={() => setEditing(null)} />
            ) : (
              <button type="button" className="name-btn" onClick={() => setEditing(a.id)} aria-label={`Rename ${a.name}`}>
                <span>{a.name}</span>
              </button>
            )}
            {kids.length > 0 && editing !== a.id && <span className="meta">{plural(kids.length, 'sub-area')}</span>}
          </div>
          <AreaMenu
            area={a}
            open={menu === a.id}
            setOpen={v => setMenu(v ? a.id : null)}
            items={[
              { label: 'Add sub-area', disabled: busy, run: () => add(a.id, 'New sub-area') },
              { label: 'Move up', disabled: busy || i === 0, run: () => move(a, -1) },
              { label: 'Move down', disabled: busy || i === sibs.length - 1, run: () => move(a, 1) },
              {
                label: 'Remove',
                danger: true,
                disabled: busy,
                run: () => {
                  const n = descendants(tree, a).length;
                  if (n) setConfirm({ a, n });
                  else void remove(a);
                },
              },
            ]}
          />
        </div>
        {open && (
          <ul className="ar-kids" id={kid}>
            {kids.map(k => row(k, depth + 1))}
          </ul>
        )}
      </li>
    );
  };

  return (
    <div className="screen narrow-screen">
      <div className="screen-head">
        <h1 className="title">Areas</h1>
      </div>
      <p className="hint ar-hint">Tap a name to rename. Use ⋯ to add sub-areas, move or remove.</p>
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
          onCancel={() => {
            focusMore(confirm.a.id);
            setConfirm(null);
          }}
        >
          <p>
            Remove {confirm.a.name} and its {plural(confirm.n, 'sub-area')}? Past check-ins keep their history.
          </p>
        </Confirm>
      )}
    </div>
  );
}

interface MenuItem {
  label: string;
  disabled?: boolean;
  danger?: boolean;
  run: () => void;
}

/** "⋯" button with a small action menu (arrow keys move, Escape closes). */
function AreaMenu({ area, open, setOpen, items }: { area: Area; open: boolean; setOpen: (v: boolean) => void; items: MenuItem[] }) {
  const btn = useRef<HTMLButtonElement>(null);
  const ref = useRef<HTMLUListElement>(null);
  const [up, setUp] = useState(false);
  const close = useCallback(() => setOpen(false), [setOpen]);
  useDismiss(open, ref, close, btn);
  const enabled = () => Array.from(ref.current?.querySelectorAll<HTMLButtonElement>('button:not(:disabled)') ?? []);
  useEffect(() => {
    if (open) enabled()[0]?.focus();
  }, [open]);
  const id = `am-${area.id}`;
  return (
    <div className="ar-more-wrap">
      <button
        ref={btn}
        type="button"
        className="ar-more"
        data-more={area.id}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? id : undefined}
        aria-label={`Actions for ${area.name}`}
        onClick={() => {
          const r = btn.current?.getBoundingClientRect();
          const tabbar = parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--tabbar-h')) || 0;
          setUp(!!r && window.innerHeight - tabbar - r.bottom < 210);
          setOpen(!open);
        }}
      >
        <span aria-hidden="true">⋯</span>
      </button>
      {open && (
        <ul
          className={`pop ar-menu${up ? ' up' : ''}`}
          id={id}
          ref={ref}
          role="menu"
          aria-label={`Actions for ${area.name}`}
          onKeyDown={e => {
            const list = enabled();
            const k = list.indexOf(document.activeElement as HTMLButtonElement);
            if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
              e.preventDefault();
              const d = e.key === 'ArrowDown' ? 1 : -1;
              list[(k + d + list.length) % list.length]?.focus();
            } else if (e.key === 'Home' || e.key === 'End') {
              e.preventDefault();
              list[e.key === 'Home' ? 0 : list.length - 1]?.focus();
            } else if (e.key === 'Tab') {
              close();
            }
          }}
        >
          {items.map(it => (
            <li key={it.label} role="none">
              <button
                type="button"
                role="menuitem"
                className={it.danger ? 'danger-ghost' : undefined}
                disabled={it.disabled}
                onClick={() => {
                  close();
                  it.run();
                }}
              >
                {it.label}
              </button>
            </li>
          ))}
        </ul>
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
