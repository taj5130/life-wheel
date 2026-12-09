import { useState } from 'react';
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom';
import { Crumbs } from '../components/Crumbs';
import { IconBack } from '../components/Icons';
import { TrendChart } from '../components/TrendChart';
import { Wheel } from '../components/Wheel';
import { fmtDate, fmtOverall, fmtScore } from '../lib/format';
import { importance, overall, score } from '../lib/scoring';
import type { CheckIn } from '../lib/types';
import { useApp } from '../state/app';
import { useToast } from '../state/toast';
import { Confirm } from '../components/Confirm';

export function HistoryScreen() {
  const [params, setParams] = useSearchParams();
  const view = params.get('view') === 'trends' ? 'trends' : 'list';
  return (
    <div className="screen">
      <div className="screen-head">
        <h1 className="title">History</h1>
        <div className="seg" role="tablist" aria-label="History view">
          <button type="button" role="tab" aria-selected={view === 'list'} onClick={() => setParams({})}>
            Check-ins
          </button>
          <button type="button" role="tab" aria-selected={view === 'trends'} onClick={() => setParams({ view: 'trends' })}>
            Trends
          </button>
        </div>
      </div>
      {view === 'list' ? <CheckInList /> : <Trends />}
    </div>
  );
}

function CheckInList() {
  const app = useApp();
  const { id } = useParams();
  const { tree, checkIns } = app;
  if (!checkIns.length)
    return (
      <div className="panel">
        <p>Your check-ins will be listed here.</p>
        <div className="acts">
          <Link to="/check-in" className="btn pri">
            Do your first check-in
          </Link>
        </div>
      </div>
    );
  const list = checkIns.slice().reverse();
  const selected = (id && checkIns.find(c => c.id === id)) || null;
  const shown = selected ?? list[0];
  return (
    <div className={`hist-grid${selected ? ' has-detail' : ''}`}>
      <ul className="hist" aria-label="Check-ins, newest first">
        {list.map(c => (
          <li key={c.id}>
            <Link to={`/history/${c.id}`} className={`hist-row${c.id === shown.id ? ' on' : ''}`} aria-current={c.id === shown.id ? 'true' : undefined}>
              <span className="hs">{fmtOverall(overall(tree, c))}</span>
              <span className="hm">
                <span className="hd">{fmtDate(c.date)}</span>
                {c.reflection ? <span className="hr">{c.reflection}</span> : <span className="hr muted">No reflection</span>}
              </span>
            </Link>
          </li>
        ))}
      </ul>
      <Detail c={shown} key={shown.id} />
    </div>
  );
}

function Detail({ c }: { c: CheckIn }) {
  const app = useApp();
  const toast = useToast();
  const nav = useNavigate();
  const [ask, setAsk] = useState(false);
  const { tree } = app;
  const prev = app.prevOf(c);
  const [scope, setScope] = useState<string | null>(null);
  const notes = tree.tops.filter(a => c.items[a.id]?.note);

  async function remove() {
    setAsk(false);
    const copy = c;
    try {
      await app.mutate(s => s.deleteCheckIn(copy.id));
      nav('/history');
      toast(`Check-in from ${fmtDate(copy.date)} deleted`, async () => {
        try {
          await app.mutate(s =>
            s.saveCheckIn({
              id: null,
              date: copy.date,
              reflection: copy.reflection,
              items: Object.entries(copy.items)
                .filter(([aid]) => app.allAreas.some(a => a.id === aid))
                .map(([areaId, it]) => ({ areaId, ...it })),
            }),
          );
        } catch {
          toast('Could not restore it. Try again.');
        }
      });
    } catch {
      toast('Could not delete. Try again.');
    }
  }

  return (
    <article className="detail" aria-labelledby="detail-h">
      <Link to="/history" className="back">
        <IconBack /> All check-ins
      </Link>
      <div className="detail-head">
        <div>
          <h2 id="detail-h">{fmtDate(c.date)}</h2>
          <p className="hint">
            Overall <b className="num">{fmtOverall(overall(tree, c))}</b>
            {prev ? ` · previous ${fmtOverall(overall(tree, prev))} on ${fmtDate(prev.date)}` : ' · first check-in'}
          </p>
        </div>
        <div className="acts tight">
          <button
            type="button"
            onClick={() => {
              app.setViewId(c.id);
              app.setRootId(null);
              nav('/');
            }}
          >
            Show on wheel
          </button>
          <button
            type="button"
            onClick={() => {
              app.startDraft(c.id);
              nav('/check-in');
            }}
          >
            Edit
          </button>
          <button type="button" className="danger-ghost" onClick={() => setAsk(true)}>
            Delete
          </button>
        </div>
      </div>
      <Crumbs tree={tree} rootId={scope} onPick={setScope} />
      <Wheel tree={tree} checkIn={c} prev={prev} scopeId={scope} onDrill={setScope} maxHeight={440} label={`Wheel for ${fmtDate(c.date)}`} />
      {c.reflection && (
        <section>
          <h3>Reflection</h3>
          <p className="prose">{c.reflection}</p>
        </section>
      )}
      {notes.length > 0 && (
        <section>
          <h3>Notes</h3>
          <dl className="notes">
            {notes.map(a => (
              <div key={a.id}>
                <dt>
                  {a.name} <span className="muted">{fmtScore(score(tree, c, a))} · importance {importance(c, a)}</span>
                </dt>
                <dd>{c.items[a.id].note}</dd>
              </div>
            ))}
          </dl>
        </section>
      )}
      {ask && (
        <Confirm title="Delete this check-in?" confirmLabel="Delete" danger onConfirm={remove} onCancel={() => setAsk(false)}>
          <p>The check-in from {fmtDate(c.date)} will be removed. You can undo right after.</p>
        </Confirm>
      )}
    </article>
  );
}

function Trends() {
  const app = useApp();
  const { tree, checkIns, latest, rootId, setRootId } = app;
  const S = rootId ? tree.kidsOf(rootId) : tree.tops;
  if (!latest || !S.length) return <p className="empty">Trends appear after your first check-in.</p>;
  return (
    <>
      <Crumbs tree={tree} rootId={rootId} onPick={setRootId} />
      <p className="legend">
        <span>
          <i className="lg-s" />
          Score (0–10)
        </span>
        <span>
          <i className="lg-i" />
          Importance (0–5, same top)
        </span>
      </p>
      <div className="trends">
        {S.map(a => {
          const kids = tree.kidsOf(a.id).length > 0;
          return (
            <div key={a.id} className={kids ? 'tc tc-drill' : 'tc'}>
              <div className="th">
                {kids ? (
                  <button type="button" className="tc-open" onClick={() => setRootId(a.id)} aria-label={`${a.name}: open its sub-areas`}>
                    {a.name} <span aria-hidden="true">›</span>
                  </button>
                ) : (
                  <b>{a.name}</b>
                )}
                <span>
                  {fmtScore(score(tree, latest, a))} · importance {importance(latest, a)}
                </span>
              </div>
              <TrendChart tree={tree} area={a} checkIns={checkIns} />
            </div>
          );
        })}
      </div>
    </>
  );
}
