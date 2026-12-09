// Export file, version 1 (spec/export-format.md). Pure: no storage, no DOM.
import { ordered } from './records';
import type { AreaRecord, CheckInItemRecord, CheckInRecord, Records } from './types';

export const FORMAT = 'life-wheel';
export const VERSION = 1;

/** The exact messages from spec/export-format.md. */
export const IMPORT_ERRORS = {
  notExport: "This isn't a Life Wheel export file.",
  newer: 'This file is from a newer version of Life Wheel. Update the app and try again.',
  missingAreas: 'The file is damaged: missing areas.',
  missingCheckIns: 'The file is damaged: missing checkIns.',
  missingItems: 'The file is damaged: missing items.',
  id: 'The file is damaged: duplicate or missing id.',
  name: 'The file is damaged: an area has no name.',
  parent: "The file is damaged: an area's parent is missing.",
  importance: 'The file is damaged: importance out of range.',
  score: 'The file is damaged: score out of range.',
  date: 'The file is damaged: bad check-in date.',
  areaRef: 'The file is damaged: a check-in refers to a missing area.',
} as const;

export interface ExportFile extends Records {
  format: typeof FORMAT;
  version: typeof VERSION;
  exportedAt: string;
}

export type ImportResult = { ok: true; file: ExportFile } | { ok: false; error: string };

/** `life-wheel-YYYY-MM-DD.json`, with the device's local date. */
export const exportFileName = (localDate: string) => `life-wheel-${localDate}.json`;

/** The export object with keys and arrays in the order the format asks for. */
export function buildExport(records: Records, exportedAt: string): ExportFile {
  const o = ordered(records);
  return {
    format: FORMAT,
    version: VERSION,
    exportedAt,
    areas: o.areas.map(a => ({
      id: a.id,
      parentId: a.parentId,
      name: a.name,
      sortOrder: a.sortOrder,
      defaultImportance: a.defaultImportance,
      archivedAt: a.archivedAt,
      createdAt: a.createdAt,
      updatedAt: a.updatedAt,
    })),
    checkIns: o.checkIns.map(c => ({
      id: c.id,
      date: c.date,
      reflection: c.reflection,
      createdAt: c.createdAt,
      updatedAt: c.updatedAt,
      items: c.items.map(i => ({ areaId: i.areaId, score: i.score, importance: i.importance, note: i.note })),
    })),
  };
}

export const serializeExport = (file: ExportFile) => JSON.stringify(file, null, 2) + '\n';

type Obj = Record<string, unknown>;
const isObj = (v: unknown): v is Obj => typeof v === 'object' && v !== null && !Array.isArray(v);
const isInt = (v: unknown, lo: number, hi: number) => typeof v === 'number' && Number.isInteger(v) && v >= lo && v <= hi;
const okId = (v: unknown): v is string => typeof v === 'string' && v.length > 0 && v.length <= 64;
const strOr = (v: unknown, fallback: string) => (typeof v === 'string' ? v : fallback);

export function isRealDate(s: unknown): s is string {
  if (typeof s !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(s)) return false;
  const [y, m, d] = s.split('-').map(Number);
  const t = new Date(Date.UTC(y, m - 1, d));
  return t.getUTCFullYear() === y && t.getUTCMonth() === m - 1 && t.getUTCDate() === d;
}

function uniqueIds(list: unknown[]): boolean {
  const seen = new Set<string>();
  for (const x of list) {
    if (!isObj(x) || !okId(x.id) || seen.has(x.id)) return false;
    seen.add(x.id);
  }
  return true;
}

/**
 * Validates an export file's text. Checks run in the order of the table in export-format.md,
 * so the message names the first rule that fails.
 */
