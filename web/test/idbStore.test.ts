// The IndexedDB store, on fake-indexeddb.
import 'fake-indexeddb/auto';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { afterEach, describe, expect, it } from 'vitest';
import { IdbStore } from '../src/data/idbStore';
import { buildExport, parseExport, serializeExport } from '../src/lib/exportFormat';

const exampleText = readFileSync(fileURLToPath(new URL('../../spec/export-example.json', import.meta.url)), 'utf8');
const example = () => {
  const r = parseExport(exampleText);
  if (!r.ok) throw new Error(r.error);
  return r.file;
};

let n = 0;
const open: IdbStore[] = [];
const fresh = (name = `test-${++n}`) => {
  const s = new IdbStore(name);
  open.push(s);
  return s;
};
afterEach(async () => {
  await Promise.all(open.splice(0).map(s => s.close()));
});

describe('IdbStore', () => {
  it('starts empty', async () => {
    expect(await fresh().load()).toEqual({ areas: [], checkIns: [], lastExportAt: null });
  });

  it('adds areas and saves, edits and persists check-ins across connections', async () => {
    const name = `test-${++n}`;
    const s = fresh(name);
    const a = await s.addArea({ name: '  Health ', parentId: null, sortOrder: 0 });
    expect(a).toMatchObject({ name: 'Health', defaultImportance: 3, archived: false });
    const kid = await s.addArea({ name: 'Sleep', parentId: a.id, sortOrder: 0 });
    await expect(s.addArea({ name: 'X', parentId: 'missing', sortOrder: 0 })).rejects.toThrow();

    const id = await s.saveCheckIn({
      id: null,
      date: '2026-12-01',
      reflection: 'r',
      items: [
        { areaId: a.id, score: null, importance: 5, note: ' note ' },
        { areaId: kid.id, score: 6, importance: 4, note: null },
      ],
    });
    const before = (await s.exportRecords()).checkIns[0];
    expect(before.items[0].note).toBe('note');

    await s.saveCheckIn({ id, date: '2026-12-02', reflection: 'r2', items: [{ areaId: kid.id, score: 7, importance: 4, note: null }] });
    await s.close();

    const again = fresh(name);
    const snap = await again.load();
    expect(snap.areas.map(x => x.name)).toEqual(['Health', 'Sleep']);
    expect(snap.checkIns).toHaveLength(1);
    expect(snap.checkIns[0]).toMatchObject({ id, date: '2026-12-02', reflection: 'r2', createdAt: before.createdAt });
    expect(snap.checkIns[0].items).toEqual({ [kid.id]: { score: 7, importance: 4, note: null } });
    await expect(again.saveCheckIn({ id: 'nope', date: '2026-12-02', reflection: '', items: [] })).rejects.toThrow();
  });

  it('delete then undo restores the same record', async () => {
    const s = fresh();
    await s.replaceAll(example());
    const target = example().checkIns[1];
    const rec = await s.deleteCheckIn(target.id);
    expect(rec).toEqual(target);
    expect((await s.load()).checkIns).toHaveLength(3);
    await s.restoreCheckIn(rec!);
    expect((await s.exportRecords()).checkIns.find(c => c.id === target.id)).toEqual(target);
    expect(await s.deleteCheckIn('missing')).toBeNull();
  });

  it('archives a subtree and undo clears exactly that set', async () => {
    const s = fresh();
    const top = await s.addArea({ name: 'Health', parentId: null, sortOrder: 0 });
    const a = await s.addArea({ name: 'Sleep', parentId: top.id, sortOrder: 0 });
    const b = await s.addArea({ name: 'Food', parentId: top.id, sortOrder: 1 });
    const deep = await s.addArea({ name: 'Bedtime', parentId: a.id, sortOrder: 0 });
    expect(await s.archiveArea(b.id)).toEqual([b.id]); // archived earlier, on its own
    const ids = await s.archiveArea(top.id);
    expect(new Set(ids)).toEqual(new Set([top.id, a.id, deep.id]));
    expect((await s.load()).areas.every(x => x.archived)).toBe(true);
    await s.unarchiveAreas(ids);
    const after = (await s.load()).areas;
    expect(after.filter(x => x.archived).map(x => x.id)).toEqual([b.id]);
  });

  it('renames, reorders and seeds starter areas', async () => {
    const s = fresh();
    await s.seedStarterAreas();
    let areas = (await s.load()).areas;
    expect(areas).toHaveLength(11);
    const tops = areas.filter(x => !x.parentId);
    await s.setSortOrders([
      { id: tops[0].id, sortOrder: tops[1].sortOrder },
      { id: tops[1].id, sortOrder: tops[0].sortOrder },
    ]);
    await s.renameArea(tops[0].id, 'Body');
    areas = (await s.load()).areas.filter(x => !x.parentId);
    expect(areas.slice(0, 2).map(x => x.name)).toEqual(['Work & career', 'Body']);
  });

  it('imports the example, exports it unchanged, erases everything', async () => {
    const s = fresh();
    await s.addArea({ name: 'Old', parentId: null, sortOrder: 0 });
    const file = example();
    await s.replaceAll(file);
    const snap = await s.load();
    expect(snap.areas).toHaveLength(14);
    expect(snap.checkIns).toHaveLength(4);
    expect(serializeExport(buildExport(await s.exportRecords(), file.exportedAt))).toBe(serializeExport(file));

    await s.markExported('2026-12-09T20:00:00Z');
    expect((await s.load()).lastExportAt).toBe('2026-12-09T20:00:00Z');
    await s.eraseAll();
    expect(await s.load()).toEqual({ areas: [], checkIns: [], lastExportAt: null });
  });
});
