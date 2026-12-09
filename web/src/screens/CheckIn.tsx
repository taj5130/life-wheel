import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react';
import { useNavigate } from 'react-router-dom';
import { IconChevron } from '../components/Icons';
import { Importance } from '../components/Importance';
import { useDismiss } from '../components/useDismiss';
import { useMedia } from '../components/useMedia';
import { Wheel } from '../components/Wheel';
import { fmtChange, fmtDate, fmtOverall, fmtScore, r1, today } from '../lib/format';
import { importance, overall, score, type Tree } from '../lib/scoring';
import type { Area, CheckIn } from '../lib/types';
import { useApp, type Draft } from '../state/app';
import { useToast } from '../state/toast';

type Patch = Partial<{ score: number; importance: number; note: string }>;

/** Where the stepper was, so coming back to the tab resumes the same unsaved draft at the same step. */
const resume: { editingId: string | null; step: number } = { editingId: null, step: 0 };

export function CheckInScreen() {
  const app = useApp();
  const toast = useToast();
  const nav = useNavigate();
  const wide = useMedia('(min-width: 1060px)');
  const [saving, setSaving] = useState(false);
  const { draft, tree } = app;
  const [step, setStepRaw] = useState(() =>
    app.draft?.dirty && app.draft.editingId === resume.editingId ? resume.step : 0,
  );
  const [jumpOpen, setJumpOpen] = useState(false);
  const [impOpen, setImpOpen] = useState<string | null>(null);
  const [noteOpen, setNoteOpen] = useState<Set<string>>(() => new Set());
  const [collapsed, setCollapsed] = useState<Set<string>>(() => new Set());
  const headRef = useRef<HTMLHeadingElement>(null);
  const jumpBtn = useRef<HTMLButtonElement>(null);
  const jumpRef = useRef<HTMLUListElement>(null);
  const moved = useRef(false);
  const closeJump = useCallback(() => setJumpOpen(false), []);
  useDismiss(jumpOpen, jumpRef, closeJump, jumpBtn);

  // A clean (unedited) draft always restarts from the latest data.
  useEffect(() => {
    if (!app.draft || !app.draft.dirty) {
      app.startDraft();
      setStepRaw(0);
    }
  }, []); // run once on entering the tab

  const n = tree.tops.length;
  const last = n; // index of the Review step
  const cur = Math.min(step, last);

  useEffect(() => {
    resume.editingId = draft?.editingId ?? null;
    resume.step = cur;
  }, [cur, draft?.editingId]);

  // After a step change: back to the top, focus on the step's title.
  useEffect(() => {
    if (!moved.current) return;
    moved.current = false;
    window.scrollTo({ top: 0 });
    headRef.current?.focus({ preventScroll: true });
  }, [cur]);

  useEffect(() => {
    if (!jumpOpen) return;
    jumpRef.current?.querySelector<HTMLButtonElement>('[aria-current="step"]')?.focus();
  }, [jumpOpen]);

  if (!draft) return null;
  if (!n) {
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
  const editing = draft.editingId;

  const go = (i: number) => {
    moved.current = true;
    setJumpOpen(false);
    setImpOpen(null);
    setStepRaw(Math.max(0, Math.min(last, i)));
  };
  const setItem = (id: string, patch: Patch) =>
    app.setDraft(dr => ({ ...dr, items: { ...dr.items, [id]: { ...dc.items[id], ...dr.items[id], ...patch } } }));
  const toggleImp = (id: string) => setImpOpen(o => (o === id ? null : id));
  const toggle = (id: string) =>
    setCollapsed(s => {
      const x = new Set(s);
      if (x.has(id)) x.delete(id);
      else x.add(id);
      return x;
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
      resume.step = 0;
      app.setViewId(id);
      nav('/');
      toast('Check-in saved');
    } catch {
      toast('Could not save. Check your connection and try again.');
    } finally {
      setSaving(false);
    }
  }

  const a = cur < last ? tree.tops[cur] : null;
  const rowProps = { tree, dc, impOpen, toggleImp, setItem, collapsed, toggle };

  const stepper = (
    <div className="stepper">
      <header className="st-head">
        <div className="st-meta">
          <span className="st-kind">
            {editing ? 'Edit check-in' : 'New check-in'}
            {draft.dirty && <span className="st-dirty"> · Unsaved</span>}
          </span>
          <div className="st-jump">
            <button
              ref={jumpBtn}
              type="button"
              className="st-count"
              aria-expanded={jumpOpen}
              aria-controls="st-jump-list"
              aria-label={`${a ? `Area ${cur + 1} of ${n}` : 'Review'}. Jump to another step`}
              onClick={() => setJumpOpen(o => !o)}
            >
              {a ? `${cur + 1} of ${n}` : 'Review'}
              <IconChevron open={jumpOpen} />
            </button>
            {jumpOpen && (
              <ul className="pop st-list" id="st-jump-list" ref={jumpRef} aria-label="Steps">
                {tree.tops.map((t, i) => (
                  <li key={t.id}>
                    <button
                      type="button"
                      aria-current={i === cur ? 'step' : undefined}
                      className={importance(dc, t) === 0 ? 'off' : undefined}
                      onClick={() => go(i)}
                    >
                      <span className="st-li-n">{t.name}</span>
                      <span className="st-li-s">{fmtScore(score(tree, dc, t))}</span>
                    </button>
                  </li>
                ))}
                <li>
                  <button type="button" aria-current={cur === last ? 'step' : undefined} onClick={() => go(last)}>
                    <span className="st-li-n">Review and save</span>
                  </button>
                </li>
              </ul>
            )}
          </div>
        </div>
        <div className="st-title">
          <h1 ref={headRef} tabIndex={-1} id="ci-title">
            {a ? a.name : 'Review'}
          </h1>
          {a && (
            <output className="st-score" aria-label={`${a.name} score`}>
              {fmtScore(score(tree, dc, a))}
            </output>
          )}
        </div>
        <div className="st-prog" aria-hidden="true">
          <i style={{ width: `${(((cur + 1) / (n + 1)) * 100).toFixed(1)}%` }} />
        </div>
      </header>

      {a ? (
        <section className="st-body" aria-labelledby="ci-title" key={a.id}>
          <TopRow a={a} {...rowProps} />
          {tree.kidsOf(a.id).length > 0 && (
            <div className="cr-list">
              {tree.kidsOf(a.id).map(k => (
                <AreaNode key={k.id} a={k} {...rowProps} />
              ))}
            </div>
          )}
          <NoteField
            a={a}
            value={draft.items[a.id]?.note ?? ''}
            open={noteOpen.has(a.id) || !!draft.items[a.id]?.note}
            onOpen={() => setNoteOpen(s => new Set(s).add(a.id))}
            onChange={v => setItem(a.id, { note: v })}
          />
        </section>
      ) : (
        <Review
          tree={tree}
          dc={dc}
          prev={prev}
          draft={draft}
          setDraft={app.setDraft}
          onSubmit={submit}
          onJump={go}
          onDiscard={() => {
            app.startDraft();
            resume.step = 0;
            setStepRaw(0);
            if (editing) nav('/history/' + editing);
          }}
        />
      )}

      <div className="st-bar">
        <div className="st-bar-in">
          <button type="button" onClick={() => go(cur - 1)} disabled={cur === 0}>
            Back
          </button>
          {a ? (
            // Distinct keys: reusing one <button> as it turns into a submit button would submit on the same click.
            <button key="next" type="button" className="pri" onClick={() => go(cur + 1)}>
              {cur === n - 1 ? 'Review' : 'Next'}
            </button>
          ) : (
            <button key="save" type="submit" form="ci-review" className="pri" disabled={saving}>
              {saving ? 'Saving…' : 'Save check-in'}
            </button>
          )}
        </div>
      </div>
    </div>
  );

  return (
    <div className="screen ci-screen">
      {wide ? (
        <div className="ci-grid">
          {stepper}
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
        </div>
      ) : (
        stepper
      )}
    </div>
  );
}

interface RowProps {
  tree: Tree;
  dc: CheckIn;
  impOpen: string | null;
  toggleImp: (id: string) => void;
  setItem: (id: string, patch: Patch) => void;
  collapsed: Set<string>;
  toggle: (id: string) => void;
}

/** "Importance 4" chip; tapping it reveals the 0–5 picker for that row. */
function ImpChip({ a, value, open, onToggle }: { a: Area; value: number; open: boolean; onToggle: () => void }) {
  return (
    <button
      type="button"
      className={`chip${value === 0 ? ' chip-off' : ''}`}
      aria-expanded={open}
      aria-controls={`imp-${a.id}`}
      aria-label={`Importance of ${a.name}: ${value}${value === 0 ? ', not counted' : ''}`}
      data-chip={a.id}
      onClick={onToggle}
    >
      Importance {value}
    </button>
  );
}

function ImpPicker({ a, value, onChange, onClose }: { a: Area; value: number; onChange: (v: number) => void; onClose: () => void }) {
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    ref.current?.querySelector<HTMLInputElement>('input:checked')?.focus();
  }, []);
  const close = () => {
    onClose();
    document.querySelector<HTMLButtonElement>(`[data-chip="${a.id}"]`)?.focus();
  };
  return (
    <div
      className="imp-pop"
      id={`imp-${a.id}`}
      ref={ref}
      onKeyDown={e => {
        if (e.key === 'Escape' || e.key === 'Enter') {
          e.preventDefault();
          close();
        }
      }}
      // A tap or click picks and closes; arrow keys (clicks with detail 0) keep it open.
      onClick={e => {
        if (e.detail > 0 && (e.target as HTMLElement).closest('label')) close();
      }}
    >
      <Importance id={a.id} name={a.name} value={value} onChange={onChange} />
      <span className="imp-help">0 = not counted for now</span>
    </div>
  );
}

