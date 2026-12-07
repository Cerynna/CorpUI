--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : mes encheres (compagnon et page)

    Tes ventes en cours (C_AuctionHouse.GetOwnedAuctionInfo, relu a chaque
    OWNED_AUCTIONS_UPDATED, que la requete vienne de nous ou de Blizzard),
    groupees par variante d objet (itemKey : « ... du singe » et « ... de
    l aigle » a part) et par prix, avec leur etat :
      - sous-cotee : quelqu un vend moins cher (de combien, par qui) ;
      - peut-etre : la base des prix (scan) a vu moins cher, nos propres
        annonces retirees ;
      - la moins chere / seule en vente ;
      - vendue (l argent arrive par courrier) ;
      - pas verifiee.
    Liste redemandee au serveur (QueryOwnedAuctions, tri du joueur) quand la
    page, le compagnon, la tuile de l Accueil ou le badge du menu s affiche,
    si elle date de plus de 30 s ou si une vente a ete creee ou annulee
    depuis (une seule minuterie a la fois) ; JAMAIS d office quand la liste
    des ventes de Blizzard est a l ecran (elle se redemande elle-meme, et
    chaque reponse en trop y efface la ligne choisie) : seul le bouton
    Actualiser le fait alors. Tant que la reponse n est pas la (liste vide
    et HasFullOwnedAuctionResults faux) : « chargement » (au plus 6 s).
    « Verifier » lance une recherche par variante (SendSearchQuery, une a
    la fois, au rythme que le serveur accepte) et lit les resultats sans
    nos propres annonces (AH.LiveCommodity / AH.LiveItems, Vente.lua) ;
    une verification vaut 15 min. Annuler reste dans l onglet des ventes de
    Blizzard (son texte : AUCTION_HOUSE_AUCTIONS_SUB_TAB) : ce client
    l interdit aux addons, c est rappele partout ou c est utile.

    1) Compagnon "mine" (Blizzard sur son onglet des ventes) : resume,
       boutons Verifier (tout) et Actualiser, liste compacte (sous-cotees en
       tete) ; clic : chercher l objet (fil d achat, AH.StartFeed), clic
       droit : la ligne dans la page ; lien « Tout voir › ».
    2) Page "mine" (ordre 50, badge « sous-cotees / total ») : recherche,
       case « Seulement les sous-cotees », Actualiser, Tout verifier ;
       tableau (objet, quantite, ton prix, plus bas vu, etat, temps
       restant ; sous-cotees en tete) ; bandeau de la ligne choisie (prix,
       plus bas des autres, verification, rappel de l annulation ; boutons
       Verifier et Chercher dans l HV) ; clic droit ou Maj-clic sur une
       ligne : chercher.
    3) Accueil (AH.AddSummary "mine", ordre 20) : tuile (encheres en cours,
       sous-cotees, vendues) et taches (une par objet sous-cote jusqu a 3,
       sinon une seule ; a defaut, celles que le scan dit peut-etre
       sous-cotees). Bouton Voir : la page, sur la ligne.

    AH.MineGroups() -> groupes { id, vk (variante : itemID, ou
    "id:suffixe:mascotte"), key (itemKey), link, price, qty, n, sold, left,
    band, bid, gk (cle du groupe), name (variante comprise), status, info
    (sous-cotee : low, owner ; peut-etre : min), low, lowSrc ("check" |
    "scan"), lowMine (scan : peut-etre la notre), checkedAt, scanAt }
    (Essences.lua).
    Reglages : CorpUIDB.auction.mine = { onlyUnder, sortCol, sortDesc }.
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local AH = ns.AH

local num, call = AH.num, AH.call
local format, floor, max = string.format, math.floor, math.max
local issecret = issecretvalue or function() return false end

local PAD = 8
local ROW_H = 34              -- lignes du compagnon
local DETAIL_H = 132          -- bandeau de la page
local CHECK_TTL = 15 * 60     -- une verification vaut 15 min
local QUERY_GAP = 0.4         -- entre deux recherches
local QUERY_WAIT = 6          -- reponse attendue au plus 6 s
local QUERY_AGAIN = 30        -- liste redemandee si elle date de plus de 30 s
local REMODEL = 2             -- etats recalcules toutes les 2 s au plus
local TODO_ITEMS = 3          -- Accueil : une tache par objet jusqu a 3
local GREY = "|cff9d9d9d"
local BADGE_RED = "|cffff6b5e"
local TILE_RED = "|cffff8a7e"
-- vert des gains (AH.TINT.good, Widgets.lua) : la moins chere, seule
local GOOD = (AH.TINT and AH.TINT.good) or { 0.44, 0.88, 0.54 }
local GOOD_HEX = (AH.Hex and AH.Hex(GOOD)) or "|cff70e08a"
local TINT = {
    under = { 1, 0.38, 0.38 }, maybe = { 1, 0.63, 0.25 }, best = GOOD,
    alone = GOOD, sold = { 1, 0.82, 0 }, unknown = { 0.62, 0.62, 0.62 },
}

-- etat partage : encheres lues (owned ; ownedAt : derniere lecture ;
-- loaded : liste complete lue depuis l ouverture de l HV ; waitSince :
-- attente de la reponse), demandes (queriedAt, stale, primed, timer),
-- verification en cours (running, total, lastQuery)
local st = { owned = {}, dirty = true, stale = true, total = 0 }
local checks = {}             -- variante (vk) -> { low, owner, count, at }
local queue = {}              -- verifications a faire (la courante : st.running)
local P = {}                  -- page : cadres, filtres, ligne choisie
local Cp = {}                 -- compagnon : cadres, dernier dessin

---------------------------------------------------------------------------
-- Lecture
---------------------------------------------------------------------------

-- tri des recherches d objet (verifications)
local function sorts()
    local E = Enum and Enum.AuctionHouseSortOrder
    return { { sortOrder = (E and E.Name) or 1, reverseSort = false }, { sortOrder = (E and E.Price) or 0, reverseSort = false } }
end

