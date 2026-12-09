// The one interface the screens use for data. Two implementations: Supabase and in-memory demo.
import type { Area, CheckIn } from '../lib/types';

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

export interface Snapshot {
  areas: Area[];
  checkIns: CheckIn[];
}

export interface DataStore {
  readonly kind: 'supabase' | 'demo';
  load(): Promise<Snapshot>;
  saveCheckIn(input: SaveCheckInInput): Promise<string>;
  deleteCheckIn(id: string): Promise<void>;
  addArea(input: { name: string; parentId: string | null; sortOrder: number }): Promise<Area>;
  renameArea(id: string, name: string): Promise<void>;
  /** Normally the two swapped siblings; more if siblings shared a sort order. */
  setSortOrders(updates: { id: string; sortOrder: number }[]): Promise<void>;
  setAreaArchived(id: string, archived: boolean): Promise<void>;
  seedStarterAreas(): Promise<void>;
  deleteAccount(): Promise<void>;
}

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
