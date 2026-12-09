// The one interface the screens use for data. Two implementations: IndexedDB (idbStore.ts) and
// in-memory demo data (demoStore.ts). Every operation is atomic (spec section 2).
import type { SaveCheckInInput } from '../lib/records';
import type { Area, CheckIn, CheckInRecord, Records } from '../lib/types';

export { STARTER_AREAS, type SaveCheckInInput, type SaveItem } from '../lib/records';

export interface Snapshot {
  areas: Area[];
  checkIns: CheckIn[];
  /** When this device last exported a file (ISO), or null. */
  lastExportAt: string | null;
}

export interface DataStore {
  readonly kind: 'local' | 'demo';
  load(): Promise<Snapshot>;
  /** New (id null) or edited check-in. Returns its id. */
  saveCheckIn(input: SaveCheckInInput): Promise<string>;
  /** Returns the deleted record so Undo can put it back unchanged. */
  deleteCheckIn(id: string): Promise<CheckInRecord | null>;
  /** Puts a deleted record back as it was (same id and createdAt). */
  restoreCheckIn(record: CheckInRecord): Promise<void>;
  addArea(input: { name: string; parentId: string | null; sortOrder: number }): Promise<Area>;
  renameArea(id: string, name: string): Promise<void>;
  /** Normally the two swapped siblings; more if siblings shared a sort order. */
  setSortOrders(updates: { id: string; sortOrder: number }[]): Promise<void>;
  /** Archives the area and its active subtree; returns the ids it archived (for Undo). */
  archiveArea(id: string): Promise<string[]>;
  unarchiveAreas(ids: string[]): Promise<void>;
  seedStarterAreas(): Promise<void>;
  /** All stored records, archived areas included. */
  exportRecords(): Promise<Records>;
  markExported(at: string): Promise<void>;
  /** Replaces all areas and check-ins in one transaction. */
  replaceAll(records: Records): Promise<void>;
  eraseAll(): Promise<void>;
}
