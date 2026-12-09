import { useEffect, useState, type FormEvent } from 'react';
import { useNavigate } from 'react-router-dom';
import { IconChevron } from '../components/Icons';
import { Importance } from '../components/Importance';
import { useMedia } from '../components/useMedia';
import { Wheel } from '../components/Wheel';
import { fmtChange, fmtDate, fmtOverall, fmtScore, r1, today } from '../lib/format';
import { overall, score, type Tree } from '../lib/scoring';
import type { Area, CheckIn } from '../lib/types';
import { useApp } from '../state/app';
import { useToast } from '../state/toast';

export function CheckInScreen() {
  const app = useApp();
  const toast = useToast();
  const nav = useNavigate();
  const wide = useMedia('(min-width: 1060px)');
  const [saving, setSaving] = useState(false);
  const [collapsed, setCollapsed] = useState<Set<string>>(() => new Set());
  const { draft, tree } = app;

  // A clean (unedited) draft always restarts from the latest data.
  useEffect(() => {
    if (!app.draft || !app.draft.dirty) app.startDraft();
  }, []); // run once on entering the tab

  if (!draft) return null;
  if (!tree.areas.length) {
    return (
      <div className="screen">
        <h1 className="title">New check-in</h1>
        <div className="panel">
          <p>Add some areas first, then come back to rate them.</p>
          <div className="acts">
            <button type="button" className="pri" onClick={() => nav('/areas')}>
              Go to Areas
            </button>
          </div>
        </div>
      </div>
    );
  }

  const dc = app.draftCheckIn(draft);
  const prev = app.prevOf(dc);
  const o = overall(tree, dc);
  const po = overall(tree, prev);
  const d = o != null && po != null ? r1(o - po) : null;
  const editing = draft.editingId;

  const setItem = (id: string, patch: Partial<{ score: number; importance: number; note: string }>) =>
    app.setDraft(dr => ({ ...dr, items: { ...dr.items, [id]: { ...dc.items[id], ...dr.items[id], ...patch } } }));
  const toggle = (id: string) =>
    setCollapsed(s => {
      const n = new Set(s);
      if (n.has(id)) n.delete(id);
      else n.add(id);
      return n;
    });

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!draft || saving) return;
    setSaving(true);
    try {
      const id = await app.mutate(s =>
        s.saveCheckIn({ id: draft.editingId, date: draft.date || today(), reflection: draft.reflection.trim(), items: app.draftItems(draft) }),
      );
      app.discardDraft();
      app.setViewId(id);
      nav('/');
      toast('Check-in saved');
    } catch {
      toast('Could not save. Check your connection and try again.');
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="screen">
      <div className={wide ? 'ci-grid' : ''}>
        <form className="ci-form" onSubmit={submit} autoComplete="off" aria-labelledby="ci-title">
          <div className="ci-head">
            <h1 className="title" id="ci-title">
              {editing ? 'Edit check-in' : 'New check-in'}
            </h1>
            <label className="date-field">
              <span>Date</span>
              <input
                type="date"
                required
                value={draft.date}
                max="2100-12-31"
                onChange={e => app.setDraft(dr => ({ ...dr, date: e.target.value }))}
              />
            </label>
          </div>
          <div className="ci-sum" aria-live="polite">
            <span className="ci-sum-l">Overall</span>
            <b>{fmtOverall(o)}</b>
            {d ? <span className={d > 0 ? 'up' : 'dn'}>{fmtChange(d, true)}</span> : null}
            <span className="ci-sum-m">{prev ? `vs ${fmtDate(prev.date)}` : 'first check-in'}</span>
            {draft.dirty && <span className="ci-sum-dot">Unsaved</span>}
          </div>
          <p className="hint">
            For each area: how it is going (0–10) and how much it matters right now (0–5; 0 means it doesn't count for now).
          </p>

          {tree.tops.map(a => (
            <section className="card ci-card" key={a.id} aria-label={a.name}>
              <AreaNode a={a} depth={0} tree={tree} dc={dc} collapsed={collapsed} toggle={toggle} setItem={setItem} />
              <label className="note">
                <span className="sr-only">Note on {a.name}</span>
                <input
                  type="text"
                  maxLength={1000}
                  placeholder={`Note on ${a.name} (optional)`}
                  value={draft.items[a.id]?.note ?? ''}
                  onChange={e => setItem(a.id, { note: e.target.value })}
                />
              </label>
            </section>
          ))}

          <label className="rl" htmlFor="refl">
            Reflection
          </label>
          <textarea
            id="refl"
            maxLength={5000}
            placeholder="What changed since last time? What one thing will you do before the next check-in?"
            value={draft.reflection}
            onChange={e => app.setDraft(dr => ({ ...dr, reflection: e.target.value }))}
          />
          <div className="acts">
            <button className="pri" type="submit" disabled={saving}>
              {saving ? 'Saving…' : 'Save check-in'}
            </button>
            {draft.dirty && (
              <button
                type="button"
                onClick={() => {
                  app.startDraft();
                  if (editing) nav('/history/' + editing);
                }}
              >
                Discard changes
              </button>
            )}
          </div>
        </form>
        {wide && (
          <aside className="ci-preview" aria-label="Preview">
            <div className="ci-preview-in">
              <h2>Preview</h2>
              <Wheel tree={tree} checkIn={dc} prev={prev} scopeId={null} maxHeight={460} label="Preview of this check-in" />
              <p className="legend">
                <span>
                  <i className="lg-g" />
                  {prev ? `Previous: ${fmtDate(prev.date)}` : 'No previous check-in'}
                </span>
              </p>
            </div>
          </aside>
        )}
      </div>
    </div>
  );
}

