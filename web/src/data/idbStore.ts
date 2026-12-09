// Local-first store: everything lives in this browser's IndexedDB (spec section 2). No network.
import { openDB, type DBSchema, type IDBPDatabase } from 'idb';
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

interface Schema extends DBSchema {
  areas: { key: string; value: AreaRecord };
  checkIns: { key: string; value: CheckInRecord };
  /** Small key/value settings, e.g. "lastExportAt". */
  meta: { key: string; value: string };
}

type DB = IDBPDatabase<Schema>;

export const DB_NAME = 'life-wheel';

export class IdbStore implements DataStore {
  readonly kind = 'local' as const;
  private dbp: Promise<DB> | null = null;

  constructor(private name = DB_NAME) {}

  private db(): Promise<DB> {
    if (!this.dbp) {
      const p = openDB<Schema>(this.name, 1, {
        upgrade(db) {
          db.createObjectStore('areas', { keyPath: 'id' });
          db.createObjectStore('checkIns', { keyPath: 'id' });
          db.createObjectStore('meta');
        },
        // A newer version of the app opened in another tab wants to upgrade: let it.
        blocking: () => {
          void p.then(d => d.close());
          this.dbp = null;
        },
        terminated: () => {
          this.dbp = null;
        },
      });
      p.catch(() => {
        this.dbp = null;
      });
      this.dbp = p;
    }
    return this.dbp;
  }

  /** Closes the connection (tests, and before deleting the database). */
  async close() {
    const p = this.dbp;
    this.dbp = null;
    if (p) (await p).close();
  }

  async load(): Promise<Snapshot> {
    const db = await this.db();
    const tx = db.transaction(['areas', 'checkIns', 'meta'], 'readonly');
    const [areas, checkIns, lastExportAt] = await Promise.all([
      tx.objectStore('areas').getAll(),
      tx.objectStore('checkIns').getAll(),
      tx.objectStore('meta').get('lastExportAt'),
    ]);
    await tx.done;
    return { ...toShapes({ areas, checkIns }), lastExportAt: lastExportAt ?? null };
  }

  async saveCheckIn(input: SaveCheckInInput): Promise<string> {
    const db = await this.db();
    const tx = db.transaction('checkIns', 'readwrite');
    let existing: CheckInRecord | null = null;
    if (input.id) {
      existing = (await tx.store.get(input.id)) ?? null;
      if (!existing) throw new Error('Check-in not found'); // nothing written; the transaction ends empty
    }
    const rec = checkInRecord(input, existing);
    await tx.store.put(rec);
    await tx.done;
    void persist();
    return rec.id;
  }

  async deleteCheckIn(id: string): Promise<CheckInRecord | null> {
    const db = await this.db();
    const tx = db.transaction('checkIns', 'readwrite');
    const rec = (await tx.store.get(id)) ?? null;
    if (rec) await tx.store.delete(id);
    await tx.done;
    return rec;
  }

  async restoreCheckIn(record: CheckInRecord) {
    const db = await this.db();
    await db.put('checkIns', record);
  }

  async addArea(input: { name: string; parentId: string | null; sortOrder: number }): Promise<Area> {
    const db = await this.db();
    const tx = db.transaction('areas', 'readwrite');
    const all = await tx.store.getAll();
    checkParent(all, null, input.parentId); // throws before anything is written
    const rec = areaRecord(input);
    await tx.store.add(rec);
    await tx.done;
    void persist();
    return toArea(rec);
  }

  /** Runs `fn` on every area in one transaction and writes the ones it returns. */
  private async updateAreas(fn: (all: AreaRecord[], now: string) => AreaRecord[]) {
    const db = await this.db();
    const tx = db.transaction('areas', 'readwrite');
    const changed = fn(await tx.store.getAll(), nowIso());
    await Promise.all(changed.map(a => tx.store.put(a)));
    await tx.done;
  }

  async renameArea(id: string, name: string) {
    await this.updateAreas((all, now) => all.filter(a => a.id === id).map(a => ({ ...a, name: name.trim(), updatedAt: now })));
  }

  async setSortOrders(updates: { id: string; sortOrder: number }[]) {
    const to = new Map(updates.map(u => [u.id, u.sortOrder]));
    await this.updateAreas((all, now) => all.filter(a => to.has(a.id)).map(a => ({ ...a, sortOrder: to.get(a.id)!, updatedAt: now })));
  }

  async archiveArea(id: string): Promise<string[]> {
    let ids: string[] = [];
    await this.updateAreas((all, now) => {
      const sub = new Set(subtreeIds(all, id));
      const hit = all.filter(a => sub.has(a.id) && !a.archivedAt);
      ids = hit.map(a => a.id);
      return hit.map(a => ({ ...a, archivedAt: now, updatedAt: now }));
    });
    return ids;
  }

  async unarchiveAreas(ids: string[]) {
    const set = new Set(ids);
    await this.updateAreas((all, now) => all.filter(a => set.has(a.id)).map(a => ({ ...a, archivedAt: null, updatedAt: now })));
  }

  async seedStarterAreas() {
    await this.updateAreas((all, now) => starterAreaRecords(all, now));
    void persist();
  }

  async exportRecords(): Promise<Records> {
    const db = await this.db();
    const tx = db.transaction(['areas', 'checkIns'], 'readonly');
    const [areas, checkIns] = await Promise.all([tx.objectStore('areas').getAll(), tx.objectStore('checkIns').getAll()]);
    await tx.done;
    return { areas, checkIns };
  }

  async markExported(at: string) {
    const db = await this.db();
    await db.put('meta', at, 'lastExportAt');
  }

  async replaceAll(records: Records) {
    const db = await this.db();
    const tx = db.transaction(['areas', 'checkIns'], 'readwrite');
    const areas = tx.objectStore('areas');
    const checkIns = tx.objectStore('checkIns');
    await Promise.all([areas.clear(), checkIns.clear()]);
    await Promise.all([...records.areas.map(a => areas.put(a)), ...records.checkIns.map(c => checkIns.put(c))]);
    await tx.done;
    void persist();
  }

  async eraseAll() {
    const db = await this.db();
    const tx = db.transaction(['areas', 'checkIns', 'meta'], 'readwrite');
    await Promise.all([tx.objectStore('areas').clear(), tx.objectStore('checkIns').clear(), tx.objectStore('meta').clear()]);
    await tx.done;
  }
}

/** Ask the browser not to evict our data under storage pressure. Best effort, once. */
let persistAsked = false;
async function persist() {
  if (persistAsked || typeof navigator === 'undefined' || !navigator.storage?.persist) return;
  persistAsked = true;
  try {
    if (!(await navigator.storage.persisted())) await navigator.storage.persist();
  } catch {
    /* not supported: data still stays, it may just be evicted under heavy storage pressure */
  }
}
