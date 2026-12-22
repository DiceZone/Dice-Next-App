// Makes assets/i18n/<lang>.json the WebUI's complete copy.
//
// Copy that both show lives in Dice-Next-WebUI only; never edit it here. Copy
// that only the App shows belongs in assets/i18n/app/<lang>.json.
//
// The WebUI keeps part of its copy in src/i18n/*.ts next to the locale JSONs,
// so this evaluates src/i18n/index.ts and takes the resources it hands to
// i18next. Usage:
//   node tool/sync_webui_i18n.mjs [--check] [Dice-Next-WebUI] [node_modules]
// --check writes nothing and fails when the App's files are out of date.
import { createHash } from 'node:crypto';
import { createRequire } from 'node:module';
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const appDir = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const args = process.argv.slice(2);
const check = args[0] === '--check' && !!args.shift();
const webui = resolve(args[0] ?? join(appDir, '..', 'Dice-Next-WebUI'));
const modules = resolve(args[1] ?? join(webui, 'node_modules'));
const { build } = createRequire(join(modules, 'noop.js'))('esbuild');

const out = mkdtempSync(join(tmpdir(), 'webui-i18n-'));
const file = join(out, 'bundle.mjs');
let resources;
try {
  await build({
    entryPoints: [join(webui, 'src/i18n/index.ts')],
    bundle: true,
    format: 'esm',
    outfile: file,
    logLevel: 'error',
    plugins: [{
      name: 'stub-i18next',
      setup(b) {
        b.onResolve({ filter: /^(i18next|react-i18next)$/ }, (a) => ({ path: a.path, namespace: 'stub' }));
        b.onLoad({ filter: /.*/, namespace: 'stub' }, () => ({
          contents: `const i18n = { use: () => i18n, init: (o) => { globalThis.__resources = o.resources; } };
            export default i18n; export const initReactI18next = {};`,
        }));
      },
    }],
  });
  globalThis.localStorage = { getItem: () => null, setItem() {} };
  globalThis.document = { documentElement: {} };
  await import(pathToFileURL(file).href);
  resources = globalThis.__resources;
} finally {
  rmSync(out, { recursive: true, force: true });
}

// Keeps the App file's key order, so a sync only shows real copy changes.
function merge(web, app) {
  const isMap = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
  const keys = [...Object.keys(app).filter((k) => k in web), ...Object.keys(web).filter((k) => !(k in app))];
  return Object.fromEntries(keys.map((k) => [k, isMap(web[k]) ? merge(web[k], isMap(app[k]) ? app[k] : {}) : web[k]]));
}

const files = {};
const hashes = {};
for (const lang of ['zh-Hans', 'zh-Hant', 'en', 'ja']) {
  const old = JSON.parse(readFileSync(join(appDir, 'assets/i18n', `${lang}.json`), 'utf8'));
  const text = `${JSON.stringify(merge(resources[lang].translation, old), null, 2)}\n`;
  files[`assets/i18n/${lang}.json`] = text;
  hashes[lang] = createHash('sha256').update(text).digest('hex');
}
// The App's tests compare these, so a file edited by hand is noticed.
files['tool/webui_i18n.sha256.json'] = `${JSON.stringify(hashes, null, 2)}\n`;

const stale = Object.keys(files).filter((path) => {
  const target = join(appDir, path);
  const old = existsSync(target) ? readFileSync(target, 'utf8') : '';
  if (old.replaceAll('\r\n', '\n') === files[path]) return false;
  if (!check) writeFileSync(target, old.includes('\r\n') ? files[path].replaceAll('\n', '\r\n') : files[path]);
  return true;
});
if (stale.length) console.log(`${check ? 'Out of date' : 'Updated'}: ${stale.join(', ')}`);
if (check && stale.length) process.exitCode = 1;
