// Ouvre de vraies adresses dans Chrome/Edge (protocole DevTools) et vérifie le résultat.
// Usage : node Essai-Navigateur.mjs <navigateur.exe> <port>
import { spawn } from 'node:child_process';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, basename } from 'node:path';

const [exe, port] = process.argv.slice(2);
const pause = ms => new Promise(r => setTimeout(r, ms));
const nav = spawn(exe, ['--headless=new', '--disable-gpu', '--no-first-run', `--remote-debugging-port=${port}`,
  `--user-data-dir=${mkdtempSync(join(tmpdir(), 'mc-'))}`, 'about:blank'], { stdio: 'ignore' });
let cible;
for (let i = 0; i < 40 && !cible; i++) {
  await pause(500);
  try { cible = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find(t => t.type === 'page'); } catch {}
}
if (!cible) { console.log('ECHEC navigateur non démarré'); nav.kill(); process.exit(1); }
const ws = new WebSocket(cible.webSocketDebuggerUrl);
await new Promise(r => { ws.onopen = r; });
let n = 0; const attente = new Map();
ws.onmessage = m => { const d = JSON.parse(m.data); attente.get(d.id)?.(d); };
const envoyer = (method, params = {}) => new Promise(r => { attente.set(++n, r); ws.send(JSON.stringify({ id: n, method, params })); });
const ouvrir = async url => {
  const r = await Promise.race([envoyer('Page.navigate', { url }), pause(30000).then(() => ({ result: { errorText: 'DELAI' } }))]);
  return r.result?.errorText || 'ouvert';
};
let echecs = 0;
const verifier = async (url, attendu, essais = 1) => {
  let r;
  for (let i = 0; i < essais; i++) {
    r = await ouvrir(url);
    if (attendu.test(r)) break;
    await pause(5000);
  }
  const ok = attendu.test(r);
  if (!ok) echecs++;
  console.log(`${ok ? 'OK   ' : 'ECHEC'} ${basename(exe)} ${url} -> ${r}`);
};
await verifier('https://example.com/', /^ouvert$/);
await verifier('https://www.pornhub.com/', /ERR_BLOCKED_BY_ADMINISTRATOR/);
await verifier('https://nic.xxx/', /ERR_BLOCKED_BY_ADMINISTRATOR/);
// Sites hors de la liste : c'est le DNS familial qui les refuse. Le navigateur ne s'en
// sert que quelques secondes après son démarrage, le temps de le joindre.
await pause(25000);
await verifier('https://nudity.testcategory.com/', /ERR_ADDRESS_INVALID/);
await verifier('https://www.pornhat.com/', /ERR_ADDRESS_INVALID/);
await verifier('https://example.org/', /^ouvert$/);
nav.kill();
process.exit(echecs ? 1 : 0);
