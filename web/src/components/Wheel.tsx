// The life wheel (spec section 5), drawn as SVG at the container's real pixel size.
import { useEffect, useMemo, useState, type ReactElement } from 'react';
import { fmtOverall, fmtScore } from '../lib/format';
import { focus, importance, leaves, overall, score, type Tree } from '../lib/scoring';
import type { CheckIn } from '../lib/types';
import { textWidth, useSize } from './useWidth';

interface Props {
  tree: Tree;
  checkIn: CheckIn | null;
  prev: CheckIn | null;
  scopeId: string | null;
  onDrill?: (areaId: string) => void;
  /** Largest height to use; the wheel is square and only as tall as it needs. */
  maxHeight?: number;
  label?: string;
}

const clamp10 = (v: number) => Math.max(0, Math.min(10, v));
const f1 = (n: number) => n.toFixed(1);

let fontsReady = false;

export function Wheel({ tree, checkIn: c, prev, scopeId, onDrill, maxHeight = 620, label }: Props) {
  const [ref, { w: W }] = useSize<HTMLDivElement>();
  const [intro, setIntro] = useState(true);
  const [, setFontTick] = useState(0);

  useEffect(() => {
    const t = window.setTimeout(() => setIntro(false), 900);
    return () => window.clearTimeout(t);
  }, []);
  // Re-measure labels once the web fonts have loaded.
  useEffect(() => {
    if (fontsReady || !document.fonts) return;
    let alive = true;
    document.fonts.ready.then(() => {
      fontsReady = true;
      if (alive) setFontTick(t => t + 1);
    });
    return () => {
      alive = false;
    };
  }, []);

  const scope = scopeId ? tree.kidsOf(scopeId) : tree.tops;
  const V = scope.filter(a => importance(c, a) > 0);
  const narrow = W < 520;
  const lab = narrow ? (V.length <= 4 ? 100 : 56) : 128;
  // Height: just enough for the largest wheel the width allows, within maxHeight.
  const H = Math.max(200, Math.min(maxHeight, Math.round(Math.max(70, W / 2 - lab) * 2 + 60)));

  const hot = useMemo(
    () => new Set(focus(tree, c, prev, scopeId).filter(r => r.hot).map(r => r.areaId)),
    [tree, c, prev, scopeId],
  );

  let body: ReactElement | null = null;
  if (W > 0) {
    const R = Math.max(70, Math.min(W / 2 - lab, H / 2 - 30));
    const r0 = 0.25 * R;
    const cx = W / 2;
    const cy = H / 2;
    const rad = (v: number) => r0 + ((R - r0) * clamp10(v)) / 10;
    const P = (r: number, a: number) => `${f1(cx + r * Math.cos(a))} ${f1(cy + r * Math.sin(a))}`;
    const sector = (ri: number, ro: number, a0: number, a1: number) => {
      const L = a1 - a0 > Math.PI ? 1 : 0;
      return `M${P(ri, a0)}L${P(ro, a0)}A${f1(ro)} ${f1(ro)} 0 ${L} 1 ${P(ro, a1)}L${P(ri, a1)}A${f1(ri)} ${f1(ri)} 0 ${L} 0 ${P(ri, a0)}Z`;
    };
    const arc = (r: number, a0: number, a1: number) =>
      `M${P(r, a0)}A${f1(r)} ${f1(r)} 0 ${a1 - a0 > Math.PI ? 1 : 0} 1 ${P(r, a1)}`;

    const tw = V.reduce((s, a) => s + importance(c, a), 0) || 1;
    const fontPx = narrow ? 13 : 14;
    const lineH = fontPx + 3;
    const wedges: ReactElement[] = [];
    const labels: ReactElement[] = [];
    let ang = -Math.PI / 2;

    for (const ar of V) {
      const span = (2 * Math.PI * importance(c, ar)) / tw;
      const gp = Math.min(0.025, span * 0.08);
      const a0 = ang + gp;
      const a1 = ang + span - gp;
      const m = ang + span / 2;
      ang += span;
      const s = score(tree, c, ar);
      const ps = score(tree, prev, ar);
      const isHot = hot.has(ar.id);
      const drill = tree.kidsOf(ar.id).length > 0 && !!onDrill;
      const click = drill ? () => onDrill!(ar.id) : undefined;
      const cls = (base: string) => `${base}${isHot ? ' hot' : ''}${drill ? ' dr' : ''}`;

      const parts: ReactElement[] = [<path key="bg" className={cls('bgw')} d={sector(r0, R, a0, a1)} onClick={click} />];
      let b = a0;
      leaves(tree, c, ar).forEach((l, i) => {
        const sub = (a1 - a0) * l.share;
        const gk = Math.min(0.007, sub * 0.12);
        const ls = score(tree, c, l.area);
        if (sub > 0 && ls != null && ls > 0) {
          const name = l.area === ar ? ar.name : pathNames(tree, ar.id, l.area.id).join(' › ');
          parts.push(
            <path
              key={i}
              className={cls('pet')}
              d={sector(r0, rad(ls), b + (b > a0 ? gk : 0), b + sub - (b + sub < a1 - 1e-6 ? gk : 0))}
              onClick={click}
            >
              <title>{`${name}: ${fmtScore(ls)}/10`}</title>
            </path>,
          );
        }
        b += sub;
      });
      if (ps != null) parts.push(<path key="ghost" className="ghost" d={arc(rad(ps), a0, a1)} />);
      wedges.push(
        <g key={ar.id} data-area={ar.id}>
          {parts}
        </g>,
      );

      // Label outside the rim at the mid-angle.
      const cs = Math.cos(m);
      const sn = Math.sin(m);
      const anchor = Math.abs(cs) < 0.25 ? 'middle' : cs > 0 ? 'start' : 'end';
      const lx = cx + (R + 10) * cs;
      const ly = cy + (R + 10) * sn;
      const sv = fmtScore(s);
      const room = anchor === 'middle' ? Math.min(W - 8, 2 * Math.min(lx, W - lx) - 8) : anchor === 'start' ? W - lx - 4 : lx - 4;
      const lines = labelLines(ar.name, sv, room, fontPx);
      const n = lines.length;
      const y0 = sn > 0.6 ? ly + fontPx : sn < -0.6 ? ly - 4 - (n - 1) * lineH : ly + 5 - ((n - 1) * lineH) / 2;
      labels.push(
        <text
          key={ar.id}
          className={drill ? 'wl-label dr' : 'wl-label'}
          x={f1(lx)}
          y={f1(y0)}
          textAnchor={anchor}
          style={{ fontSize: fontPx }}
          onClick={click}
        >
          <title>{`${ar.name}: ${sv}`}</title>
          {lines.map((ln, i) => (
            <tspan key={i} x={f1(lx)} dy={i ? lineH : 0}>
              {ln.text}
              {ln.score != null && (
                <tspan className={isHot ? 'lv hot' : 'lv'}>
                  {ln.text ? ' ' : ''}
                  {ln.score}
                </tspan>
              )}
            </tspan>
          ))}
        </text>,
      );
    }

    const o = scopeId ? score(tree, c, tree.byId.get(scopeId)) : overall(tree, c);
    const big = Math.round(Math.min(34, r0 * 0.55));
    const centre = V.length ? (
      <g className="ctr-g">
        <circle cx={f1(cx)} cy={f1(cy)} r={f1(r0 - 2)} className="ctr-bg" />
        <text className="ctr" x={f1(cx)} y={f1(cy + (r0 < 60 ? big * 0.35 : 8))} textAnchor="middle" style={{ fontSize: big }}>
          {fmtOverall(o)}
        </text>
        {r0 >= 60 && (
          <text className="ctr2" x={f1(cx)} y={f1(cy + 28)} textAnchor="middle">
            weighted
          </text>
        )}
      </g>
    ) : (
      <text className="ctr2" x={f1(cx)} y={f1(cy)} textAnchor="middle">
        {scope.length ? 'Everything here is at importance 0' : 'No areas yet'}
      </text>
    );

    body = (
      <svg
        className={intro ? 'wheel intro' : 'wheel'}
        width={W}
        height={H}
        viewBox={`0 0 ${W} ${H}`}
        role="img"
        aria-label={label || 'Life wheel'}
      >
        {[2, 4, 6, 8, 10].map(v => (
          <circle key={v} className="ring" cx={f1(cx)} cy={f1(cy)} r={f1(rad(v))} />
        ))}
        {wedges}
        {labels}
        {centre}
      </svg>
    );
  }

  return (
    <div className="fig" ref={ref} style={{ height: W ? H : 320 }}>
      {body}
    </div>
  );
}

