#!/usr/bin/env node
// Synthèse d'une trace CSV de scripts/probe.mjs (ts,probe,status,ok,latency_ms,error).
// La sonde ne donne que des comptes bruts : ce script les regroupe par sonde, liste les échecs
// et mesure les fenêtres d'indisponibilité (du premier échec au succès suivant). Il n'en tire
// aucun verdict : l'interprétation reste à faire (tunnel, Service, base...).
// Usage : node synthese-sonde.mjs TRACE.csv [--depuis ISO] [--max-echecs 20]
import { readFileSync } from 'node:fs';

const [file, ...argv] = process.argv.slice(2);
if (!file) { console.error('usage : synthese-sonde.mjs TRACE.csv [--depuis ISO] [--max-echecs N]'); process.exit(2); }
const opt = (n, d) => { const i = argv.indexOf(n); return i >= 0 ? argv[i + 1] : d; };
const since = opt('--depuis') ? Date.parse(opt('--depuis')) : -Infinity;
const maxFailures = Number(opt('--max-echecs', 20));

function parseLine(line) {
  const cells = []; let cur = '', q = false;
  for (let i = 0; i < line.length; i++) {
    const c = line[i];
    if (q) { if (c === '"' && line[i + 1] === '"') { cur += '"'; i++; } else if (c === '"') q = false; else cur += c; }
    else if (c === '"') q = true; else if (c === ',') { cells.push(cur); cur = ''; } else cur += c;
  }
  cells.push(cur); return cells;
}
const rows = readFileSync(file, 'utf8').split('\n').filter(Boolean).slice(1).map(parseLine)
  .map(([ts, probe, status, ok, ms, error]) => ({ ts, t: Date.parse(ts), probe, status: Number(status), ok: ok === 'true', ms: Number(ms), error }))
  .filter(r => r.t >= since);
const pct = (v, p) => { if (!v.length) return null; const s = [...v].sort((a, b) => a - b); return s[Math.max(0, Math.ceil(p * s.length) - 1)]; };

const out = { trace: file.split('/').pop(), lignes: rows.length, debut: rows[0]?.ts ?? null, fin: rows.at(-1)?.ts ?? null, sondes: {} };
for (const name of [...new Set(rows.map(r => r.probe))]) {
  const rs = rows.filter(r => r.probe === name);
  const okMs = rs.filter(r => r.ok).map(r => r.ms);
  const windows = []; let open = null;
  for (const r of rs) {
    if (!r.ok && !open) open = { debut: r.ts, t0: r.t, echecs: 0, codes: {} };
    if (!r.ok) { open.echecs++; const k = r.status ? String(r.status) : (r.error || 'transport'); open.codes[k] = (open.codes[k] || 0) + 1; }
    if (r.ok && open) { windows.push({ debut: open.debut, premier_succes_suivant: r.ts, duree_ms: r.t - open.t0, echecs: open.echecs, codes: open.codes }); open = null; }
  }
  if (open) windows.push({ debut: open.debut, premier_succes_suivant: null, duree_ms: null, echecs: open.echecs, codes: open.codes, note: 'non résorbé à la fin de la trace' });
  out.sondes[name] = {
    total: rs.length, ok: okMs.length, echecs: rs.length - okMs.length,
    premier_succes: rs.find(r => r.ok)?.ts ?? null,
    latence_ok_ms: { p50: pct(okMs, 0.5), p95: pct(okMs, 0.95), max: okMs.length ? Math.max(...okMs) : null },
    fenetres_indisponibilite: windows,
    echecs_detail: rs.filter(r => !r.ok).slice(0, maxFailures).map(r => ({ ts: r.ts, status: r.status, error: r.error, ms: r.ms }))
  };
}
console.log(JSON.stringify(out, null, 2));
