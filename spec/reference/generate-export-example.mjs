// Builds spec/export-example.json: the starter areas (with Sleep split in two) and four check-ins.
// Run: node spec/reference/generate-export-example.mjs
import { writeFileSync } from 'node:fs';

const uuid = n => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
let n = 0;
const T = '2026-08-30T09:00:00Z';
const areas = [];
const add = (name, parentId, sortOrder, defaultImportance) => {
  const a = { id: uuid(++n), parentId, name, sortOrder, defaultImportance, archivedAt: null, createdAt: T, updatedAt: T };
  areas.push(a);
  return a.id;
};
const health = add('Health & body', null, 0, 5);
const sleep = add('Sleep', health, 0, 5);
const bed = add('Consistent bedtime', sleep, 0, 3);
const quality = add('Sleep quality', sleep, 1, 4);
const move = add('Movement', health, 1, 4);
const food = add('Food', health, 2, 3);
const work = add('Work & career', null, 1, 4);
const money = add('Money', null, 2, 3);
const love = add('Partner & love', null, 3, 4);
const fam = add('Family & friends', null, 4, 4);
const fun = add('Fun & play', null, 5, 2);
const learn = add('Growth & learning', null, 6, 3);
const home = add('Home & surroundings', null, 7, 2);
const old = add('Side project', null, 8, 3);
areas[areas.length - 1].archivedAt = '2026-10-01T08:00:00Z';

const tops = [health, work, money, love, fam, fun, learn, home];
const leaves = [bed, quality, move, food, work, money, love, fam, fun, learn, home];
const rows = [
  ['2026-09-10', [4, 5, 3, 3, 4, 2, 3, 2], [3, 5, 5, 6, 6, 4, 6, 7, 3, 5, 6], 'Busy quarter. Sleep is the first thing to go.', { [old]: [6, 3] }],
  ['2026-10-15', [5, 4, 3, 4, 4, 2, 3, 2], [4, 5, 6, 6, 6, 5, 5, 7, 4, 6, 6], "Started walking at lunch. Haven't called my brother in weeks.", {}],
  ['2026-11-12', [5, 4, 3, 4, 4, 2, 3, 2], [4, 6, 7, 5, 7, 5, 5, 6, 5, 6, 7], 'Better month. Money still tight.', {}],
  ['2026-12-03', [5, 3, 3, 5, 4, 1, 3, 2], [3, 6, 7, 6, 6, 6, 4, 6, 8, 7, 7], "Work feels good, but we barely talk at dinner. That's the one.", {}],
];
const notes = { '2026-12-03': { [love]: 'Plan a proper evening out, phones away.' } };
const checkIns = rows.map(([date, imp, sc, reflection, extra], i) => {
  const items = [];
  const impOf = { [sleep]: 5, [bed]: 3, [quality]: 4, [move]: 4, [food]: 3 };
  tops.forEach((id, j) => (impOf[id] = imp[j]));
  for (const a of areas) {
    if (a.archivedAt && !extra[a.id]) continue;
    const li = leaves.indexOf(a.id);
    if (extra[a.id]) { items.push({ areaId: a.id, score: extra[a.id][0], importance: extra[a.id][1], note: null }); continue; }
    items.push({ areaId: a.id, score: li >= 0 ? sc[li] : null, importance: impOf[a.id], note: notes[date]?.[a.id] ?? null });
  }
  const ts = `${date}T20:00:00Z`;
  return { id: uuid(100 + i), date, reflection, createdAt: ts, updatedAt: ts, items };
});

const file = { format: 'life-wheel', version: 1, exportedAt: '2026-12-09T18:30:00Z', areas, checkIns };
writeFileSync(new URL('../export-example.json', import.meta.url), JSON.stringify(file, null, 2) + '\n');
console.log(areas.length, 'areas,', checkIns.length, 'check-ins');