/** The step's own area: importance, and its slider when it has no sub-areas. */
function TopRow({ a, tree, dc, impOpen, toggleImp, setItem }: RowProps & { a: Area }) {
  const it = dc.items[a.id];
  const leaf = tree.kidsOf(a.id).length === 0;
  const v = it.score ?? 5;
  const sid = `s-${a.id}`;
  return (
    <div className={`cr cr-top-area${it.importance === 0 ? ' off' : ''}`}>
      <div className="cr-line">
        <ImpChip a={a} value={it.importance} open={impOpen === a.id} onToggle={() => toggleImp(a.id)} />
      </div>
      {impOpen === a.id && (
        <ImpPicker a={a} value={it.importance} onChange={w => setItem(a.id, { importance: w })} onClose={() => toggleImp(a.id)} />
      )}
      {leaf && (
        <label htmlFor={sid} className="sr-only">
          {a.name}, 0 to 10
        </label>
      )}
      {leaf && (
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
      )}
    </div>
  );
}

function AreaNode(props: RowProps & { a: Area }) {
  const { a, tree, dc, impOpen, toggleImp, setItem, collapsed, toggle } = props;
  const kids = tree.kidsOf(a.id);
  const it = dc.items[a.id];
  const off = it.importance === 0;
  const picker = impOpen === a.id && (
    <ImpPicker a={a} value={it.importance} onChange={w => setItem(a.id, { importance: w })} onClose={() => toggleImp(a.id)} />
  );
  const chip = <ImpChip a={a} value={it.importance} open={impOpen === a.id} onToggle={() => toggleImp(a.id)} />;
  if (!kids.length) {
    const v = it.score ?? 5;
    const sid = `s-${a.id}`;
    return (
      <div className={`cr${off ? ' off' : ''}`}>
        <div className="cr-line">
          <label htmlFor={sid} className="cr-name">
            {a.name}
          </label>
          {chip}
          <output htmlFor={sid} className="cr-val">
            {v}
          </output>
        </div>
        {picker}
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
      </div>
    );
  }
  const open = !collapsed.has(a.id);
  const gid = `g-${a.id}`;
  return (
    <div className={`cg${off ? ' off' : ''}`}>
      <div className="cr cg-head">
        <div className="cr-line">
          <button type="button" className="chev cr-name" aria-expanded={open} aria-controls={gid} onClick={() => toggle(a.id)}>
            <IconChevron open={open} />
            <span>{a.name}</span>
          </button>
          {chip}
          <output className="cr-val" aria-label={`${a.name} score`}>
            {fmtScore(score(tree, dc, a))}
          </output>
        </div>
        {picker}
      </div>
      <div className="cg-kids" id={gid} hidden={!open}>
        {open && kids.map(k => <AreaNode key={k.id} {...props} a={k} />)}
      </div>
    </div>
  );
}

