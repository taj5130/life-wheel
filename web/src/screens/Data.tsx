// Data screen (spec section 4): where data lives, export, import, erase, version.
import { useRef, useState, type ChangeEvent, type FormEvent } from 'react';
import { Link } from 'react-router-dom';
import { Confirm } from '../components/Confirm';
import { IconBack } from '../components/Icons';
import { APP_VERSION, DEMO } from '../lib/config';
import { buildExport, exportFileName, importQuestion, parseExport, serializeExport, type ExportFile } from '../lib/exportFormat';
import { fmtDateTime, fmtLocalDate, plural, today } from '../lib/format';
import { useApp } from '../state/app';
import { useToast } from '../state/toast';

/** Export timestamps use whole seconds, like the example file. */
const exportStamp = () => new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');

function download(name: string, text: string) {
  const url = URL.createObjectURL(new Blob([text], { type: 'application/json' }));
  const a = document.createElement('a');
  a.href = url;
  a.download = name;
  a.hidden = true;
  document.body.append(a);
  a.click();
  a.remove();
  window.setTimeout(() => URL.revokeObjectURL(url), 10_000);
}

export function DataScreen() {
  const app = useApp();
  const toast = useToast();
  const fileRef = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const [importErr, setImportErr] = useState('');
  const [pending, setPending] = useState<ExportFile | null>(null);
  const [eraseText, setEraseText] = useState('');
  const [eraseErr, setEraseErr] = useState('');

  async function exportData() {
    setBusy(true);
    try {
      const at = exportStamp();
      const name = exportFileName(today());
      download(name, serializeExport(buildExport(await app.store.exportRecords(), at)));
      await app.mutate(s => s.markExported(at));
      toast(`Exported ${name}`);
    } catch {
      toast('Could not export. Try again.');
    } finally {
      setBusy(false);
    }
  }

  async function pickFile(e: ChangeEvent<HTMLInputElement>) {
    const f = e.target.files?.[0];
    e.target.value = ''; // so choosing the same file again fires change
    setImportErr('');
    if (!f) return;
    let text: string;
    try {
      text = await f.text();
    } catch {
      setImportErr('Could not read that file. Try again.');
      return;
    }
    const res = parseExport(text);
    if (res.ok) setPending(res.file);
    else setImportErr(res.error);
  }

  async function confirmImport() {
    const file = pending;
    setPending(null);
    if (!file) return;
    setBusy(true);
    try {
      await app.mutate(s => s.replaceAll({ areas: file.areas, checkIns: file.checkIns }));
      app.resetView();
      toast(`Imported ${plural(file.areas.length, 'area')} and ${plural(file.checkIns.length, 'check-in')}`);
    } catch {
      setImportErr('Could not import. Nothing was changed. Try again.');
    } finally {
      setBusy(false);
    }
  }

  async function erase(e: FormEvent) {
    e.preventDefault();
    if (eraseText !== 'ERASE') return setEraseErr('Type ERASE in capitals to confirm.');
    setEraseErr('');
    setBusy(true);
    try {
      await app.mutate(s => s.eraseAll());
      app.resetView();
      setEraseText('');
      toast('All data erased');
    } catch {
      setEraseErr('Could not erase. Try again.');
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="screen narrow-screen">
      <Link to="/" className="back">
        <IconBack /> Wheel
      </Link>
      <div className="screen-head">
        <h1 className="title">Data</h1>
      </div>

      <section className="panel" aria-labelledby="data-where">
        <h2 id="data-where">Your data</h2>
        <p>
          {DEMO
            ? 'Demo mode: sample data in this tab only. Nothing is saved; reloading starts over.'
            : 'Stored in this browser only. Export a file to keep a backup.'}
        </p>
        <p className="hint">
          {plural(app.allAreas.filter(a => !a.archived).length, 'area')} · {plural(app.checkIns.length, 'check-in')}
        </p>
      </section>

      <section className="panel" aria-labelledby="data-export">
        <h2 id="data-export">Export data</h2>
        <p className="hint">
          Saves everything as one file you can keep as a backup or import into Life Wheel on another device.
          {' '}
          {app.lastExportAt ? `Last export: ${fmtLocalDate(app.lastExportAt)}.` : 'Not exported yet.'}
        </p>
        <div className="acts">
          <button type="button" className="pri" onClick={exportData} disabled={busy}>
            Export data
          </button>
        </div>
      </section>

      <section className="panel" aria-labelledby="data-import">
        <h2 id="data-import">Import data</h2>
        <p className="hint">Replaces everything in this browser with the contents of a Life Wheel export file.</p>
        <input
          ref={fileRef}
          type="file"
          accept="application/json,.json"
          hidden
          onChange={pickFile}
          aria-hidden="true"
          tabIndex={-1}
          data-testid="import-file"
        />
        {importErr && (
          <p className="err" role="alert">
            {importErr}
          </p>
        )}
        <div className="acts">
          <button type="button" onClick={() => fileRef.current?.click()} disabled={busy}>
            Import data…
          </button>
        </div>
      </section>

      <section className="panel danger-zone" aria-labelledby="data-erase">
        <h2 id="data-erase">Erase all data</h2>
        <p className="hint">Permanently deletes all areas and check-ins in this browser. Export first if you may want them back.</p>
        <form onSubmit={erase} className="stack">
          <label className="field">
            <span>Type ERASE to confirm</span>
            <input
              type="text"
              autoComplete="off"
              autoCapitalize="characters"
              spellCheck={false}
              value={eraseText}
              onChange={e => setEraseText(e.target.value)}
              aria-invalid={!!eraseErr}
              aria-describedby={eraseErr ? 'erase-err' : undefined}
            />
          </label>
          {eraseErr && (
            <p className="err" id="erase-err" role="alert">
              {eraseErr}
            </p>
          )}
          <div className="acts">
            <button type="submit" className="danger" disabled={busy || eraseText !== 'ERASE'}>
              Erase all data
            </button>
          </div>
        </form>
      </section>

      <p className="hint version">
        Life Wheel {APP_VERSION}
        {DEMO ? ' · demo' : ''}
      </p>

      {pending && (
        <Confirm title="Import data?" confirmLabel="Replace everything" danger onConfirm={confirmImport} onCancel={() => setPending(null)}>
          <p>{importQuestion(pending, fmtDateTime(pending.exportedAt))}</p>
        </Confirm>
      )}
    </div>
  );
}
