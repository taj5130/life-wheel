import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { DemoStore } from '../data/demoStore';
import type { DataStore, SaveItem } from '../data/store';
import { SupabaseStore } from '../data/supabaseStore';
import { DEMO, supabase } from '../lib/config';
import { today } from '../lib/format';
import { buildTree, importance, inherited, sortCheckIns, type Tree } from '../lib/scoring';
import type { Area, CheckIn, CheckInItem } from '../lib/types';
import { useAuth } from './auth';

export interface Draft {
  editingId: string | null;
  date: string;
  reflection: string;
  items: Record<string, CheckInItem>;
  dirty: boolean;
}

interface AppState {
  store: DataStore;
  loading: boolean;
  error: string | null;
  allAreas: Area[];
  tree: Tree;
  checkIns: CheckIn[];
  latest: CheckIn | null;
  reload: () => Promise<void>;
  /** Run a change, then reload. Throws so callers can show their own message. */
  mutate: <T>(fn: (s: DataStore) => Promise<T>) => Promise<T>;
  prevOf: (c: CheckIn | null) => CheckIn | null;
  viewId: string | null;
  setViewId: (id: string | null) => void;
  rootId: string | null;
  setRootId: (id: string | null) => void;
  draft: Draft | null;
  setDraft: (fn: (d: Draft) => Draft) => void;
  startDraft: (editId?: string | null) => void;
  discardDraft: () => void;
  draftCheckIn: (d: Draft) => CheckIn;
  draftItems: (d: Draft) => SaveItem[];
}

const Ctx = createContext<AppState | null>(null);

let demoStore: DemoStore | null = null;
function makeStore(): DataStore {
  if (DEMO) return (demoStore ??= new DemoStore());
  if (!supabase) throw new Error('Supabase is not configured');
  return new SupabaseStore(supabase);
}

const clampScore = (v: number) => Math.max(0, Math.min(10, Math.round(v)));

