<div align="center">

<img src=".github/logo.png" alt="Logo CorpUI" width="128">

# CorpUI

**Une interface complète et modulaire pour WoWForever.**

Cadres, barres d'action, chat, sacs, hôtel des ventes, outils de groupe et de raid : tout se règle dans une seule fenêtre, `/corp`.

![WoWForever](https://img.shields.io/badge/WoWForever-d65cff?style=for-the-badge)
![Interface](https://img.shields.io/badge/Interface-16001-ffd100?style=for-the-badge)
![Langues](https://img.shields.io/badge/Langues-10-5b8def?style=for-the-badge)
[![Version](https://img.shields.io/github/v/release/Cerynna/CorpUI?style=for-the-badge&label=Version&color=3fb950)](https://github.com/Cerynna/CorpUI/releases/latest)

[Modules](#ce-quil-contient) · [Installation](#installation) · [Commandes](#commandes) · [Apparence](#apparence) · [Pensé pour WoWForever](#pensé-pour-wowforever) · [Crédits](#crédits)

</div>

---

## Présentation

CorpUI remplace l'interface du jeu par un ensemble de modules cohérents, du cadre du joueur jusqu'à l'hôtel des ventes. Chaque module s'active ou se coupe à part, se règle dans la même fenêtre et suit le profil du personnage.

- **Une seule fenêtre de réglages** : une colonne de pages (Interface, Groupe et raid, Social, Outils), une recherche dans toutes les options, un aperçu en direct des cadres pendant qu'on les règle.
- **Une apparence plate et sobre** : fonds neutres, liserés fins, accent à la couleur de la classe, avec une disposition d'écran prête à l'emploi.
- **Profils** par personnage, copie et partage par texte.
- **10 langues** : français, anglais, allemand, espagnol, portugais, italien, russe, chinois simplifié et traditionnel, coréen.
- **Assistant d'installation** au premier lancement.

## Ce qu'il contient

### Interface

| Module | Ce qu'il fait | Commande |
| --- | --- | --- |
| **Cadres d'unité** | Joueur, cible, cible de la cible, focalisation, cible de la focalisation, familier, boss, arène ; barres de sort, auras, ressources, totems actifs du chaman, minuteur de coups blancs, icône de raid réglable, emblème JcJ (avec le compte à rebours quand il se coupe). Un seul éditeur pour tous les cadres. | `/corp cadres` |
| **Groupe et raid** | Cadres de groupe et de raid à nous : débuffs, dissipation, soins entrants, tes soins sur la durée (HoT, boucliers) avec leur temps restant, sorts suivis au choix (un sort précis par icône, placée au pixel : un HoT, le buff de tes soins, l'Âme affaiblie…), aggro, icône de raid, réglages pour les soigneurs. | `/corp groupe` |
| **Barres d'action** | Neuf barres, barre du familier, barre des totems, bouton de sortie de véhicule ; taille, espacement, fond, visibilité par condition, fondu au survol ou hors combat, raccourcis rapides façon ElvUI ; le bouton s'allume quand tu appuies sur sa touche et passe en rouge hors de portée (option). | `/corp barres` |
| **Menus** | Barre des postures et formes, micro-menu et barre des sacs, réglables comme les barres d'action. | `/corp menus` |
| **Barres de sort** | Barres d'incantation du joueur, de la cible et de la focalisation ; sort non interruptible, interruption prête. | `/corp incantations` |
| **Auras** | Buffs et débuffs du joueur et de la cible, filtres par listes. | `/corp auras` |
| **Expérience** | Barre d'XP : quêtes, repos, XP par heure, temps avant le niveau. | `/corp xp` |
| **Minicarte** | Minicarte carrée avec zone, coordonnées et heure ; icônes rangées dans une boîte. Points de vol sur la carte du monde : bleu pour l'Alliance, rouge pour la Horde, vert pour les deux factions. Icône de la plante, du minerai ou du coffre à la place du point jaune des recherches. Boutons des addons dans un tiroir à chevron, du côté du bord de l'écran. | `/corp minicarte` |
| **Barres d'infos** | Jusqu'à dix bandeaux : or, sacs, durabilité, FPS, latence, heure, coordonnées, amis, guilde. | `/corp infos` |
| **Suivi de quêtes** | Quêtes suivies et leurs objectifs, couleur de difficulté, infos et récompenses dans l'infobulle, membres du groupe qui ont la quête et leur progression (partagée entre CorpUI), menu au clic droit. | `/corp quetes` |
| **Plaques de nom** | Plaques des unités : sort en cours, tes débuffs, points de combo, cible actuelle, icône de raid. | `/corp plaques` |
| **Infobulles** | Infobulles au style CorpUI, prix de l'hôtel des ventes, objets possédés par tes personnages et ID de l'objet. | `/corp infobulles` |
| **Chat** | Fenêtres de discussion au style CorpUI : onglets détachés, colonne d'icônes, champ de saisie encadré, onglets par défaut, historique, copie du texte et des liens. | `/corp chat` |
| **Compteur** | Fenêtres façon Details : dégâts, soins, absorptions, interruptions, dissipations, morts, détail par sort et par rang de chaque joueur, même en combat, et la menace du groupe sur ta cible avec alerte avant l'aggro. | `/corp compteur` |
| **Sacs** | Tous les sacs en un seul, recherche et tri ; banque ; icône de l'ensemble d'équipement sur les objets qui en font partie, et ces objets à part, un bloc par ensemble à cacher ou montrer d'un clic sur son titre (sacs et banque). En combat aussi : déplacer les sacs, cacher ou montrer un ensemble, la rangée des sacs ou le trousseau. Maj + clic pour partager une pile ; Ctrl + clic gauche pour verrouiller un objet (cadenas : jamais vendu chez le marchand ni à l'HV) ; Ctrl + clic droit pour l'essayer ; double clic pour copier l'ID d'un objet (aussi dans AtlasLoot). | `/corp sacs` |
| **Butin** | Fenêtre de butin et jets de groupe (Besoin, Cupidité, Passer), avec sous chaque jet le choix et le jet de chacun dans le groupe, jusqu'au gagnant. | `/corp butin` |
| **Éclats du butin** | Les objets de quête scintillent toujours ; herbes et filons scintillent à l'approche (plus vifs à portée, gris si la récolte est impossible). | `/corp eclats` |
| **Marchand** | Réparation et vente des objets gris automatiques (sauf les objets verrouillés dans les sacs), rachat des réactifs. | `/corp marchand` |
| **Habillage** | Les fenêtres de Blizzard au style CorpUI (fiche du personnage, grimoire, talents, journal, métiers, hôtel des ventes, courrier…), déplaçables. | `/corp habillage` |

### Groupe et raid

| Module | Ce qu'il fait | Commande |
| --- | --- | --- |
| **Buffs** | Buffs des paladins, prêtres, mages et druides : qui manque quoi, répartition par groupe, résurrections. | `/corp buffs` |
| **Dissipation** | Alerte de dissipation sur les cadres de groupe (couleur, son) et répartition des groupes du raid. | `/corp dissipation` |
| **Rappels** | Tes buffs personnels et enchantements d'arme manquants, un clic pour les lancer. | `/corp rappels` |
| **Recharges** | Suivi des temps de recharge du groupe et du raid, barre de recharges personnelle. | `/corp cd` |
| **Notes de raid** | Notes partagées avec le groupe façon MRT : éditeur, fenêtre de note, marqueurs. | `/corp note` |
| **Barre de raid** | Marqueurs de cible et au sol, appel, vérification des rôles, décompte de pull ; lance le journal de combat (format avancé, pour Warcraft Logs) en entrant en raid. | `/corp raid` |
| **Invitations** | Invite automatiquement les joueurs qui envoient un mot clé (`+1`). | `/corp inv` |
| **Sorts au clic** | Lancer un sort en cliquant sur un cadre CorpUI. | `/corp clics` |
| **Qui a CorpUI** | Les joueurs de ta guilde et de ton groupe qui utilisent CorpUI. Quand l'un d'eux a une version plus récente, une fenêtre te le dit, avec le lien de téléchargement à copier (`/corp qui test` pour la voir). | `/corp qui` |

### Social

| Module | Ce qu'il fait | Commande |
| --- | --- | --- |
| **Flood** | Tes messages enregistrés (pub, recrutement de guilde…), jusqu'à 20, chacun avec son canal (`/1` à `/10`, dire, crier, guilde) et sa faction. Toutes les X minutes en capitale, un bouton apparaît : un clic envoie l'un d'eux, tiré au hasard (clic droit : pas cette fois ; Maj + clic : un autre message). Rien ne part sans ton clic. Liste commune à tous tes personnages. | `/corp flood` |

### Outils

| Module | Ce qu'il fait | Commande |
| --- | --- | --- |
| **Persos** | Tous tes personnages : niveau, or, métiers, objets, raids verrouillés. | `/corp persos` |
| **Métiers** | File de fabrication et liste de courses façon Skillet, bénéfice par recette ; chance de montée et coût par point de compétence (onglet Montée) ; recettes rentables à fabriquer pour désenchanter, tous composants achetés (onglet Dez, « dez +X » en vert sur les lignes des recettes). | `/corp metiers` |
| **Désenchanteur** | Une icône pour désenchanter un par un les objets des sacs. | `/corp dez` |
| **Hôtel des ventes** | Scan, valeur marché et historique, aide à la vente, mes enchères, listes d'achats, bonnes affaires, façon TSM ; bons plans à désenchanter avec leurs chances de rembourser l'achat (le dez est un tirage, corrigé par tes propres désenchantements) ; crafts à revendre au marchand (composants achetés moins chers que ce que paie le marchand, liste d'achats en un clic) ; achat d'une marchandise même quand les prix bougent (« n'est plus disponible »). | `/corp hv` |
| **Comptabilité** | Ventes, achats, frais de l'hôtel des ventes, or de tous les personnages. | `/corp compta` |
| **Swap d'essences** | Essences d'enchantement : 3 inférieures = 1 supérieure. Quand l'écart de prix couvre la commission de 5 % et ta marge : quoi acheter, combien, et ce que ça rapporte ; suivi des achats, des ventes et du bénéfice, essences en vente. Onglet Essences du volet de l'HV. | `/corp essences` |
| **Commissions d'artisan** | La réputation des intendances (Administration commerciale d'Azeroth, Transports logistiques Durotar) au meilleur prix : chaque commission de ton camp avec ce qu'elle coûte (commission + objet demandé, à l'HV ou fabriqué par un de tes persos), sa réputation (compagnon 75, expert 125, artisan 200) et son coût pour 100 points ; journalières déjà rendues, commissions scellées au coût moyen, ce qu'il manque pour le niveau suivant, point sur la carte chez le client, liste d'achats en un clic. Onglet Commissions du volet de l'HV. | `/corp hv` |
| **Talents** | Export et import des talents. | `/corp talents` |
| **Sorts à venir** | Les prochains sorts et le niveau pour les apprendre. | `/corp sorts` |
| **Profils** | Réglages par personnage, copie, partage. | `/corp profils` |
| **Erreurs Lua** | Capte les erreurs Lua et les actions bloquées, avec la pile d'appels et le contexte ; icône sur la minicarte avec le compteur. | `/corp erreurs` |

### Mini-jeux

| Module | Ce qu'il fait | Commande |
| --- | --- | --- |
| **Course du murloc** | Fais courir un murloc sur la plage et saute les obstacles. | `/corp murloc` |
| **Fusion des minerais** | Un 2048 de mineur : du cuivre jusqu'aux objets légendaires. | `/corp minerais` |
| **Éboulis** | Des blocs de minerai tombent dans un puits : tourne-les et place-les pour remplir des lignes entières (pièces suivantes, réserve, ombre d'arrivée, niveaux). | `/corp eboulis` |
| **L'établi du joaillier** | Échange deux gemmes voisines pour en aligner trois ou plus, ou former un carré de 2×2 ; gemmes taillées, filantes, éclatantes et diamants, combinaisons de gemmes spéciales, cascades fréquentes, bouquet final au dernier coup, 30 coups par partie ; classement de la guilde (record et semaine, une ligne par compte). | `/corp joaillier` |
| **Le siège** | Casse-briques : renvoie le boulet avec ton bouclier contre douze murailles (pierres renforcées, plaques de fer, bonus aux icônes de sorts du jeu). | `/corp siege` |
| **Les chats de l'auberge** | Casse-tête de placement : un chat par chambre de couleur, par ligne et par colonne, sans que deux chats se touchent ; grilles de 5×5 à 9×9 à solution unique, grille du jour commune à tous, 3 vies, indices. | `/corp chats` |
| **Podomètre** | Les kilomètres parcourus font gagner des boosters de cartes (zones, objets, montures, élites de zone, boss de donjon et de raid en 3D, trophées) à ranger dans un classeur (ouverts un par un, par 10 ou par 100) ; très rarement, le butin d'un monstre en cache un (un par jour au plus) ; les doublons donnent des éclats à jouer à la machine à sous pour gagner d'autres boosters ; classement de la semaine avec la guilde, une ligne par joueur (les rerolls comptent avec leur main). | `/corp podometre` |

Les mini-jeux peuvent s'ouvrir tout seuls pendant les trajets en griffon. La page Mini-jeux (`/corp jeux`) les réunit : le jeu à ouvrir en vol se choisit une fois en haut, puis une ligne par jeu avec son record et un bouton Jouer ; un clic sur la ligne déplie ses règles et ses réglages. On y choisit aussi le personnage principal du compte (le nom qui représente le joueur et ses rerolls dans les classements de guilde, podomètre compris) et le partage des records avec la guilde.

## Installation

1. Ouvre la [dernière version](https://github.com/Cerynna/CorpUI/releases/latest) (rubrique **Releases** du dépôt) et télécharge **CorpUI-X.Y.Z.zip**, pas « Source code ».
2. Décompresse-le dans `World of Warcraft\_forever_\Interface\AddOns\` : tu obtiens le dossier `CorpUI` (le noyau) et un dossier `CorpUI_Xxx` par module (`CorpUI_Cadres`, `CorpUI_Barres`…).
3. Lance le jeu, active CorpUI dans la liste des addons (les modules sont rangés dessous), puis tape `/corp`.

Chaque module est un addon : un module coupé (page **Modules** de `/corp`, ou liste des addons du jeu) n'est pas chargé du tout.

Mise à jour : supprime les anciens dossiers `CorpUI` et `CorpUI_Xxx`, puis décompresse la nouvelle version. Tes réglages sont gardés (ils sont dans `WTF`). `/corp qui` montre la version de CorpUI des joueurs de ta guilde et de ton groupe. Dès qu'un guildeux a une version plus récente que la tienne, CorpUI te prévient à la connexion par une fenêtre, jusqu'à ce que tu mettes à jour.

> [!NOTE]
> Version en cours de développement : bouton **Code** puis **Download ZIP** (ou `git clone`), puis copie les dossiers `CorpUI` et `CorpUI_*` dans `AddOns`. Pour développer, `.github\scripts\liens.ps1` (PowerShell) crée à la place des liens vers le dépôt.

> [!TIP]
> Les nouvelles images, polices et sons ne sont pris en compte qu'après un redémarrage complet du jeu ; un `/reload` suffit pour le reste.

## Commandes

| Commande | Effet |
| --- | --- |
| `/corp` | Ouvre ou ferme la fenêtre de réglages. |
| `/corp <module>` | Ouvre la page d'un module, par exemple `/corp barres` ou `/corp chat`. |
| `/corp barres kb` | Mode raccourcis rapides : survoler un bouton et appuyer sur une touche. |
| `/corp lang <code>` | Change la langue de CorpUI (`frFR`, `enUS`, `deDE`…). |
| `/corp minimap` | Affiche ou cache le bouton de la minicarte. |

`/corpui` et `/cui` sont des alias de `/corp`. Le bouton **Déverrouiller** de la page Général affiche les poignées pour déplacer les cadres et les barres ; un clic droit sur une poignée ouvre les réglages de ce cadre.

## Signaler un bug

1. Clique sur l'icône d'erreur de la minicarte (ou tape `/corp erreurs`).
2. Choisis l'erreur avec les flèches, puis clique sur **Copier** et fais Ctrl+C.
3. Colle le texte tel quel sur Discord : il est déjà mis en forme (2000 caractères au plus ; **Format : complet** pour tout avoir).

## Apparence

- Thème plat, liserés fins, fonds neutres ; la couleur d'accent se choisit dans **Général** (couleur de la classe par défaut).
- Police **Saira Semi Condensed** (repli sur la police du jeu en russe, chinois et coréen), au choix dans **Général**.
- Disposition prête à l'emploi au premier lancement ; **Profils › Réinitialiser** la remet.

## Pensé pour WoWForever

WoWForever protège beaucoup de données en combat (valeurs « secrètes ») et bloque le code des addons qui touche à l'interface de Blizzard. CorpUI est écrit en conséquence :

- aucun crochet ni remplacement de fonction de Blizzard, aucune variable globale qu'il lit ;
- les actions protégées passent par des boutons sécurisés et leurs extraits (lancer un sort, choisir un totem, ouvrir le journal de quêtes), donc elles fonctionnent aussi en combat ;
- les valeurs secrètes sont transmises telles quelles aux barres et aux textes, jamais comparées ni calculées ;
- les auras passent par le conteneur sécurisé de Blizzard (`CustomAuraContainerTemplate`).

## Publier une version

Depuis le dépôt, dans Git Bash : `.github/scripts/release.sh 1.2.0`. Le script met la version dans tous les `.toc` (noyau et modules), commite, pose le tag `v1.2.0` et pousse. GitHub construit alors `CorpUI-1.2.0.zip` (les dossiers `CorpUI` et `CorpUI_Xxx`, sans les fichiers de développement) et publie la release. Ses notes : le fichier `.github/notes/v1.2.0.md` s'il existe (rédigé, avec accents), sinon la liste des changements depuis la version précédente.

## Crédits

- **Polices** : [Saira](https://github.com/Omnibus-Type/Saira) et [Archivo Black](https://github.com/Omnibus-Type/ArchivoBlack) (Omnibus-Type), [Roboto](https://fonts.google.com/specimen/Roboto) (Google), toutes sous licence SIL Open Font License 1.1 (fichiers `OFL.txt` dans `Media`).
- **Sons** : Kenney et Robin Lamb (CC0), Joe Lamb et dobroide (CC BY 3.0), AntumDeluge (CC0). Détail dans [`Media/Sons/CREDITS.txt`](Media/Sons/CREDITS.txt).
- **Images** des mini-jeux et icônes : générées pour CorpUI avec Nano Banana Pro. Détail dans [`Media/Jeux/CREDITS.txt`](Media/Jeux/CREDITS.txt) et [`Media/Podometre/CREDITS.txt`](Media/Podometre/CREDITS.txt).
- **Inspirations** : ElvUI, Details!, TradeSkillMaster, Method Raid Tools, Skillet, NaowhForever, ForeverLootSparkles, NodeSight et tullaRange, pour les idées ; le code de CorpUI est écrit pour lui.

---

## Licence

Aucune licence n'est publiée pour l'instant : le code de CorpUI reste la propriété de son auteur. Les polices, sons et images gardent leurs licences propres, indiquées dans les crédits.