function NoteField({
  a,
  value,
  open,
  onOpen,
  onChange,
}: {
  a: Area;
  value: string;
  open: boolean;
  onOpen: () => void;
  onChange: (v: string) => void;
}) {
  const ref = useRef<HTMLTextAreaElement>(null);
  const opened = useRef(false);
  useEffect(() => {
    if (open && opened.current) ref.current?.focus();
    opened.current = false;
  }, [open]);
  if (!open) {
    return (
      <button
        type="button"
        className="link note-add"
        aria-expanded={false}
        onClick={() => {
          opened.current = true;
          onOpen();
        }}
      >
        + Add note
      </button>
    );
  }
  return (
    <label className="note">
      <span className="note-l">Note on {a.name}</span>
      <textarea ref={ref} rows={2} maxLength={1000} value={value} onChange={e => onChange(e.target.value)} />
    </label>
  );
}

interface Change {
  a: Area;
  top: Area;
  from: number | null;
  to: number | null;
  wFrom: number;
  wTo: number;
}

function changes(tree: Tree, dc: CheckIn, prev: CheckIn | null): Change[] {
  if (!prev) return [];
  const out: Change[] = [];
  const walk = (a: Area, top: Area) => {
    const s = score(tree, dc, a);
    const ps = score(tree, prev, a);
    const w = importance(dc, a);
    const pw = importance(prev, a);
    const sc = s != null && ps != null && r1(s) !== r1(ps);
    if (sc || w !== pw) out.push({ a, top, from: ps, to: s, wFrom: pw, wTo: w });
    for (const k of tree.kidsOf(a.id)) walk(k, top);
  };
  for (const t of tree.tops) walk(t, t);
  return out;
}

