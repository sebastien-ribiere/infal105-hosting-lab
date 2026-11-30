// Relais TCP minimal (Node 22, aucune dépendance) pour ouvrir le jeu dans un navigateur
// SANS publier le service Swarm : l'ingress écouterait sur toutes les interfaces du nœud.
// Le relais tourne dans un conteneur attaché au réseau overlay « front » et c'est Docker
// (publication classique, hors Swarm) qui le lie au loopback de l'hôte :
//
//   docker run -d --name guildops-acces --network guildops_front -p 127.0.0.1:8080:8080 \
//     -v "$PWD/deploy/swarm/relais-loopback.mjs:/relais.mjs:ro" "$GUILDOPS_IMAGE_A" node /relais.mjs
//
// La cible « app:8080 » est l'adresse virtuelle (VIP) du service : Swarm répartit les
// connexions TCP entre les tâches saines. Une connexion keep-alive du navigateur reste sur
// la même tâche ; ce relais n'ajoute aucune affinité de session.
// Variables : RELAIS_CIBLE (défaut app:8080), RELAIS_ECOUTE (défaut 0.0.0.0:8080).
import net from 'node:net';

const split = (v) => { const i = v.lastIndexOf(':'); return [v.slice(0, i), Number(v.slice(i + 1))]; };
const [toHost, toPort] = split(process.env.RELAIS_CIBLE || 'app:8080');
const [onHost, onPort] = split(process.env.RELAIS_ECOUTE || '0.0.0.0:8080');

const server = net.createServer((client) => {
  const upstream = net.connect(toPort, toHost);
  const close = () => { client.destroy(); upstream.destroy(); };
  client.on('error', close); upstream.on('error', close);
  client.pipe(upstream).pipe(client);
});
server.listen(onPort, onHost, () => console.log(`relais ${onHost}:${onPort} -> ${toHost}:${toPort}`));
// Aucun état à préserver : arrêt immédiat (node en PID 1 ignorerait sinon SIGTERM).
for (const s of ['SIGTERM', 'SIGINT']) process.once(s, () => process.exit(0));
