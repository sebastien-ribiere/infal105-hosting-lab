// Relais TCP minimal (Node 22, aucune dépendance) : plusieurs couples ÉCOUTE=CIBLE.
//   node relais.mjs 0.0.0.0:28105=127.0.0.1:18105 127.0.0.1:5105=10.0.0.2:5000
// Sert au moteur isolé de qualification (qualification/lot-a/moteur-isole.sh) : il tourne DANS le
// dind (réseau de l'hôte du dind) pour rendre joignables les ports de recette publiés sur le
// loopback du dind, et le registre de labo sous son adresse du verrou (127.0.0.1:5105).
// Aucun état ; arrêt immédiat sur SIGTERM.
import net from 'node:net';

const split = (v) => { const i = v.lastIndexOf(':'); return [v.slice(0, i), Number(v.slice(i + 1))]; };
const pairs = process.argv.slice(2).map((a) => a.split('='));
if (!pairs.length || pairs.some((p) => p.length !== 2)) { console.error('usage : relais.mjs ECOUTE=CIBLE...'); process.exit(2); }
for (const [on, to] of pairs) {
  const [onHost, onPort] = split(on), [toHost, toPort] = split(to);
  net.createServer((client) => {
    const upstream = net.connect(toPort, toHost);
    const close = () => { client.destroy(); upstream.destroy(); };
    client.on('error', close); upstream.on('error', close);
    client.pipe(upstream).pipe(client);
  }).on('error', (e) => { console.error(`relais ${on} : ${e.message}`); process.exit(1); })
    .listen(onPort, onHost, () => console.log(`relais ${on} -> ${to}`));
}
for (const s of ['SIGTERM', 'SIGINT']) process.once(s, () => process.exit(0));
