#!/usr/bin/env node
// Lecture du verrou guildops.lock.json (source unique des références du kit).
// Usage :
//   node oci/lock.mjs env [--repo REGISTRE/DEPOT] [--export]
//       -> variables KEY=VALUE (fichier --env-file) ou « export KEY='VALUE' » (--export, pour eval/source)
//   node oci/lock.mjs check-checkout DOSSIER
//       -> vérifie que DOSSIER est au SHA épinglé, propre, avec le package-lock.json attendu
//   node oci/lock.mjs check-ref REF [--repo R]
//       -> code 0 si REF est exactement une référence applicative du verrou (dépôt retenu + digest)
// Aucune dépendance ; aucune écriture.
//
// Fail-closed : le schéma du verrou et chaque valeur émise sont validés strictement AVANT toute
// sortie. Une valeur qui ne respecte pas sa grammaire (référence OCI, digest, SHA) arrête tout :
// aucune valeur brute n'est donc jamais évaluée par un shell.
//
// Dépôt applicatif retenu (ordre de priorité) :
//   1. --repo explicite (grammaire OCI stricte ; le contenu reste imposé par le digest du verrou) ;
//   2. application.approved_registry du verrou, quand le formateur l'a décidé ;
//   3. application.lab_registry_repository (registre de labo).
// GUILDOPS_IMAGE_SOURCE indique lequel a été retenu (override | approved | lab).
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const die = (msg, code = 1) => { console.error('KO verrou : ' + msg); process.exit(code); };

