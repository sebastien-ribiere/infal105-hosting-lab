#!/usr/bin/env node
// Pilote de l'invariant métier inter-répliques (contrat docs/23 § 1) — test d'INFRASTRUCTURE,
// pas une nouvelle suite métier : il n'emploie que l'API publique du jeu et ses règles existantes
// (session Bearer, Idempotency-Key, badge unique). Aucune dépendance : exécutable par Node 22,
// y compris depuis l'image du MMO montée dans le réseau privé d'un orchestrateur.
//
// Les répliques sont désignées EXPLICITEMENT par l'appelant (adresse interne, port-forward
// individuel...) : NOM=URL. Le pilote n'en déduit aucune répartition.
//
//   node invariant.mjs setup      --target r1=http://10.0.1.5:8080 --state /work/inv.json
//   node invariant.mjs verify     --target r1=URL --target r2=URL --state /work/inv.json
//   node invariant.mjs concurrent --target r1=URL --target r2=URL [--state /work/conc.json]
//
// Le jeton de session est écrit dans le fichier d'état (mode 0600) et n'est JAMAIS affiché.
// Sortie : une ligne JSON par contrôle, puis un résumé ; code de sortie 1 si un contrôle échoue.
import { writeFileSync, readFileSync } from 'node:fs';
import { lookup } from 'node:dns/promises';
import { isDeepStrictEqual } from 'node:util';
import { randomUUID } from 'node:crypto';

const [cmd, ...argv] = process.argv.slice(2);
const targets = [];
let statePath = null, timeoutMs = 5000;
for (let i = 0; i < argv.length; i++) {
  if (argv[i] === '--target') { const [n, ...u] = argv[++i].split('='); targets.push({ name: n, url: u.join('=').replace(/\/$/, '') }); }
  else if (argv[i] === '--state') statePath = argv[++i];
  else if (argv[i] === '--timeout-ms') timeoutMs = Number(argv[++i]);
  else { console.error('option inconnue : ' + argv[i]); process.exit(2); }
}
if (!['setup', 'verify', 'concurrent'].includes(cmd) || !targets.length || (cmd !== 'concurrent' && !statePath) || (cmd === 'concurrent' && targets.length < 2)) {
  console.error('usage : invariant.mjs setup|verify|concurrent --target NOM=URL [...] [--state FICHIER]');
  process.exit(2);
}

let failures = 0;
const results = [];
function record(check, target, ok, detail = {}) {
  const line = { ts: new Date().toISOString(), cmd, check, target: target?.name ?? null, address: target?.address ?? null, ok, ...detail };
  results.push(line); if (!ok) failures++;
  console.log(JSON.stringify(line));
}
async function call(t, path, { method = 'GET', token, key, body } = {}) {
  const headers = { 'content-type': 'application/json' };
  if (token) headers.authorization = 'Bearer ' + token;
  if (key) headers['idempotency-key'] = key;
  const t0 = performance.now();
  try {
    const r = await fetch(t.url + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body), signal: AbortSignal.timeout(timeoutMs) });
    const text = await r.text();
    let json = null; try { json = JSON.parse(text); } catch {}
    return { status: r.status, json, ms: Math.round(performance.now() - t0) };
  } catch (e) { return { status: 0, json: null, error: e.cause?.code || e.name, ms: Math.round(performance.now() - t0) }; }
}
for (const t of targets) {
  try { t.address = (await lookup(new URL(t.url).hostname)).address; } catch { t.address = null; }
}
const talk = { action: 'talk', target: 'guildmaster' };

