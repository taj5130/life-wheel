// Export file v1 (spec/export-format.md): reads spec/export-example.json in place, round trip, every error message.
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { buildExport, exportFileName, IMPORT_ERRORS, importQuestion, parseExport, serializeExport } from '../src/lib/exportFormat';
import { toShapes } from '../src/lib/records';
import { buildTree, overall, sortCheckIns } from '../src/lib/scoring';

const examplePath = fileURLToPath(new URL('../../spec/export-example.json', import.meta.url));
const exampleText = readFileSync(examplePath, 'utf8');
const example = () => JSON.parse(exampleText) as Record<string, any>;

function imported(text = exampleText) {
  const res = parseExport(text);
  if (!res.ok) throw new Error(res.error);
  return res.file;
}

/** Applies `change` to a copy of the example and returns the import error. */
function errorAfter(change: (f: Record<string, any>) => void): string | null {
  const f = example();
  change(f);
  const res = parseExport(JSON.stringify(f));
  return res.ok ? null : res.error;
}

describe('import spec/export-example.json', () => {
  it('has 14 areas (one archived) and 4 check-ins', () => {
    const file = imported();
    expect(file.exportedAt).toBe('2026-12-09T18:30:00Z');
    expect(file.areas).toHaveLength(14);
    expect(file.areas.filter(a => a.archivedAt != null)).toHaveLength(1);
    expect(file.checkIns).toHaveLength(4);
  });

  it('gives the expected overall scores by date', () => {
    const { areas, checkIns } = toShapes(imported());
    const tree = buildTree(areas);
    const got = sortCheckIns(checkIns).map(c => [c.date, Number(overall(tree, c)!.toFixed(2))]);
    expect(got).toEqual([
      ['2026-09-10', 5.41],
      ['2026-10-15', 5.63],
      ['2026-11-12', 5.84],
      ['2026-12-03', 5.85],
    ]);
  });

  it('asks the confirmation question from the spec', () => {
    expect(importQuestion(imported(), 'Dec 9, 2026')).toBe(
      'Replace everything on this device with 14 areas and 4 check-ins from Dec 9, 2026?',
    );
  });
});

describe('export', () => {
  it('re-exports the example unchanged (keys, order, values)', () => {
    const file = imported();
    const again = buildExport({ areas: file.areas, checkIns: file.checkIns }, file.exportedAt);
    expect(again).toEqual(example());
    expect(JSON.stringify(again)).toBe(JSON.stringify(example()));
  });

  it('round-trips export → import → export with no loss, whatever the stored order', () => {
    const file = imported();
    const shuffled = {
      areas: file.areas.slice().reverse(),
      checkIns: file.checkIns.slice().reverse().map(c => ({ ...c, items: c.items.slice().reverse() })),
    };
    const text = serializeExport(buildExport(shuffled, '2026-12-10T08:00:00Z'));
    expect(text.startsWith('{\n  "format": "life-wheel",\n  "version": 1,\n  "exportedAt"')).toBe(true);
    const back = imported(text);
    expect(serializeExport(buildExport(back, '2026-12-10T08:00:00Z'))).toBe(text);
    expect(back.areas).toEqual(file.areas);
    expect(back.checkIns).toEqual(file.checkIns);
  });

  it('names the file with the local date', () => {
    expect(exportFileName('2026-12-09')).toBe('life-wheel-2026-12-09.json');
  });
});

describe('lenient import', () => {
  it('ignores unknown keys and fills missing note, reflection, timestamps and sortOrder', () => {
    const f = example();
    f.extra = { anything: true };
    delete f.areas[3].sortOrder;
    delete f.areas[3].createdAt;
    delete f.areas[3].updatedAt;
    delete f.checkIns[0].reflection;
    delete f.checkIns[0].createdAt;
    delete f.checkIns[0].items[0].note;
    const file = imported(JSON.stringify(f));
    expect(file.areas[3].sortOrder).toBe(3);
    expect(file.areas[3].createdAt).toBe(f.exportedAt);
    expect(file.areas[3].updatedAt).toBe(f.exportedAt);
    expect(file.checkIns[0].reflection).toBe('');
    expect(file.checkIns[0].createdAt).toBe(f.exportedAt);
    expect(file.checkIns[0].items[0].note).toBeNull();
  });
});

