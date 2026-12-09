// Checks src/lib/scoring.ts against the shared vectors in spec/scoring-cases.json (read from the repo, not copied).
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { buildTree, focus, insights, leaves, overall, score, sortCheckIns } from '../src/lib/scoring';
import type { Area, CheckIn } from '../src/lib/types';

interface ExpectedRow {
  areaId: string;
  score: number | null;
  importance: number;
  priority: number;
  scoreChange: number | null;
  importanceChange: number;
  hot: boolean;
  drag: { leafId: string; score: number; weightedGap: number } | null;
}
interface ExpectedPerCheckIn {
  checkInId: string;
  previousId: string | null;
  overall: number | null;
  scores: Record<string, number | null>;
  slices: Record<string, [string, number][]>;
  focus: { scope: string | null; rows: ExpectedRow[]; insights: Record<string, unknown>[] }[];
}
interface Case {
  name: string;
  areas: Area[];
  checkIns: CheckIn[];
  expect: { checkInOrder: string[]; perCheckIn: ExpectedPerCheckIn[] };
}

const path = fileURLToPath(new URL('../../spec/scoring-cases.json', import.meta.url));
const data = JSON.parse(readFileSync(path, 'utf8')) as { tolerance: number; cases: Case[] };
const tol = data.tolerance;

function near(actual: number | null | undefined, expected: number | null, label: string) {
  if (expected == null) {
    expect(actual ?? null, label).toBeNull();
    return;
  }
  expect(actual, label).not.toBeNull();
  expect(Math.abs((actual as number) - expected), `${label}: ${actual} vs ${expected}`).toBeLessThanOrEqual(tol);
}

describe('scoring matches spec/scoring-cases.json', () => {
  it('has cases', () => {
    expect(data.cases.length).toBeGreaterThan(0);
  });

  for (const cs of data.cases) {
    describe(cs.name, () => {
      const t = buildTree(cs.areas);
      const sorted = sortCheckIns(cs.checkIns);

      it('orders check-ins', () => {
        expect(sorted.map(c => c.id)).toEqual(cs.expect.checkInOrder);
      });

      cs.expect.perCheckIn.forEach((pc, i) => {
        describe(`check-in ${pc.checkInId}`, () => {
          const c = sorted[i];
          const prev = i ? sorted[i - 1] : null;

          it('previous and overall', () => {
            expect(c.id).toBe(pc.checkInId);
            expect(prev ? prev.id : null).toBe(pc.previousId);
            near(overall(t, c), pc.overall, 'overall');
          });

          it('scores', () => {
            expect(Object.keys(pc.scores).sort()).toEqual(t.areas.map(a => a.id).sort());
            for (const [id, v] of Object.entries(pc.scores)) near(score(t, c, t.byId.get(id)), v, `score ${id}`);
          });

          it('slices', () => {
            expect(Object.keys(pc.slices)).toEqual(t.tops.map(a => a.id));
            for (const [id, exp] of Object.entries(pc.slices)) {
              const got = leaves(t, c, t.byId.get(id)!);
              expect(got.map(l => l.area.id), `slice ids ${id}`).toEqual(exp.map(e => e[0]));
              got.forEach((l, j) => near(l.share, exp[j][1], `share ${id}/${l.area.id}`));
            }
          });

          for (const f of pc.focus) {
            it(`focus and insights, scope ${f.scope ?? 'top'}`, () => {
              const rows = focus(t, c, prev, f.scope);
              expect(rows.map(r => r.areaId), 'order').toEqual(f.rows.map(r => r.areaId));
              rows.forEach((r, j) => {
                const e = f.rows[j];
                const L = `${f.scope}/${r.areaId}`;
                near(r.score, e.score, `${L} score`);
                expect(r.importance, `${L} importance`).toBe(e.importance);
                near(r.priority, e.priority, `${L} priority`);
                near(r.scoreChange, e.scoreChange, `${L} scoreChange`);
                expect(r.importanceChange, `${L} importanceChange`).toBe(e.importanceChange);
                expect(r.hot, `${L} hot`).toBe(e.hot);
                if (e.drag == null) expect(r.drag, `${L} drag`).toBeNull();
                else {
                  expect(r.drag?.leafId, `${L} drag leaf`).toBe(e.drag.leafId);
                  near(r.drag?.score, e.drag.score, `${L} drag score`);
                  near(r.drag?.weightedGap, e.drag.weightedGap, `${L} drag gap`);
                }
              });

              const got = insights(t, c, prev, f.scope) as unknown as Record<string, unknown>[];
              expect(got.length, 'insight count').toBe(f.insights.length);
              got.forEach((g, j) => {
                const e = f.insights[j];
                expect(Object.keys(g).sort(), 'insight keys').toEqual(Object.keys(e).sort());
                for (const [k, v] of Object.entries(e)) {
                  if (typeof v === 'number') near(g[k] as number, v, `insight ${j} ${k}`);
                  else expect(g[k], `insight ${j} ${k}`).toBe(v);
                }
              });
            });
          }
        });
      });
    });
  }
});
