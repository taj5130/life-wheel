import { NavLink, Navigate, Route, Routes } from 'react-router-dom';
import { IconAreas, IconCheck, IconHistory, IconWheel } from './components/Icons';
import { DEMO } from './lib/config';
import { AreasScreen } from './screens/Areas';
import { CheckInScreen } from './screens/CheckIn';
import { DataScreen } from './screens/Data';
import { HistoryScreen } from './screens/History';
import { WheelScreen } from './screens/Wheel';
import { AppProvider, useApp } from './state/app';

export function App() {
  return (
    <AppProvider>
      <Shell />
    </AppProvider>
  );
}

const TABS = [
  { to: '/', label: 'Wheel', icon: <IconWheel />, end: true },
  { to: '/check-in', label: 'Check-in', icon: <IconCheck />, end: false },
  { to: '/history', label: 'History', icon: <IconHistory />, end: false },
  { to: '/areas', label: 'Areas', icon: <IconAreas />, end: false },
];

function Shell() {
  const app = useApp();
  return (
    <div className="shell">
      <a className="skip" href="#main">
        Skip to content
      </a>
      <header className="topbar">
        <div className="topbar-in">
          <span className="brand">
            <svg width="24" height="24" viewBox="0 0 32 32" aria-hidden="true">
              <circle cx="16" cy="16" r="15" fill="var(--pane)" />
              <path d="M16 16V3a13 13 0 0 1 11.3 6.5Z" fill="var(--pet)" />
              <path d="M16 16l9.5 5.5A11 11 0 0 1 16 27Z" fill="var(--acc)" />
              <path d="M16 16v9A9 9 0 0 1 8.2 11.5Z" fill="var(--pet)" />
            </svg>
            Life Wheel
          </span>
          {DEMO && (
            <span className="badge" title="Demo mode: sample data, nothing is saved">
              Demo data
            </span>
          )}
          <nav className="tabs" aria-label="Main">
            {TABS.map(t => (
              <NavLink key={t.to} to={t.to} end={t.end} className="tab">
                {t.icon}
                <span>{t.label}</span>
              </NavLink>
            ))}
          </nav>
        </div>
      </header>
      <main id="main" className="main" tabIndex={-1}>
        {app.loading ? (
          <p className="loading" aria-busy="true">
            Loading…
          </p>
        ) : app.error ? (
          <div className="panel error-panel" role="alert">
            <h2>Could not load your data</h2>
            <p className="hint">{app.error}</p>
            <p className="hint">
              Life Wheel keeps your data in this browser. Some private windows and strict privacy settings block that storage.
            </p>
            <button type="button" className="pri" onClick={() => void app.reload()}>
              Try again
            </button>
          </div>
        ) : (
          <Routes>
            <Route path="/" element={<WheelScreen />} />
            <Route path="/check-in" element={<CheckInScreen />} />
            <Route path="/history" element={<HistoryScreen />} />
            <Route path="/history/:id" element={<HistoryScreen />} />
            <Route path="/areas" element={<AreasScreen />} />
            <Route path="/data" element={<DataScreen />} />
            <Route path="*" element={<Navigate to="/" replace />} />
          </Routes>
        )}
      </main>
    </div>
  );
}
