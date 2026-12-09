// TypeScript port of spec/reference/scoring.mjs. Must give the same results on spec/scoring-cases.json.
import type { Area, CheckIn } from './types';

const MAX_DEPTH = 40;

export interface Tree {
  areas: Area[];
  byId: Map<string, Area>;
  tops: Area[];
  kidsOf: (id: string) => Area[];
  parentOf: (a: Area) => Area | null;
}

type MaybeCheckIn = CheckIn | null | undefined;

export function buildTree(allAreas: Area[]): Tree {
  const areas = allAreas
    .filter(a => !a.archived)
    .slice()
    .sort((a, b) => a.sortOrder - b.sortOrder || a.name.localeCompare(b.name) || (a.id < b.id ? -1 : 1));
  const byId = new Map(areas.map(a => [a.id, a] as const));
  const kids = new Map<string | null, Area[]>();
  for (const a of areas) {
    const p = a.parentId && byId.has(a.parentId) ? a.parentId : null;
    let list = kids.get(p);
    if (!list) kids.set(p, (list = []));
    list.push(a);
  }
  return {
    areas,
    byId,
    tops: kids.get(null) || [],
    kidsOf: id => kids.get(id) || [],
    parentOf: a => (a.parentId && byId.has(a.parentId) ? byId.get(a.parentId)! : null),
  };
}

export const sortCheckIns = <T extends Pick<CheckIn, 'date' | 'createdAt'>>(list: T[]): T[] =>
  list
    .slice()
    .sort((a, b) =>
      a.date < b.date ? -1 : a.date > b.date ? 1 : a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0,
    );

export function importance(c: MaybeCheckIn, a: Area): number {
  const v = c?.items?.[a.id]?.importance;
  return v == null ? a.defaultImportance : Math.max(0, Math.min(5, Math.round(v)));
}

const raw = (c: MaybeCheckIn, a: Area): number | null => {
  const v = c?.items?.[a.id]?.score;
  return v == null ? null : v;
};

// A bottom-level area with no score of its own takes the nearest ancestor's stored score
// (this happens when an area was split into sub-areas after it had been rated).
export function inherited(t: Tree, c: MaybeCheckIn, a: Area): number | null {
  let n: Area | null = a;
  let i = 0;
  while (n && i++ < MAX_DEPTH) {
    const v = raw(c, n);
    if (v != null) return v;
    n = t.parentOf(n);
  }
  return null;
}

export const liveKids = (t: Tree, c: MaybeCheckIn, a: Area): Area[] => t.kidsOf(a.id).filter(k => importance(c, k) > 0);

export function score(t: Tree, c: MaybeCheckIn, a: Area | null | undefined, depth = 0): number | null {
  if (!c || !a || depth > MAX_DEPTH) return null;
  if (t.kidsOf(a.id).length === 0) return inherited(t, c, a);
  let w = 0;
  let s = 0;
  for (const k of liveKids(t, c, a)) {
    const v = score(t, c, k, depth + 1);
    if (v != null) {
      const q = importance(c, k);
      w += q;
      s += q * v;
    }
  }
  return w ? s / w : raw(c, a);
}

// Overall: importance-weighted average of the top-level areas.
export function overall(t: Tree, c: MaybeCheckIn): number | null {
  if (!c) return null;
  let w = 0;
  let s = 0;
  for (const a of t.tops) {
    const v = score(t, c, a);
    const q = importance(c, a);
    if (v != null && q > 0) {
      w += q;
      s += q * v;
    }
  }
  return w ? s / w : null;
}

export interface Leaf {
  area: Area;
  share: number;
}

// Bottom-level areas under `a`, each with its share of a's wedge (shares sum to 1).
export function leaves(t: Tree, c: MaybeCheckIn, a: Area, share = 1, depth = 0): Leaf[] {
  const K = depth < MAX_DEPTH ? liveKids(t, c, a) : [];
  if (!K.length) return [{ area: a, share }];
  const total = K.reduce((s, k) => s + importance(c, k), 0);
  return K.flatMap(k => leaves(t, c, k, (share * importance(c, k)) / total, depth + 1));
}

// How many items are highlighted ("hot") when n items are ranked.
export const nHot = (n: number): number => Math.min(3, Math.ceil(n / 3));

export interface Drag {
  leafId: string;
  score: number;
  weightedGap: number;
}

export interface FocusRow {
  areaId: string;
  score: number | null;
  importance: number;
  priority: number;
  scoreChange: number | null;
  importanceChange: number;
  drag: Drag | null;
  hot: boolean;
}

// Ranking for one level of the tree. scopeId = null ranks the top-level areas.
export function focus(t: Tree, c: MaybeCheckIn, prev: MaybeCheckIn, scopeId: string | null = null): FocusRow[] {
  const list = scopeId ? t.kidsOf(scopeId) : t.tops;
  const rows: FocusRow[] = list.map(a => {
    const s = score(t, c, a);
    const w = importance(c, a);
    const gap = s == null ? 0 : Math.max(0, 10 - s);
    let drag: Drag | null = null;
    if (liveKids(t, c, a).length) {
      for (const l of leaves(t, c, a)) {
        const v = score(t, c, l.area);
        if (v == null) continue;
        const g = l.share * (10 - v);
        if (g > 0 && (!drag || g > drag.weightedGap)) drag = { leafId: l.area.id, score: v, weightedGap: g };
      }
    }
    const ps = score(t, prev, a);
    return {
      areaId: a.id,
      score: s,
      importance: w,
      priority: w * gap,
      scoreChange: s != null && ps != null ? s - ps : null,
      importanceChange: prev ? w - importance(prev, a) : 0,
      drag,
      hot: false,
    };
  });
  const order = new Map(list.map((a, i) => [a.id, i] as const));
  rows.sort(
    (x, y) => y.priority - x.priority || y.importance - x.importance || order.get(x.areaId)! - order.get(y.areaId)!,
  );
  const n = nHot(rows.length);
  rows.forEach((r, i) => {
    r.hot = i < n && r.priority > 0;
  });
  return rows;
}

export type Insight =
  | { kind: 'lowImportanceHighScore'; areaId: string; score: number; importance: number }
  | {
      kind: 'importanceRoseScoreDidNot';
      areaId: string;
      fromImportance: number;
      toImportance: number;
      fromScore: number;
      toScore: number;
    };

// "Worth noticing" notes for one level of the tree.
export function insights(t: Tree, c: MaybeCheckIn, prev: MaybeCheckIn, scopeId: string | null = null): Insight[] {
  const out: Insight[] = [];
  if (!c) return out;
  for (const a of scopeId ? t.kidsOf(scopeId) : t.tops) {
    const s = score(t, c, a);
    const w = importance(c, a);
    if (s == null) continue;
    if (w <= 2 && s >= 8) out.push({ kind: 'lowImportanceHighScore', areaId: a.id, score: s, importance: w });
    if (prev) {
      const pw = importance(prev, a);
      const ps = score(t, prev, a);
      if (w > pw && ps != null && s <= ps)
        out.push({
          kind: 'importanceRoseScoreDidNot',
          areaId: a.id,
          fromImportance: pw,
          toImportance: w,
          fromScore: ps,
          toScore: s,
        });
    }
  }
  return out;
}
