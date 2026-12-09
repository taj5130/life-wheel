// In-memory store for demo mode (VITE_DEMO=1). Nothing is saved; a reload starts over.
import { addDays, newId, today } from '../lib/format';
import type { Area, CheckIn, CheckInItem } from '../lib/types';
import { STARTER_AREAS, type DataStore, type SaveCheckInInput, type Snapshot } from './store';

const wait = () => new Promise(r => setTimeout(r, 60));
const clone = <T>(v: T): T => JSON.parse(JSON.stringify(v)) as T;

function sampleData(): Snapshot {
  const areas: Area[] = [];
  const add = (key: string, name: string, parentId: string | null, sortOrder: number, w: number) => {
    areas.push({ id: key, parentId, name, sortOrder, defaultImportance: w, archived: false });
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
  const checkIns: CheckIn[] = plan.map(([ago, imp, sc, reflection, notes], i) => {
    const items: Record<string, CheckInItem> = {};
    for (const a of areas) {
      const ti = tops.indexOf(a.id);
      items[a.id] = {
        score: sc[a.id] ?? null,
        importance: ti >= 0 ? imp[ti] : a.defaultImportance,
        note: ti >= 0 ? notes[a.id] ?? null : null,
      };
    }
    const date = addDays(t, -ago);
    return { id: `demo-c${i + 1}`, date, createdAt: `${date}T19:00:00.000Z`, reflection, items };
  });
  return { areas, checkIns };
}

export class DemoStore implements DataStore {
  readonly kind = 'demo' as const;
  private data: Snapshot = sampleData();

  async load(): Promise<Snapshot> {
    await wait();
    return clone(this.data);
  }

  async saveCheckIn(input: SaveCheckInInput): Promise<string> {
    await wait();
    const items: Record<string, CheckInItem> = {};
    for (const i of input.items) items[i.areaId] = { score: i.score, importance: i.importance, note: i.note?.trim() || null };
    if (input.id) {
      const c = this.data.checkIns.find(x => x.id === input.id);
      if (!c) throw new Error('check-in not found');
      Object.assign(c, { date: input.date, reflection: input.reflection, items });
      return c.id;
    }
    const id = newId();
    this.data.checkIns.push({ id, date: input.date, createdAt: new Date().toISOString(), reflection: input.reflection, items });
    return id;
  }

  async deleteCheckIn(id: string) {
    await wait();
    this.data.checkIns = this.data.checkIns.filter(c => c.id !== id);
  }

  async addArea(input: { name: string; parentId: string | null; sortOrder: number }): Promise<Area> {
    await wait();
    const a: Area = { id: newId(), parentId: input.parentId, name: input.name, sortOrder: input.sortOrder, defaultImportance: 3, archived: false };
    this.data.areas.push(a);
    return clone(a);
  }

  async renameArea(id: string, name: string) {
    await wait();
    const a = this.data.areas.find(x => x.id === id);
    if (a) a.name = name;
  }

  async setSortOrders(updates: { id: string; sortOrder: number }[]) {
    await wait();
    for (const u of updates) {
      const a = this.data.areas.find(x => x.id === u.id);
      if (a) a.sortOrder = u.sortOrder;
    }
  }

  async setAreaArchived(id: string, archived: boolean) {
    await wait();
    const ids = new Set([id]);
    let grew = true;
    while (grew) {
      grew = false;
      for (const a of this.data.areas)
        if (a.parentId && ids.has(a.parentId) && !ids.has(a.id)) {
          ids.add(a.id);
          grew = true;
        }
    }
    for (const a of this.data.areas) if (ids.has(a.id)) a.archived = archived;
  }

  async seedStarterAreas() {
    await wait();
    STARTER_AREAS.forEach(([name, w, sub], i) => {
      const id = newId();
      this.data.areas.push({ id, parentId: null, name, sortOrder: i, defaultImportance: w, archived: false });
      sub.forEach(([n, sw], j) =>
        this.data.areas.push({ id: newId(), parentId: id, name: n, sortOrder: j, defaultImportance: sw, archived: false }),
      );
    });
  }

  async deleteAccount() {
    await wait();
    this.data = { areas: [], checkIns: [] };
  }

  /** Demo "sign out": start over with the sample data. */
  reset() {
    this.data = sampleData();
  }
}
