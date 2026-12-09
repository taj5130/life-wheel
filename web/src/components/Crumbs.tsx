import { pathTo } from '../state/app';
import type { Tree } from '../lib/scoring';

/** Level trail: "All areas › Health & body › Sleep", each part but the last is a button. */
export function Crumbs({ tree, rootId, onPick }: { tree: Tree; rootId: string | null; onPick: (id: string | null) => void }) {
  if (!rootId) return null;
  const A = pathTo(tree, rootId);
  return (
    <nav className="crumbs" aria-label="Level">
      <button type="button" className="link" onClick={() => onPick(null)}>
        All areas
      </button>
      {A.map((a, i) => (
        <span key={a.id} className="crumb">
          <span className="sep" aria-hidden="true">
            ›
          </span>
          {i === A.length - 1 ? (
            <span className="here" aria-current="location">
              {a.name}
            </span>
          ) : (
            <button type="button" className="link" onClick={() => onPick(a.id)}>
              {a.name}
            </button>
          )}
        </span>
      ))}
    </nav>
  );
}
