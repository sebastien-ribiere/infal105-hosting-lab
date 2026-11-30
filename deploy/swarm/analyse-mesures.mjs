#!/usr/bin/env node
// Analyse des mesures du TP03 (Node 22, aucune dépendance). N'invente rien : lit les fichiers
// produits par les scripts du jeu (scripts/probe.mjs, scripts/load.mjs) et le /metrics des tâches.
//
//   node analyse-mesures.mjs sonde SONDE.csv [EVENEMENTS.tsv]
//       CSV de probe.mjs découpé en phases par un journal d'événements « horodatage ISO<TAB>libellé »
//       (chaque événement ouvre une phase). Par phase et par sonde : nombre, erreurs, types d'erreur,
//       latences des succès (p50/p95/max) et plus longue série d'échecs consécutifs (fenêtre).
//   node analyse-mesures.mjs charge SYNTHESE.json [...]
//       Tableau des synthèses JSON de load.mjs (les répliques sont lues dans le nom : …-rN-…) et
//       médianes par nombre de répliques. Le script de charge peut sortir en 0 malgré un échec
//       métier : on lit errors et failed_journeys.
//   node analyse-mesures.mjs metriques IP [...]
//       Total des requêtes /api/* servies par chaque tâche (compteur par processus de /metrics).
//       À exécuter DANS le réseau overlay (conteneur client), avant et après une charge.
import { readFileSync } from 'node:fs';

const [cmd, ...args] = process.argv.slice(2);
const pct = (a, p) => { if (!a.length) return null; const s = [...a].sort((x, y) => x - y); return s[Math.max(0, Math.ceil(p * s.length) - 1)]; };
const r2 = (n) => n === null || n === undefined ? null : Math.round(n * 100) / 100;
const median = (a) => r2(pct(a, 0.5));

if (cmd === 'sonde') {
  const [csvPath, eventsPath] = args;
  const lines = readFileSync(csvPath, 'utf8').trim().split('\n');
  const header = lines.shift().split(',');
  const col = Object.fromEntries(header.map((h, i) => [h, i]));
  const rows = lines.map((l) => l.split(',')).map((c) => ({ ts: c[col.ts], t: Date.parse(c[col.ts]), probe: c[col.probe], status: c[col.status], ok: c[col.ok] === 'true', ms: Number(c[col.latency_ms]), error: c.slice(col.error).join(',') }));
  const events = eventsPath ? readFileSync(eventsPath, 'utf8').trim().split('\n').filter(Boolean).map((l) => { const [ts, label] = l.split('\t'); return { ts, t: Date.parse(ts), label }; }) : [];
  const bounds = [{ label: 'avant-premier-evenement', t: -Infinity }, ...events];
  const phases = bounds.map((b, i) => ({ label: b.label, from: b.ts ?? null, to: bounds[i + 1]?.ts ?? null, t0: b.t, t1: bounds[i + 1]?.t ?? Infinity }));
  const describe = (sel) => {
    const out = {};
    for (const probe of [...new Set(sel.map((r) => r.probe))]) {
      const s = sel.filter((r) => r.probe === probe);
      const okMs = s.filter((r) => r.ok).map((r) => r.ms);
      const kinds = {};
      let run = 0, worst = { n: 0, from: null, to: null }, cur = null;
      for (const r of s) {
        if (!r.ok) { kinds[r.error || 'HTTP ' + r.status] = (kinds[r.error || 'HTTP ' + r.status] || 0) + 1; run++; cur ??= r.ts; if (run > worst.n) worst = { n: run, from: cur, to: r.ts }; }
        else { run = 0; cur = null; }
      }
      out[probe] = { n: s.length, erreurs: s.length - okMs.length, types: kinds, p50_ms: r2(pct(okMs, 0.5)), p95_ms: r2(pct(okMs, 0.95)), max_ms: r2(okMs.length ? Math.max(...okMs) : null), plus_longue_serie_echecs: worst };
    }
    return out;
  };
  const result = {
    fichier: csvPath, premiere_mesure: rows[0]?.ts ?? null, derniere_mesure: rows.at(-1)?.ts ?? null,
    premier_succes_game: rows.find((r) => r.probe === 'game' && r.ok)?.ts ?? null,
    evenements: events.map(({ ts, label }) => ({ ts, label })),
    global: describe(rows),
    phases: phases.map((p) => { const sel = rows.filter((r) => r.t >= p.t0 && r.t < p.t1); return { phase: p.label, de: p.from, a: p.to, mesures: sel.length, sondes: describe(sel) }; }).filter((p) => p.mesures),
    erreurs: rows.filter((r) => !r.ok).slice(0, 200).map(({ ts, probe, status, error, ms }) => ({ ts, probe, status, error, ms })),
  };
  console.log(JSON.stringify(result, null, 2));
} else if (cmd === 'charge') {
  const runs = args.map((f) => {
    const j = JSON.parse(readFileSync(f, 'utf8'));
    const replicas = Number(/-r(\d+)-/.exec(f)?.[1] ?? NaN);
    return { fichier: f.split('/').pop(), repliques: replicas, debut: j.started_at, requetes: j.requests, erreurs: j.errors, parcours_en_echec: j.failed_journeys, debit_req_s: j.throughput_req_s, p50_ms: j.overall.p50_ms, p95_ms: j.overall.p95_ms, p99_ms: j.overall.p99_ms, max_ms: j.overall.max_ms, types_erreur: j.error_kinds };
  });
  const groups = {};
  for (const r of runs) (groups[r.repliques] ??= []).push(r);
  const synthese = Object.fromEntries(Object.entries(groups).map(([k, g]) => [k + ' réplique(s)', {
    executions: g.length, requetes: g.reduce((a, r) => a + r.requetes, 0), erreurs: g.reduce((a, r) => a + r.erreurs, 0), parcours_en_echec: g.reduce((a, r) => a + r.parcours_en_echec, 0),
    debit_median_req_s: median(g.map((r) => r.debit_req_s)), debit_min_max: [Math.min(...g.map((r) => r.debit_req_s)), Math.max(...g.map((r) => r.debit_req_s))],
    p50_median_ms: median(g.map((r) => r.p50_ms)), p95_median_ms: median(g.map((r) => r.p95_ms)), p99_median_ms: median(g.map((r) => r.p99_ms)), max_ms: Math.max(...g.map((r) => r.max_ms)),
  }]));
  console.log(JSON.stringify({ executions: runs, synthese }, null, 2));
} else if (cmd === 'metriques') {
  for (const ip of args) {
    try {
      const text = await (await fetch(`http://${ip}:8080/metrics`, { signal: AbortSignal.timeout(3000) })).text();
      let api = 0;
      for (const l of text.split('\n')) if (l.startsWith('guildops_http_requests_total{') && l.includes('route="/api/')) api += Number(l.split(' ').pop());
      const started = /guildops_process_start_time_seconds ([\d.]+)/.exec(text)?.[1];
      console.log(JSON.stringify({ ip, requetes_api: api, demarrage_processus: started ? new Date(Number(started) * 1000).toISOString() : null }));
    } catch (e) { console.log(JSON.stringify({ ip, erreur: e.cause?.code || e.name })); }
  }
} else {
  console.error('usage : analyse-mesures.mjs sonde CSV [EVENEMENTS] | charge JSON... | metriques IP...');
  process.exit(2);
}
