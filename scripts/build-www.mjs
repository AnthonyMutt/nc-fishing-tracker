// Builds the Capacitor web bundle (www/) from the source site.
// The website itself is served from the repo root by Vercel; the native app
// bundles the same index.html, so we copy it into www/ (Capacitor's webDir).
// Run via: npm run build:app
import { mkdirSync, copyFileSync } from 'node:fs';

mkdirSync('www', { recursive: true });
copyFileSync('index.html', 'www/index.html');
console.log('Copied index.html -> www/index.html');
