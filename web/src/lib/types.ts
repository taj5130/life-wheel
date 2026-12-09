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
