import { createContext, useCallback, useContext, useEffect, useRef, useState, type ReactNode } from 'react';

interface ToastMsg {
  id: number;
  text: string;
  undo?: () => void | Promise<void>;
}

type ShowToast = (text: string, undo?: () => void | Promise<void>) => void;
const Ctx = createContext<ShowToast>(() => {});

export function ToastProvider({ children }: { children: ReactNode }) {
  const [msg, setMsg] = useState<ToastMsg | null>(null);
  const timer = useRef<number | undefined>(undefined);

  const show = useCallback<ShowToast>((text, undo) => {
    window.clearTimeout(timer.current);
    setMsg({ id: Date.now(), text, undo });
  }, []);

  useEffect(() => {
    if (!msg) return;
    timer.current = window.setTimeout(() => setMsg(null), msg.undo ? 8000 : 4000);
    return () => window.clearTimeout(timer.current);
  }, [msg]);

  return (
    <Ctx.Provider value={show}>
      {children}
      <div className="toast-region" role="status" aria-live="polite">
        {msg && (
          <div className="toast" key={msg.id}>
            <span>{msg.text}</span>
            {msg.undo && (
              <button
                type="button"
                onClick={async () => {
                  const f = msg.undo;
                  setMsg(null);
                  await f?.();
                }}
              >
                Undo
              </button>
            )}
            <button type="button" className="toast-x" aria-label="Dismiss" onClick={() => setMsg(null)}>
              ×
            </button>
          </div>
        )}
      </div>
    </Ctx.Provider>
  );
}

export const useToast = () => useContext(Ctx);