function AreaNode({
  a,
  depth,
  tree,
  dc,
  collapsed,
  toggle,
  setItem,
}: {
  a: Area;
  depth: number;
  tree: Tree;
  dc: CheckIn;
  collapsed: Set<string>;
  toggle: (id: string) => void;
  setItem: (id: string, patch: Partial<{ score: number; importance: number; note: string }>) => void;
}) {
  const kids = tree.kidsOf(a.id);
  const it = dc.items[a.id];
  const off = it.importance === 0;
  const sid = `s-${a.id}`;
  if (!kids.length) {
    const v = it.score ?? 5;
    return (
      <div className={`sr${off ? ' off' : ''}`}>
        <div className="sr-top">
          <label htmlFor={sid} className="sr-name">
            {a.name}
          </label>
          <output htmlFor={sid} className="sr-val">
            {v}
          </output>
        </div>
        <input
          id={sid}
          type="range"
          min={0}
          max={10}
          step={1}
          value={v}
          aria-valuetext={`${v} out of 10`}
          onChange={e => setItem(a.id, { score: Number(e.target.value) })}
        />
        <Importance id={a.id} name={a.name} value={it.importance} onChange={w => setItem(a.id, { importance: w })} />
      </div>
    );
  }
  const open = !collapsed.has(a.id);
  const gid = `g-${a.id}`;
  return (
    <div className={`grp${off ? ' off' : ''}`}>
      <div className="sr ph">
        <div className="sr-top">
          <button
            type="button"
            className="chev"
            aria-expanded={open}
            aria-controls={gid}
            onClick={() => toggle(a.id)}
          >
            <IconChevron open={open} />
            <span className="sr-name">{a.name}</span>
          </button>
          <output className="sr-val" aria-label={`${a.name} score`}>
            {fmtScore(score(tree, dc, a))}
          </output>
        </div>
        <Importance id={a.id} name={a.name} value={it.importance} onChange={w => setItem(a.id, { importance: w })} />
      </div>
      {open && (
        <div className="kids" id={gid}>
          {kids.map(k => (
            <AreaNode key={k.id} a={k} depth={depth + 1} tree={tree} dc={dc} collapsed={collapsed} toggle={toggle} setItem={setItem} />
          ))}
        </div>
      )}
      {!open && <span id={gid} hidden />}
    </div>
  );
}
