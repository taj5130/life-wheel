import { readFileSync } from 'node:fs';
import { defineConfig, type Plugin } from 'vitest/config';
import react from '@vitejs/plugin-react';

const pkg = JSON.parse(readFileSync(new URL('./package.json', import.meta.url), 'utf8')) as { version: string };

// Production builds forbid every network request (spec section 7). Not applied in dev, where Vite needs its websocket.
const CSP = [
  "default-src 'self'",
  "connect-src 'none'",
  "img-src 'self' data: blob:",
  "style-src 'self' 'unsafe-inline'",
  "font-src 'self'",
  "object-src 'none'",
  "base-uri 'none'",
  "form-action 'none'",
].join('; ');

const csp = (): Plugin => ({
  name: 'life-wheel-csp',
  apply: 'build',
  transformIndexHtml: html =>
    html.replace('<meta charset="utf-8" />', `<meta charset="utf-8" />\n    <meta http-equiv="Content-Security-Policy" content="${CSP}" />`),
});

export default defineConfig({
  plugins: [react(), csp()],
  define: { __APP_VERSION__: JSON.stringify(pkg.version) },
  // The port is DevPorts' (`devports run` sets PORT); 5173 only when started without it.
  server: { port: Number(process.env.PORT) || 5173, strictPort: Boolean(process.env.PORT) },
  test: { include: ['test/**/*.test.ts'], environment: 'node' },
});
