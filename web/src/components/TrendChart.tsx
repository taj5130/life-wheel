// Small multiple: solid line = score (0–10), dashed line = importance × 2 (so 5 reaches the top).
import { fmtShortDate, parseDate } from '../lib/format';
import { importance, score, type Tree } from '../lib/scoring';
import type { Area, CheckIn } from '../lib/types';
import { useSize } from './useWidth';

export function TrendChart({ tree, area, checkIns }: { tree: Tree; area: Area; checkIns: CheckIn[] }) {
  const [ref, { w: W, h: H }] = useSize<HTMLDivElement>();
  const C = checkIns;
  let svg = null;
  if (W > 0 && H > 0 && C.length) {
    const t0 = parseDate(C[0].date).getTime();
    const span = parseDate(C[C.length - 1].date).getTime() - t0;
    const X = (c: CheckIn) => (span ? 8 + ((W - 16) * (parseDate(c.date).getTime() - t0)) / span : W / 2);
    const Y = (v: number) => 6 + (H - 12) * (1 - v / 10);
    const S = C.map(c => [X(c), score(tree, c, area)] as const)
      .filter((q): q is readonly [number, number] => q[1] != null)
      .map(q => [q[0], Y(q[1])] as const);
    const M = C.map(c => [X(c), Y(importance(c, area) * 2)] as const);
    const d = (pts: readonly (readonly [number, number])[]) => 'M' + pts.map(q => `${q[0].toFixed(1)} ${q[1].toFixed(1)}`).join('L');
    const lastS = S[S.length - 1];
    const lastM = M[M.length - 1];
    svg = (
      <svg width={W} height={H} aria-hidden="true">
        {[0, 5, 10].map(v => (
          <line key={v} className="tg" x1={0} x2={W} y1={Y(v)} y2={Y(v)} />
        ))}
        {M.length > 1 && <path className="tl-imp" d={d(M)} />}
        {S.length > 1 && <path className="tl-score" d={d(S)} />}
        {lastM && <circle cx={lastM[0]} cy={lastM[1]} r={3.5} className="td-imp" />}
        {lastS && <circle cx={lastS[0]} cy={lastS[1]} r={4} className="td-score" />}
      </svg>
    );
  }
  const desc = C.map(c => `${fmtShortDate(c.date)}: score ${fmtNum(score(tree, c, area))}, importance ${importance(c, area)}`).join('; ');
  return (
    <>
      <div className="tf" ref={ref} role="img" aria-label={`${area.name} over time. ${desc}`}>
        {svg}
      </div>
      {C.length > 0 && (
        <div className="tx" aria-hidden="true">
          <span>{fmtShortDate(C[0].date)}</span>
          {C.length > 1 && <span>{fmtShortDate(C[C.length - 1].date)}</span>}
        </div>
      )}
    </>
  );
}

const fmtNum = (v: number | null) => (v == null ? 'none' : String(Math.round(v * 10) / 10));