export function AppProvider({ children }: { children: ReactNode }) {
  const auth = useAuth();
  const store = useMemo(makeStore, []);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [allAreas, setAreas] = useState<Area[]>([]);
  const [checkIns, setCheckIns] = useState<CheckIn[]>([]);
  const [viewId, setViewId] = useState<string | null>(null);
  const [rootId, setRootIdRaw] = useState<string | null>(null);
  const [draft, setDraftRaw] = useState<Draft | null>(null);
  const loadSeq = useRef(0);

  const reload = useCallback(async () => {
    const seq = ++loadSeq.current;
    try {
      const snap = await store.load();
      if (seq !== loadSeq.current) return;
      setAreas(snap.areas);
      setCheckIns(sortCheckIns(snap.checkIns));
      setError(null);
    } catch (e) {
      if (seq === loadSeq.current) setError(e instanceof Error ? e.message : String(e));
    } finally {
      if (seq === loadSeq.current) setLoading(false);
    }
  }, [store]);

  // Initial load, and a fresh demo seed after a demo "sign out".
  useEffect(() => {
    if (DEMO && demoStore && auth.userKey !== 'demo-0') demoStore.reset();
    setDraftRaw(null);
    setViewId(null);
    setRootIdRaw(null);
    setLoading(true);
    void reload();
  }, [auth.userKey, reload]);

  const mutate = useCallback(
    async <T,>(fn: (s: DataStore) => Promise<T>): Promise<T> => {
      try {
        return await fn(store);
      } finally {
        await reload();
      }
    },
    [store, reload],
  );

  const tree = useMemo(() => buildTree(allAreas), [allAreas]);
  const latest = checkIns.length ? checkIns[checkIns.length - 1] : null;

  // Drop a view or scope that no longer exists.
  useEffect(() => {
    if (viewId && !checkIns.some(c => c.id === viewId)) setViewId(null);
  }, [checkIns, viewId]);
  const setRootId = useCallback(
    (id: string | null) => setRootIdRaw(id && tree.byId.has(id) && tree.kidsOf(id).length ? id : null),
    [tree],
  );
  useEffect(() => {
    let r = rootId;
    while (r && (!tree.byId.has(r) || !tree.kidsOf(r).length)) r = tree.byId.get(r)?.parentId ?? null;
    if (r !== rootId) setRootIdRaw(r);
  }, [tree, rootId]);

  const prevOf = useCallback(
    (c: CheckIn | null): CheckIn | null => {
      if (!c) return null;
      if (c.id === 'draft') {
        const base = draft?.editingId ? checkIns.find(x => x.id === draft.editingId) : null;
        if (base) {
          const i = checkIns.indexOf(base);
          return i > 0 ? checkIns[i - 1] : null;
        }
        return latest;
      }
      const i = checkIns.findIndex(x => x.id === c.id);
      return i > 0 ? checkIns[i - 1] : null;
    },
    [checkIns, draft, latest],
  );

  const startDraft = useCallback(
    (editId: string | null = null) => {
      const src = editId ? checkIns.find(c => c.id === editId) ?? null : latest;
      const items: Record<string, CheckInItem> = {};
      for (const a of tree.areas) {
        const leaf = tree.kidsOf(a.id).length === 0;
        const s = leaf ? inherited(tree, src, a) : null;
        items[a.id] = {
          score: leaf ? clampScore(s ?? 5) : null,
          importance: importance(src, a),
          note: editId ? src?.items[a.id]?.note ?? null : null,
        };
      }
      setDraftRaw({
        editingId: editId,
        date: editId && src ? src.date : today(),
        reflection: editId && src ? src.reflection : '',
        items,
        dirty: !!editId,
      });
    },
    [checkIns, latest, tree],
  );

  const setDraft = useCallback((fn: (d: Draft) => Draft) => setDraftRaw(d => (d ? { ...fn(d), dirty: true } : d)), []);
  const discardDraft = useCallback(() => setDraftRaw(null), []);

  // Areas added after the draft started get the defaults (5, default importance).
  const fill = useCallback(
    (d: Draft): Record<string, CheckInItem> => {
      const items: Record<string, CheckInItem> = {};
      for (const a of tree.areas) {
        const leaf = tree.kidsOf(a.id).length === 0;
        const it = d.items[a.id];
        items[a.id] = {
          score: leaf ? clampScore(it?.score ?? inherited(tree, { ...EMPTY, items: d.items }, a) ?? 5) : null,
          importance: it?.importance ?? a.defaultImportance,
          note: it?.note ?? null,
        };
      }
      return items;
    },
    [tree],
  );

  const draftCheckIn = useCallback(
    (d: Draft): CheckIn => ({ id: 'draft', date: d.date, createdAt: '', reflection: d.reflection, items: fill(d) }),
    [fill],
  );

  const draftItems = useCallback(
    (d: Draft): SaveItem[] => {
      const items = fill(d);
      return tree.areas.map(a => {
        const it = items[a.id];
        const top = tree.parentOf(a) == null;
        return {
          areaId: a.id,
          score: tree.kidsOf(a.id).length === 0 ? it.score : null,
          importance: it.importance,
          note: top ? it.note?.trim() || null : null,
        };
      });
    },
    [fill, tree],
  );

  const value: AppState = {
    store,
    loading,
    error,
    allAreas,
    tree,
    checkIns,
    latest,
    reload,
    mutate,
    prevOf,
    viewId,
    setViewId,
    rootId,
    setRootId,
    draft,
    setDraft,
    startDraft,
    discardDraft,
    draftCheckIn,
    draftItems,
  };
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

const EMPTY: CheckIn = { id: '', date: '', createdAt: '', reflection: '', items: {} };

export function useApp(): AppState {
  const v = useContext(Ctx);
  if (!v) throw new Error('useApp outside AppProvider');
  return v;
}

/** Ancestors of an area, top first, including the area itself. */
export function pathTo(tree: Tree, id: string | null): Area[] {
  const out: Area[] = [];
  let a = id ? tree.byId.get(id) ?? null : null;
  let i = 0;
  while (a && i++ < 40) {
    out.unshift(a);
    a = tree.parentOf(a);
  }
  return out;
}

/** Names from below `anc` down to `leaf`, e.g. ["Sleep", "Consistent bedtime"]. */
export function pathBelow(tree: Tree, anc: Area, leaf: Area): string[] {
  const p: string[] = [];
  let x: Area | null = leaf;
  let i = 0;
  while (x && x.id !== anc.id && i++ < 40) {
    p.unshift(x.name);
    x = tree.parentOf(x);
  }
  return p;
}

export function descendants(tree: Tree, a: Area): Area[] {
  const out: Area[] = [];
  const walk = (n: Area) => {
    for (const k of tree.kidsOf(n.id)) {
      out.push(k);
      walk(k);
    }
  };
  walk(a);
  return out;
}
