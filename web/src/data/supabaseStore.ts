import type { SupabaseClient } from '@supabase/supabase-js';
import type { Area, CheckIn, CheckInItem } from '../lib/types';
import { STARTER_AREAS, type DataStore, type SaveCheckInInput, type Snapshot } from './store';

interface AreaRow {
  id: string;
  parent_id: string | null;
  name: string;
  sort_order: number;
  default_importance: number;
  archived_at: string | null;
}
interface ItemRow {
  area_id: string;
  score: number | null;
  importance: number;
  note: string | null;
}
interface CheckInRow {
  id: string;
  check_date: string;
  reflection: string | null;
  created_at: string;
  check_in_items: ItemRow[] | null;
}

const toArea = (r: AreaRow): Area => ({
  id: r.id,
  parentId: r.parent_id,
  name: r.name,
  sortOrder: r.sort_order,
  defaultImportance: r.default_importance,
  archived: r.archived_at != null,
});

const toCheckIn = (r: CheckInRow): CheckIn => {
  const items: Record<string, CheckInItem> = {};
  for (const it of r.check_in_items || []) items[it.area_id] = { score: it.score, importance: it.importance, note: it.note };
  // check_date is a plain "YYYY-MM-DD" string from PostgREST; keep it as is (no Date/UTC round trip).
  return { id: r.id, date: r.check_date, createdAt: r.created_at, reflection: r.reflection || '', items };
};

function check<T>(res: { data: T; error: { message: string } | null }): T {
  if (res.error) throw new Error(res.error.message);
  return res.data;
}

export class SupabaseStore implements DataStore {
  readonly kind = 'supabase' as const;
  constructor(private sb: SupabaseClient) {}

  async load(): Promise<Snapshot> {
    const [areas, checkIns] = await Promise.all([
      this.sb.from('areas').select('id,parent_id,name,sort_order,default_importance,archived_at'),
      this.sb
        .from('check_ins')
        .select('*,check_in_items(*)')
        .order('check_date', { ascending: true })
        .order('created_at', { ascending: true }),
    ]);
    return {
      areas: (check(areas) as AreaRow[]).map(toArea),
      checkIns: (check(checkIns) as CheckInRow[]).map(toCheckIn),
    };
  }

  async saveCheckIn(input: SaveCheckInInput): Promise<string> {
    const res = await this.sb.rpc('save_check_in', {
      p_id: input.id,
      p_date: input.date,
      p_reflection: input.reflection,
      p_items: input.items.map(i => ({ area_id: i.areaId, score: i.score, importance: i.importance, note: i.note })),
    });
    return check(res) as string;
  }

  async deleteCheckIn(id: string) {
    check(await this.sb.from('check_ins').delete().eq('id', id));
  }

  async addArea(input: { name: string; parentId: string | null; sortOrder: number }): Promise<Area> {
    const row = check(
      await this.sb
        .from('areas')
        .insert({ name: input.name, parent_id: input.parentId, sort_order: input.sortOrder, default_importance: 3 })
        .select('id,parent_id,name,sort_order,default_importance,archived_at')
        .single(),
    ) as AreaRow;
    return toArea(row);
  }

  async renameArea(id: string, name: string) {
    check(await this.sb.from('areas').update({ name }).eq('id', id));
  }

  async setSortOrders(updates: { id: string; sortOrder: number }[]) {
    const results = await Promise.all(
      updates.map(u => this.sb.from('areas').update({ sort_order: u.sortOrder }).eq('id', u.id)),
    );
    results.forEach(check);
  }

  async setAreaArchived(id: string, archived: boolean) {
    check(await this.sb.rpc('set_area_archived', { p_id: id, p_archived: archived }));
  }

  async seedStarterAreas() {
    const tops = check(
      await this.sb
        .from('areas')
        .insert(STARTER_AREAS.map(([name, w], i) => ({ name, default_importance: w, sort_order: i })))
        .select('id,name'),
    ) as { id: string; name: string }[];
    const kids = STARTER_AREAS.flatMap(([name, , sub]) => {
      const parent = tops.find(t => t.name === name);
      return parent ? sub.map(([n, w], j) => ({ name: n, default_importance: w, sort_order: j, parent_id: parent.id })) : [];
    });
    if (kids.length) check(await this.sb.from('areas').insert(kids));
  }

  async deleteAccount() {
    check(await this.sb.rpc('delete_my_account'));
    await this.sb.auth.signOut();
  }
}
