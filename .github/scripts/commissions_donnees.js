// Genere CorpUI_HV/Encheres/CommissionsDonnees.lua : les commissions d artisan
// de Forever (quetes journalieres de reputation des intendances, Autorite
// commerciale d Azeroth / Intendance de Durotar), tirees de la base
// d AllTheThings pour Forever (licence MIT) et verifiees sur les tables du jeu.
//
// Les fichiers d AllTheThings sont LUS, jamais executes : releve par motifs
// des appels q(<quete>, { ... }) et de leurs champs (qs, cr, coord, cost, races).
// Nom anglais du client : le commentaire de cr (« cr = 8305, -- Kixxle <Potions & Herbs> »),
// seule source (la table Creature du jeu n a que les mascottes) ; le jeu donne le nom
// localise des PNJ deja vus (Commissions.lua).
//
// Usage (Git Bash, depuis le depot) :
//   mkdir -p /tmp/comm && cd /tmp/comm
//   gh api "repos/ATTWoWAddon/AllTheThings/contents/.contrib/.db/forever/expansion%20features/craftsman's%20writs.lua?ref=master" \
//     -H "Accept: application/vnd.github.raw" > writs.lua
//   gh api "repos/ATTWoWAddon/AllTheThings/contents/.contrib/.db/forever/.config/constants/maps.lua?ref=master" \
//     -H "Accept: application/vnd.github.raw" > maps.lua
//   gh api "repos/ATTWoWAddon/AllTheThings/commits?path=.contrib/.db/forever/expansion%20features/craftsman's%20writs.lua&per_page=1" \
//     --jq '.[0].sha' > sha
//   B=1.60.1.71309; curl -s "https://wago.tools/db2/ItemSparse/csv?build=$B&locale=frFR" -o ItemSparse.csv
//   cd - && node .github/scripts/commissions_donnees.js /tmp/comm $B
const fs = require('fs');
const path = require('path');

const SRC = process.argv[2];
const BUILD = process.argv[3] || '?';
const OUT = path.join(__dirname, '..', '..', 'CorpUI_HV', 'Encheres', 'CommissionsDonnees.lua');

const writs = fs.readFileSync(path.join(SRC, 'writs.lua'), 'utf8');
const mapsSrc = fs.readFileSync(path.join(SRC, 'maps.lua'), 'utf8');
let sha = '?';
try { sha = fs.readFileSync(path.join(SRC, 'sha'), 'utf8').trim().slice(0, 12); } catch (e) { /* facultatif */ }

// cartes : NOM = numero ;
const MAPS = {};
for (const m of mapsSrc.matchAll(/^\s*([A-Z_]+)\s*=\s*(\d+)\s*;/gm)) MAPS[m[1]] = +m[2];

// metiers d AllTheThings -> numero de la competence du jeu
const PROF = { ALCHEMY: 171, BLACKSMITHING: 164, ENGINEERING: 202, LEATHERWORKING: 165, TAILORING: 197,
               ENCHANTING: 333, COOKING: 185, FIRST_AID: 129 };
const TIER = { Journeyman: 1, Expert: 2, Artisan: 3 };

