// In-memory store for demo mode (VITE_DEMO=1). Nothing is saved; a reload starts over with the sample data.
import { addDays, today } from '../lib/format';
import {
  areaRecord,
  checkInRecord,
  checkParent,
  nowIso,
  starterAreaRecords,
  subtreeIds,
  toArea,
  toShapes,
  type SaveCheckInInput,
} from '../lib/records';
import type { Area, AreaRecord, CheckInRecord, Records } from '../lib/types';
import type { DataStore, Snapshot } from './store';

const wait = () => new Promise(r => setTimeout(r, 60));
const clone = <T>(v: T): T => JSON.parse(JSON.stringify(v)) as T;

function sampleData(): Records {
  const areas: AreaRecord[] = [];
  const created = `${addDays(today(), -100)}T09:00:00.000Z`;
  const add = (key: string, name: string, parentId: string | null, sortOrder: number, w: number) => {
    areas.push({ id: key, parentId, name, sortOrder, defaultImportance: w, archivedAt: null, createdAt: created, updatedAt: created });
  };
  // Starter areas, with Sleep and Work split one level further.
  add('health', 'Health & body', null, 0, 5);
  add('sleep', 'Sleep', 'health', 0, 5);
  add('bed', 'Consistent bedtime', 'sleep', 0, 3);
  add('quality', 'Sleep quality', 'sleep', 1, 4);
  add('move', 'Movement', 'health', 1, 4);
  add('food', 'Food', 'health', 2, 3);
  add('work', 'Work & career', null, 1, 4);
  add('sat', 'Satisfaction', 'work', 0, 4);
  add('grow', 'Growth', 'work', 1, 3);
  add('load', 'Workload', 'work', 2, 3);
  add('money', 'Money', null, 2, 3);
  add('love', 'Partner & love', null, 3, 4);
  add('fam', 'Family & friends', null, 4, 4);
  add('fun', 'Fun & play', null, 5, 2);
  add('learn', 'Growth & learning', null, 6, 3);
  add('home', 'Home & surroundings', null, 7, 2);

  const t = today();
  // [days ago, top-level importance (health, work, money, love, fam, fun, learn, home), leaf scores, reflection, notes]
  const plan: [number, number[], Record<string, number>, string, Record<string, string>][] = [
    [90, [4, 5, 3, 3, 4, 2, 3, 2],
      { bed: 3, quality: 5, move: 5, food: 6, sat: 6, grow: 5, load: 4, money: 4, love: 6, fam: 7, fun: 3, learn: 5, home: 6 },
      'Busy quarter. Sleep is the first thing to go.', { work: 'Launch week, long evenings.' }],
    [62, [5, 4, 3, 4, 4, 2, 3, 2],
      { bed: 4, quality: 5, move: 6, food: 6, sat: 6, grow: 6, load: 5, money: 5, love: 5, fam: 7, fun: 4, learn: 6, home: 6 },
      "Started walking at lunch. Haven't called my brother in weeks.", { health: 'Walking at lunch most days.' }],
    [34, [5, 4, 3, 4, 4, 2, 3, 2],
      { bed: 4, quality: 6, move: 7, food: 6, sat: 7, grow: 8, load: 6, money: 5, love: 4, fam: 6, fun: 6, learn: 7, home: 7 },
      "Work feels good, but we barely talk at dinner. That's the one to work on.", { love: 'Barely talk at dinner.' }],
    [6, [5, 3, 3, 5, 4, 1, 3, 2],
      { bed: 4, quality: 6, move: 7, food: 5, sat: 7, grow: 7, load: 6, money: 6, love: 4, fam: 6, fun: 8, learn: 7, home: 7 },
      'Phones out of the bedroom helps. Still need a proper evening together each week.', { love: 'One evening a week, no screens.' }],
  ];
  const tops = ['health', 'work', 'money', 'love', 'fam', 'fun', 'learn', 'home'];
  const checkIns: CheckInRecord[] = plan.map(([ago, imp, sc, reflection, notes], i) => {
    const items = areas.map(a => {
      const ti = tops.indexOf(a.id);
      return {
        areaId: a.id,
        score: sc[a.id] ?? null,
        importance: ti >= 0 ? imp[ti] : a.defaultImportance,
        note: ti >= 0 ? notes[a.id] ?? null : null,
      };
    });
    const date = addDays(t, -ago);
    const at = `${date}T19:00:00.000Z`;
    return { id: `demo-c${i + 1}`, date, reflection, createdAt: at, updatedAt: at, items };
  });
  return { areas, checkIns };
}

export class DemoStore implements DataStore {
  readonly kind = 'demo' as const;
  private data: Records = sampleData();
  private lastExportAt: string | null = null;

  async load(): Promise<Snapshot> {
    await wait();
    return { ...toShapes(clone(this.data)), lastExportAt: this.lastExportAt };
  }

  async saveCheckIn(input: SaveCheckInInput): Promise<string> {
    await wait();
    const existing = input.id ? this.data.checkIns.find(x => x.id === input.id) ?? null : null;
    if (input.id && !existing) throw new Error('Check-in not found');
    const rec = checkInRecord(input, existing);
    this.data.checkIns = [...this.data.checkIns.filter(c => c.id !== rec.id), rec];
    return rec.id;
  }

  async deleteCheckIn(id: string): Promise<CheckInRecord | null> {
    await wait();
    const rec = this.data.checkIns.find(c => c.id === id) ?? null;
    this.data.checkIns = this.data.checkIns.filter(c => c.id !== id);
    return rec && clone(rec);
  }

  async restoreCheckIn(record: CheckInRecord) {
    await wait();
    this.data.checkIns = [...this.data.checkIns.filter(c => c.id !== record.id), clone(record)];
  }

  async addArea(input: { name: string; parentId: string | null; sortOrder: number }): Promise<Area> {
    await wait();
    checkParent(this.data.areas, null, input.parentId);
    const rec = areaRecord(input);
    this.data.areas.push(rec);
    return toArea(rec);
  }

  private update(ids: Iterable<string>, change: Partial<AreaRecord>) {
    const set = new Set(ids);
    const now = nowIso();
    this.data.areas = this.data.areas.map(a => (set.has(a.id) ? { ...a, ...change, updatedAt: now } : a));
  }

  async renameArea(id: string, name: string) {
    await wait();
    this.update([id], { name: name.trim() });
  }

  async setSortOrders(updates: { id: string; sortOrder: number }[]) {
    await wait();
    for (const u of updates) this.update([u.id], { sortOrder: u.sortOrder });
  }

  async archiveArea(id: string): Promise<string[]> {
    await wait();
    const sub = new Set(subtreeIds(this.data.areas, id));
    const ids = this.data.areas.filter(a => sub.has(a.id) && !a.archivedAt).map(a => a.id);
    this.update(ids, { archivedAt: nowIso() });
    return ids;
  }

  async unarchiveAreas(ids: string[]) {
    await wait();
    this.update(ids, { archivedAt: null });
  }

  async seedStarterAreas() {
    await wait();
    this.data.areas.push(...starterAreaRecords(this.data.areas));
  }

  async exportRecords(): Promise<Records> {
    await wait();
    return clone(this.data);
  }

  async markExported(at: string) {
    this.lastExportAt = at;
  }

  async replaceAll(records: Records) {
    await wait();
    this.data = clone(records);
  }

  async eraseAll() {
    await wait();
    this.data = { areas: [], checkIns: [] };
    this.lastExportAt = null;
  }
}
