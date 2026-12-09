import { useEffect, useRef, useState } from 'react';

/** Observes an element's content box (ResizeObserver) so SVGs can be drawn at real pixel size. */
export function useSize<T extends HTMLElement>() {
  const ref = useRef<T>(null);
  const [size, setSize] = useState({ w: 0, h: 0 });
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const ro = new ResizeObserver(entries => {
      const r = entries[0].contentRect;
      setSize(s => (Math.abs(s.w - r.width) < 0.5 && Math.abs(s.h - r.height) < 0.5 ? s : { w: r.width, h: r.height }));
    });
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  return [ref, size] as const;
}

let ctx: CanvasRenderingContext2D | null | undefined;
/** Text width in px for the label font; falls back to an estimate. */
export function textWidth(s: string, px: number, weight = 400): number {
  if (ctx === undefined) ctx = typeof document !== 'undefined' ? document.createElement('canvas').getContext('2d') : null;
  if (!ctx) return s.length * px * 0.55;
  ctx.font = `${weight} ${px}px Inter, system-ui, sans-serif`;
  return ctx.measureText(s).width;
}