-- tri de la liste de nos ventes : celui que le joueur a choisi dans
-- l onglet des ventes de Blizzard (leur variable sauvee, lue et copiee,
-- jamais ecrite), sinon nom puis prix (leur tri par defaut) : leur liste
-- lit la meme reponse et garde ainsi l ordre de son en-tete
local function ownedSorts()
    local field = AH.field
    local ctx = num(field(AuctionHouseSearchContext, "AllAuctions"))
    local saved = ctx and field(g_auctionHouseSortsBySearchContext, ctx)
    local out = {}
    for i = 1, 2 do
        local s = field(saved, i)
        local order, rev = num(field(s, "sortOrder")), field(s, "reverseSort")
        if order then out[#out + 1] = { sortOrder = order, reverseSort = not issecret(rev) and rev == true } end
    end
    if #out > 0 then return out end
    return sorts()
end

-- variante d un objet (vk) : l itemID pour un objet ordinaire, sinon
-- « id:suffixe:mascotte » (« ... du singe » et « ... de l aigle » ont le
-- meme itemID, pas la meme itemKey, et une recherche ne voit que la
-- sienne). Le niveau d objet ne varie pas d un exemplaire a l autre dans
-- ce client : ignore.
local function variantOf(key, id)
    local suffix = num(AH.field(key, "itemSuffix")) or 0
    local pet = num(AH.field(key, "battlePetSpeciesID")) or 0
    if suffix == 0 and pet == 0 then return id end
    return id .. ":" .. suffix .. ":" .. pet
end

-- nom complet tire d un lien d objet (suffixe compris) ; nil sans lien
local function linkName(link)
    link = AH.str(link)
    return link and link:match("%[(.-)%]") or nil
end

-- une annonce (table rendue par Blizzard, lue seulement) ; nil si illisible
local function readOne(a)
    local field = AH.field
    local key = field(a, "itemKey")
    local id = type(key) == "table" and num(field(key, "itemID"))
    local buy, bid = num(field(a, "buyoutAmount")), num(field(a, "bidAmount"))
    local price = buy or bid
    if not (id and price) then return nil end
    return { id = id, vk = variantOf(key, id), key = key, link = AH.str(field(a, "itemLink")),
             qty = num(field(a, "quantity")) or 1, price = price, sold = num(field(a, "status")) == 1,
             left = num(field(a, "timeLeftSeconds")), band = num(field(a, "timeLeft")), bid = bid ~= nil and buy == nil }
end

-- lit la liste du client. sure : reponse du serveur (OWNED_AUCTIONS_UPDATED)
-- ou attente depassee ; sinon une liste vide que le client ne dit pas
-- complete (HasFullOwnedAuctionResults, comme leur propre liste) est une
-- reponse pas encore arrivee : on garde l etat de chargement (ou la liste
-- precedente) au lieu d afficher « aucune enchere »
local function readOwned(sure)
    local ah = AH.api()
    if not ah then return end
    local n = num(call(ah.GetNumOwnedAuctions)) or 0
    if not sure and n == 0 and ah.HasFullOwnedAuctionResults and call(ah.HasFullOwnedAuctionResults) ~= true then
        return
    end
    local list = {}
    for i = 1, n do
        local a = call(ah.GetOwnedAuctionInfo, i)
        if type(a) == "table" then list[#list + 1] = readOne(a) end
    end
    st.owned, st.ownedAt, st.loaded, st.waitSince, st.dirty = list, GetTime(), true, nil, true
end

-- demande la liste au serveur (reponse : OWNED_AUCTIONS_UPDATED) ; vrai si
-- la requete est partie (rien en combat)
local function query()
    local ah = AH.api()
    if not (ah and ah.QueryOwnedAuctions) or InCombatLockdown() then return false end
    if not pcall(ah.QueryOwnedAuctions, ownedSorts()) then return false end
    st.queriedAt, st.stale = GetTime(), false
    return true
end

local function needQuery()
    return st.stale or not st.queriedAt or GetTime() - st.queriedAt > QUERY_AGAIN
end

-- leur liste des ventes est a l ecran (onglet « Ventes », sous-onglet des
-- encheres, meme sous notre vue plein format ; lecture seule) : Blizzard
-- la redemande lui-meme a son affichage et apres chaque annulation, et
-- chaque reponse en trop y efface la ligne choisie (bouton d annulation
-- grise) et la ramene en haut. Leur sous-onglet des offres ne demande que
-- les offres : la, c est a nous de redemander nos ventes.
local function blizzOwns()
    local ahf = ns.AHFrame and ns.AHFrame()
    local af = ahf and AH.field(ahf, "AuctionsFrame")
    if not AH.visible(af) then return false end
    local cancel = AH.field(af, "CancelAuctionButton")
    if cancel ~= nil then return AH.visible(cancel) end
    return not AH.visible(AH.field(af, "BidsList"))
end

-- requete automatique (affichage, Accueil, vente creee ou annulee) : HV
-- ouvert, hors combat, et jamais quand leur liste est a l ecran (le bouton
-- Actualiser, choix du joueur, redemande toujours)
local function mayQuery()
    return (ns.AHFrame and ns.AHFrame() and not InCombatLockdown() and not blizzOwns()) and true or false
end

-- page, compagnon ou Accueil a l ecran : liste redemandee si elle date
-- (sauf si Blizzard s en charge), puis relue ; tant que la reponse n est
-- pas la : chargement, et lecture quand meme apres QUERY_WAIT s
local function onShowView()
    st.dirty = true
    if needQuery() and mayQuery() then query() end
    if not st.loaded and not st.waitSince then st.waitSince = GetTime() end
    readOwned()
end

-- Accueil et badge du menu : liste lue une fois par ouverture de l HV, et
-- redemandee si une vente a ete creee ou annulee depuis. En combat la
-- requete ne partirait pas : on reessaie a l appel suivant (l Accueil et
-- le menu se redessinent chaque seconde au plus)
local function prime()
    if not (ns.AHFrame and ns.AHFrame()) then return end
    if st.primed and not (st.stale and mayQuery()) then return end
    if not st.primed and InCombatLockdown() and needQuery() and not blizzOwns() then return end
    st.primed = true
    onShowView()
end

-- reponse jamais venue : on lit ce qu il y a (liste vide comprise)
local function settle()
    if not st.loaded and st.waitSince and GetTime() - st.waitSince > QUERY_WAIT then readOwned(true) end
end

---------------------------------------------------------------------------
-- Verification : une recherche par objet, l une apres l autre
---------------------------------------------------------------------------

local function finishOne(vk, live)
    if live then checks[vk] = { low = live.low, owner = live.owner, count = live.count, at = time() } end
    st.running = nil
    st.dirty = true
end

local function nextQuery()
    if st.running or #queue == 0 then return end
    local ah = AH.api()
    if not (ah and ah.SendSearchQuery) or InCombatLockdown() or not (ns.AHFrame and ns.AHFrame()) then
        wipe(queue)
        return
    end
    if ah.IsThrottledMessageSystemReady and call(ah.IsThrottledMessageSystemReady) == false then return end
    local job = table.remove(queue, 1)
    st.running = { id = job.id, vk = job.vk, key = job.key, commodity = job.commodity, at = GetTime() }
    local ok = pcall(ah.SendSearchQuery, job.key, sorts(), true)
    if not ok then finishOne(job.vk, nil) end
    st.dirty = true
end

-- resultats d une recherche : la notre ? (objet : la variante cherchee
-- seulement ; une recherche du joueur sur une autre variante du meme
-- objet ne compte pas)
if ns.AHResultsListen then
    ns.AHResultsListen(function(kind, id, key)
        local r = st.running
        if not r or kind == "browse" or id ~= r.id then return end
        if kind == "item" and key ~= nil and variantOf(key, id) ~= r.vk then return end
        local live
        if kind == "commodity" then live = AH.LiveCommodity and AH.LiveCommodity(id)
        else live = AH.LiveItems and AH.LiveItems(key or r.key) end
        if live then finishOne(r.vk, live) end
    end)
end

local function isBusy() return st.running ~= nil or #queue > 0 end

local function isChecking(vk)
    if st.running and st.running.vk == vk then return true end
    for i = 1, #queue do
        if queue[i].vk == vk then return true end
    end
    return false
end

local function jobOf(a)
    local key = a.key
    local ok, commodity = pcall(function()
        local info = C_AuctionHouse.GetItemKeyInfo(key)
        return info and info.isCommodity
    end)
    return { id = a.id, vk = a.vk, key = key, commodity = ok and commodity == true }
end

-- verifie une variante (only : son groupe ou sa cle vk ; la recherche part
-- avec l itemKey d une de ses annonces) ou toutes celles en vente (rien si
-- deja en cours)
local function startCheck(only)
    if only ~= nil then
        local vk = only
        if type(only) == "table" then vk = only.vk end
        if isChecking(vk) then return end
        for _, a in ipairs(st.owned) do
            if a.vk == vk and not a.sold then
                if not isBusy() then st.total = 0 end
                queue[#queue + 1] = jobOf(a)
                st.total = st.total + 1
                st.dirty, st.busySeen = true, true
                nextQuery()
                return
            end
        end
        return
    end
    if isBusy() then return end
    local seen = {}
    for _, a in ipairs(st.owned) do
        if not a.sold and not seen[a.vk] then
            seen[a.vk] = true
            queue[#queue + 1] = jobOf(a)
        end
    end
    st.total = #queue
    st.dirty, st.busySeen = true, true
    nextQuery()
end

local function stepQueue()
    local r = st.running
    if r and GetTime() - r.at > QUERY_WAIT then
        -- reponse jamais venue (ou deja la : on lit ce qu il y a)
        local live
        if r.commodity then live = AH.LiveCommodity and AH.LiveCommodity(r.id)
        else live = AH.LiveItems and AH.LiveItems(r.key) end
        finishOne(r.vk, live)
    end
    if not st.running and #queue > 0 and (not st.lastQuery or GetTime() - st.lastQuery >= QUERY_GAP) then
        st.lastQuery = GetTime()
        nextQuery()
    end
end

-- une verification peut partir (HV ouvert, hors combat)
local function canCheck()
    local ah = AH.api()
    return (ah and ah.SendSearchQuery and not InCombatLockdown() and ns.AHFrame and ns.AHFrame()) and true or false
end

---------------------------------------------------------------------------
-- Etat de chaque groupe (objet, prix)
---------------------------------------------------------------------------

local RANK = { under = 1, maybe = 2, unknown = 3, best = 4, alone = 5, sold = 6 }

local NO_OWN = {}

-- meme prix (a un demi-cuivre pres : l echelle garde les fractions)
local function samePrice(a, b) return math.abs(a - b) < 0.5 end

-- plus bas des autres vendeurs d apres le scan (base des prix : rangee par
-- itemID, variantes confondues, NOS annonces comprises). own : nos
-- annonces de l objet (vendues comprises : le scan a pu les voir).
-- Echelle du releve connue : nos quantites retirees a nos prix, le
-- premier palier qui reste (nil : personne d autre). Sinon le minimum ;
-- s il tombe sur un de nos prix, c est peut-etre le notre (2e resultat
-- vrai : pas de « peut-etre sous-cotee » ; un concurrent exactement a ce
-- prix ne se distingue pas de nous, seul « Verifier » le dira). Une
-- annonce posee apres le scan n y est pas : rien a retirer.
local function scanLow(v, own)
    local lad = v.lad
    if type(lad) == "table" and #lad > 0 then
        for _, lv in ipairs(lad) do
            local p, q = num(lv[1]), num(lv[2]) or 0
            if p then
                for _, a in ipairs(own) do
                    if samePrice(a.price, p) then q = q - a.qty end
                end
                if q > 0 then return p, false end
            end
        end
        return nil, false
    end
    local vmin = num(v.min)
    if vmin then
        for _, a in ipairs(own) do
            if samePrice(a.price, vmin) then return vmin, true end
        end
    end
    return vmin, false
end

-- etat d un groupe, et le plus bas des autres vendeurs : verification
-- fraiche de sa variante, sinon base des prix (scan, sans nos annonces)
local function judge(g, own)
    g.low, g.lowSrc, g.lowMine, g.checkedAt, g.scanAt = nil, nil, nil, nil, nil
    if g.sold then return "sold" end
    local c = checks[g.vk]
    if c and time() - c.at < CHECK_TTL then
        g.low, g.lowSrc, g.checkedAt = c.low, "check", c.at
        if not c.low then return "alone" end
        if g.price <= c.low then return "best" end
        return "under", c
    end
    local v = ns.AHValues and ns.AHValues(g.id)
    if v and num(v.min) then
        local low, mine = scanLow(v, own or NO_OWN)
        g.low, g.lowMine, g.lowSrc, g.scanAt = low, mine or nil, "scan", num(v.seen)
        if low and not mine and low < g.price - 0.005 then return "maybe", { min = low, seen = g.scanAt } end
    end
    return "unknown"
end

local function byRank(a, b)
    if RANK[a.status] ~= RANK[b.status] then return RANK[a.status] < RANK[b.status] end
    if a.name ~= b.name then return a.name < b.name end
    return a.price < b.price
end

-- groupes : une variante a un prix (vendues a part) ; nom complet tire du
-- lien (suffixe compris)
local function groups()
    local by, out, own = {}, {}, {}
    for _, a in ipairs(st.owned) do
        local o = own[a.id]
        if not o then
            o = {}
            own[a.id] = o
        end
        o[#o + 1] = a
        local gk = a.vk .. ":" .. floor(a.price) .. ":" .. (a.sold and 1 or 0)
        local g = by[gk]
        if not g then
            g = { id = a.id, vk = a.vk, key = a.key, link = a.link, price = a.price, qty = 0, n = 0, sold = a.sold,
                  left = a.left, band = a.band, gk = gk, name = linkName(a.link) or ns.ItemName(a.id) or "" }
            by[gk] = g
            out[#out + 1] = g
        end
        g.qty, g.n = g.qty + a.qty, g.n + 1
        if a.bid then g.bid = true end
        if a.left and (not g.left or a.left < g.left) then g.left = a.left end
        if a.band and (not g.band or a.band < g.band) then g.band = a.band end
    end
    for _, g in ipairs(out) do g.status, g.info = judge(g, own[g.id]) end
    table.sort(out, byRank)
    return out
end
AH.MineGroups = groups

-- groupes et comptes partages par le compagnon, la page, le menu et
-- l Accueil : recalcules si quelque chose a change, sinon toutes les 2 s
-- (fin des verifications, base des prix) ; stamp change a chaque calcul
local model = { groups = {}, stamp = 0, active = 0, under = 0, maybe = 0, sold = 0, value = 0 }

local function getModel()
    settle()
    local m = model
    local now = GetTime()
    if not st.dirty and m.at and now - m.at < REMODEL then return m end
    st.dirty = false
    m.at = now
    m.groups = groups()
    m.stamp = m.stamp + 1
    m.active, m.under, m.maybe, m.sold, m.value = 0, 0, 0, 0, 0
    for _, g in ipairs(m.groups) do
        if g.sold then
            m.sold = m.sold + g.n
        else
            m.active = m.active + g.n
            m.value = m.value + g.price * g.qty
            if g.status == "under" then
                m.under = m.under + g.n
            elseif g.status == "maybe" then
                m.maybe = m.maybe + g.n
            end
        end
    end
    return m
end

---------------------------------------------------------------------------
-- Textes
---------------------------------------------------------------------------

-- nom de l onglet des ventes de Blizzard (leur texte, sinon le notre)
local function tabName()
    return AH.str(AUCTION_HOUSE_AUCTIONS_SUB_TAB) or L.MINE_TAB
end

local function cancelText() return format(L.MINE_CANCEL, tabName()) end

-- secondes restantes : le temps lu, moins ce qui s est ecoule depuis
local function leftSecs(g)
    if not g.left then return nil end
    return max(0, g.left - (GetTime() - (st.ownedAt or GetTime())))
end

local BANDS = { [0] = "MINE_BAND_0", [1] = "MINE_BAND_1", [2] = "MINE_BAND_2", [3] = "MINE_BAND_3" }
local BAND_SECS = { [0] = 900, [1] = 4500, [2] = 25200, [3] = 86400 }

-- temps restant (short : forme courte du tableau)
local function leftText(g, short)
    local s = leftSecs(g)
    if s then
        if s >= 3600 then return format(short and L.MINE_LEFT_HS or L.MINE_LEFT_H, floor(s / 3600)) end
        return format(short and L.MINE_LEFT_MS or L.MINE_LEFT_M, max(1, floor(s / 60)))
    end
    local k = g.band and BANDS[g.band]
    return k and L[k] or ""
end

-- tri du temps restant : secondes, sinon le milieu de la tranche
local function leftKey(g)
    return leftSecs(g) or (g.band and BAND_SECS[g.band]) or nil
end

-- etat en toutes lettres et en couleur (compagnon, infobulles, bandeau)
local function statusLine(g)
    local M = AH.Money
    local s = g.status
    if s == "under" then
        local who = g.info and AH.str(g.info.owner)
        local text = format(L.MINE_UNDER, M(g.price - g.info.low))
        if who then text = format(L.MINE_WHO, text, who) end
        return "|cffff6060" .. text .. "|r"
    elseif s == "maybe" then
        return "|cffffa040" .. format(L.MINE_MAYBE, M(g.info.min)) .. "|r"
    elseif s == "best" then
        return GOOD_HEX .. L.MINE_BEST .. "|r"
    elseif s == "alone" then
        return GOOD_HEX .. L.MINE_ALONE .. "|r"
    elseif s == "sold" then
        return "|cffffd100" .. L.MINE_SOLD .. "|r"
    end
    return GREY .. L.MINE_UNKNOWN .. "|r"
end

-- etat court (colonne du tableau, fil d achat)
local function stateText(g)
    local s = g.status
    if s == "under" then return format(L.MINE_UNDER, AH.Money(g.price - g.info.low)) end
    if s == "maybe" then return L.MINE_ST_MAYBE end
    if s == "best" then return L.MINE_BEST end
    if s == "alone" then return L.MINE_ALONE end
    if s == "sold" then return L.MINE_ST_SOLD end
    return L.MINE_UNKNOWN
end

local function tint(key)
    local c = TINT[key] or TINT.unknown
    return c[1], c[2], c[3]
end

local function summaryText(m)
    if not st.loaded then return L.MINE_LOADING end
    local s = format(L.MINE_SUMMARY, m.active, m.under, AH.Money(m.value))
    if m.sold > 0 then s = s .. "  ·  " .. format(L.MINE_SUMMARY_SOLD, m.sold) end
    return s
end

-- nom d un groupe (variante comprise) dans la couleur de sa qualite
local function itemText(g)
    local name = g.name
    if not name or name == "" then name = AH.ItemLabel(g.id) end
    return AH.QualityHex(g.id) .. name .. "|r"
end

-- le rappel de l annulation a un sens (pas vendue, pas deja la moins chere)
local function cancelUseful(g)
    return not g.sold and g.status ~= "best" and g.status ~= "alone"
end

-- plus bas des autres vendeurs, en clair
local function lowLine(g)
    if g.lowSrc == "check" then
        if not g.low then return L.MINE_ALONE end
        local c = checks[g.vk]
        local parts = { AH.Money(g.low) }
        if c and AH.str(c.owner) then parts[#parts + 1] = c.owner end
        if c and num(c.count) then parts[#parts + 1] = format(L.MINE_D_COUNT, c.count) end
        return table.concat(parts, "  ·  ")
    elseif g.lowSrc == "scan" then
        local ago = g.scanAt and ns.FormatAgo(g.scanAt) or "?"
        if not g.low then return format(L.MINE_D_LOW_SCAN_NONE, ago) end
        if g.lowMine then return format(L.MINE_D_LOW_SCAN_MINE, AH.Money(g.low), ago) end
        return format(L.MINE_D_LOW_SCAN, AH.Money(g.low), ago)
    end
    return L.MINE_D_LOW_NONE
end

-- derniere verification de la variante
local function checkedLine(g)
    if isChecking(g.vk) then return L.MINE_D_CHECKING end
    if g.checkedAt then return ns.FormatAgo(g.checkedAt) end
    local c = checks[g.vk]
    if c then return format(L.MINE_D_EXPIRED, ns.FormatAgo(c.at)) end
    return L.MINE_D_NEVER
end

-- lignes ajoutees a l infobulle de l objet (comp : compagnon)
local function tipExtra(g, comp)
    local k = 0.7
    local extra = { { statusLine(g) } }
    local tl = leftText(g)
    if tl ~= "" then extra[#extra + 1] = { tl, k, k, k } end
    if comp then
        extra[#extra + 1] = { L.MINE_TIP_CLICK, k, k, k }
        extra[#extra + 1] = { L.MINE_TIP_RIGHT_PAGE, k, k, k }
    else
        extra[#extra + 1] = { L.MINE_TIP_RIGHT_SEARCH, k, k, k }
    end
    if cancelUseful(g) then extra[#extra + 1] = { cancelText(), k, k, k } end
    return extra
end

-- infobulle d un groupe : celle du jeu sur le lien complet (suffixe
-- compris), sinon celle de l objet (AH.ItemTip, qui ne prend qu un itemID)
local function itemTip(owner, g, extra)
    if not g.link then return AH.ItemTip(owner, g.id, extra) end
    local t = ns.Tooltip(owner, "ANCHOR_RIGHT")
    if not pcall(t.SetHyperlink, t, g.link) and not pcall(t.SetItemByID, t, g.id) then
        t:AddLine(itemText(g))
    end
    for _, l in ipairs(extra or {}) do t:AddLine(l[1], l[2] or 1, l[3] or 1, l[4] or 1, true) end
    t:Show()
end

---------------------------------------------------------------------------
-- Actions et petits outils d interface
---------------------------------------------------------------------------

-- chercher l objet dans l HV : fil d achat (lien de retour vers la page)
local function searchGroup(g)
    if not g then return end
    local feed = { id = g.id, label = L.MINE_TITLE .. " · " .. stateText(g), source = "mine", page = "mine" }
    if AH.StartFeed then AH.StartFeed(feed) else AH.Search(g.id) end
end

-- ouvre la page (sur le groupe gk s il est donne)
local function openPage(gk)
    P.pending = gk
    if not (AH.ShowFull and AH.ShowFull(true, "mine")) then P.pending = nil end
end

local function openAll() openPage(nil) end

local function buttonTip(self)
    if not self.cuiTipTitle then return end
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(self.cuiTipTitle)
    t:AddLine(self.cuiTipText, 1, 1, 1, true)
    t:Show()
end

local function hideTip() ns.HideTooltip() end

local function withTip(b, title, text)
    b.cuiTipTitle, b.cuiTipText = title, text
    b:HookScript("OnEnter", buttonTip)
    b:HookScript("OnLeave", hideTip)
    return b
end

-- texte d un de nos boutons, largeur ajustee (mini minW)
local function setButtonText(b, text, minW)
    if b.cuiLabel == text then return end
    b.cuiLabel = text
    b:SetText(text)
    local w = AH.TextWidth and AH.TextWidth(b.cuiText)
    b:SetWidth(max(minW, floor((w or 0) + 20)))
end

local function checkAll() startCheck() end
local function reloadAll() query() end

---------------------------------------------------------------------------
-- Compagnon (Blizzard sur son onglet des ventes)
---------------------------------------------------------------------------

local function compRowClick(self, button)
    local g = self.g
    if not g then return end
    if button == "RightButton" then openPage(g.gk) else searchGroup(g) end
end

local function compRowEnter(self)
    if self.g then itemTip(self, self.g, tipExtra(self.g, true)) end
end

local function makeRow(list, i)
    local row = AH.ItemRow(list, ROW_H)
    row:SetScript("OnClick", compRowClick)
    row:SetScript("OnEnter", compRowEnter)
    return row
end

local function fillRow(row, g, i)
    row.g = g
    row.stripe:SetShown(i % 2 == 0)
    row.icon:SetTexture(ns.ItemIcon(g.id))
    row.name:SetText(itemText(g) .. (g.qty > 1 and (" |cffffffff" .. format(L.MINE_QTY, g.qty) .. "|r") or ""))
    row.right:SetText(AH.Money(g.price))
    local tl = leftText(g)
    row.sub:SetText(statusLine(g) .. (tl ~= "" and (GREY .. "  ·  " .. tl .. "|r") or ""))
end

local function compButtons(page)
    local check = withTip(ns.UI.Button(page, L.MINE_CHECK, 110, checkAll), L.MINE_CHECK, L.MINE_CHECK_TIP)
    check:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, -38)
    local reload = withTip(ns.UI.Button(page, L.MINE_RELOAD, 90, reloadAll), L.MINE_RELOAD, L.MINE_RELOAD_TIP)
    reload:SetPoint("LEFT", check, "RIGHT", 6, 0)
    local progress = AH.Text(page, "GameFontDisableSmall", "LEFT")
    progress:SetPoint("LEFT", reload, "RIGHT", 8, 0)
    progress:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)
    Cp.check, Cp.reload, Cp.progress = check, reload, progress
end

local function compBuild(page)
    Cp.page = page
    local s = AH.Text(page, "GameFontHighlightSmall", "LEFT")
    s:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, -8)
    s:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)
    s:SetHeight(26)
    s:SetWordWrap(true)
    s:SetJustifyV("TOP")
    Cp.summary = s
    compButtons(page)
    local list = AH.List(page, ROW_H, makeRow, fillRow)
    list:SetPoint("TOPLEFT", page, "TOPLEFT", PAD - 2, -66)
    list:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -PAD + 2, 50)
    Cp.list = list
    local e = AH.Text(page, "GameFontDisableSmall", "LEFT")
    e:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, -74)
    e:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)
    e:SetWordWrap(true)
    Cp.empty = e
    local h = AH.Text(page, "GameFontDisableSmall", "LEFT")
    h:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", PAD, 6)
    h:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)
    h:SetHeight(40)
    h:SetWordWrap(true)
    h:SetJustifyV("BOTTOM")
    Cp.hint = h
end

local function compShow()
    Cp.stamp = nil
    if Cp.hint then Cp.hint:SetText(cancelText() .. "\n" .. L.MINE_COMP_HINT) end
    onShowView()
end

local function compRefresh()
    if not Cp.page then return end
    local m = getModel()
    if Cp.stamp ~= m.stamp then
        Cp.stamp = m.stamp
        Cp.summary:SetText(summaryText(m))
        Cp.list:SetData(m.groups)
        local none = #m.groups == 0
        Cp.empty:SetText(none and (st.loaded and L.MINE_NONE or L.MINE_LOADING) or "")
        Cp.empty:SetShown(none)
    end
    if isBusy() then
        Cp.progress:SetText(format(L.MINE_CHECKING, st.total - #queue, st.total))
        Cp.check:SetEnabled(false)
    else
        Cp.progress:SetText("")
        Cp.check:SetEnabled(m.active > 0)
    end
end

AH.AddCompanion({
    key = "mine",
    title = function() return L.MINE_TITLE end,
    link = function() return L.MINE_SEE_ALL, openAll end,
    build = compBuild, show = compShow, refresh = compRefresh,
})

---------------------------------------------------------------------------
-- Page « Mes encheres »
---------------------------------------------------------------------------

-- CorpUIDB.auction.mine : onlyUnder, tri du tableau (sortCol, sortDesc)
local function opts()
    local db = AH.DB()
    if not db then
        P.scratch = P.scratch or {}
        return P.scratch
    end
    if type(db.mine) ~= "table" then db.mine = {} end
    return db.mine
end

-- liste filtree : recherche (nom, sans casse), sous-cotees seulement
local function filtered(list)
    local q, only = P.search or "", opts().onlyUnder
    if q == "" and not only then return list end
    local out = {}
    for _, g in ipairs(list) do
        if not only or g.status == "under" then
            local name = g.name ~= "" and g.name or AH.ItemLabel(g.id)
            if q == "" or string.find(string.lower(name), q, 1, true) then out[#out + 1] = g end
        end
    end
    return out
end

-- cellules et cles de tri du tableau
local function colItem(g) return g.id end
local function keyName(g) return g.name ~= "" and g.name or AH.ItemLabel(g.id) end
local function cellName(g) return itemText(g) end
local function cellQty(g) return tostring(g.qty) end
local function keyQty(g) return g.qty end
local function cellPrice(g) return AH.Money(g.price) end
local function keyPrice(g) return g.price end

local function cellLow(g)
    if g.sold or not g.lowSrc then return "" end
    if g.lowSrc == "check" then
        if not g.low then return L.MINE_LOW_NONE, tint("alone") end
        return AH.Money(g.low), tint(g.low < g.price and "under" or "best")
    end
    -- scan : personne d autre, ou plus bas (orange seulement si l etat
    -- est « peut-etre » : pas pour une annonce qui est peut-etre la notre)
    if not g.low then return format(L.MINE_APPROX, L.MINE_LOW_NONE), tint("unknown") end
    return format(L.MINE_APPROX, AH.Money(g.low)), tint(g.status == "maybe" and "maybe" or "unknown")
end

local function keyLow(g)
    if not g.sold then return g.low end
end

local function tipLow(g, cell)
    if g.sold or not g.lowSrc then return false end
    local t = ns.Tooltip(cell, "ANCHOR_TOP")
    t:AddLine(L.MINE_D_LOW)
    t:AddLine(lowLine(g), 1, 1, 1, true)
    t:AddLine(format(L.MINE_TIP_CHECKED, checkedLine(g)), 0.7, 0.7, 0.7, true)
    t:Show()
end

local function cellState(g) return stateText(g), tint(g.status) end
local function keyState(g) return RANK[g.status] end

local function cellLeft(g)
    if g.sold then return "" end
    return leftText(g, true), tint("unknown")
end

local function keyLeft(g)
    if not g.sold then return leftKey(g) end
end

local function isSold(g) return g.sold end
local function keyOf(g) return g.gk end

local function tableEmpty()
    if not st.loaded then return L.MINE_LOADING end
    if #getModel().groups == 0 then return L.MINE_NONE end
    if opts().onlyUnder and (P.search or "") == "" then return L.MINE_NONE_UNDER end
    return L.MINE_NONE_FOUND
end

-- bandeau de la ligne choisie
local function detailLines(g)
    local price = AH.Money(g.price)
    if g.qty > 1 then price = format(L.MINE_D_TOTAL, price, g.qty, AH.Money(g.price * g.qty)) end
    if g.bid then price = price .. "  " .. GREY .. L.MINE_BID_ONLY .. "|r" end
    if g.sold then
        return { { L.MINE_COL_PRICE, price }, "|cffffd100" .. L.MINE_SOLD .. "|r" }
    end
    return {
        { L.MINE_COL_PRICE, price },
        { L.MINE_D_LOW, lowLine(g) },
        { L.MINE_D_CHECKED, checkedLine(g) },
        GREY .. cancelText() .. "|r",
    }
end

local paintDetail

local function detailCheck()
    local g = P.sel
    if not g then return end
    startCheck(g)
    paintDetail()
end

local function detailSearch() searchGroup(P.sel) end

paintDetail = function()
    local d, g = P.detail, P.sel
    if not d then return end
    if not g then
        local rows = P.table and P.table:GetRows()
        d:SetEmpty((rows and #rows > 0) and L.MINE_PICK or cancelText())
        return
    end
    local sub = statusLine(g)
    if g.n > 1 then sub = sub .. GREY .. "  ·  " .. format(L.MINE_D_AUCTIONS, g.n) .. "|r" end
    local tl = leftText(g)
    if tl ~= "" then sub = sub .. GREY .. "  ·  " .. tl .. "|r" end
    d:SetItem(g.id, g.name ~= "" and g.name or nil, sub)
    d:SetLines(detailLines(g))
    d:SetButtons({
        { text = L.MINE_CHECK, onClick = detailCheck, tip = L.MINE_CHECK_ONE_TIP,
          disabled = g.sold or isChecking(g.vk) or not canCheck() },
        { text = L.MINE_SEARCH, onClick = detailSearch, tip = L.MINE_SEARCH_TIP },
    })
end

local function onSelect(g)
    P.sel = g
    paintDetail()
end

-- clic droit ou Maj-clic : chercher dans l HV (meme geste que les autres
-- tableaux de l HV)
local function onRowClick(g, button)
    if button == "RightButton" or (IsShiftKeyDown and IsShiftKeyDown()) then searchGroup(g) end
end

local function onRowEnter(rowFrame, g)
    itemTip(rowFrame, g, tipExtra(g, false))
end

-- barre du haut : resume, bouton Tout verifier (progression pendant la
-- verification)
local function paintBar(m)
    P.summary:SetText(summaryText(m))
    if isBusy() then
        setButtonText(P.checkAll, format(L.MINE_CHECKING, st.total - #queue, st.total), 100)
        P.checkAll:SetEnabled(false)
    else
        setButtonText(P.checkAll, L.MINE_CHECK_ALL, 100)
        P.checkAll:SetEnabled(m.active > 0)
    end
end

local function fillTable()
    local m = getModel()
    P.stamp, P.filterDirty = m.stamp, false
    P.table:SetData(filtered(m.groups))
end

local function findGroup(gk)
    for _, g in ipairs(getModel().groups) do
        if g.gk == gk then return g end
    end
end

-- ligne demandee (Accueil, compagnon) : choisie ; cachee par les
-- filtres : on les retire
local function applyPending()
    local gk = P.pending
    if gk == nil or not P.table then return end
    P.pending = nil
    if P.table:Select(gk) or not findGroup(gk) then return end
    P.search = ""
    P.box:SetText("")
    local o = opts()
    if o.onlyUnder then
        o.onlyUnder = false
        P.only:SetChecked(false)
    end
    fillTable()
    P.table:Select(gk)
end

local function pageRefresh()
    if not P.table then return end
    local m = getModel()
    if P.stamp ~= m.stamp or P.filterDirty then fillTable() end
    applyPending()
    paintBar(m)
    paintDetail()
end

local function onSearch(text, user)
    P.search = string.lower(strtrim(text or ""))
    P.filterDirty = true
    if user then pageRefresh() end
end

local function onOnly(v)
    opts().onlyUnder = v and true or false
    P.filterDirty = true
    pageRefresh()
end

local function pageCheckAll()
    startCheck()
    pageRefresh()
end

local function buildTitle(page)
    local t = page:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    pcall(ns.UI.HeadFont, t, AH.TITLE_SIZE or 16)
    t:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    t:SetPoint("BOTTOMRIGHT", page, "TOPLEFT", 220, -22)
    t:SetJustifyH("LEFT")
    t:SetWordWrap(false)
    t:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    t:SetText(L.MINE_TITLE)
    local s = AH.Label(page, "", "GameFontHighlightSmall")
    s:SetPoint("TOPLEFT", page, "TOPLEFT", 224, 0)
    s:SetPoint("BOTTOMRIGHT", page, "TOPRIGHT", 0, -22)
    s:SetJustifyH("RIGHT")
    P.title, P.summary = t, s
end

local function buildFilters(page)
    local box = ns.UI.SearchBox(page, AH.FILTER_W or 150, onSearch, L.MINE_FIND_HINT)
    box:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -30)
    local only = ns.UI.Check(page, L.MINE_ONLY_UNDER, onOnly)
    only:SetPoint("LEFT", box, "RIGHT", 8, 0)
    only:SetChecked(opts().onlyUnder and true or false)
    local all = withTip(ns.UI.Button(page, L.MINE_CHECK_ALL, 100, pageCheckAll), L.MINE_CHECK_ALL, L.MINE_CHECK_TIP)
    all:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -29)
    all.cuiLabel = L.MINE_CHECK_ALL
    local reload = withTip(ns.UI.Button(page, L.MINE_RELOAD, 80, reloadAll), L.MINE_RELOAD, L.MINE_RELOAD_TIP)
    reload:SetPoint("RIGHT", all, "LEFT", -6, 0)
    P.box, P.only, P.checkAll, P.reload = box, only, all, reload
end

local function buildTable(page)
    local t = AH.Table(page, {
        rowH = AH.ROW_H or 24,
        cols = {
            { key = "item", title = L.MINE_COL_ITEM, width = 0, min = 120, flex = 1.5, item = colItem, text = cellName,
              sortKey = keyName },
            { key = "qty", title = L.MINE_COL_QTY, width = 36, align = "RIGHT", text = cellQty, sortKey = keyQty },
            { key = "price", title = L.MINE_COL_PRICE, width = 80, align = "RIGHT", text = cellPrice, sortKey = keyPrice },
            { key = "low", title = L.MINE_COL_LOW, width = 84, align = "RIGHT", text = cellLow, sortKey = keyLow,
              firstDesc = false, tip = tipLow, headTip = L.MINE_COL_LOW_TIP },
            { key = "state", title = L.MINE_COL_STATE, width = 0, min = 100, text = cellState, sortKey = keyState,
              firstDesc = false },
            { key = "left", title = L.MINE_COL_LEFT, width = 64, align = "RIGHT", text = cellLeft, sortKey = keyLeft,
              firstDesc = false },
        },
        sort = { col = "state", desc = false },
        store = opts(),
        key = keyOf,
        onSelect = onSelect,
        onClick = onRowClick,
        onEnter = onRowEnter,
        empty = tableEmpty,
        foot = L.MINE_FOOT,
        dim = isSold,
    })
    t:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -58)
    t:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, DETAIL_H + 8)
    local d = AH.Detail(page, DETAIL_H)
    d:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
    d:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    P.table, P.detail = t, d
end

local function pageBuild(page)
    P.page = page
    P.search = ""
    buildTitle(page)
    buildFilters(page)
    buildTable(page)
end

local function pageShow()
    P.stamp = nil
    if P.only then P.only:SetChecked(opts().onlyUnder and true or false) end
    onShowView()
end

---------------------------------------------------------------------------
-- Menu et Accueil
---------------------------------------------------------------------------

-- badge du menu : « sous-cotees / en cours » (rouge s il y en a) ; la
-- liste est lue a la premiere demande, quelle que soit la page ouverte
local function badge()
    prime()
    if not st.loaded then return nil end
    local m = getModel()
    if m.active == 0 then return nil end
    local s = m.under .. " / " .. m.active
    if m.under > 0 then return BADGE_RED .. s .. "|r" end
    return s
end

AH.AddPage({
    key = "mine", order = 50,
    label = function() return L.MINE_TITLE end,
    badge = badge,
    build = pageBuild, show = pageShow, refresh = pageRefresh,
})

local function plural(n, one, many)
    if n == 1 then return one end
    return format(many, n)
end

local function tile()
    prime()
    local m = getModel()
    if not st.loaded then return { label = L.MINE_TITLE, value = L.MINE_TILE_WAIT, sub = L.MINE_LOADING } end
    local sub = L.MINE_N_UNDER0
    if m.under > 0 then sub = TILE_RED .. plural(m.under, L.MINE_N_UNDER1, L.MINE_N_UNDER) .. "|r" end
    if m.sold > 0 then sub = sub .. " · " .. plural(m.sold, L.MINE_N_SOLD1, L.MINE_N_SOLD) end
    return { label = L.MINE_TITLE, value = tostring(m.active), sub = sub }
end

-- objets sous-cotes (par variante) : encheres, plus gros ecart et son vendeur
local function underItems(m)
    local per, order = {}, {}
    for _, g in ipairs(m.groups) do
        if g.status == "under" then
            local e = per[g.vk]
            if not e then
                e = { id = g.id, vk = g.vk, name = g.name, n = 0, gk = g.gk }
                per[g.vk] = e
                order[#order + 1] = e
            end
            e.n = e.n + g.n
            local by = g.price - g.info.low
            if not e.by or by > e.by then e.by, e.owner = by, AH.str(g.info.owner) end
        end
    end
    return order
end

local function todoSub(e)
    local by
    if e.owner then by = format(L.MINE_TODO_BY, e.owner, AH.Money(e.by))
    else by = format(L.MINE_TODO_BY_ANON, AH.Money(e.by)) end
    return by .. " · " .. format(L.MINE_TODO_CANCEL, tabName())
end

local function todoOpen(gk) return function() openPage(gk) end end

local function todoMaybe(m)
    for _, g in ipairs(m.groups) do
        if g.status == "maybe" then
            return { text = format(L.MINE_TODO_MAYBE, m.maybe), sub = L.MINE_TODO_MAYBE_SUB, button = L.MINE_SEE,
                     onClick = todoOpen(g.gk), prio = 30, item = g.id }
        end
    end
end

local function todo()
    prime()
    local m = getModel()
    local out = {}
    if not st.loaded then return out end
    local items = underItems(m)
    if #items > TODO_ITEMS then
        local names = {}
        for i = 1, TODO_ITEMS do names[i] = itemText(items[i]) end
        local more = #items - TODO_ITEMS
        local list = format(more == 1 and L.MINE_TODO_MORE1 or L.MINE_TODO_MORE, table.concat(names, L.MINE_LIST_SEP), more)
        out[1] = { text = format(L.MINE_TODO_ALL, m.under), sub = list .. " · " .. format(L.MINE_TODO_CANCEL, tabName()),
                   button = L.MINE_SEE, onClick = todoOpen(items[1].gk), prio = 60 }
    elseif #items > 0 then
        for _, e in ipairs(items) do
            out[#out + 1] = { text = format(e.n == 1 and L.MINE_TODO_ITEM1 or L.MINE_TODO_ITEM, itemText(e), e.n),
                              sub = todoSub(e), button = L.MINE_SEE, onClick = todoOpen(e.gk), prio = 60, item = e.id }
        end
    elseif m.maybe > 0 then
        out[1] = todoMaybe(m)
    end
    return out
end

AH.AddSummary({ key = "mine", order = 20, page = "mine", tile = tile, todo = todo })

---------------------------------------------------------------------------
-- Evenements
---------------------------------------------------------------------------

local function shown() return AH.Shown and AH.Shown("mine") end

-- requete differee (vente creee ou annulee) : une minuterie a la fois ;
-- partie seulement si notre page ou notre compagnon est encore la et que
-- leur liste des ventes n est pas a l ecran
local function queryLater()
    st.timer = nil
    if st.stale and shown() and mayQuery() then query() end
end

-- liste a jour, encheres creees ou annulees
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event)
    if ns.ModuleOff("hv", ev) then return end
    if event == "OWNED_AUCTIONS_UPDATED" then
        -- reponse a notre requete ou a celle de Blizzard : liste a jour
        st.queriedAt, st.stale = GetTime(), false
        readOwned(true)
        AH.Refresh("mine")
    elseif event == "AUCTION_HOUSE_CLOSED" then
        wipe(queue)
        st.running = nil
        -- prochaine ouverture : liste redemandee, « chargement » d ici la
        -- (st.owned reste lisible : AH.MineGroups, HV ferme)
        st.primed, st.loaded, st.stale, st.waitSince, st.dirty = false, false, true, nil, true
    else
        -- vente creee ou annulee : liste perimee. Leur liste des ventes a
        -- l ecran : Blizzard la redemande lui-meme apres une annulation (et
        -- a son prochain affichage), notre ecoute suffit. Sinon, notre page
        -- ou notre compagnon affiche : redemandee dans 1 s ; ni l un ni
        -- l autre : au prochain affichage (ou par l Accueil)
        st.stale = true
        if shown() and not st.timer and not blizzOwns() then
            st.timer = true
            C_Timer.After(1, queryLater)
        end
    end
end)
for _, e in ipairs({ "OWNED_AUCTIONS_UPDATED", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_CANCELED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
-- file des verifications : avance meme si rien n est affiche ; une fois
-- finie (derniere reponse arrivee, HV ferme, combat), on redessine
local acc = 0
ev:SetScript("OnUpdate", function(_, dt)
    if not isBusy() then
        if st.busySeen then
            st.busySeen = nil
            AH.Refresh("mine")
        end
        return
    end
    acc = acc + dt
    if acc < 0.1 then return end
    acc = 0
    stepQueue()
end)

-- banc d essai
AH._mine = { read = readOwned, check = startCheck, step = function() stepQueue() end, checks = checks, queue = queue,
             running = function() return st.running end, model = getModel, state = st, page = P, comp = Cp,
             owns = blizzOwns, sorts = ownedSorts }