describe('validation messages (spec/export-format.md)', () => {
  const NOT = "This isn't a Life Wheel export file.";

  it('uses the exact texts from the spec', () => {
    expect(IMPORT_ERRORS.notExport).toBe(NOT);
    expect(IMPORT_ERRORS.newer).toBe('This file is from a newer version of Life Wheel. Update the app and try again.');
  });

  it.each([
    ['not JSON', 'not json {', NOT],
    ['a JSON array', '[1, 2]', NOT],
    ['JSON null', 'null', NOT],
    ['a JSON string', '"life-wheel"', NOT],
  ])('rejects %s', (_label, text, msg) => {
    const res = parseExport(text);
    expect(res.ok ? null : res.error).toBe(msg);
  });

  it.each<[string, (f: Record<string, any>) => void, string]>([
    ['wrong format', f => (f.format = 'something-else'), NOT],
    ['missing format', f => delete f.format, NOT],
    ['newer version', f => (f.version = 2), 'This file is from a newer version of Life Wheel. Update the app and try again.'],
    ['version 0', f => (f.version = 0), NOT],
    ['missing version', f => delete f.version, NOT],
    ['areas not an array', f => (f.areas = {}), 'The file is damaged: missing areas.'],
    ['missing checkIns', f => delete f.checkIns, 'The file is damaged: missing checkIns.'],
    ['check-in without items', f => delete f.checkIns[2].items, 'The file is damaged: missing items.'],
    ['missing area id', f => delete f.areas[2].id, 'The file is damaged: duplicate or missing id.'],
    ['empty check-in id', f => (f.checkIns[1].id = ''), 'The file is damaged: duplicate or missing id.'],
    ['id over 64 chars', f => (f.areas[0].id = 'x'.repeat(65)), 'The file is damaged: duplicate or missing id.'],
    ['numeric id', f => (f.checkIns[0].id = 7), 'The file is damaged: duplicate or missing id.'],
    ['duplicate area id', f => (f.areas[5].id = f.areas[6].id), 'The file is damaged: duplicate or missing id.'],
    ['duplicate check-in id', f => (f.checkIns[3].id = f.checkIns[0].id), 'The file is damaged: duplicate or missing id.'],
    ['area that is not an object', f => (f.areas[1] = 'Sleep'), 'The file is damaged: duplicate or missing id.'],
    ['blank area name', f => (f.areas[4].name = '   '), 'The file is damaged: an area has no name.'],
    ['missing area name', f => delete f.areas[4].name, 'The file is damaged: an area has no name.'],
    ['area name over 60 chars', f => (f.areas[4].name = 'a'.repeat(61)), 'The file is damaged: an area has no name.'],
    ['unknown parent', f => (f.areas[1].parentId = 'nope'), "The file is damaged: an area's parent is missing."],
    ['own parent', f => (f.areas[0].parentId = f.areas[0].id), "The file is damaged: an area's parent is missing."],
    [
      'parent cycle',
      f => (f.areas[0].parentId = f.areas[2].id), // Health > Sleep > Consistent bedtime > Health
      "The file is damaged: an area's parent is missing.",
    ],
    ['defaultImportance 6', f => (f.areas[0].defaultImportance = 6), 'The file is damaged: importance out of range.'],
    ['defaultImportance 2.5', f => (f.areas[0].defaultImportance = 2.5), 'The file is damaged: importance out of range.'],
    ['item importance -1', f => (f.checkIns[2].items[0].importance = -1), 'The file is damaged: importance out of range.'],
    ['item importance missing', f => delete f.checkIns[2].items[0].importance, 'The file is damaged: importance out of range.'],
    ['score 11', f => (f.checkIns[0].items[2].score = 11), 'The file is damaged: score out of range.'],
    ['score 4.5', f => (f.checkIns[0].items[2].score = 4.5), 'The file is damaged: score out of range.'],
    ['score as text', f => (f.checkIns[0].items[2].score = '4'), 'The file is damaged: score out of range.'],
    ['date with time', f => (f.checkIns[0].date = '2026-09-10T00:00:00Z'), 'The file is damaged: bad check-in date.'],
    ['impossible date', f => (f.checkIns[0].date = '2026-02-30'), 'The file is damaged: bad check-in date.'],
    ['missing date', f => delete f.checkIns[0].date, 'The file is damaged: bad check-in date.'],
    ['unknown item area', f => (f.checkIns[1].items[0].areaId = 'gone'), 'The file is damaged: a check-in refers to a missing area.'],
  ])('rejects %s', (_label, change, msg) => {
    expect(errorAfter(change)).toBe(msg);
  });

  it('reports the first rule in the table order when several fail', () => {
    expect(
      errorAfter(f => {
        f.checkIns[0].date = 'bad';
        f.areas[0].defaultImportance = 9;
      }),
    ).toBe('The file is damaged: importance out of range.');
  });

  it('accepts a leap day', () => {
    expect(errorAfter(f => (f.checkIns[0].date = '2028-02-29'))).toBeNull();
  });
});
