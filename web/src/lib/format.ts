// Display and calendar-date helpers (spec section 3.11 and 2: dates never go through UTC).

const pad = (n: number) => String(n).padStart(2, '0');

export const ymd = (d: Date) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
export const today = () => ymd(new Date());
export function addDays(date: string, n: number): string {
  const d = parseDate(date);
  d.setDate(d.getDate() + n);
  return ymd(d);
}
export function parseDate(s: string): Date {
  const [y, m, d] = String(s).split('-').map(Number);
  return new Date(y, (m || 1) - 1, d || 1);
}
export const fmtDate = (s: string) =>
  parseDate(s).toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' });
export const fmtShortDate = (s: string) => parseDate(s).toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
export const daysBetween = (from: string, to: string) =>
  Math.round((parseDate(to).getTime() - parseDate(from).getTime()) / 864e5);

export const r1 = (v: number) => Math.round(v * 10) / 10;
/** Area scores: one decimal, trailing ".0" dropped. */
export const fmtScore = (v: number | null | undefined) => (v == null ? '–' : String(r1(v) || 0));
/** Overall and history scores: always one decimal. */
export const fmtOverall = (v: number | null | undefined) => (v == null ? '–' : (r1(v) || 0).toFixed(1));
/** Signed change with a real minus sign, or '' when there is none. */
export function fmtChange(d: number | null | undefined, fixed = false): string {
  if (d == null) return '';
  const v = r1(d);
  if (!v) return '';
  const abs = fixed ? Math.abs(v).toFixed(1) : String(Math.abs(v));
  return (v > 0 ? '+' : '−') + abs;
}

export const plural = (n: number, one: string, many = one + 's') => `${n} ${n === 1 ? one : many}`;

export const newId = (): string =>
  typeof crypto !== 'undefined' && 'randomUUID' in crypto
    ? crypto.randomUUID()
    : 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, c => {
        const r = (Math.random() * 16) | 0;
        return (c === 'x' ? r : (r & 3) | 8).toString(16);
      });

/** A UTC timestamp shown in local time, e.g. "Dec 9, 2026, 6:30 PM". Unparseable input is shown as is. */
export function fmtDateTime(iso: string): string {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return iso;
  return d.toLocaleString('en-US', { month: 'short', day: 'numeric', year: 'numeric', hour: 'numeric', minute: '2-digit' });
}
/** The local calendar date of a UTC timestamp, e.g. "Dec 9, 2026". */
export function fmtLocalDate(iso: string): string {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? iso : fmtDate(ymd(d));
}
