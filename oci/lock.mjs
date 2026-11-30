#!/usr/bin/env node
// Lecture du verrou guildops.lock.json (source unique des références du kit).
// Usage :
//   node oci/lock.mjs env [--repo REGISTRE/DEPOT]   -> variables KEY=VALUE pour --env-file ou eval
//   node oci/lock.mjs check-checkout DOSSIER       -> vérifie que DOSSIER est au SHA épinglé et propre
// Aucune dépendance ; aucune écriture.
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const lock = JSON.parse(readFileSync(path.join(root, 'guildops.lock.json'), 'utf8'));
const [cmd, ...args] = process.argv.slice(2);
const opt = (name) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : undefined; };
const pinned = (b) => `${b.tag}@${b.index_digest}`;

if (cmd === 'env') {
  const repo = opt('--repo') || lock.application.lab_registry_repository;
  const out = {
    GUILDOPS_REPOSITORY: lock.repository,
    GUILDOPS_COMMIT: lock.commit,
    NODE_IMAGE: pinned(lock.base_images.node),
    POSTGRES_IMAGE: pinned(lock.base_images.postgres),
    CADDY_IMAGE: pinned(lock.base_images.caddy),
    BUILDKIT_IMAGE: pinned(lock.build_tooling.buildkit),
    REGISTRY_IMAGE: pinned(lock.build_tooling.registry),
    GUILDOPS_IMAGE_REPO: repo,
  };
  for (const [rev, r] of Object.entries(lock.application.revisions || {})) {
    const d = r.manifest_digest_linux_amd64;
    if (d) out[`GUILDOPS_IMAGE_${rev.toUpperCase()}`] = `${repo}@${d}`;
  }
  const exp = args.includes('--export') ? 'export ' : '';
  for (const [k, v] of Object.entries(out)) process.stdout.write(`${exp}${k}=${v}\n`);
} else if (cmd === 'check-checkout') {
  const dir = args[0];
  if (!dir) { console.error('usage: lock.mjs check-checkout DOSSIER'); process.exit(2); }
  const git = (...a) => execFileSync('git', ['-C', dir, ...a], { encoding: 'utf8' }).trim();
  const head = git('rev-parse', 'HEAD');
  const dirty = git('status', '--porcelain');
  const lockBlob = git('rev-parse', 'HEAD:package-lock.json');
  let ok = true;
  const report = (label, good, detail) => { console.log(`${good ? 'OK ' : 'KO '} ${label}: ${detail}`); ok &&= good; };
  report('commit', head === lock.commit, head);
  report('arbre propre', dirty === '', dirty === '' ? 'aucune modification suivie ou non suivie' : dirty.split('\n').length + ' entrée(s)');
  report('package-lock.json', lockBlob === lock.package_lock_blob, lockBlob);
  process.exit(ok ? 0 : 1);
} else {
  console.error('usage: lock.mjs env [--repo R] [--export] | check-checkout DOSSIER');
  process.exit(2);
}