if (cmd === 'setup') {
  const t = targets[0];
  const keys = { accept: 'inv-accept-' + randomUUID(), talk: 'inv-talk-' + randomUUID() };
  const c = await call(t, '/api/players', { method: 'POST', body: { name: 'Invariant ' + new Date().toISOString().slice(11, 19) } });
  const token = c.json?.token, playerId = c.json?.player?.id ?? null;
  record('creation-personnage', t, c.status === 201 && !!token, { status: c.status, player_id: playerId });
  if (!token) process.exit(1);
  const a = await call(t, '/api/quests/welcome/accept', { method: 'POST', token, key: keys.accept });
  record('accepter-welcome', t, a.status === 200, { status: a.status });
  const k = await call(t, '/api/interactions', { method: 'POST', token, key: keys.talk, body: talk });
  const badge = k.json?.player?.inventory?.['badge-guilde'];
  record('parler-guildmaster', t, k.status === 200 && badge === 1 && k.json?.player?.quest === 'complete', { status: k.status, badge, quest: k.json?.player?.quest });
  const me = await call(t, '/api/players/me', { token });
  writeFileSync(statePath, JSON.stringify({ player_id: me.json?.id ?? playerId, token, keys, talk_result: k.json, created_on: t.name }, null, 2), { mode: 0o600 });
  record('etat-enregistre', t, me.status === 200, { player_id: me.json?.id });
}

if (cmd === 'verify') {
  const st = JSON.parse(readFileSync(statePath, 'utf8'));
  for (const t of targets) {
    const me = await call(t, '/api/players/me', { token: st.token });
    record('lecture-profil', t, me.status === 200 && me.json?.id === st.player_id && me.json?.quest === 'complete', { status: me.status, player_id: me.json?.id, quest: me.json?.quest, error: me.error });
    const inv = await call(t, '/api/inventory', { token: st.token });
    record('lecture-inventaire', t, inv.status === 200 && inv.json?.['badge-guilde'] === 1, { status: inv.status, badge: inv.json?.['badge-guilde'], error: inv.error });
    const rp = await call(t, '/api/interactions', { method: 'POST', token: st.token, key: st.keys.talk, body: talk });
    record('rejeu-meme-cle', t, rp.status === 200 && isDeepStrictEqual(rp.json, st.talk_result), { status: rp.status, identique: isDeepStrictEqual(rp.json, st.talk_result), error: rp.error });
  }
  const after = await call(targets[0], '/api/inventory', { token: st.token });
  record('badge-unique-apres-rejeux', targets[0], after.json?.['badge-guilde'] === 1, { badge: after.json?.['badge-guilde'] });
}

if (cmd === 'concurrent') {
  const [a, b] = targets;
  const c = await call(a, '/api/players', { method: 'POST', body: { name: 'Concurrence ' + new Date().toISOString().slice(11, 19) } });
  const token = c.json?.token;
  record('creation-personnage', a, c.status === 201 && !!token, { status: c.status, player_id: c.json?.player?.id ?? null });
  if (!token) process.exit(1);
  const acc = await call(a, '/api/quests/welcome/accept', { method: 'POST', token, key: 'conc-accept-' + randomUUID() });
  record('accepter-welcome', a, acc.status === 200, { status: acc.status, quest: acc.json?.player?.quest });
  const key = 'conc-talk-' + randomUUID();
  const [ra, rb] = await Promise.all([a, b].map(t => call(t, '/api/interactions', { method: 'POST', token, key, body: talk })));
  record('appels-simultanes-meme-cle', null, ra.status === 200 && rb.status === 200 && isDeepStrictEqual(ra.json, rb.json),
    { cibles: [a.name, b.name], statuts: [ra.status, rb.status], identiques: isDeepStrictEqual(ra.json, rb.json), ms: [ra.ms, rb.ms] });
  for (const t of [a, b]) {
    const inv = await call(t, '/api/inventory', { token });
    record('badge-unique', t, inv.json?.['badge-guilde'] === 1, { badge: inv.json?.['badge-guilde'] });
  }
  if (statePath) writeFileSync(statePath, JSON.stringify({ token, key }, null, 2), { mode: 0o600 });
}

const summary = { cmd, targets: targets.map(t => ({ name: t.name, address: t.address })), checks: results.length, failures, status: failures ? 'FAIL' : 'PASS' };
console.log(JSON.stringify({ summary }));
process.exit(failures ? 1 : 0);