// Grammaires (sous-ensemble strict de la spécification de distribution OCI).
const RE = {
  digest: /^sha256:[a-f0-9]{64}$/,
  sha1: /^[a-f0-9]{40}$/,
  // [hôte[:port]/]chemin, minuscules ; l'hôte peut contenir des points et des tirets.
  repo: /^(?:[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?(?::[0-9]{1,5})?\/)?[a-z0-9]+(?:(?:[._]|__|-+)[a-z0-9]+)*(?:\/[a-z0-9]+(?:(?:[._]|__|-+)[a-z0-9]+)*)*$/,
  tag: /^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$/,
  rev: /^[a-z]$/,
};
const isRepo = (v) => typeof v === 'string' && v.length <= 255 && RE.repo.test(v);
function tagged(v, where) { // « dépôt:tag » sans digest
  if (typeof v !== 'string') die(`${where} absent`);
  const i = v.lastIndexOf(':');
  if (i <= 0 || v.slice(i + 1).includes('/') || !isRepo(v.slice(0, i)) || !RE.tag.test(v.slice(i + 1))) die(`${where} invalide : ${JSON.stringify(v)}`);
  return v;
}
function need(re, v, where) { if (typeof v !== 'string' || !re.test(v)) die(`${where} invalide : ${JSON.stringify(v)}`); return v; }

let lock;
try { lock = JSON.parse(readFileSync(path.join(root, 'guildops.lock.json'), 'utf8')); }
catch (e) { die('guildops.lock.json illisible (' + e.message + ')'); }
if (lock.schema !== 2) die(`schéma ${lock.schema} non pris en charge (attendu 2)`);
need(RE.sha1, lock.commit, 'commit');
need(RE.sha1, lock.package_lock_blob, 'package_lock_blob');
if (typeof lock.repository !== 'string' || !/^https:\/\/[A-Za-z0-9./_-]+\.git$/.test(lock.repository)) die('repository invalide');
const pinned = (b, where) => {
  if (!b || typeof b !== 'object') die(`${where} absent`);
  return `${tagged(b.tag, where + '.tag')}@${need(RE.digest, b.index_digest, where + '.index_digest')}`;
};
const app = lock.application;
if (!app || typeof app !== 'object' || !app.revisions || typeof app.revisions !== 'object') die('application.revisions absent');
for (const [rev, r] of Object.entries(app.revisions)) {
  need(RE.rev, rev, 'nom de révision');
  for (const k of ['index_digest', 'manifest_digest_linux_amd64', 'config_digest']) need(RE.digest, r?.[k], `application.revisions.${rev}.${k}`);
}
if (app.approved_registry !== null && !isRepo(app.approved_registry)) die('application.approved_registry invalide');
if (!isRepo(app.lab_registry_repository)) die('application.lab_registry_repository invalide');
// Outils optionnels (dind, nœud kind...) : validés s'ils sont présents, émis par les lots qui les ajoutent.
for (const [k, b] of Object.entries(lock.build_tooling || {})) pinned(b, `build_tooling.${k}`);

const [cmd, ...args] = process.argv.slice(2);
function opt(name) {
  const i = args.indexOf(name);
  if (i < 0) return undefined;
  if (i + 1 >= args.length || args[i + 1].startsWith('--')) die(`${name} sans valeur`, 2);
  return args[i + 1];
}
function chooseRepo() {
  const r = opt('--repo');
  if (r !== undefined) { if (!isRepo(r)) die(`--repo invalide : ${JSON.stringify(r)}`, 2); return [r, 'override']; }
  if (app.approved_registry) return [app.approved_registry, 'approved'];
  return [app.lab_registry_repository, 'lab'];
}
function appRefs(repo) {
  const out = {};
  for (const [rev, r] of Object.entries(app.revisions)) out[`GUILDOPS_IMAGE_${rev.toUpperCase()}`] = `${repo}@${r.manifest_digest_linux_amd64}`;
  return out;
}

if (cmd === 'env') {
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--repo') i++;
    else if (args[i] !== '--export') die(`argument inconnu ${JSON.stringify(args[i])}`, 2);
  }
  const [repo, source] = chooseRepo();
  const out = {
    GUILDOPS_REPOSITORY: lock.repository,
    GUILDOPS_COMMIT: lock.commit,
    NODE_IMAGE: pinned(lock.base_images?.node, 'base_images.node'),
    POSTGRES_IMAGE: pinned(lock.base_images?.postgres, 'base_images.postgres'),
    CADDY_IMAGE: pinned(lock.base_images?.caddy, 'base_images.caddy'),
    BUILDKIT_IMAGE: pinned(lock.build_tooling?.buildkit, 'build_tooling.buildkit'),
    REGISTRY_IMAGE: pinned(lock.build_tooling?.registry, 'build_tooling.registry'),
    KIND_NODE_IMAGE: pinned(lock.build_tooling?.kind_node, 'build_tooling.kind_node'),
    GUILDOPS_IMAGE_REPO: repo,
    GUILDOPS_IMAGE_SOURCE: source,
    ...appRefs(repo),
  };
  // Défense en profondeur : aucune valeur ne contient de caractère interprétable par un shell.
  for (const [k, v] of Object.entries(out)) if (!/^[A-Za-z0-9@:/._+-]+$/.test(v)) die(`valeur non sûre pour ${k}`);
  const exp = args.includes('--export');
  process.stdout.write(Object.entries(out).map(([k, v]) => (exp ? `export ${k}='${v}'\n` : `${k}=${v}\n`)).join(''));
} else if (cmd === 'check-ref') {
  // Une recette « du verrou » n'accepte qu'une référence applicative du verrou, au dépôt retenu.
  const ref = args[0];
  if (!ref || ref.startsWith('--')) die('usage: lock.mjs check-ref REF [--repo R]', 2);
  const [repo] = chooseRepo();
  const ok = Object.values(appRefs(repo)).includes(ref);
  console.log(`${ok ? 'OK ' : 'KO '} référence applicative ${ref} ${ok ? '= verrou' : '∉ verrou (' + repo + '@<digest de manifeste du verrou>)'}`);
  process.exit(ok ? 0 : 1);
} else if (cmd === 'check-checkout') {
  const dir = args[0];
  if (!dir) die('usage: lock.mjs check-checkout DOSSIER', 2);
  const git = (...a) => execFileSync('git', ['-C', dir, ...a], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
  let ok = true;
  const report = (label, good, detail) => { console.log(`${good ? 'OK ' : 'KO '} ${label}: ${detail}`); ok &&= good; };
  const tryGit = (label, ...a) => { try { return git(...a); } catch (e) { report(label, false, 'git en échec : ' + String(e.stderr || e.message).trim().split('\n')[0]); return null; } };
  const head = tryGit('commit', 'rev-parse', '--verify', 'HEAD^{commit}');
  if (head !== null) report('commit', head === lock.commit, `${head} (attendu ${lock.commit})`);
  const dirty = tryGit('arbre propre', 'status', '--porcelain', '--untracked-files=all');
  if (dirty !== null) report('arbre propre', dirty === '', dirty === '' ? 'aucune modification suivie ou non suivie' : dirty.split('\n').length + ' entrée(s)');
  const lockBlob = tryGit('package-lock.json', 'rev-parse', '--verify', 'HEAD:package-lock.json');
  if (lockBlob !== null) report('package-lock.json', lockBlob === lock.package_lock_blob, `${lockBlob} (attendu ${lock.package_lock_blob})`);
  process.exit(ok ? 0 : 1);
} else {
  die('usage: lock.mjs env [--repo R] [--export] | check-ref REF [--repo R] | check-checkout DOSSIER', 2);
}
