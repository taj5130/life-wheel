// Reference implementation of Life Wheel scoring.
// Every app (web, iOS, Android) must give the same results as this file on spec/scoring-cases.json.
//
// Inputs use the shared shapes described in spec/SPEC.md:
//   Area    { id, parentId|null, name, sortOrder, defaultImportance, archived }
//   CheckIn { id, date "YYYY-MM-DD", createdAt ISO string, reflection, items { [areaId]: { score|null, importance, note|null } } }

const MAX_DEPTH = 40;

export function buildTree(allAreas) {
  const areas = allAreas
    .filter(a => !a.archived)
    .slice()
    .sort((a, b) => a.sortOrder - b.sortOrder || a.name.localeCompare(b.name) || (a.id < b.id ? -1 : 1));
  const byId = new Map(areas.map(a => [a.id, a]));
  const kids = new Map();
  for (const a of areas) {
    const p = a.parentId && byId.has(a.parentId) ? a.parentId : null;
    if (!kids.has(p)) kids.set(p, []);
    kids.get(p).push(a);
  }
  return {
    areas,
    byId,
    tops: kids.get(null) || [],
    kidsOf: id => kids.get(id) || [],
    parentOf: a => (a.parentId && byId.has(a.parentId) ? byId.get(a.parentId) : null),
  };
}

export const sortCheckIns = list =>
  list.slice().sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0));

export function importance(c, a) {
  const v = c?.items?.[a.id]?.importance;
  return v == null ? a.defaultImportance : Math.max(0, Math.min(5, Math.round(v)));
}

const raw = (c, a) => {
  const v = c?.items?.[a.id]?.score;
  return v == null ? null : v;
};

// A bottom-level area with no score of its own takes the nearest ancestor's stored score
// (this happens when an area was split into sub-areas after it had been rated).
export function inherited(t, c, a) {
  let n = a, i = 0;
  while (n && i++ < MAX_DEPTH) {
    const v = raw(c, n);
    if (v != null) return v;
    n = t.parentOf(n);
  }
  return null;
}

export const liveKids = (t, c, a) => t.kidsOf(a.id).filter(k => importance(c, k) > 0);

export function score(t, c, a, depth = 0) {
  if (!c || !a || depth > MAX_DEPTH) return null;
  if (t.kidsOf(a.id).length === 0) return inherited(t, c, a);
  let w = 0, s = 0;
  for (const k of liveKids(t, c, a)) {
    const v = score(t, c, k, depth + 1);
    if (v != null) { const q = importance(c, k); w += q; s += q * v; }
  }
  return w ? s / w : raw(c, a);
}

// Overall: importance-weighted average of the top-level areas.
export function overall(t, c) {
  if (!c) return null;
  let w = 0, s = 0;
  for (const a of t.tops) {
    const v = score(t, c, a), q = importance(c, a);
    if (v != null && q > 0) { w += q; s += q * v; }
  }
  return w ? s / w : null;
}

// Bottom-level areas under `a`, each with its share of a's wedge (shares sum to 1).
export function leaves(t, c, a, share = 1, depth = 0) {
  const K = depth < MAX_DEPTH ? liveKids(t, c, a) : [];
  if (!K.length) return [{ area: a, share }];
  const total = K.reduce((s, k) => s + importance(c, k), 0);
  return K.flatMap(k => leaves(t, c, k, share * importance(c, k) / total, depth + 1));
}

// How many items are highlighted ("hot") when n items are ranked.
export const nHot = n => Math.min(3, Math.ceil(n / 3));

// Ranking for one level of the tree. scopeId = null ranks the top-level areas.
export function focus(t, c, prev, scopeId = null) {
  const list = scopeId ? t.kidsOf(scopeId) : t.tops;
  const rows = list.map(a => {
    const s = score(t, c, a), w = importance(c, a);
    const gap = s == null ? 0 : Math.max(0, 10 - s);
    let drag = null;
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
    };
  });
  const order = new Map(list.map((a, i) => [a.id, i]));
  rows.sort((x, y) => y.priority - x.priority || y.importance - x.importance || order.get(x.areaId) - order.get(y.areaId));
  const n = nHot(rows.length);
  rows.forEach((r, i) => { r.hot = i < n && r.priority > 0; });
  return rows;
}

// "Worth noticing" notes for one level of the tree.
export function insights(t, c, prev, scopeId = null) {
  const out = [];
  if (!c) return out;
  for (const a of scopeId ? t.kidsOf(scopeId) : t.tops) {
    const s = score(t, c, a), w = importance(c, a);
    if (s == null) continue;
    if (w <= 2 && s >= 8) out.push({ kind: 'lowImportanceHighScore', areaId: a.id, score: s, importance: w });
    if (prev) {
      const pw = importance(prev, a), ps = score(t, prev, a);
      if (w > pw && ps != null && s <= ps)
        out.push({ kind: 'importanceRoseScoreDidNot', areaId: a.id, fromImportance: pw, toImportance: w, fromScore: ps, toScore: s });
    }
  }
  return out;
}
