// Shared in-memory shapes (spec section 2).

export interface Area {
  id: string;
  parentId: string | null;
  name: string;
  sortOrder: number;
  defaultImportance: number;
  archived: boolean;
}

export interface CheckInItem {
  score: number | null;
  importance: number;
  note: string | null;
}

export interface CheckIn {
  id: string;
  /** Calendar date "YYYY-MM-DD". Never convert through UTC. */
  date: string;
  createdAt: string;
  reflection: string;
  items: Record<string, CheckInItem>;
}

// Stored records (spec section 2) and the export file (spec/export-format.md).

export interface AreaRecord {
  id: string;
  parentId: string | null;
  name: string;
  sortOrder: number;
  defaultImportance: number;
  /** ISO 8601 UTC; null = active. */
  archivedAt: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface CheckInItemRecord {
  areaId: string;
  score: number | null;
  importance: number;
  note: string | null;
}

export interface CheckInRecord {
  id: string;
  date: string;
  reflection: string;
  createdAt: string;
  updatedAt: string;
  items: CheckInItemRecord[];
}

/** Everything the app stores. */
export interface Records {
  areas: AreaRecord[];
  checkIns: CheckInRecord[];
}
