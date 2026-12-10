// Builds spec/scoring-cases.json from the reference implementation.
// Run: node spec/reference/generate-cases.mjs
import { writeFileSync } from 'node:fs';
import { buildTree, sortCheckIns, importance, score, overall, leaves, focus, insights } from './scoring.mjs';

const R = v => (v == null ? null : Math.round(v * 1e6) / 1e6);
const area = (id, parentId, name, sortOrder, defaultImportance = 3, archived = false) =>
  ({ id, parentId, name, sortOrder, defaultImportance, archived });
const ci = (id, date, items, reflection = '') =>
  ({ id, date, createdAt: date + 'T12:00:00Z', reflection, items });
const it = (score, importance, note = null) => ({ score, importance, note });

function expectFor(areas, checkIns) {
  const t = buildTree(areas);
  const sorted = sortCheckIns(checkIns);
  const scopes = [null, ...t.areas.filter(a => t.kidsOf(a.id).length).map(a => a.id)];
  return {
    checkInOrder: sorted.map(c => c.id),
    perCheckIn: sorted.map((c, i) => {
      const prev = i ? sorted[i - 1] : null;
      return {
        checkInId: c.id,
        previousId: prev ? prev.id : null,
        overall: R(overall(t, c)),
        scores: Object.fromEntries(t.areas.map(a => [a.id, R(score(t, c, a))])),
        importances: Object.fromEntries(t.areas.map(a => [a.id, R(importance(t, c, a))])),
        slices: Object.fromEntries(t.tops.map(a => [a.id, leaves(t, c, a).map(l => [l.area.id, R(l.share)])])),
        focus: scopes.map(s => ({
          scope: s,
          rows: focus(t, c, prev, s).map(r => ({
            areaId: r.areaId, branchId: r.branchId, score: R(r.score), importance: R(r.importance), priority: R(r.priority),
            scoreChange: R(r.scoreChange), importanceChange: R(r.importanceChange), hot: r.hot, warm: r.warm,
          })),
          insights: insights(t, c, prev, s).map(x => Object.fromEntries(Object.entries(x).map(([k, v]) => [k, typeof v === 'number' ? R(v) : v]))),
        })),
      };
    }),
  };
}

const cases = [];

// 1. The suggested starter areas with three check-ins, including a 3-level branch.
{
  const A = [
    area('health', null, 'Health & body', 0, 5), area('sleep', 'health', 'Sleep', 0, 5),
    area('bed', 'sleep', 'Consistent bedtime', 0, 3), area('quality', 'sleep', 'Sleep quality', 1, 4),
    area('move', 'health', 'Movement', 1, 4), area('food', 'health', 'Food', 2, 3),
    area('work', null, 'Work & career', 1, 4), area('sat', 'work', 'Satisfaction', 0, 4),
    area('grow', 'work', 'Growth', 1, 3), area('load', 'work', 'Workload', 2, 3),
    area('money', null, 'Money', 2, 3), area('love', null, 'Partner & love', 3, 4),
    area('fam', null, 'Family & friends', 4, 4), area('fun', null, 'Fun & play', 5, 2),
    area('learn', null, 'Growth & learning', 6, 3), area('home', null, 'Home & surroundings', 7, 2),
  ];
  const mk = (id, date, top, sc, refl) => ci(id, date, {
    health: it(null, top[0]), sleep: it(null, 5), bed: it(sc.bed, 3), quality: it(sc.quality, 4), move: it(sc.move, 4), food: it(sc.food, 3),
    work: it(null, top[1]), sat: it(sc.sat, 4), grow: it(sc.grow, 3), load: it(sc.load, 3),
    money: it(sc.money, top[2]), love: it(sc.love, top[3]), fam: it(sc.fam, top[4]), fun: it(sc.fun, top[5]),
    learn: it(sc.learn, top[6]), home: it(sc.home, top[7]),
  }, refl);
  const C = [
    mk('c1', '2026-09-16', [4, 5, 3, 3, 4, 2, 3, 2], { bed: 3, quality: 5, move: 5, food: 6, sat: 6, grow: 5, load: 6, money: 4, love: 6, fam: 7, fun: 3, learn: 5, home: 6 }, 'Busy quarter.'),
    mk('c3', '2026-12-03', [5, 4, 3, 5, 4, 2, 3, 2], { bed: 4, quality: 6, move: 7, food: 6, sat: 7, grow: 8, load: 6, money: 5, love: 4, fam: 6, fun: 3, learn: 7, home: 7 }, 'Barely talk at dinner.'),
    mk('c2', '2026-10-28', [5, 4, 3, 4, 4, 2, 3, 2], { bed: 4, quality: 5, move: 6, food: 6, sat: 6, grow: 6, load: 5, money: 5, love: 5, fam: 7, fun: 4, learn: 6, home: 6 }, 'Started walking.'),
  ];
  cases.push({ name: 'starter areas, three check-ins (out of order on purpose)', areas: A, checkIns: C, expect: expectFor(A, C) });
}

