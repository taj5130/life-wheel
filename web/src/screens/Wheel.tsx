import { useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { Crumbs } from '../components/Crumbs';
import { IconChevron, IconData } from '../components/Icons';
import { Wheel } from '../components/Wheel';
import { daysBetween, fmtChange, fmtDate, fmtOverall, fmtScore, r1, today } from '../lib/format';
import { focus, importance, insights, liveKids, overall, score, type FocusRow, type Tree } from '../lib/scoring';
import type { CheckIn } from '../lib/types';
import { pathBelow, useApp } from '../state/app';
import { useToast } from '../state/toast';

export function WheelScreen() {
  const app = useApp();
  const toast = useToast();
  const nav = useNavigate();
  const { tree, checkIns, latest, rootId, setRootId } = app;
  const viewed = app.viewId ? checkIns.find(c => c.id === app.viewId) ?? null : null;
  const c = viewed ?? latest;
  const prev = app.prevOf(c);
  const o = overall(tree, c);
  const po = overall(tree, prev);
  const dO = o != null && po != null ? r1(o - po) : null;
  const days = latest ? daysBetween(latest.date, today()) : null;
  const scopeArea = rootId ? tree.byId.get(rootId) ?? null : null;

  const header = (
    <div className="screen-head wheel-head">
      <div className="kpis">
        <div className="k k-big">
          <b>
            {fmtOverall(o)}
            {dO ? <span className={dO > 0 ? 'chg up' : 'chg dn'}>{fmtChange(dO, true)}</span> : null}
          </b>
          <span>weighted score{viewed && viewed !== latest ? ` on ${fmtDate(viewed.date)}` : ''}</span>
        </div>
        <div className="k">
          <b>{checkIns.length}</b>
          <span>{checkIns.length === 1 ? 'check-in' : 'check-ins'}</span>
        </div>
        <div className="k k-wrap">
          <b>{days == null ? '–' : days}</b>
          <span>{days === 1 ? 'day' : 'days'} since last check-in</span>
        </div>
      </div>
      <Link to="/data" className="icon-btn" aria-label="Data: export, import, erase" title="Data">
        <IconData />
      </Link>
    </div>
  );

  if (!tree.areas.length) {
    return (
      <div className="screen">
        {header}
        <div className="panel empty-start">
          <h2>Start your wheel</h2>
          <p>Pick the areas of your life you want to rate. You can rename, add and remove them any time.</p>
          <div className="acts">
            <button
              type="button"
              className="pri"
              onClick={async () => {
                try {
                  await app.mutate(s => s.seedStarterAreas());
                } catch {
                  toast('Could not add the areas. Try again.');
                }
              }}
            >
              Start with suggested areas
            </button>
            <button type="button" onClick={() => nav('/areas')}>
              Start from scratch
            </button>
          </div>
        </div>
      </div>
    );
  }

  const rows = focus(tree, c, prev, rootId);
  const zero = (rootId ? tree.kidsOf(rootId) : tree.tops).filter(a => importance(c, a) === 0);

  return (
    <div className="screen">
      {header}
      {viewed && viewed !== latest && (
        <p className="banner">
          Viewing {fmtDate(viewed.date)} ·{' '}
          <button type="button" className="link" onClick={() => app.setViewId(null)}>
            Back to latest
          </button>
        </p>
      )}
      <div className="wheel-grid">
        <section className="wheel-col" aria-label="Wheel">
          <Crumbs tree={tree} rootId={rootId} onPick={setRootId} />
          <Wheel
            tree={tree}
            checkIn={c}
            prev={prev}
            scopeId={rootId}
            onDrill={setRootId}
            label={wheelLabel(tree, c, rootId)}
          />
          {zero.length > 0 && <p className="legend">Left off the wheel at importance 0: {zero.map(a => a.name).join(', ')}.</p>}
          <p className="legend legend-1">
            <span>
              <i className="lg-w" />
              Width = importance, fill = score
            </span>
            <span>
              <i className="lg-g" />
              Previous
            </span>
            <span className="wide-only">Click a sliced wedge to open it</span>
          </p>
        </section>
        <section className="focus" aria-labelledby="focus-h">
          {!c ? (
            <div className="panel">
              <h2 id="focus-h">No check-ins yet</h2>
              <p className="hint">Rate each area to draw your wheel and see where to focus.</p>
              <div className="acts">
                <button type="button" className="pri" onClick={() => nav('/check-in')}>
                  Do your first check-in
                </button>
              </div>
            </div>
          ) : (
            <FocusList key={rootId ?? ''} tree={tree} c={c} prev={prev} rows={rows} scopeId={rootId} scopeName={scopeArea?.name ?? null} onDrill={setRootId} />
          )}
        </section>
      </div>
    </div>
  );
}

function wheelLabel(tree: Tree, c: CheckIn | null, rootId: string | null) {
  const S = rootId ? tree.kidsOf(rootId) : tree.tops;
  return 'Life wheel: ' + S.map(a => `${a.name} ${fmtScore(score(tree, c, a))}, importance ${importance(c, a)}`).join('; ');
}

const TOP = 3;

function FocusList({
  tree,
  c,
  prev,
  rows,
  scopeId,
  scopeName,
  onDrill,
}: {
  tree: Tree;
  c: CheckIn;
  prev: CheckIn | null;
  rows: FocusRow[];
  scopeId: string | null;
  scopeName: string | null;
  onDrill: (id: string) => void;
}) {
  const ranked = rows.filter(r => r.priority > 0);
  const mx = Math.max(0.0001, ...rows.map(r => r.priority));
  const name = (id: string) => tree.byId.get(id)?.name ?? '';
  const dragPath = (r: FocusRow) => {
    const a = tree.byId.get(r.areaId);
    const leaf = r.drag ? tree.byId.get(r.drag.leafId) : null;
    return a && leaf ? pathBelow(tree, a, leaf) : [];
  };
  const notes = insights(tree, c, prev, scopeId);
  const [open, setOpen] = useState<Set<string>>(() => new Set());
  const [all, setAll] = useState(false);
  const [insOpen, setInsOpen] = useState(false);
  const shown = all ? rows : rows.slice(0, TOP);
  const toggle = (id: string) =>
    setOpen(s => {
      const n = new Set(s);
      if (n.has(id)) n.delete(id);
      else n.add(id);
      return n;
    });

  return (
    <>
      <h2 id="focus-h">{scopeName ? `Where to focus in ${scopeName}` : 'Where to focus'}</h2>
      <p className="lead">
        {ranked.length ? (
          <>
            Next: <b>{name(ranked[0].areaId)}</b>
            {ranked[0].drag ? ` (mostly ${dragPath(ranked[0]).join(' › ').toLowerCase()})` : ''}
            {ranked[1] ? `, then ${name(ranked[1].areaId)}` : ''}.
          </>
        ) : (
          'Everything here is at 10. Enjoy it.'
        )}
      </p>
      <ol className="flist">
        {shown.map(r => {
          const a = tree.byId.get(r.areaId)!;
          const hasKids = tree.kidsOf(a.id).length > 0;
          const K = liveKids(tree, c, a);
          const dp = dragPath(r);
          const branch = dp[0];
          const chg = fmtChange(r.scoreChange);
          const isOpen = open.has(r.areaId);
          const did = `fd-${r.areaId}`;
          return (
            <li key={r.areaId} className={`${r.hot ? 'hot' : ''}${r.importance === 0 ? ' off' : ''}`}>
              <div className="fn">
                {hasKids ? (
                  <button type="button" className="drill" onClick={() => onDrill(a.id)} aria-label={`${a.name}: open its sub-areas`}>
                    {a.name} <span aria-hidden="true">›</span>
                  </button>
                ) : (
                  <b>{a.name}</b>
                )}
                <button
                  type="button"
                  className="fs ftog"
                  aria-expanded={isOpen}
                  aria-controls={did}
                  aria-label={`${a.name}: score ${fmtScore(r.score)}${chg ? ` (${chg})` : ''}, importance ${r.importance}. Details`}
                  onClick={() => toggle(r.areaId)}
                >
                  <span>
                    {fmtScore(r.score)}
                    {chg && <span className={chg.startsWith('+') ? 'up' : 'dn'}> {chg}</span>} · importance {r.importance}
                    {r.importanceChange > 0 ? ' ↑' : r.importanceChange < 0 ? ' ↓' : ''}
                  </span>
                  <IconChevron open={isOpen} />
                </button>
              </div>
              <div className="bar" aria-hidden="true">
                <i style={{ width: `${((r.priority / mx) * 100).toFixed(1)}%` }} />
              </div>
              <div id={did} hidden={!isOpen}>
                {isOpen && (
                  <>
                    <div className="fx">
                      {r.importance === 0
                        ? 'Importance 0: not counted right now'
                        : `Importance ${r.importance} × (10 − ${fmtScore(r.score)}) = ${fmtScore(r.priority)}`}
                    </div>
                    {K.length > 0 && (
                      <div className="kx">
                        {K.map((k, i) => (
                          <span key={k.id}>
                            {i > 0 && ' · '}
                            {k.name === branch ? (
                              <b>
                                {k.name} {fmtScore(score(tree, c, k))}
                              </b>
                            ) : (
                              `${k.name} ${fmtScore(score(tree, c, k))}`
                            )}
                          </span>
                        ))}
                        {r.drag && dp.length > 1 && (
                          <div>
                            Deepest drag:{' '}
                            <b>
                              {dp.join(' › ')} {fmtScore(r.drag.score)}
                            </b>
                          </div>
                        )}
                      </div>
                    )}
                  </>
                )}
              </div>
            </li>
          );
        })}
      </ol>
      {rows.length > TOP && (
        <button type="button" className="link more" aria-expanded={all} onClick={() => setAll(v => !v)}>
          {all ? 'Show top 3 only' : `Show all ${rows.length} areas`}
        </button>
      )}
      {notes.length > 0 && (
        <div className="ins">
          <button type="button" className="ins-tog" aria-expanded={insOpen} aria-controls="ins-list" onClick={() => setInsOpen(v => !v)}>
            <span>
              {notes.length} {notes.length === 1 ? 'thing' : 'things'} worth noticing
            </span>
            <IconChevron open={insOpen} />
          </button>
          <ul id="ins-list" hidden={!insOpen}>
            {notes.map((x, i) => (
              <li key={i}>
                {x.kind === 'lowImportanceHighScore' ? (
                  <>
                    <b>{name(x.areaId)}</b> scores {fmtScore(x.score)} at importance {x.importance}. Is it taking time from
                    something that matters more?
                  </>
                ) : (
                  <>
                    <b>{name(x.areaId)}</b> rose in importance ({x.fromImportance} → {x.toImportance}) but its score hasn't
                    followed ({fmtScore(x.fromScore)} → {fmtScore(x.toScore)}).
                  </>
                )}
              </li>
            ))}
          </ul>
        </div>
      )}
    </>
  );
}