function Review({
  tree,
  dc,
  prev,
  draft,
  setDraft,
  onSubmit,
  onJump,
  onDiscard,
}: {
  tree: Tree;
  dc: CheckIn;
  prev: CheckIn | null;
  draft: Draft;
  setDraft: (fn: (d: Draft) => Draft) => void;
  onSubmit: (e: FormEvent) => void;
  onJump: (step: number) => void;
  onDiscard: () => void;
}) {
  const o = overall(tree, dc);
  const po = overall(tree, prev);
  const d = o != null && po != null ? r1(o - po) : null;
  const list = changes(tree, dc, prev);
  return (
    <form className="st-body review" id="ci-review" onSubmit={onSubmit} autoComplete="off" aria-labelledby="ci-title">
      <label className="date-field">
        <span>Date</span>
        <input
          type="date"
          required
          value={draft.date}
          max="2100-12-31"
          onChange={e => setDraft(dr => ({ ...dr, date: e.target.value }))}
        />
      </label>
      <div className="ci-sum" aria-live="polite">
        <span className="ci-sum-l">Overall</span>
        <b>{fmtOverall(o)}</b>
        {d ? <span className={d > 0 ? 'up' : 'dn'}>{fmtChange(d, true)}</span> : null}
        <span className="ci-sum-m">{prev ? `vs ${fmtOverall(po)} on ${fmtDate(prev.date)}` : 'first check-in'}</span>
      </div>
      {prev && (
        <>
          <h2 className="rv-h">{list.length ? `Changed since ${fmtDate(prev.date)}` : `No changes since ${fmtDate(prev.date)}`}</h2>
          {list.length > 0 && (
            <ul className="rv-list">
              {list.map(x => {
                const ds = x.from != null && x.to != null ? fmtChange(x.to - x.from) : '';
                const dw = x.wTo - x.wFrom;
                return (
                  <li key={x.a.id}>
                    <button
                      type="button"
                      onClick={() => onJump(tree.tops.indexOf(x.top))}
                      aria-label={`${x.a.name}: edit`}
                    >
                      <span className="rv-n">
                        {x.a.name}
                        {x.top !== x.a && <small> · {x.top.name}</small>}
                      </span>
                      <span className="rv-d">
                        {ds && (
                          <span>
                            {fmtScore(x.from)} → {fmtScore(x.to)} <b className={ds.startsWith('+') ? 'up' : 'dn'}>{ds}</b>
                          </span>
                        )}
                        {dw !== 0 && (
                          <span>
                            importance {x.wFrom} → {x.wTo}
                          </span>
                        )}
                      </span>
                    </button>
                  </li>
                );
              })}
            </ul>
          )}
        </>
      )}
      <label className="rl" htmlFor="refl">
        Reflection
      </label>
      <textarea
        id="refl"
        maxLength={5000}
        rows={3}
        placeholder="What changed since last time? What one thing will you do before the next check-in?"
        value={draft.reflection}
        onChange={e => setDraft(dr => ({ ...dr, reflection: e.target.value }))}
      />
      {draft.dirty && (
        <div className="acts">
          <button type="button" className="danger-ghost" onClick={onDiscard}>
            Discard changes
          </button>
        </div>
      )}
    </form>
  );
}