// 2. Edge cases: importance 0, inherited scores after a split, archived areas, orphans, missing items.
{
  const A = [
    area('a', null, 'Alpha', 0, 3),
    area('a1', 'a', 'Alpha one', 0, 2), area('a2', 'a', 'Alpha two', 1, 2),          // split after c1 rated 'a' directly
    area('b', null, 'Bravo', 1, 4),
    area('b1', 'b', 'Bravo one', 0, 3), area('b2', 'b', 'Bravo two', 1, 3),          // both set to importance 0 in c2
    area('c', null, 'Charlie', 2, 1),                                                  // low importance, high score
    area('d', null, 'Delta', 3, 3, true), area('d1', 'd', 'Delta one', 0, 3, true),   // archived subtree
    area('e1', 'gone', 'Echo orphan', 4, 2),                                           // parent missing: treated as top-level
    area('z', null, 'Zulu', 5, 0),                                                     // default importance 0
  ];
  const C = [
    ci('c1', '2026-01-10', { a: it(6, 3), b1: it(4, 3), b2: it(8, 3), c: it(9, 1), d1: it(2, 5), e1: it(5, 2) }),
    ci('c2', '2026-02-10', { a: it(null, 4), a1: it(9, 2), b: it(null, 5), b1: it(4, 0), b2: it(8, 0), c: it(9, 2), e1: it(5, 2), z: it(10, 0) }),
    ci('c3', '2026-02-10', {}),                                                         // same date, created later; nothing rated
  ];
  C[2].createdAt = '2026-02-10T18:00:00Z';
  cases.push({ name: 'edge cases', areas: A, checkIns: C, expect: expectFor(A, C) });
}

// 3. Deep nesting (4 levels) with uneven importance.
{
  const A = [
    area('r', null, 'Root', 0, 5), area('x', null, 'Other', 1, 1),
    area('l1', 'r', 'Level 1', 0, 4), area('l1b', 'r', 'Level 1b', 1, 1),
    area('l2', 'l1', 'Level 2', 0, 3), area('l2b', 'l1', 'Level 2b', 1, 2),
    area('l3', 'l2', 'Level 3', 0, 5), area('l3b', 'l2', 'Level 3b', 1, 1),
  ];
  const C = [ci('only', '2026-03-01', { x: it(7, 1), l1b: it(6, 1), l2b: it(5, 2), l3: it(2, 5), l3b: it(10, 1) })];
  cases.push({ name: 'deep nesting', areas: A, checkIns: C, expect: expectFor(A, C) });
}

// 4. Importance comes from sub-areas: a parent's stored importance is ignored, a parent whose
//    sub-areas are all at 0 drops off, and a sub-area can lead the ranking over a whole area.
{
  const A = [
    area('p', null, 'Parent', 0, 1), area('p1', 'p', 'Matters most', 0, 5), area('p2', 'p', 'Minor', 1, 1),
    area('q', null, 'Quiet', 1, 4), area('q1', 'q', 'Off one', 0, 0), area('q2', 'q', 'Off two', 1, 0),
    area('s', null, 'Single', 2, 3),
  ];
  const C = [
    ci('k1', '2026-04-01', { p: it(null, 1), p1: it(3, 5), p2: it(9, 1), q: it(null, 5), q1: it(6, 0), q2: it(7, 0), s: it(5, 3) }),
    ci('k2', '2026-05-01', { p: it(null, 5), p1: it(4, 5), p2: it(9, 3), q1: it(6, 2), q2: it(7, 0), s: it(5, 4) }),
  ];
  cases.push({ name: 'importance from sub-areas', areas: A, checkIns: C, expect: expectFor(A, C) });
}

// 5. A tie at the cutoff: nine areas give three hot rows, and the third and fourth have the same
//    priority (5 × 4 = 4 × 5), so both are hot. Their order still follows importance.
{
  const names = ['Alpha', 'Bravo', 'Charlie', 'Delta', 'Echo', 'Foxtrot', 'Golf', 'Hotel', 'India'];
  const A = names.map((n, i) => area(n[0].toLowerCase(), null, n, i, 3));
  const C = [
    ci('t1', '2026-06-01', { a: it(4, 5), b: it(5, 5), c: it(5, 4), d: it(6, 5), e: it(7, 3), f: it(8, 2), g: it(9, 1), h: it(9, 3), i: it(9, 2) }),
  ];
  cases.push({ name: 'tie at the cutoff', areas: A, checkIns: C, expect: expectFor(A, C) });
}

writeFileSync(new URL('../scoring-cases.json', import.meta.url), JSON.stringify({ tolerance: 1e-6, cases }, null, 1) + '\n');
console.log('wrote', cases.length, 'cases');
