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

// The importance rated for an area: stored in the check-in, or the area's default. Only bottom-level
// areas are rated; for a parent this value is kept in the file but never used.
export function ownImportance(c, a) {
  const v = c?.items?.[a.id]?.importance;
  return v == null ? a.defaultImportance : Math.max(0, Math.min(5, Math.round(v)));
}

// A bottom-level area's importance is its rated one. A parent's comes from its sub-areas: the mean
// importance of those above 0, or 0 when there are none (it then drops off the wheel).
export function importance(t, c, a, depth = 0) {
  const K = depth < MAX_DEPTH ? t.kidsOf(a.id) : [];
  if (!K.length) return ownImportance(c, a);
  let n = 0, s = 0;
  for (const k of K) {
    const q = importance(t, c, k, depth + 1);
    if (q > 0) { n += 1; s += q; }
  }
  return n ? s / n : 0;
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

export const liveKids = (t, c, a) => t.kidsOf(a.id).filter(k => importance(t, c, k) > 0);

export function score(t, c, a, depth = 0) {
  if (!c || !a || depth > MAX_DEPTH) return null;
  if (t.kidsOf(a.id).length === 0) return inherited(t, c, a);
  let w = 0, s = 0;
  for (const k of liveKids(t, c, a)) {
    const v = score(t, c, k, depth + 1);
    if (v != null) { const q = importance(t, c, k); w += q; s += q * v; }
  }
  return w ? s / w : raw(c, a);
}

// Overall: importance-weighted average of the top-level areas.
export function overall(t, c) {
  if (!c) return null;
  let w = 0, s = 0;
  for (const a of t.tops) {
    const v = score(t, c, a), q = importance(t, c, a);
    if (v != null && q > 0) { w += q; s += q * v; }
  }
  return w ? s / w : null;
}

// Bottom-level areas under `a`, each with its share of a's wedge (shares sum to 1).
export function leaves(t, c, a, share = 1, depth = 0) {
  const K = depth < MAX_DEPTH ? liveKids(t, c, a) : [];
  if (!K.length) return [{ area: a, share }];
  const total = K.reduce((s, k) => s + importance(t, c, k), 0);
  return K.flatMap(k => leaves(t, c, k, share * importance(t, c, k) / total, depth + 1));
}

// How many items are highlighted ("hot") when n items are ranked.
export const nHot = n => Math.min(3, Math.ceil(n / 3));

// Where to focus: the bottom-level areas under the scope (the whole tree when scopeId is null), each
// ranked by its own importance × distance from 10, wherever it sits. `branchId` is the area at the
// scope's level that holds it (its wedge on the wheel); for an area with no sub-areas, itself.
export function focus(t, c, prev, scopeId = null) {
  const bottom = [];
  const walk = (list, branchId, depth) => {
    for (const a of list) {
      const K = depth < MAX_DEPTH ? t.kidsOf(a.id) : [];
      if (K.length) walk(K, branchId ?? a.id, depth + 1);
      else bottom.push({ area: a, branchId: branchId ?? a.id });
    }
  };
  walk(scopeId ? t.kidsOf(scopeId) : t.tops, null, 0);
  const rows = bottom.map(({ area: a, branchId }) => {
    const s = score(t, c, a), w = importance(t, c, a);
    const gap = s == null ? 0 : Math.max(0, 10 - s);
    const ps = score(t, prev, a);
    return {
      areaId: a.id,
      branchId,
      score: s,
      importance: w,
      priority: w * gap,
      scoreChange: s != null && ps != null ? s - ps : null,
      importanceChange: prev ? w - importance(t, prev, a) : 0,
    };
  });
  const order = new Map(bottom.map((b, i) => [b.area.id, i]));
  rows.sort((x, y) => y.priority - x.priority || y.importance - x.importance || order.get(x.areaId) - order.get(y.areaId));
  // The first nHot rows, plus any row tied with the last of them, so a tie never splits on tree order.
  const n = nHot(rows.length);
  const cut = n > 0 ? rows[n - 1].priority : Infinity;
  rows.forEach(r => { r.hot = r.priority > 0 && r.priority >= cut - 1e-9; });
  // "Warm": the next nHot rows after the hot ones (worth working on too), ties at their cutoff included.
  const h = rows.filter(r => r.hot).length;
  const last = Math.min(h + n, rows.length) - 1;
  const cut2 = h > 0 && last >= h ? rows[last].priority : Infinity;
  rows.forEach(r => { r.warm = !r.hot && r.priority > 0 && r.priority >= cut2 - 1e-9; });
  // Inside an opened area the colours are still the whole wheel's: an area that is fine compared with
  // everything else stays blue, however it ranks among its siblings.
  if (scopeId) {
    const whole = new Map(focus(t, c, prev, null).map(r => [r.areaId, r]));
    rows.forEach(r => { const w = whole.get(r.areaId); r.hot = !!w?.hot; r.warm = !!w?.warm; });
  }
  return rows;
}

// "Worth noticing" notes for one level of the tree.
export function insights(t, c, prev, scopeId = null) {
  const out = [];
  if (!c) return out;
  for (const a of scopeId ? t.kidsOf(scopeId) : t.tops) {
    const s = score(t, c, a), w = importance(t, c, a);
    if (s == null) continue;
    if (w <= 2 && s >= 8) out.push({ kind: 'lowImportanceHighScore', areaId: a.id, score: s, importance: w });
    if (prev) {
      const pw = importance(t, prev, a), ps = score(t, prev, a);
      if (w > pw && ps != null && s <= ps)
        out.push({ kind: 'importanceRoseScoreDidNot', areaId: a.id, fromImportance: pw, toImportance: w, fromScore: ps, toScore: s });
    }
  }
  return out;
}
