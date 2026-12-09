// Pure helpers over stored records (spec section 2), shared by the IndexedDB and demo stores
// and by the export format.
import { newId } from './format';
import type { Area, AreaRecord, CheckIn, CheckInItem, CheckInRecord, Records } from './types';

export const nowIso = () => new Date().toISOString();

/** Starter areas (spec section 4): [name, default importance, sub-areas]. */
export const STARTER_AREAS: [string, number, [string, number][]][] = [
  ['Health & body', 5, [['Sleep', 5], ['Movement', 4], ['Food', 3]]],
  ['Work & career', 4, []],
  ['Money', 3, []],
  ['Partner & love', 4, []],
  ['Family & friends', 4, []],
  ['Fun & play', 2, []],
  ['Growth & learning', 3, []],
  ['Home & surroundings', 2, []],
];

export function areaRecord(
  input: { name: string; parentId: string | null; sortOrder: number; defaultImportance?: number },
  now = nowIso(),
): AreaRecord {
  return {
    id: newId(),
    parentId: input.parentId,
    name: input.name.trim(),
    sortOrder: input.sortOrder,
    defaultImportance: input.defaultImportance ?? 3,
    archivedAt: null,
    createdAt: now,
    updatedAt: now,
  };
}

/** Starter areas placed after any existing top-level areas. */
export function starterAreaRecords(existing: AreaRecord[], now = nowIso()): AreaRecord[] {
  const base = Math.max(-1, ...existing.filter(a => a.parentId == null && !a.archivedAt).map(a => a.sortOrder)) + 1;
  const out: AreaRecord[] = [];
  STARTER_AREAS.forEach(([name, w, sub], i) => {
    const top = areaRecord({ name, parentId: null, sortOrder: base + i, defaultImportance: w }, now);
    out.push(top);
    sub.forEach(([n, sw], j) => out.push(areaRecord({ name: n, parentId: top.id, sortOrder: j, defaultImportance: sw }, now)));
  });
  return out;
}

/** Ids of `id` and its whole subtree (archived or not). */
export function subtreeIds(areas: AreaRecord[], id: string): string[] {
  const ids = [id];
  const seen = new Set(ids);
  for (let i = 0; i < ids.length; i++)
    for (const a of areas)
      if (a.parentId === ids[i] && !seen.has(a.id)) {
        seen.add(a.id);
        ids.push(a.id);
      }
  return ids;
}

/** Throws if `parentId` is not an active area, or making it the parent of `id` would create a cycle. */
export function checkParent(areas: AreaRecord[], id: string | null, parentId: string | null) {
  if (parentId == null) return;
  const byId = new Map(areas.map(a => [a.id, a]));
  const p = byId.get(parentId);
  if (!p || p.archivedAt) throw new Error('Parent area not found');
  if (id != null && subtreeIds(areas, id).includes(parentId)) throw new Error('An area cannot be inside itself');
}

const byOrder = (a: AreaRecord, b: AreaRecord) =>
  a.sortOrder - b.sortOrder || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0) || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);

/** All areas (archived too) in tree order: depth first, siblings by sortOrder, name, id. */
export function treeOrder(areas: AreaRecord[]): AreaRecord[] {
  const ids = new Set(areas.map(a => a.id));
  const kids = new Map<string | null, AreaRecord[]>();
  for (const a of areas) {
    const p = a.parentId != null && ids.has(a.parentId) && a.parentId !== a.id ? a.parentId : null;
    (kids.get(p) ?? kids.set(p, []).get(p)!).push(a);
  }
  const out: AreaRecord[] = [];
  const seen = new Set<string>();
  const walk = (p: string | null) => {
    for (const a of (kids.get(p) ?? []).sort(byOrder)) {
      if (seen.has(a.id)) continue;
      seen.add(a.id);
      out.push(a);
      walk(a.id);
    }
  };
  walk(null);
  // Anything left is in a cycle (never written by the app); keep it rather than lose it.
  for (const a of areas.slice().sort(byOrder)) if (!seen.has(a.id)) out.push(a);
  return out;
}

const str = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);
export const checkInOrder = (a: CheckInRecord, b: CheckInRecord) =>
  str(a.date, b.date) || str(a.createdAt, b.createdAt) || str(a.id, b.id);

/** Records in the order the export file uses: areas in tree order, check-ins by date, items in tree order. */
export function ordered(r: Records): Records {
  const areas = treeOrder(r.areas);
  const rank = new Map(areas.map((a, i) => [a.id, i]));
  const at = (id: string) => rank.get(id) ?? Number.MAX_SAFE_INTEGER;
  return {
    areas,
    checkIns: r.checkIns
      .slice()
      .sort(checkInOrder)
      .map(c => ({ ...c, items: c.items.slice().sort((x, y) => at(x.areaId) - at(y.areaId)) })),
  };
}

export const toArea = (r: AreaRecord): Area => ({
  id: r.id,
  parentId: r.parentId,
  name: r.name,
  sortOrder: r.sortOrder,
  defaultImportance: r.defaultImportance,
  archived: r.archivedAt != null,
});

export function toCheckIn(r: CheckInRecord): CheckIn {
  const items: Record<string, CheckInItem> = {};
  for (const it of r.items) items[it.areaId] = { score: it.score, importance: it.importance, note: it.note };
  return { id: r.id, date: r.date, createdAt: r.createdAt, reflection: r.reflection, items };
}

export function toShapes(r: Records): { areas: Area[]; checkIns: CheckIn[] } {
  const o = ordered(r);
  return { areas: o.areas.map(toArea), checkIns: o.checkIns.map(toCheckIn) };
}

export interface SaveItem {
  areaId: string;
  score: number | null;
  importance: number;
  note: string | null;
}

export interface SaveCheckInInput {
  /** null creates a new check-in. */
  id: string | null;
  date: string;
  reflection: string;
  items: SaveItem[];
}

/** New or edited check-in. Editing keeps `id` and `createdAt` and replaces date, reflection and items. */
export function checkInRecord(input: SaveCheckInInput, existing: CheckInRecord | null, now = nowIso()): CheckInRecord {
  return {
    id: existing?.id ?? newId(),
    date: input.date,
    reflection: input.reflection,
    createdAt: existing?.createdAt ?? now,
    updatedAt: now,
    items: input.items.map(i => ({ areaId: i.areaId, score: i.score, importance: i.importance, note: i.note?.trim() || null })),
  };
}
