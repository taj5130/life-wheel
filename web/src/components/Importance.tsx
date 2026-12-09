/** 0–5 importance as a segmented control of native radios (arrow keys move between values). */
export function Importance({ id, name, value, onChange }: { id: string; name: string; value: number; onChange: (v: number) => void }) {
  return (
    <div className="iw">
      <span className="il" aria-hidden="true">
        Importance
      </span>
      <div className="imp" role="radiogroup" aria-label={`Importance of ${name}`}>
        {[0, 1, 2, 3, 4, 5].map(v => (
          <label key={v}>
            <input
              type="radio"
              name={`imp-${id}`}
              value={v}
              checked={v === value}
              onChange={() => onChange(v)}
              aria-label={`${v}${v === 0 ? ' (not counted)' : ''}`}
            />
            <span aria-hidden="true">{v}</span>
          </label>
        ))}
      </div>
    </div>
  );
}
