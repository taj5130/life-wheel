import { useEffect, useRef, type ReactNode } from 'react';

/** Small modal confirmation built on <dialog> (focus trap and Escape come from the browser). */
export function Confirm({
  title,
  children,
  confirmLabel,
  danger,
  onConfirm,
  onCancel,
}: {
  title: string;
  children?: ReactNode;
  confirmLabel: string;
  danger?: boolean;
  onConfirm: () => void;
  onCancel: () => void;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const d = ref.current;
    if (d && !d.open) d.showModal();
  }, []);
  return (
    <dialog
      ref={ref}
      className="dialog"
      aria-labelledby="dlg-title"
      onCancel={e => {
        e.preventDefault();
        onCancel();
      }}
    >
      <h2 id="dlg-title">{title}</h2>
      {children}
      <div className="acts">
        <button type="button" className={danger ? 'danger' : 'pri'} onClick={onConfirm}>
          {confirmLabel}
        </button>
        <button type="button" onClick={onCancel} autoFocus>
          Cancel
        </button>
      </div>
    </dialog>
  );
}