// metier de chaque position du fichier (le dernier prof(...) vu avant)
const profAt = [];
for (const m of writs.matchAll(/prof\(([A-Z_]+),/g)) profAt.push([m.index, m[1]]);
function profOf(pos) {
  let p = null;
  for (const [i, name] of profAt) if (i < pos) p = name;
  return p;
}

const rows = [];
const re = /q\((\d+),\s*\{\s*--\s*Craftsman's Writ: (.*?) \[(\w+)\]([\s\S]*?)\n\t+\}\),/g;
for (const m of writs.matchAll(re)) {
  const quest = +m[1], label = m[2], tier = TIER[m[3]], body = m[4];
  if (!tier) throw new Error('niveau inconnu : ' + m[3] + ' (quete ' + quest + ')');
  const qs = /qs\s*=\s*(\d+)/.exec(body);
  const cost = /cost\s*=\s*\{\s*\{\s*"i",\s*(\d+),\s*(\d+)\s*\}\s*\}/.exec(body);
  if (!qs || !cost) throw new Error('quete ' + quest + ' : commission ou objet introuvable');
  if (/cost\s*=\s*\{\s*\{[^}]*\}\s*,\s*\{/.test(body)) throw new Error('quete ' + quest + ' : plusieurs objets demandes');
  const cr = /\bcr\s*=\s*(\d+)/.exec(body);
  const crName = /\bcr\s*=\s*\d+\s*,[ \t]*--[ \t]*([^\r\n<]*?)[ \t]*(?:<([^>\r\n]*)>)?[ \t]*\r?$/m.exec(body);
  const coord = /coord\s*=\s*\{\s*([\d.]+),\s*([\d.]+),\s*MAP\.([A-Z_]+)\s*\}/.exec(body);
  const races = /races\s*=\s*([A-Z_]+)/.exec(body);
  let side = '';
  if (races) {
    if (races[1] === 'HORDE_ONLY') side = 'H';
    else if (races[1] === 'ALLIANCE_ONLY') side = 'A';
    else throw new Error('quete ' + quest + ' : races ' + races[1]);
  }
  let map = 0, x = '', y = '';
  if (coord) {
    map = MAPS[coord[3]];
    if (!map) throw new Error('carte inconnue : ' + coord[3]);
    x = coord[1]; y = coord[2];
  }
  const prof = profOf(m.index);
  if (!PROF[prof]) throw new Error('metier inconnu : ' + prof + ' (quete ' + quest + ')');
  rows.push({ writ: +qs[1], quest, tier, item: +cost[1], qty: +cost[2], side, skill: PROF[prof],
              map, x, y, npc: cr ? +cr[1] : 0, label,
              npcName: crName ? crName[1].trim() : '', npcTitle: crName && crName[2] ? crName[2].trim() : '' });
}
if (rows.length < 100) throw new Error('trop peu de commissions lues : ' + rows.length);

// commissions scellees : contenu de chaque niveau (i(262888, { ... }))
const SEALED = { 262888: 1, 262889: 2, 262890: 3 };
const pools = {};
for (const [sid, tier] of Object.entries(SEALED)) {
  const m = new RegExp('i\\(' + sid + ',\\s*\\{([\\s\\S]*?)\\n\\t+\\}\\),').exec(writs);
  if (!m) throw new Error('commission scellee ' + sid + ' introuvable');
  pools[tier] = [...m[1].matchAll(/i\((\d+)\)/g)].map(x => +x[1]);
}
const byWrit = new Map(rows.map(r => [r.writ, r]));
for (const [tier, list] of Object.entries(pools)) {
  for (const w of list) {
    const r = byWrit.get(w);
    if (!r) throw new Error('commission ' + w + ' du niveau ' + tier + ' sans quete');
    if (r.tier !== +tier) throw new Error('commission ' + w + ' : niveau ' + r.tier + ' dans le paquet ' + tier);
  }
}

// verification sur les tables du jeu : la commission lance bien cette quete
const csv = path.join(SRC, 'ItemSparse.csv');
if (fs.existsSync(csv)) {
  const lines = fs.readFileSync(csv, 'utf8').split('\n');
  const H = lines[0].split(',');
  const iQ = H.indexOf('StartQuestID');
  // la colonne est apres les chaines (entre guillemets, avec virgules) : lecture complete
  const want = new Map(rows.map(r => [r.writ, r.quest]));
  let checked = 0;
  for (const l of lines.slice(1)) {
    const m = /^(\d+),/.exec(l);
    if (!m || !want.has(+m[1])) continue;
    const f = []; let field = '', q = false;
    for (let i = 0; i < l.length; i++) {
      const c = l[i];
      if (q) { if (c === '"') { if (l[i + 1] === '"') { field += '"'; i++; } else q = false; } else field += c; }
      else if (c === '"') q = true; else if (c === ',') { f.push(field); field = ''; } else field += c;
    }
    f.push(field);
    if (+f[iQ] !== want.get(+m[1])) throw new Error('commission ' + m[1] + ' : quete ' + f[iQ] + ' dans le jeu, ' + want.get(+m[1]) + ' chez ATT');
    checked++;
  }
  if (checked !== rows.length) throw new Error('commissions absentes des tables du jeu : ' + (rows.length - checked));
  console.log('verifie sur les tables du jeu :', checked);
}

rows.sort((a, b) => a.writ - b.writ);

// clients : nom (et titre) anglais, un par PNJ ; le meme PNJ doit avoir le meme nom partout
const npcs = new Map();
for (const r of rows) {
  if (!r.npc) continue;
  if (!r.npcName) throw new Error('quete ' + r.quest + ' : client ' + r.npc + ' sans nom');
  const prev = npcs.get(r.npc);
  if (prev && (prev.name !== r.npcName || prev.title !== r.npcTitle)) {
    throw new Error('client ' + r.npc + ' : ' + prev.name + ' / ' + r.npcName);
  }
  npcs.set(r.npc, { name: r.npcName, title: r.npcTitle });
}
// chaine Lua entre guillemets (ASCII seulement, comme les commentaires d ATT)
function luaStr(v) {
  if (/[^\x20-\x7e]/.test(v)) throw new Error('nom hors ASCII : ' + v);
  return '"' + v.replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '"';
}
const count = { 1: 0, 2: 0, 3: 0 };
for (const r of rows) count[r.tier]++;
let out = `--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : commissions d artisan (fichier GENERE, ne pas editer)
    Genere par .github/scripts/commissions_donnees.js depuis la base
    d AllTheThings pour Forever (licence MIT, ${sha}), verifiee sur les
    tables du jeu (${BUILD}).
    commission : "quete,niveau,objet,nombre,camp,metier,carte,x,y,client"
      niveau : 1 compagnon, 2 expert, 3 artisan ; camp : H (Horde), A
      (Alliance), vide (les deux) ; carte = uiMapID, client = PNJ
    npcs : client -> { nom anglais, titre anglais (facultatif) } ; nom
      localise : lu en jeu (PNJ deja vus), Commissions.lua
    sealed : commission scellee -> niveau (ouverte : une commission au hasard)
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)

ns.WritData = {
    source = "AllTheThings ${sha}, ${BUILD}",
    sealed = { [262888] = 1, [262889] = 2, [262890] = 3 },
    writs = {
`;
for (const r of rows) {
  out += `        [${r.writ}] = "${r.quest},${r.tier},${r.item},${r.qty},${r.side},${r.skill},${r.map || ''},${r.x},${r.y},${r.npc || ''}",   -- ${r.label}\n`;
}
out += `    },
    npcs = {
`;
for (const id of [...npcs.keys()].sort((a, b) => a - b)) {
  const n = npcs.get(id);
  out += `        [${id}] = { ${luaStr(n.name)}${n.title ? ', ' + luaStr(n.title) : ''} },\n`;
}
out += `    },
}
`;
fs.writeFileSync(OUT, out);
console.log('clients :', npcs.size);
console.log('commissions :', rows.length, '(compagnon', count[1] + ', expert', count[2] + ', artisan', count[3] + ')');
console.log('ecrit :', OUT);