function pathNames(tree: Tree, ancId: string, leafId: string): string[] {
  const out: string[] = [];
  let x = tree.byId.get(leafId) ?? null;
  let i = 0;
  while (x && i++ < 40) {
    out.unshift(x.name);
    if (x.id === ancId) break;
    x = tree.parentOf(x);
  }
  return out;
}

interface Line {
  text: string;
  score?: string;
}

/** Fit "name score" into `room` px: one line if it fits, else wrap the name over two lines (truncating with "…"). */
function labelLines(name: string, sv: string, room: number, px: number): Line[] {
  const wN = (s: string) => textWidth(s, px, 400);
  const wS = textWidth(' ' + sv, px, 700);
  if (wN(name) + wS <= room) return [{ text: name, score: sv }];
  const words = name.split(/\s+/);
  const lines: string[] = [];
  let cur = '';
  for (const w of words) {
    const next = cur ? cur + ' ' + w : w;
    if (!cur || wN(next) <= room) cur = next;
    else {
      lines.push(cur);
      cur = w;
    }
  }
  if (cur) lines.push(cur);
  const fit = (s: string, max: number) => {
    if (wN(s) <= max) return s;
    let t = s;
    while (t.length > 1 && wN(t.trimEnd() + '…') > max) t = t.slice(0, -1);
    return t.trimEnd() + '…';
  };
  let out = lines.slice(0, 2);
  if (lines.length > 2) out[1] = fit(lines.slice(1).join(' '), room);
  out = out.map(l => fit(l, room));
  const last = out[out.length - 1];
  if (wN(last) + wS <= room) return [...out.slice(0, -1).map(t => ({ text: t })), { text: last, score: sv }];
  return [...out.map(t => ({ text: t })), { text: '', score: sv }];
}