export function parseExport(text: string): ImportResult {
  const fail = (error: string): ImportResult => ({ ok: false, error });
  let raw: unknown;
  try {
    raw = JSON.parse(text.replace(/^﻿/, ''));
  } catch {
    return fail(IMPORT_ERRORS.notExport);
  }
  if (!isObj(raw) || raw.format !== FORMAT) return fail(IMPORT_ERRORS.notExport);
  if (typeof raw.version === 'number' && raw.version > VERSION) return fail(IMPORT_ERRORS.newer);
  if (raw.version !== VERSION) return fail(IMPORT_ERRORS.notExport);
  if (!Array.isArray(raw.areas)) return fail(IMPORT_ERRORS.missingAreas);
  if (!Array.isArray(raw.checkIns)) return fail(IMPORT_ERRORS.missingCheckIns);
  const rawAreas = raw.areas as unknown[];
  const rawCheckIns = raw.checkIns as unknown[];

  if (!uniqueIds(rawAreas) || !uniqueIds(rawCheckIns)) return fail(IMPORT_ERRORS.id);
  const areasIn = rawAreas as Obj[];
  const checkInsIn = rawCheckIns as Obj[];
  if (checkInsIn.some(c => !Array.isArray(c.items))) return fail(IMPORT_ERRORS.missingItems);
  const itemsOf = (c: Obj) => c.items as unknown[];

  for (const a of areasIn) {
    const n = typeof a.name === 'string' ? a.name.trim() : '';
    if (n.length < 1 || n.length > 60) return fail(IMPORT_ERRORS.name);
  }

  const areaIds = new Set(areasIn.map(a => a.id as string));
  const parentOf = new Map<string, string | null>();
  for (const a of areasIn) {
    const p = a.parentId ?? null;
    if (p !== null && (typeof p !== 'string' || p === a.id || !areaIds.has(p))) return fail(IMPORT_ERRORS.parent);
    parentOf.set(a.id as string, p as string | null);
  }
  for (const id of areaIds) {
    const seen = new Set<string>();
    for (let x: string | null = id; x != null; x = parentOf.get(x) ?? null) {
      if (seen.has(x)) return fail(IMPORT_ERRORS.parent);
      seen.add(x);
    }
  }

  if (areasIn.some(a => !isInt(a.defaultImportance, 0, 5))) return fail(IMPORT_ERRORS.importance);
  for (const c of checkInsIn)
    for (const it of itemsOf(c)) if (!isObj(it) || !isInt(it.importance, 0, 5)) return fail(IMPORT_ERRORS.importance);

  for (const c of checkInsIn)
    for (const it of itemsOf(c) as Obj[]) if (it.score != null && !isInt(it.score, 0, 10)) return fail(IMPORT_ERRORS.score);

  if (checkInsIn.some(c => !isRealDate(c.date))) return fail(IMPORT_ERRORS.date);

  for (const c of checkInsIn)
    for (const it of itemsOf(c) as Obj[]) if (typeof it.areaId !== 'string' || !areaIds.has(it.areaId)) return fail(IMPORT_ERRORS.areaRef);

  // Valid. Fill in what the format is lenient about.
  const exportedAt = typeof raw.exportedAt === 'string' && raw.exportedAt ? raw.exportedAt : new Date().toISOString();
  const areas: AreaRecord[] = areasIn.map((a, i) => ({
    id: a.id as string,
    parentId: (a.parentId ?? null) as string | null,
    name: (a.name as string).trim(),
    sortOrder: typeof a.sortOrder === 'number' && Number.isFinite(a.sortOrder) ? a.sortOrder : i,
    defaultImportance: a.defaultImportance as number,
    archivedAt: typeof a.archivedAt === 'string' && a.archivedAt ? a.archivedAt : null,
    createdAt: strOr(a.createdAt, exportedAt),
    updatedAt: strOr(a.updatedAt, exportedAt),
  }));
  const checkIns: CheckInRecord[] = checkInsIn.map(c => ({
    id: c.id as string,
    date: c.date as string,
    reflection: strOr(c.reflection, ''),
    createdAt: strOr(c.createdAt, exportedAt),
    updatedAt: strOr(c.updatedAt, exportedAt),
    items: (itemsOf(c) as Obj[]).map(
      (it): CheckInItemRecord => ({
        areaId: it.areaId as string,
        score: (it.score ?? null) as number | null,
        importance: it.importance as number,
        note: typeof it.note === 'string' && it.note ? it.note : null,
      }),
    ),
  }));
  return { ok: true, file: { format: FORMAT, version: VERSION, exportedAt, areas, checkIns } };
}

/** The confirmation question (spec section 2.1). `when` is the exportedAt as shown to the person. */
export function importQuestion(file: ExportFile, when: string): string {
  const n = file.areas.length;
  const m = file.checkIns.length;
  return `Replace everything on this device with ${n} ${n === 1 ? 'area' : 'areas'} and ${m} ${m === 1 ? 'check-in' : 'check-ins'} from ${when}?`;
}
