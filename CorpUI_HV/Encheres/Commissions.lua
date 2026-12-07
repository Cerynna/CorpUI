--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : page Commissions de la vue plein format
    (Plein.lua, cle "writs", ordre 30 ; 06/12, page plein format le 07/12)

    Les commissions d artisan de Forever : des objets vendus a l HV qui
    lancent une quete journaliere, livrer un objet fabrique a un client
    (pas besoin du metier). Reputation avec l intendance du camp
    (Administration commerciale d Azeroth 2586, Transports logistiques
    Durotar 2587) selon le niveau : compagnon 75, expert 125, artisan 200
    (guides de Forever), plus un bonus de reputation (compteur de la page).
    Pour chaque commission du camp (CommissionsDonnees.lua, 150) :
      - la commission : la moins chere au dernier scan ; 0 si elle est dans
        les sacs ou si la quete est deja prise ;
      - l objet demande : le moins cher entre l HV (echelle des prix, n
        exemplaires) et la fabrication quand un perso du compte connait la
        recette (composants au prix de l HV ou du marchand, module Metiers,
        case de la page) ; 0 s il est dans les sacs ;
      - le cout pour 100 points de reputation : tri de depart du tableau.
    Un objet absent du dernier scan complet n est plus en vente : sa
    commission n a pas de prix (case "Pas en vente aussi" : en bas).
    Commissions scellees (une commission au hasard du niveau) : leur prix
    plus le cout moyen de l objet demande sur les commissions du paquet
    qui ont un prix.
    Journaliere deja rendue aujourd hui : apres les autres, grisee (ou
    cachee).

    Page : en-tete (titre, intendance, niveau de reputation et barre, plan
    du jour pour le niveau suivant ; le niveau prend la largeur de son
    texte, le plan le reste, et son infobulle le montre en entier s il est
    coupe), filtres (recherche dans le nom de la commission et dans celui
    de l objet demande, infobulle du champ ; bonus de reputation en
    compteur, chaque cran recalcule seulement la reputation de la derniere
    liste ; cases Fabrication / Cacher les faites / Pas en
    vente aussi), sous-entrees du menu Toutes / Compagnon / Expert /
    Artisan (all, t1, t2, t3, avec leur nombre ; le niveau choisi reste
    dans db.writs.tier), tableau a colonnes triables (tri garde dans
    db.writs.sortCol / sortDesc ; niveau et objet demande coupes : leur
    texte entier en infobulle) et bandeau de la commission choisie (4e
    ligne : le client, ou le total pour une scellee), avec
    ses boutons : chercher la commission ou l objet (fil d achat de
    Fil.lua, AH.StartFeed ; sinon AH.Search), liste d achats, point sur la
    carte. Raccourcis sur les lignes : Maj-clic l objet demande, Ctrl-clic
    point sur la carte chez le client, clic droit la commission et l objet
    (ou ses composants) dans la liste d achats "Commissions" (page Listes
    d achats). Aucun achat (interdit aux addons).
    Regroupement (liste deroulante « Regrouper », db.writs.group : none,
    npc, zone ; 07/12, idee de joueur : tout faire d un coup chez le meme
    client) : rien (le tableau ci-dessus, inchange), par PNJ (le client a
    qui on livre) ou par zone. Les filtres (niveau, recherche, cases,
    bonus) passent avant. Une ligne d en-tete par groupe, en or : nom du
    PNJ (celui du jeu s il est deja en cache, dans sa langue, par
    C_TooltipInfo.GetHyperlink ; sinon le nom anglais des donnees, sinon
    « PNJ <numero> »), zone, nombre de commissions, et pour celles a faire
    (rang 1 : un prix, pas rendue aujourd hui) prix des commissions, cout
    des objets, total et cout pour 100 rep. ; grisee s il n y en a aucune.
    Ses commissions suivent. Les en-tetes se trient par la colonne choisie
    (valeur du groupe), les commissions dans leur groupe comme sans
    regroupement ; clients inconnus (un groupe par zone), puis scellees,
    toujours en dernier. En-tete choisi : bandeau du groupe (commissions,
    total, reputation, lieu) avec « Tout chercher » (fil d achat : les
    commissions et objets a acheter du groupe, Ensuite = les suivants),
    liste d achats (tout le groupe d un coup), point sur la carte chez le
    PNJ. Raccourcis de l en-tete : Maj-clic tout chercher, Ctrl-clic carte,
    clic droit liste d achats.
    Accueil (AH.AddSummary "writs", ordre 40) : tuile du meilleur prix pour
    100 rep. du jour, et tache "la moins chere du jour" (bouton : la page,
    Toutes, sans recherche, la ligne choisie ; clic sur la ligne de la
    tache : la page sur Toutes).
    Calcul hors de la page (badge du menu, Accueil) : liste gardee 30 s,
    15 s apres un changement (sacs, quetes, recherches a l HV), refaite
    une fois a la fin d un scan complet.
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local AH = ns.AH
local issecret = issecretvalue or function() return false end

local num, str = AH.num, AH.str

local REP = { 75, 125, 200 }                      -- compagnon, expert, artisan
local TIER_HEX = { "1eff00", "4da6ff", "c080ff" }
local TIER_RGB = { { 0.12, 1, 0 }, { 0.30, 0.65, 1 }, { 0.75, 0.50, 1 } }
local FACTION = { H = 2587, A = 2586 }            -- Durotar, Azeroth
local EXALTED = 8
local NO_GATHER = {}                              -- couts en or : pas de recolte gratuite
local SUB_TIER = { all = 0, t1 = 1, t2 = 2, t3 = 3 }
local TIER_SUB = { [0] = "all", "t1", "t2", "t3" }
local RECOMPUTE = 5      -- page affichee : liste refaite toutes les 5 s (et aussitot apres un changement)
local IDLE = 30          -- ailleurs (badge du menu, Accueil) : 30 s
local IDLE_DIRTY = 15    -- ailleurs, apres un changement : 15 s (pas a chaque recherche a l HV)
local FEED_NEXT = 5      -- commissions suivantes proposees au fil d achat
local NAME_RETRY = 60    -- nom d un PNJ pas encore en cache : redemande au jeu au plus toutes les 60 s
local TIP_KIDS = 8       -- commissions listees dans l infobulle d un groupe
local GROUP_W = 110      -- liste deroulante « Regrouper »

-- mesures (page de 614 x 492 ; maquette a l echelle 1,25)
local ROW_H = AH.ROW_H or 24             -- ligne commune des tableaux (Widgets.lua)
local DETAIL_H = 134
local BAR_H = 8
local GAP = 8
local SEARCH_W, SEARCH_MIN = AH.FILTER_W or 150, 120   -- champ de filtre commun
local STEP_W = 64
local STAND_W, STAND_MAX = 190, 300   -- niveau de reputation : avant mesure, au plus
local PLAN_GAP = 8

local GRAY = { 0.62, 0.60, 0.66 }
local WHITE = { 1, 1, 1 }
local GOOD = (AH.TINT and AH.TINT.good) or { 0.44, 0.88, 0.54 }      -- vert des gains
local MID = { 1, 0.82, 0 }
local HIGH = { 1, 0.60, 0.25 }
local BAR_RGB = (AH.TINT and AH.TINT.badge) or { 0.56, 0.82, 0.415 } -- barres (#8fd16a)

local W = {}            -- outils (banc d essai : AH._writs)

---------------------------------------------------------------------------
-- Donnees
---------------------------------------------------------------------------

local list               -- commissions decodees, par numero
local producers          -- objet -> { recettes qui le fabriquent }

function W.List()
    if list then return list end
    list = {}
    local D = ns.WritData
    if type(D) ~= "table" or type(D.writs) ~= "table" then return list end
    for id, raw in pairs(D.writs) do
        local f = {}
        for v in (raw .. ","):gmatch("([^,]*),") do f[#f + 1] = v end
        list[#list + 1] = { writ = id, quest = tonumber(f[1]), tier = tonumber(f[2]) or 1, item = tonumber(f[3]),
                            qty = tonumber(f[4]) or 1, side = f[5] ~= "" and f[5] or nil, skill = tonumber(f[6]),
                            map = tonumber(f[7]), x = tonumber(f[8]), y = tonumber(f[9]), npc = tonumber(f[10]) }
    end
    table.sort(list, function(a, b) return a.writ < b.writ end)
    return list
end

-- recettes (module Metiers) qui fabriquent les objets demandes ; rien
-- n est garde tant que les recettes manquent (module Metiers absent)
local function recipesFor(item)
    if not producers then
        local data = ns.CraftData and ns.CraftData.recipes
        if type(data) ~= "table" then return nil end
        producers = {}
        local want = {}
        for _, w in ipairs(W.List()) do want[w.item] = true end
        for rid, raw in pairs(data) do
            local out = type(raw) == "string" and tonumber(raw:match("^[^,]*,[^,]*,[^,]*,[^,]*,(%d+),"))
            if out and want[out] then
                local t = producers[out] or {}
                t[#t + 1] = rid
                producers[out] = t
            end
        end
    end
    return producers[item]
end

-- reglages : db.writs = { bonus, tier, craft, hideDone, all, sortCol,
-- sortDesc, group ("none", "npc", "zone") }
local function opts()
    local db = AH.DB()
    if not db then return nil end
    if type(db.writs) ~= "table" then db.writs = {} end
    local o = db.writs
    if type(o.bonus) ~= "number" then o.bonus = 0 end
    if o.tier ~= 0 and o.tier ~= 1 and o.tier ~= 2 and o.tier ~= 3 then o.tier = 0 end
    if o.craft == nil then o.craft = true end
    if o.hideDone == nil then o.hideDone = false end
    if o.all == nil then o.all = false end
    if o.group ~= "none" and o.group ~= "npc" and o.group ~= "zone" then o.group = "none" end
    return o
end
W.Opts = opts

function W.Side()
    local f = str(AH.call(UnitFactionGroup, "player"))
    if f == "Horde" then return "H" elseif f == "Alliance" then return "A" end
end

function W.Rep(tier, o)
    return math.floor((REP[tier] or 0) * (1 + ((o and o.bonus) or 0) / 100))
end

---------------------------------------------------------------------------
-- Calcul
---------------------------------------------------------------------------

-- achat de n exemplaires a l HV (echelle du dernier releve) : cout, prix
-- du plus cher pris et exemplaires en vente ; nil (et le dernier prix vu)
-- si l objet n etait pas dans le dernier scan complet ; nil, dernier prix
-- et exemplaires en vente s il n y en a pas assez
local function ahBuy(id, n, lastScan)
    local v = ns.AHValues and ns.AHValues(id)
    if not v then return nil end
    if lastScan and num(v.seen) and v.seen < lastScan - 120 then return nil, v.min end
    local lad = v.lad or { { v.min, v.qty } }
    local cost, got, top = 0, 0, 0
    for _, lv in ipairs(lad) do
        if got >= n then break end
        local take = math.min(lv[2], n - got)
        cost, got, top = cost + take * lv[1], got + take, lv[1]
    end
    if got < n then return nil, v.min, num(v.qty) end
    return cost, top, num(v.qty)
end
W.AHBuy = ahBuy

-- fabrication la moins chere de n exemplaires par un perso qui connait la
-- recette : { cost, spell, who, n (fabrications), recipe, parts } ou nil ;
-- 2e valeur : vrai si un perso connait au moins une recette de l objet
local function craftOf(item, n, ctx)
    local S = ns.CraftSkill
    if not (ctx and S and S.Recipe and S.Cost) then return nil, false end
    local best, known = nil, false
    for _, rid in ipairs(recipesFor(item) or {}) do
        local who = ctx.known[rid]
        local r = who and S.Recipe(rid)
        if r then
            known = true
            local unit, missing, parts = S.Cost(r, NO_GATHER)
            if missing == 0 then
                local crafts = math.ceil(n / math.max(1, r.count or 1))
                local c = unit * crafts
                if not best or c < best.cost then
                    best = { cost = c, spell = rid, who = who, n = crafts, recipe = r, parts = parts }
                end
            end
        end
    end
    return best, known
end

local function questDone(q)
    local fn = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    local v = q and fn and AH.call(fn, q)
    return not issecret(v) and v == true
end

local function inLog(q)
    local fn = C_QuestLog and C_QuestLog.GetLogIndexForQuestID
    local v = q and fn and num(AH.call(fn, q))
    return v ~= nil and v > 0
end

-- fabrication de l objet demande (case Fabrication cochee) : la moins
-- chere remplace l achat a l HV ; r.craftAny la garde meme plus chere
local function evalCraft(r, w, ctx)
    local craft, known = craftOf(w.item, w.qty, ctx)
    r.craftAny, r.craftKnown, r.craftCtx = craft, known, ctx ~= nil
    if craft and (not r.itemBuy or craft.cost < r.itemBuy) then
        r.itemBuy, r.itemSrc, r.craft = craft.cost, "craft", craft
    end
end

-- cout total et cout pour 100 rep. d une ligne, d apres r.rep
local function price(r)
    if r.writCost and r.itemCost and r.rep > 0 then
        r.cost = r.writCost + r.itemCost
        r.per = r.cost * 100 / r.rep
    else
        r.cost, r.per = nil, nil
    end
end

-- une commission : { w, id, tier, rep, done, writCost, writSrc, writTop,
-- writLast, writQty, itemCost, itemSrc, itemTop, itemLast, itemQty, itemAh,
-- itemBuy, craft, craftAny, craftKnown, craftCtx, cost, per } ; itemBuy =
-- cout pour l obtenir (HV ou fabrication), sans les sacs ; writQty /
-- itemQty : exemplaires en vente au dernier scan ; craftCtx : faux si les
-- donnees du module Metiers manquaient (rien n a pu etre verifie)
-- writSrc : ah, bags, active (quete prise) ; itemSrc : ah, craft, bags
local function evaluate(w, o, lastScan, ctx)
    local r = { w = w, id = w.writ, tier = w.tier, rep = W.Rep(w.tier, o), done = questDone(w.quest) }
    if inLog(w.quest) then
        r.writCost, r.writSrc = 0, "active"
    elseif ns.ItemCount(w.writ) > 0 then
        r.writCost, r.writSrc = 0, "bags"
    else
        local c, top, n = ahBuy(w.writ, 1, lastScan)
        r.writQty = n
        if c then r.writCost, r.writSrc, r.writTop = c, "ah", top else r.writLast = top end
    end
    local c, top, n = ahBuy(w.item, w.qty, lastScan)
    r.itemQty = n
    if c then r.itemAh, r.itemBuy, r.itemSrc, r.itemTop = c, c, "ah", top else r.itemLast = top end
    if o.craft then evalCraft(r, w, ctx) end
    r.itemCost = r.itemBuy
    if ns.ItemCount(w.item) >= w.qty then r.itemCost, r.itemSrc = 0, "bags" end
    price(r)
    return r
end
W.Evaluate = evaluate

-- commission scellee : prix (0 dans les sacs) + cout moyen de l objet sur
-- les commissions du niveau qui ont un prix
local function evaluateSealed(id, tier, o, lastScan, pool, size)
    local r = { id = id, tier = tier, rep = W.Rep(tier, o), sealed = true, n = #pool, size = size }
    if ns.ItemCount(id) > 0 then
        r.writCost, r.writSrc = 0, "bags"
    else
        local c, top, n = ahBuy(id, 1, lastScan)
        r.writQty = n
        if c then r.writCost, r.writSrc, r.writTop = c, "ah", top else r.writLast = top end
    end
    if #pool > 0 then
        local sum, lo, hi = 0, nil, nil
        for _, v in ipairs(pool) do
            sum = sum + v
            lo, hi = math.min(lo or v, v), math.max(hi or v, v)
        end
        r.itemCost, r.lo, r.hi = sum / #pool, lo, hi
    end
    price(r)
    return r
end

local ctxCache, ctxAt

local function rank(r)
    if not r.per then return 3 end
    if r.done then return 2 end
    return 1
end

local function byRank(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.per and b.per and a.per ~= b.per then return a.per < b.per end
    if a.tier ~= b.tier then return a.tier < b.tier end
    return a.id < b.id
end

-- toutes les lignes du camp (scellees comprises), triees : celles qui ont
-- un prix (cout pour 100 rep.), puis rendues aujourd hui, puis sans prix
function W.Compute(o)
    o = o or opts()
    if not o then return {} end
    local info = ns.AHScanInfo and ns.AHScanInfo()
    local lastScan = info and num(info.lastScan)
    local F = AH.Fab
    local ctx
    if o.craft and F and F.Ready() then
        local now = GetTime()
        if not ctxCache or now - (ctxAt or 0) > 60 then ctxCache, ctxAt = F.Context(), now end
        ctx = ctxCache
    end
    local side = W.Side()
    local out, pools, sizes = {}, { {}, {}, {} }, { 0, 0, 0 }
    for _, w in ipairs(W.List()) do
        local r = evaluate(w, o, lastScan, ctx)
        -- paquet scelle : toutes les commissions du niveau, les deux camps
        sizes[w.tier] = (sizes[w.tier] or 0) + 1
        if r.itemBuy and pools[w.tier] then table.insert(pools[w.tier], r.itemBuy) end
        if not w.side or not side or w.side == side then out[#out + 1] = r end
    end
    for id, tier in pairs((ns.WritData and ns.WritData.sealed) or {}) do
        if pools[tier] then out[#out + 1] = evaluateSealed(id, tier, o, lastScan, pools[tier], sizes[tier]) end
    end
    for _, r in ipairs(out) do r.rank = rank(r) end
    table.sort(out, byRank)
    return out
end

-- recherche : nom de la commission ou de l objet demande (sans casse)
local function matches(r, q)
    if not q then return true end
    if string.lower(AH.ItemLabel(r.id)):find(q, 1, true) then return true end
    return r.w ~= nil and string.lower(AH.ItemLabel(r.w.item)):find(q, 1, true) ~= nil
end

-- lignes montrees : filtres de la page (niveau, faites, sans prix,
-- recherche) ; counts : nombre par niveau (0 : tous), sans la recherche
function W.Shown(rows, o, query)
    local q = type(query) == "string" and query ~= "" and string.lower(query) or nil
    local out, counts = {}, { [0] = 0, 0, 0, 0 }
    for _, r in ipairs(rows) do
        local keep = (r.per or o.all) and not (r.done and o.hideDone)
        if keep then
            counts[0] = counts[0] + 1
            counts[r.tier] = (counts[r.tier] or 0) + 1
            if (o.tier == 0 or o.tier == r.tier) and matches(r, q) then out[#out + 1] = r end
        end
    end
    return out, counts
end

-- reputation du camp : { name, reaction, label, cur, max, next (libelle
-- du niveau suivant), missing } ou nil (faction pas encore rencontree)
local function standingLabel(reaction)
    local key = "FACTION_STANDING_LABEL" .. reaction
    local t = GetText and str(AH.call(GetText, key, num(AH.call(UnitSex, "player"))))
    return t or str(_G[key]) or tostring(reaction)
end

function W.Standing()
    local side = W.Side()
    local fid = side and FACTION[side]
    local fn = C_Reputation and C_Reputation.GetFactionDataByID
    local d = fid and fn and AH.call(fn, fid)
    if type(d) ~= "table" then return nil, fid end
    local name, reaction = str(d.name), num(d.reaction)
    local cur, lo, hi = num(d.currentStanding), num(d.currentReactionThreshold), num(d.nextReactionThreshold)
    if not (name and name ~= "" and reaction and cur and lo and hi) then return nil, fid end
    local s = { name = name, reaction = reaction, label = standingLabel(reaction), cur = cur - lo, max = hi - lo }
    if reaction < EXALTED then
        s.next = standingLabel(reaction + 1)
        s.missing = math.max(0, hi - cur)
    end
    return s, fid
end

-- les commissions du jour les moins cheres pour combler `missing` :
-- nombre, reputation, cout (lignes de rang 1, pas les scellees)
function W.Plan(rows, missing)
    local n, rep, cost = 0, 0, 0
    for _, r in ipairs(rows) do
        if rep >= missing then break end
        if r.rank == 1 and not r.sealed then
            n, rep, cost = n + 1, rep + r.rep, cost + r.cost
        end
    end
    return n, rep, cost
end

-- liste du jour, gardee RECOMPUTE s (sauf changement : W.dirty) ; partagee
-- par la page, son badge, ses sous-entrees et l Accueil
local rows = {}                -- derniere liste calculee
local builtAt, dirty = nil, true
local stamp = 0                -- numero de la derniere liste calculee
local median                   -- mediane des couts pour 100 rep. (couleurs)

-- apres un calcul : mediane des couts pour 100 rep., nouveau numero
local function finish()
    local pers = {}
    for _, r in ipairs(rows) do
        if r.rank == 1 then pers[#pers + 1] = r.per end
    end
    table.sort(pers)
    median = pers[math.max(1, math.ceil(#pers / 2))]
    stamp = stamp + 1
end

local function computeRows(o)
    rows = W.Compute(o)
    finish()
end

-- idle : appel hors de la page (badge du menu chaque seconde, Accueil) :
-- liste gardee IDLE s, IDLE_DIRTY s apres un changement (une serie de
-- recherches a l HV ne la fait pas refaire toutes les 5 s) ; page
-- affichee : RECOMPUTE s, aussitot apres un changement
function W.Rows(force, idle)
    local o = opts()
    if not o then return rows end
    local now = GetTime()
    local age = builtAt and now - builtAt
    local need
    if force or not age then
        need = true
    elseif idle then
        need = age > IDLE or (dirty and age > IDLE_DIRTY)
    else
        need = dirty or age > RECOMPUTE
    end
    if need then
        builtAt, dirty = now, false
        computeRows(o)
    end
    return rows
end

-- bonus de reputation change (chaque cran du compteur) : seule la
-- reputation bouge, donc le cout pour 100 rep., le rang, l ordre et la
-- mediane ; les prix de la derniere liste restent (pas de reevaluation
-- des 150 commissions par cran). Faux : pas de liste a jour, a refaire
function W.Rebonus(o)
    if dirty or not builtAt or #rows == 0 or not o then return false end
    for _, r in ipairs(rows) do
        r.rep = W.Rep(r.tier, o)
        price(r)
        r.rank = rank(r)
    end
    table.sort(rows, byRank)
    finish()
    return true
end

-- la moins chere du jour (rang 1, pas une scellee) ou nil
function W.Best(rs)
    for _, r in ipairs(rs or W.Rows(false, true)) do
        if r.rank == 1 and not r.sealed then return r end
    end
end

---------------------------------------------------------------------------
-- Textes
---------------------------------------------------------------------------

local function M(c) return AH.Money(c) end

local function hexOf(c)
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
        math.floor(c[3] * 255 + 0.5))
end

local function tierName(t)
    return L["WRIT_TIER" .. tostring(t)] or "?"
end

local function tierTag(t)
    return "|cff" .. (TIER_HEX[t] or "ffffff") .. tierName(t) .. "|r"
end

local function big(n)
    n = math.floor((n or 0) + 0.5)
    return str(AH.call(BreakUpLargeNumbers, n)) or tostring(n)
end

local function label(r)
    return AH.ItemLabel(r.sealed and r.id or r.w.item)
end

local function zoneName(map)
    local info = map and C_Map and C_Map.GetMapInfo and AH.call(C_Map.GetMapInfo, map)
    local n = type(info) == "table" and str(info.name)
    return n or ("#" .. tostring(map))
end

local function coords(w)
    return string.format("%.1f, %.1f", w.x, w.y)
end

local function factionName(fid)
    if fid == FACTION.A then return L.WRIT_FACTION_A end
    if fid == FACTION.H then return L.WRIT_FACTION_H end
    return ""
end

-- niveau de reputation court : « Amicale 650 / 6 000 » (Exalte : le nom)
function W.StandingShort(s)
    if not s then return L.WRIT_NOT_MET end
    local lab = hexOf(C.gold) .. s.label .. "|r"
    if not s.missing then return lab end
    return lab .. " " .. big(s.cur) .. " / " .. big(s.max)
end

-- plan du jour pour le niveau suivant ("" : Exalte ou pas rencontree)
function W.PlanText(s, rs)
    if not (s and s.missing and s.missing > 0) then return "" end
    local n, rep, cost = W.Plan(rs, s.missing)
    if n == 0 then return string.format(L.WRIT_PLAN_NONE, big(s.missing), s.next) end
    if rep >= s.missing then return string.format(L.WRIT_PLAN, big(s.missing), s.next, n, M(cost)) end
    return string.format(L.WRIT_PLAN_PART, big(s.missing), s.next, big(rep), n, M(cost))
end

-- cout pour 100 rep. : vert sous 3/4 de la mediane, jaune jusqu a 5/4, orange
local function perColor(r)
    if median and median > 0 then
        if r.per <= median * 0.75 then return GOOD elseif r.per > median * 1.25 then return HIGH end
    end
    return MID
end

-- qui fabrique : « Ceryn, Alchimie »
local function whoText(craft)
    local who = table.concat(craft.who or {}, ", ")
    local F = AH.Fab
    local skill = craft.recipe and craft.recipe.skill
    if skill and F and F.ProfName then
        local p = str(AH.call(F.ProfName, skill))
        if p and p ~= "" then who = who .. ", " .. p end
    end
    return who
end

-- lignes de l infobulle (format de AH.ItemTip)
function W.TipLines(r, standing)
    local out = {}
    local fname = standing and standing.name or "?"
    out[#out + 1] = { string.format(L.WRIT_TIP_TIER, tierTag(r.tier), big(r.rep), fname), 1, 0.82, 0 }
    if r.sealed then
        out[#out + 1] = { string.format(L.WRIT_TIP_SEALED, r.size or 0), 0.8, 0.8, 0.8 }
    end
    if r.writSrc == "ah" then out[#out + 1] = { string.format(L.WRIT_TIP_WRIT_AH, M(r.writCost)), 1, 1, 1 }
    elseif r.writSrc == "bags" then out[#out + 1] = { L.WRIT_TIP_WRIT_BAGS, GOOD[1], GOOD[2], GOOD[3] }
    elseif r.writSrc == "active" then out[#out + 1] = { L.WRIT_TIP_WRIT_ACTIVE, GOOD[1], GOOD[2], GOOD[3] }
    elseif r.writLast then out[#out + 1] = { string.format(L.WRIT_TIP_WRIT_GONE, M(r.writLast)), 1, 0.6, 0.25 }
    else out[#out + 1] = { L.WRIT_TIP_WRIT_NEVER, 1, 0.6, 0.25 } end
    if r.sealed then
        if r.itemCost then
            out[#out + 1] = { string.format(L.WRIT_TIP_MEAN, M(r.itemCost), M(r.lo), M(r.hi), r.n, r.size or 0), 1, 1, 1 }
        end
    else
        local w = r.w
        local what = AH.ItemLabel(w.item) .. (w.qty > 1 and (" x" .. w.qty) or "")
        out[#out + 1] = { string.format(L.WRIT_TIP_ITEM, what), 1, 0.82, 0 }
        local have = ns.ItemCount(w.item)
        if have > 0 then out[#out + 1] = { string.format(L.WRIT_TIP_ITEM_BAGS, have), GOOD[1], GOOD[2], GOOD[3] } end
        if r.itemAh then
            out[#out + 1] = { string.format(L.WRIT_TIP_ITEM_AH, M(r.itemAh), r.itemQty or w.qty), 1, 1, 1 }
        elseif r.itemLast then
            out[#out + 1] = { string.format(L.WRIT_TIP_ITEM_GONE, M(r.itemLast)), 1, 0.6, 0.25 }
        end
        if r.craft then
            out[#out + 1] = { string.format(L.WRIT_TIP_ITEM_CRAFT, M(r.craft.cost), table.concat(r.craft.who, ", ")), GOOD[1], GOOD[2], GOOD[3] }
        end
        if w.map and w.x then
            out[#out + 1] = { string.format(L.WRIT_TIP_PLACE, zoneName(w.map), coords(w)), 0.8, 0.8, 0.8 }
        else
            out[#out + 1] = { L.WRIT_TIP_NOPLACE, 0.6, 0.6, 0.6 }
        end
    end
    if r.per then
        out[#out + 1] = { string.format(L.WRIT_TIP_TOTAL, M(r.cost), M(r.per)), GOOD[1], GOOD[2], GOOD[3] }
    end
    if r.done then out[#out + 1] = { L.WRIT_TIP_DONE, 1, 0.6, 0.25 } end
    out[#out + 1] = { r.sealed and L.WRIT_TIP_CLICK_SEALED or L.WRIT_TIP_CLICK, 0.7, 0.7, 0.7 }
    return out
end

-- bandeau : la commission (prix et exemplaires en vente, ou son etat)
local function writLine(r)
    if r.writSrc == "ah" then return string.format(L.WRIT_D_AH, M(r.writCost), r.writQty or 1) end
    if r.writSrc == "bags" then return L.WRIT_D_BAGS end
    if r.writSrc == "active" then return L.WRIT_D_ACTIVE end
    if r.writLast then return string.format(L.WRIT_D_GONE, M(r.writLast)) end
    return L.WRIT_D_NEVER
end

-- bandeau : l objet demande (scellee : cout moyen du niveau)
local function itemLine(r)
    if r.sealed then
        if not r.itemCost then return L.WRIT_D_MEAN_NONE end
        return string.format(L.WRIT_D_MEAN, M(r.itemCost), M(r.lo), M(r.hi), r.n, r.size or 0)
    end
    if r.itemSrc == "bags" then return string.format(L.WRIT_D_ITEM_BAGS, ns.ItemCount(r.w.item)) end
    if r.itemAh then return string.format(L.WRIT_D_AH, M(r.itemAh), r.itemQty or r.w.qty) end
    if r.itemLast then return string.format(L.WRIT_D_GONE, M(r.itemLast)) end
    return L.WRIT_D_NEVER_ITEM
end

-- bandeau : la fabrication de l objet demande
local function craftLine(r, o)
    if not (o and o.craft) then return L.WRIT_D_CRAFT_OFF end
    if r.craft then return string.format(L.WRIT_D_CRAFT_YES, M(r.craft.cost), whoText(r.craft)) end
    if r.craftAny then return string.format(L.WRIT_D_CRAFT_MORE, M(r.craftAny.cost), whoText(r.craftAny)) end
    -- sans les donnees du module Metiers, rien n a pu etre verifie
    if not r.craftCtx then return L.WRIT_D_CRAFT_NODATA end
    if not recipesFor(r.w.item) then return L.WRIT_D_CRAFT_NONE end
    if r.craftKnown then return L.WRIT_D_CRAFT_NOPRICE end
    return L.WRIT_D_CRAFT_UNKNOWN
end

-- lignes du bandeau : paires { libelle, valeur }
function W.DetailLines(r, o)
    local out = { { L.WRIT_D_WRIT, writLine(r) }, { L.WRIT_D_ITEM, itemLine(r) } }
    if r.sealed then
        out[3] = { L.WRIT_D_SEALED_L, string.format(L.WRIT_D_SEALED, r.size or 0) }
        out[4] = { L.WRIT_D_TOTAL, r.per and (M(r.cost) .. " · " .. string.format(L.WRIT_PER, M(r.per))) or "—" }
        return out
    end
    local w = r.w
    out[3] = { L.WRIT_D_CRAFT, craftLine(r, o) }
    out[4] = { L.WRIT_D_PLACE, (w.map and w.x) and (zoneName(w.map) .. " (" .. coords(w) .. ")") or L.WRIT_D_NOPLACE }
    return out
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------

-- point sur la carte chez le client (bouton, Ctrl-clic)
function W.Waypoint(r)
    local w = r and r.w
    if not (w and w.map and w.x and w.y) then ns.Say(L.WRIT_NO_PLACE) return end
    local P = UiMapPoint
    if not (C_Map and C_Map.SetUserWaypoint and type(P) == "table" and P.CreateFromCoordinates) then
        ns.Say(L.WRIT_NO_WAYPOINT)
        return
    end
    local okp, point = pcall(P.CreateFromCoordinates, w.map, w.x / 100, w.y / 100)
    local ok, set = false, nil
    if okp and point then ok, set = pcall(C_Map.SetUserWaypoint, point) end
    if not ok or set == false then ns.Say(L.WRIT_NO_WAYPOINT) return end
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true) end
    ns.Say(string.format(L.WRIT_WAYPOINT, zoneName(w.map), coords(w)))
end

-- ce qu il faut acheter a l HV : la commission, l objet ou les composants
-- d une fabrication ; { { id, n, prix max } }, fournitures des marchands
local function shoppingOf(r)
    local add, vendor = {}, {}
    if r.writSrc == "ah" then add[#add + 1] = { r.id, 1, r.writTop } end
    if not r.sealed and r.itemSrc == "ah" then
        add[#add + 1] = { r.w.item, r.w.qty, r.itemTop }
    elseif not r.sealed and r.itemSrc == "craft" then
        for _, p in ipairs(r.craft.parts or {}) do
            local n = p[2] * r.craft.n
            if p[4] == "ah" then add[#add + 1] = { p[1], n, p[3] }
            elseif p[4] == "vendor" then vendor[#vendor + 1] = n .. " " .. AH.ItemLabel(p[1]) end
        end
    end
    return add, vendor
end

local function addItems(target, add)
    for _, a in ipairs(add) do
        local max = num(a[3]) and math.ceil(a[3]) or nil
        local found
        for _, it in ipairs(target.items) do
            if it.id == a[1] then
                it.qty = (num(it.qty) or 0) + a[2]
                if max and num(it.max) then it.max = math.max(it.max, max) end
                found = true
                break
            end
        end
        if not found then target.items[#target.items + 1] = { id = a[1], qty = a[2], max = max } end
    end
end

-- bouton, clic droit : ce qu il faut acheter a l HV dans la liste
-- "Commissions" (page Listes d achats) ; marchand : dans le chat
function W.AddToList(r)
    local s = r and AH.ShopDB and AH.ShopDB()
    if not s then return end
    local name = L.WRIT_LIST
    local target
    for _, l in ipairs(s.lists) do
        if l.name == name then target = l break end
    end
    local items = target and target.items or {}
    if r.writSrc == "ah" then
        for _, it in ipairs(items) do
            if it.id == r.id then
                ns.Say(string.format(L.WRIT_LIST_ALREADY, label(r), name))
                return
            end
        end
    end
    local add, vendor = shoppingOf(r)
    if #add == 0 then
        ns.Say(string.format(L.WRIT_LIST_NOTHING, label(r)))
        return
    end
    if not target then
        target = { name = name, items = items }
        s.lists[#s.lists + 1] = target
    end
    addItems(target, add)
    local msg = string.format(L.WRIT_LIST_DONE, label(r), name)
    if #vendor > 0 then msg = msg .. " " .. string.format(L.WRIT_LIST_VENDOR, table.concat(vendor, ", ")) end
    ns.Say(msg)
    if AH.Refresh then AH.Refresh("shop") end
end

local ui = {}

-- fil d achat (Fil.lua, charge apres cette page : lu a l appel) ; sinon
-- la recherche simple
local function startFeed(f)
    if AH.StartFeed then AH.StartFeed(f) else AH.Search(f.id) end
end

-- un fil d achat : la commission (what "writ") ou l objet demande ("item")
function W.FeedOf(r, what)
    local o = opts()
    local f = { source = "writs", page = "writs", sub = TIER_SUB[o and o.tier or 0] }
    if what == "item" and not r.sealed then
        f.id, f.qty = r.w.item, r.w.qty
        f.max = num(r.itemTop) and math.ceil(r.itemTop) or nil
        f.label = string.format(L.WRIT_FEED_ITEM, tierName(r.tier), big(r.rep))
    else
        f.id, f.qty = r.id, 1
        f.max = num(r.writTop) and math.ceil(r.writTop) or nil
        f.label = string.format(L.WRIT_FEED_WRIT, tierName(r.tier), big(r.rep))
    end
    return f
end

-- fil d une commission, avec les suivantes du tableau (« Ensuite »)
local writFeed
local function feedsAfter(r)
    local out, after = {}, false
    local shown = ui.table and ui.table:GetRows() or rows
    for _, x in ipairs(shown) do
        if #out >= FEED_NEXT then break end
        if after and x.rank == 1 and x.writSrc == "ah" then out[#out + 1] = writFeed(x) end
        if x == r or x.id == r.id then after = true end
    end
    return out
end

writFeed = function(r)
    local f = W.FeedOf(r, "writ")
    f.nextFn = function() return feedsAfter(r) end
    return f
end

function W.SearchWrit(r)
    if r then startFeed(writFeed(r)) end
end

function W.SearchItem(r)
    if not r then return end
    if r.sealed then W.SearchWrit(r) return end
    startFeed(W.FeedOf(r, "item"))
end

---------------------------------------------------------------------------
-- Regroupement (par PNJ client ou par zone)
---------------------------------------------------------------------------

-- nom du client : celui du jeu (PNJ deja en cache, dans sa langue), sinon
-- le nom anglais des donnees, sinon « PNJ <numero> » ; le jeu n est
-- redemande qu au bout de NAME_RETRY s (un PNJ demande arrive en cache)
local npcSeen, npcAsked = {}, {}

local function firstLine(data) return data.lines[1].leftText end

local function gameNpcName(id)
    local fn = C_TooltipInfo and C_TooltipInfo.GetHyperlink
    if type(fn) ~= "function" then return nil end
    local ok, data = pcall(fn, string.format("unit:Creature-0-0-0-0-%d-0000000000", id))
    if not ok or type(data) ~= "table" then return nil end
    local ok2, txt = pcall(firstLine, data)
    if not ok2 or issecret(txt) or type(txt) ~= "string" or txt == "" then return nil end
    for _, k in ipairs({ "RETRIEVING_DATA", "UNKNOWN", "UNKNOWNOBJECT" }) do
        if txt == str(rawget(_G, k)) then return nil end
    end
    return txt
end

function W.NpcName(id)
    if not id then return nil end
    local n = npcSeen[id]
    if n then return n end
    local now = GetTime()
    if not npcAsked[id] or now - npcAsked[id] >= NAME_RETRY then
        npcAsked[id] = now
        n = gameNpcName(id)
        if n then
            npcSeen[id] = n
            return n
        end
    end
    local D = ns.WritData and ns.WritData.npcs
    local e = type(D) == "table" and D[id]
    local en = type(e) == "table" and str(e[1])
    if en and en ~= "" then return en end
    return string.format(L.WRIT_NPC_ID, id)
end

-- groupe d une ligne : genre, rang du groupe (1 : PNJ ou zone connus,
-- 2 : client ou lieu inconnu, 3 : scellees), cle
local function groupOf(r, mode)
    if r.sealed then return "sealed", 3, "s" end
    local w = r.w
    if mode == "npc" then
        if w.npc then return "npc", 1, "n" .. w.npc end
        return "unknown", 2, "u" .. tostring(w.map or "?")
    end
    if w.map then return "zone", 1, "z" .. w.map end
    return "unknown", 2, "u?"
end

-- ordre de depart des groupes : PNJ / zones connus par cout pour 100 rep.
-- (sans commission a faire : apres), inconnus par zone, scellees
local function groupOrder(a, b)
    if a.bucket ~= b.bucket then return a.bucket < b.bucket end
    if a.bucket == 2 and (a.map ~= nil) ~= (b.map ~= nil) then return a.map ~= nil end
    if a.bucket == 1 then
        if (a.per ~= nil) ~= (b.per ~= nil) then return a.per ~= nil end
        if a.per and b.per and a.per ~= b.per then return a.per < b.per end
    end
    local na, nb = string.lower(a.bucket == 2 and a.src or a.name), string.lower(b.bucket == 2 and b.src or b.name)
    if na ~= nb then return na < nb end
    return a.id < b.id
end

-- groupes des lignes montrees (W.Shown, dans leur ordre) : { group = true,
-- id (cle du tableau), kind ("npc", "zone", "unknown", "sealed"),
-- bucket, npc, map, x, y, name, src, kids (commissions), n, todo (a faire :
-- rang 1), writCost, itemCost, cost, rep, per (des commissions a faire),
-- minTier, nNpc (par zone : clients connus) }, dans l ordre de depart
function W.Groups(shown, mode)
    local out, by = {}, {}
    for _, r in ipairs(shown or {}) do
        local kind, bucket, key = groupOf(r, mode)
        local g = by[key]
        if not g then
            g = { group = true, id = "g:" .. key, kind = kind, bucket = bucket, kids = {}, n = 0, todo = 0,
                  npcs = {}, nNpc = 0 }
            if kind == "npc" then g.npc = r.w.npc end
            if kind ~= "sealed" then g.map = r.w.map end
            by[key] = g
            out[#out + 1] = g
        end
        local w = r.w
        g.kids[#g.kids + 1] = r
        g.n = g.n + 1
        g.minTier = math.min(g.minTier or r.tier, r.tier)
        -- point sur la carte : chez le PNJ (sa premiere commission placee)
        if (kind == "npc" or kind == "unknown") and not g.x and w.x and w.y then g.x, g.y = w.x, w.y end
        if kind == "zone" and w.npc and not g.npcs[w.npc] then
            g.npcs[w.npc] = true
            g.nNpc = g.nNpc + 1
        end
        if r.rank == 1 then
            g.todo = g.todo + 1
            g.cost = (g.cost or 0) + r.cost
            g.rep = (g.rep or 0) + r.rep
            g.writCost = (g.writCost or 0) + (r.writCost or 0)
            g.itemCost = (g.itemCost or 0) + (r.itemCost or 0)
        end
    end
    for _, g in ipairs(out) do
        if g.rep and g.rep > 0 then g.per = g.cost * 100 / g.rep end
        if g.kind == "npc" then
            g.name, g.src = W.NpcName(g.npc), g.map and zoneName(g.map) or L.WRIT_G_NOPLACE
        elseif g.kind == "zone" then
            g.name, g.src = zoneName(g.map), string.format(L.WRIT_G_CLIENTS, g.nNpc)
        elseif g.kind == "unknown" then
            if mode == "npc" then
                g.name, g.src = L.WRIT_G_UNKNOWN, g.map and zoneName(g.map) or L.WRIT_G_NOPLACE
            else
                g.name, g.src = L.WRIT_G_NOPLACE, ""
            end
        else
            g.name, g.src = L.WRIT_G_SEALED, ""
        end
    end
    table.sort(out, groupOrder)
    return out
end

-- liste du tableau : chaque en-tete suivi de ses commissions
function W.Flat(groups)
    local out = {}
    for _, g in ipairs(groups or {}) do
        out[#out + 1] = g
        for _, r in ipairs(g.kids) do out[#out + 1] = r end
    end
    return out
end

-- le groupe de cette cle dans la derniere liste regroupee de la page
-- (sinon g lui-meme : fil lance avant un nouveau calcul)
local function currentGroup(g)
    for _, x in ipairs(ui.groups or {}) do
        if x.id == g.id then return x end
    end
    return g
end

-- fils d achat d un groupe : commissions et objets a acheter a l HV de
-- celles a faire, dans l ordre du groupe (le libelle dit le client)
local function groupFeeds(g)
    local out = {}
    for _, r in ipairs(g.kids) do
        if r.rank == 1 then
            if r.writSrc == "ah" then out[#out + 1] = W.FeedOf(r, "writ") end
            if not r.sealed and r.itemSrc == "ah" then out[#out + 1] = W.FeedOf(r, "item") end
        end
    end
    for _, f in ipairs(out) do f.label = g.name .. " · " .. f.label end
    return out
end
W.GroupFeeds = groupFeeds

-- bouton « Tout chercher », Maj-clic sur l en-tete : le premier, Ensuite =
-- les autres du groupe (Fil.lua retire le fil en cours et ceux passes)
function W.SearchGroup(g)
    if not g then return end
    local list = groupFeeds(g)
    if #list == 0 then
        ns.Say(string.format(L.WRIT_G_FEED_NOTHING, g.name))
        return
    end
    local first = list[1]
    first.nextFn = function() return groupFeeds(currentGroup(g)) end
    startFeed(first)
end

-- bouton liste d achats, clic droit sur l en-tete : tout ce qu il faut
-- acheter pour les commissions a faire du groupe, d un coup (une commission
-- deja dans la liste n est pas remise) ; marchand : dans le chat
function W.AddGroupToList(g)
    local s = g and AH.ShopDB and AH.ShopDB()
    if not s then return end
    local name = L.WRIT_LIST
    local target
    for _, l in ipairs(s.lists) do
        if l.name == name then target = l break end
    end
    local have = {}
    for _, it in ipairs(target and target.items or {}) do have[it.id] = true end
    local add, vendor, n = {}, {}, 0
    for _, r in ipairs(g.kids) do
        if r.rank == 1 and not (r.writSrc == "ah" and have[r.id]) then
            local a, v = shoppingOf(r)
            if #a > 0 then n = n + 1 end
            for _, x in ipairs(a) do add[#add + 1] = x end
            for _, x in ipairs(v) do vendor[#vendor + 1] = x end
        end
    end
    if #add == 0 then
        ns.Say(string.format(L.WRIT_G_LIST_NOTHING, g.name))
        return
    end
    if not target then
        target = { name = name, items = {} }
        s.lists[#s.lists + 1] = target
    end
    addItems(target, add)
    local msg = string.format(L.WRIT_G_LIST_DONE, n, g.name, name)
    if #vendor > 0 then msg = msg .. " " .. string.format(L.WRIT_LIST_VENDOR, table.concat(vendor, ", ")) end
    ns.Say(msg)
    if AH.Refresh then AH.Refresh("shop") end
end

-- point sur la carte chez le client du groupe (bouton, Ctrl-clic)
function W.GroupWaypoint(g)
    if not g then return end
    W.Waypoint({ w = { map = g.map, x = g.x, y = g.y } })
end

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------

-- la page : relire les filtres et redessiner tout de suite
local function changed(recompute, top)
    if recompute then dirty = true end
    ui.need = true
    if top then ui.top = true end
    if AH.Refresh then AH.Refresh("writs") end
end

local function wid(f)
    local ok, v = pcall(f.GetWidth, f)
    return ok and num(v) or 0
end

-- colonnes du tableau ; en-tete d un groupe (r.group) : ses totaux, en or
-- (somme des commissions a faire), tiret s il n y en a aucune
local function gMoney(g, v)
    if g.todo == 0 or not v then return "—", GRAY[1], GRAY[2], GRAY[3] end
    return M(v), C.gold[1], C.gold[2], C.gold[3]
end
local function cTier(r)
    if r.group then return string.format(L.WRIT_G_COUNT, r.n), GRAY[1], GRAY[2], GRAY[3] end
    local c = TIER_RGB[r.tier] or WHITE
    return tierName(r.tier), c[1], c[2], c[3]
end
local function cShown(r)
    if r.group then return nil end
    return r.sealed and r.id or r.w.item
end
local function cName(r)
    if r.group then return hexOf(C.gold) .. r.name .. "|r" end
    -- nom de la commission demande au client tout de suite (recherche par nom)
    if not r.sealed then AH.ItemLabel(r.id) end
    local id = cShown(r)
    local qty = (not r.sealed and r.w.qty > 1) and ("|cffffffff x" .. r.w.qty .. "|r") or ""
    return AH.QualityHex(id) .. AH.ItemLabel(id) .. "|r" .. qty
end
local function kName(r) return string.lower(label(r)) end
local function cPrice(r)
    if r.group then return gMoney(r, r.writCost) end
    if r.writSrc == "ah" then return M(r.writCost), WHITE[1], WHITE[2], WHITE[3] end
    if r.writSrc == "bags" then return L.WRIT_CELL_BAGS, GOOD[1], GOOD[2], GOOD[3] end
    if r.writSrc == "active" then return L.WRIT_CELL_ACTIVE, GOOD[1], GOOD[2], GOOD[3] end
    return "—", GRAY[1], GRAY[2], GRAY[3]
end
local function kPrice(r) return r.writCost end
local function cSrc(r)
    if r.group then return r.src, GRAY[1], GRAY[2], GRAY[3] end
    if r.sealed then return string.format(L.WRIT_SRC_SEALED, r.size or 0) end
    if r.itemSrc == "bags" then return L.WRIT_SRC_BAGS, GOOD[1], GOOD[2], GOOD[3] end
    if r.itemSrc == "craft" then return string.format(L.WRIT_SRC_CRAFT, (r.craft.who or {})[1] or "?") end
    if r.itemSrc == "ah" then return string.format(L.WRIT_SRC_AH, r.itemQty or r.w.qty) end
    return L.WRIT_SRC_NONE, HIGH[1], HIGH[2], HIGH[3]
end
local function kSrc(r) return (cSrc(r)) end
local function cItem(r)
    if r.group then return gMoney(r, r.itemCost) end
    if not r.itemCost then return "—", GRAY[1], GRAY[2], GRAY[3] end
    return (r.sealed and "~" or "") .. M(r.itemCost)
end
local function kItem(r) return r.itemCost end
local function cTotal(r)
    if r.group then return gMoney(r, r.cost) end
    if not r.cost then return "—", GRAY[1], GRAY[2], GRAY[3] end
    return M(r.cost), WHITE[1], WHITE[2], WHITE[3]
end
local function kTotal(r) return r.cost end
local function cPer(r)
    if not r.per then return "—", GRAY[1], GRAY[2], GRAY[3] end
    local c = perColor(r)
    return M(r.per), c[1], c[2], c[3]
end
-- rendues aujourd hui apres les autres (tri croissant), sans prix en bas
local function kPer(r)
    if not r.per then return nil end
    return (r.rank == 2 and 1e12 or 0) + r.per
end

-- Tri regroupe. Le tableau (Widgets.lua) trie une seule liste par une cle
-- par ligne ; regroupe, chaque ligne rend sa place dans l ordre voulu
-- (place, ou -place en decroissant) : groupes connus tries par la valeur
-- du groupe dans la colonne, inconnus puis scellees ensuite, chaque
-- en-tete avant ses commissions, triees comme sans regroupement. Memes
-- regles que le tableau : nil en bas dans les deux sens, nombres avant
-- textes, textes sans casse, egalites dans l ordre de depart.
local KID_KEY = { tier = function(r) return r.tier end, name = kName, price = kPrice, src = kSrc, item = kItem,
                  total = kTotal, per = kPer }
local GROUP_KEY = {
    tier = function(g) return g.minTier end,
    name = function(g) return g.name end,
    price = function(g) return g.todo > 0 and g.writCost or nil end,
    src = function(g) return g.src end,
    item = function(g) return g.todo > 0 and g.itemCost or nil end,
    total = function(g) return g.cost end,
    per = function(g) return g.per end,
}

local function normKey(v)
    if issecret(v) then return nil end
    if type(v) == "number" then
        if v ~= v then return nil end
        return v
    end
    if type(v) == "string" then return string.lower(v) end
    return nil
end

-- liste triee par fn (nil : ordre donne), selon les regles du tableau
local function sortedBy(list, fn, desc)
    local idx, keys = {}, {}
    for i, x in ipairs(list) do
        idx[i] = i
        if fn then keys[i] = normKey(fn(x)) end
    end
    if fn then
        table.sort(idx, function(a, b)
            local ka, kb = keys[a], keys[b]
            if ka == nil or kb == nil then
                if ka ~= nil then return true end
                if kb ~= nil then return false end
                return a < b
            end
            if type(ka) ~= type(kb) then return type(ka) == "number" end
            if ka == kb then return a < b end
            if desc then return ka > kb end
            return ka < kb
        end)
    end
    local out = {}
    for i, j in ipairs(idx) do out[i] = list[j] end
    return out
end

-- places des lignes regroupees pour (colonne, sens), gardees tant que les
-- groupes et le tri ne changent pas
local placed = {}
local function places(col, desc)
    if placed.groups == ui.groups and placed.col == col and placed.desc == desc then return placed.map end
    local map, p = {}, 0
    local gfn, kfn = col and GROUP_KEY[col], col and KID_KEY[col]
    local buckets = { {}, {}, {} }
    for _, g in ipairs(ui.groups or {}) do table.insert(buckets[g.bucket] or buckets[3], g) end
    for b = 1, 3 do
        local gs = b == 1 and sortedBy(buckets[1], gfn, desc) or buckets[b]
        for _, g in ipairs(gs) do
            p = p + 1
            map[g] = p
            for _, r in ipairs(sortedBy(g.kids, kfn, desc)) do
                p = p + 1
                map[r] = p
            end
        end
    end
    placed.groups, placed.col, placed.desc, placed.map = ui.groups, col, desc, map
    return map
end

-- cle de tri d une colonne : celle de la commission, ou (regroupe) la place
local function sortKeyOf(col)
    local kid = KID_KEY[col]
    return function(r)
        if ui.groups then
            local desc = (ui.table and ui.table.sortDesc) and true or false
            local p = places(col, desc)[r]
            if p then return desc and -p or p end
            return nil
        end
        return kid(r)
    end
end

-- cellule coupee (langue, nom long) : son texte entier en infobulle ;
-- sinon false, l infobulle de la ligne (mesure : ui.measure, meme police)
local function cutTip(fn)
    return function(r, cell)
        local txt = fn(r)
        local m = ui.measure
        if type(txt) ~= "string" or txt == "" or not (m and ns.Tooltip) then return false end
        m:SetText(txt)
        local w = AH.TextWidth and AH.TextWidth(m)
        if not w or w <= wid(cell) + 0.5 then return false end
        local tt = ns.Tooltip(cell, "ANCHOR_TOP")
        tt:AddLine(txt, 1, 1, 1, true)
        tt:Show()
        return true
    end
end

-- largeurs : tier + src prises sur la colonne souple (133 px pour 614,
-- au-dessus de son min de 120) ; les nombres en vente viennent en tete
-- des textes longs (StringsCommissions) pour survivre a une coupure
local COLS = {
    { key = "tier", width = 66, text = cTier, sortKey = sortKeyOf("tier"), firstDesc = false,
      tip = cutTip(cTier) },
    { key = "name", width = 0, min = 120, item = cShown, text = cName, sortKey = sortKeyOf("name") },
    { key = "price", width = 61, align = "RIGHT", text = cPrice, sortKey = sortKeyOf("price"), firstDesc = false },
    { key = "src", width = 116, color = GRAY, text = cSrc, sortKey = sortKeyOf("src"), tip = cutTip(cSrc) },
    { key = "item", width = 59, align = "RIGHT", text = cItem, sortKey = sortKeyOf("item"), firstDesc = false },
    { key = "total", width = 56, align = "RIGHT", text = cTotal, sortKey = sortKeyOf("total"), firstDesc = false },
    { key = "per", width = 67, align = "RIGHT", font = "GameFontNormalSmall", text = cPer, sortKey = sortKeyOf("per"),
      firstDesc = false },
}
local COL_TITLES = { tier = "WRIT_COL_TIER", name = "WRIT_COL_WRIT", price = "WRIT_COL_PRICE", src = "WRIT_COL_SRC",
                     item = "WRIT_COL_ITEM", total = "WRIT_COL_TOTAL", per = "WRIT_COL_PER" }

-- bandeau de la ligne choisie : titre, lignes, boutons
local function btnWrit() W.SearchWrit(ui.sel) end
local function btnItem() W.SearchItem(ui.sel) end
local function btnList() W.AddToList(ui.sel) end
local function btnMap() W.Waypoint(ui.sel) end

function W.Buttons(r)
    local noMap = r.sealed or not (r.w and r.w.map and r.w.x)
    return {
        { text = L.WRIT_BTN_WRIT, onClick = btnWrit, tip = L.WRIT_BTN_WRIT_TIP },
        { text = L.WRIT_BTN_ITEM, onClick = btnItem, disabled = r.sealed,
          tip = r.sealed and L.WRIT_BTN_ITEM_SEALED or L.WRIT_BTN_ITEM_TIP },
        { text = L.WRIT_BTN_LIST, onClick = btnList, tip = L.WRIT_BTN_LIST_TIP },
        { text = L.WRIT_BTN_MAP, onClick = btnMap, disabled = noMap, tip = L.WRIT_BTN_MAP_TIP },
    }
end

-- bandeau d un groupe : ses commissions, total et reputation de celles a
-- faire, lieu ; boutons : tout chercher, liste d achats, carte
local function btnGroupFeed() W.SearchGroup(ui.sel) end
local function btnGroupList() W.AddGroupToList(ui.sel) end
local function btnGroupMap() W.GroupWaypoint(ui.sel) end

function W.GroupButtons(g)
    return {
        { text = L.WRIT_G_BTN_FEED, onClick = btnGroupFeed, disabled = #groupFeeds(g) == 0, tip = L.WRIT_G_BTN_FEED_TIP },
        { text = L.WRIT_BTN_LIST, onClick = btnGroupList, tip = L.WRIT_G_BTN_LIST_TIP },
        { text = L.WRIT_BTN_MAP, onClick = btnGroupMap, disabled = not (g.map and g.x), tip = L.WRIT_BTN_MAP_TIP },
    }
end

function W.GroupLines(g)
    local names = {}
    for i, r in ipairs(g.kids) do names[i] = label(r) end
    local place
    if g.kind == "sealed" then place = "—"
    elseif g.map and g.x then place = zoneName(g.map) .. " (" .. coords(g) .. ")"
    elseif g.map then place = zoneName(g.map)
    else place = L.WRIT_D_NOPLACE end
    return {
        { L.WRIT_G_D_LIST, table.concat(names, ", ") },
        { L.WRIT_D_TOTAL, g.per and (M(g.cost) .. " · " .. string.format(L.WRIT_PER, M(g.per))) or "—" },
        { L.WRIT_G_D_REP, g.todo > 0 and string.format(L.WRIT_G_REP_VAL, big(g.rep), g.todo) or "—" },
        { L.WRIT_D_PLACE, place },
    }
end

local function paintGroup(d, g)
    d:SetItem(nil, g.name, string.format(L.WRIT_G_SUB, g.src ~= "" and g.src or "—", g.n, g.todo))
    d:SetLines(W.GroupLines(g))
    d:SetButtons(W.GroupButtons(g))
end

local function paintDetail(r)
    ui.sel = r
    local d = ui.detail
    if not d then return end
    if not r then
        d:SetEmpty(L.WRIT_PICK)
        return
    end
    if r.group then
        paintGroup(d, r)
        return
    end
    local id = cShown(r)
    local qty = (not r.sealed and r.w.qty > 1) and (" x" .. r.w.qty) or ""
    local sub = tierTag(r.tier) .. " · " .. string.format(L.WRIT_REP, big(r.rep))
    if r.sealed then sub = sub .. " · " .. L.WRIT_SEALED end
    if r.done then sub = sub .. " · |cffff9a40" .. L.WRIT_DONE .. "|r" end
    d:SetItem(id, AH.ItemLabel(id) .. qty, sub)
    d:SetLines(W.DetailLines(r, opts()))
    d:SetButtons(W.Buttons(r))
end

-- lignes : Maj-clic l objet, Ctrl-clic la carte, clic droit la liste ;
-- en-tete d un groupe : Maj-clic tout chercher, Ctrl-clic la carte, clic
-- droit tout le groupe dans la liste
local function onRowClick(r, button)
    if not r then return end
    if r.group then
        if button == "RightButton" then W.AddGroupToList(r)
        elseif IsControlKeyDown and IsControlKeyDown() then W.GroupWaypoint(r)
        elseif IsShiftKeyDown and IsShiftKeyDown() then W.SearchGroup(r) end
        return
    end
    if button == "RightButton" then W.AddToList(r) return end
    if IsControlKeyDown and IsControlKeyDown() then
        if not r.sealed then W.Waypoint(r) end
        return
    end
    if IsShiftKeyDown and IsShiftKeyDown() then W.SearchItem(r) end
end

-- infobulle d un en-tete : lieu, ses commissions (cout, faites), total
function W.GroupTip(frame, g)
    if not ns.Tooltip then return end
    local t = ns.Tooltip(frame, "ANCHOR_RIGHT")
    t:AddLine(g.name, C.gold[1], C.gold[2], C.gold[3])
    if g.map and g.x then
        t:AddLine(string.format(L.WRIT_TIP_PLACE, zoneName(g.map), coords(g)), 0.8, 0.8, 0.8)
    elseif g.src ~= "" then
        t:AddLine(g.src, 0.8, 0.8, 0.8)
    end
    for i, r in ipairs(g.kids) do
        if i > TIP_KIDS then
            t:AddLine(string.format(L.WRIT_G_TIP_MORE, #g.kids - TIP_KIDS), 0.7, 0.7, 0.7)
            break
        end
        local txt = tierTag(r.tier) .. " " .. label(r) .. " · " .. (r.cost and M(r.cost) or "—")
        if r.done then txt = txt .. " · " .. L.WRIT_DONE end
        local dim = r.rank ~= 1
        t:AddLine(txt, dim and 0.6 or 1, dim and 0.6 or 1, dim and 0.6 or 1)
    end
    if g.per then
        t:AddLine(string.format(L.WRIT_TIP_TOTAL, M(g.cost), M(g.per)), GOOD[1], GOOD[2], GOOD[3])
    else
        t:AddLine(L.WRIT_G_TIP_NONE, 1, 0.6, 0.25)
    end
    t:AddLine(L.WRIT_G_TIP_CLICK, 0.7, 0.7, 0.7)
    t:Show()
end

local function onRowEnter(frame, r)
    if r.group then W.GroupTip(frame, r) return end
    AH.ItemTip(frame, r.id, W.TipLines(r, ui.standing))
end

local function emptyText()
    if #W.List() == 0 then return L.WRIT_NO_DATA end
    if ui.query and ui.query ~= "" then return L.WRIT_EMPTY_SEARCH end
    return L.WRIT_EMPTY
end

-- aide : nombre de commissions (sans les en-tetes), et de groupes
local function footText(t)
    local n, ng = 0, 0
    for _, r in ipairs(t:GetRows()) do
        if r.group then ng = ng + 1 else n = n + 1 end
    end
    local s = string.format(L.WRIT_FOOT, n)
    if ng > 0 then s = string.format(L.WRIT_FOOT_GROUPS, ng) .. " · " .. s end
    return s
end

local function isDim(r)
    if r.group then return r.todo == 0 end
    return r.done or not r.per
end

local function buildTable(page)
    for _, c in ipairs(COLS) do c.title = L[COL_TITLES[c.key]] end
    COLS[7].headTip = L.WRIT_COL_PER_TIP
    local t = AH.Table(page, {
        rowH = ROW_H, cols = COLS, sort = { col = "per", desc = false }, store = opts(),
        key = function(r) return r.id end,
        onSelect = paintDetail, onClick = onRowClick, onEnter = onRowEnter,
        empty = emptyText, foot = footText, dim = isDim,
    })
    t:SetPoint("TOPLEFT", ui.filters, "BOTTOMLEFT", 0, -GAP)
    t:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, DETAIL_H + GAP)
    ui.table = t
    local d = AH.Detail(page, DETAIL_H)
    d:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
    d:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    d:SetEmpty(L.WRIT_PICK)
    ui.detail = d
    -- mesure des textes coupes (cellules) : invisible, boite tres large,
    -- meme police que les cellules
    local m = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    m:SetWordWrap(false)
    m:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    m:SetPoint("TOPRIGHT", page, "TOPLEFT", 2000, 0)
    m:SetHeight(14)
    m:SetAlpha(0)
    ui.measure = m
end

-- en-tete : titre, intendance, niveau, barre, plan du jour
local function text(page, font, justify, color)
    local fs = page:CreateFontString(nil, "OVERLAY", font)
    fs:SetJustifyH(justify)
    fs:SetWordWrap(false)
    if color then fs:SetTextColor(color[1], color[2], color[3]) end
    return fs
end

-- bord droit du niveau de reputation a w (re-ancre seulement s il bouge)
local function placeStanding(w)
    local st = ui.standingText
    if not st or ui.standW == w then return end
    ui.standW = w
    st:ClearAllPoints()
    st:SetPoint("TOPLEFT", ui.page, "TOPLEFT", 0, -26)
    st:SetPoint("TOPRIGHT", ui.page, "TOPLEFT", w, -26)
    st:SetHeight(14)
end

-- plan coupe (langue, grands nombres) : le texte entier, cout compris
local function planTip(self)
    local txt = ui.planText
    if type(txt) ~= "string" or txt == "" or not ns.Tooltip then return end
    local w = AH.TextWidth and AH.TextWidth(ui.plan)
    if w and w <= wid(ui.plan) + 0.5 then return end
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(txt, 1, 1, 1, true)
    t:Show()
end

local function buildHeader(page)
    local title = text(page, "GameFontNormalLarge", "LEFT", C.gold)
    if ns.UI.HeadFont then pcall(ns.UI.HeadFont, title, AH.TITLE_SIZE or 16) end
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    title:SetPoint("TOPRIGHT", page, "TOPRIGHT", -260, 0)
    title:SetHeight(20)
    title:SetText(L.WRIT_TITLE)
    ui.title = title
    local fac = text(page, "GameFontHighlightSmall", "RIGHT", GRAY)
    fac:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 4, 2)
    fac:SetPoint("BOTTOMRIGHT", page, "TOPRIGHT", 0, -18)
    ui.faction = fac
    -- niveau : deux ancres (cadre cree cache), la droite suit la largeur
    -- de son texte (placeStanding) ; le plan prend tout le reste
    local st = text(page, "GameFontHighlightSmall", "LEFT")
    ui.standingText = st
    placeStanding(STAND_W)
    local plan = text(page, "GameFontHighlightSmall", "RIGHT", GRAY)
    plan:SetPoint("TOPLEFT", st, "TOPRIGHT", PLAN_GAP, 0)
    plan:SetPoint("BOTTOMRIGHT", page, "TOPRIGHT", 0, -40)
    ui.plan = plan
    -- infobulle du plan, s il est coupe (une FontString n en porte pas)
    local hit = CreateFrame("Frame", nil, page)
    hit:SetPoint("TOPLEFT", plan, "TOPLEFT", 0, 0)
    hit:SetPoint("BOTTOMRIGHT", plan, "BOTTOMRIGHT", 0, 0)
    hit:EnableMouse(true)
    hit:SetScript("OnEnter", planTip)
    hit:SetScript("OnLeave", function() ns.HideTooltip() end)
    ui.planHit = hit
    -- barre de reputation : notre cadre (fond et lisere), barre a 1 px dedans
    local holder = CreateFrame("Frame", nil, page)
    holder:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -44)
    holder:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -44)
    holder:SetHeight(BAR_H)
    AH.Box(holder)
    local bar = CreateFrame("StatusBar", nil, holder)
    bar:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
    bar:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetStatusBarColor(BAR_RGB[1], BAR_RGB[2], BAR_RGB[3])
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    ui.bar = bar
end

-- filtres : places de gauche a droite, a la ligne si la page est trop
-- etroite (libelles plus longs selon la langue)
local function textW(fs, fallback)
    local w = AH.TextWidth and AH.TextWidth(fs)
    return w or fallback
end

local function flowFilters()
    local f, items = ui.filters, ui.flow
    if not (f and items) then return end
    local avail = wid(ui.page)
    if avail <= 0 then avail = 614 end
    local others = 0
    for i = 2, #items do others = others + items[i].w() + items[i].gap end
    local sw = math.max(SEARCH_MIN, math.min(SEARCH_W, avail - others - items[1].gap))
    ui.search:SetWidth(sw)
    local x, y = 0, 0
    for i, it in ipairs(items) do
        local w = i == 1 and sw or it.w()
        if x > 0 and x + w > avail then x, y = 0, y + 24 end
        it.frame:ClearAllPoints()
        it.frame:SetPoint("LEFT", f, "TOPLEFT", x, -(y + 10))
        if it.right then it.frame:SetPoint("RIGHT", f, "TOPLEFT", x + w, -(y + 10)) end
        x = x + w + it.gap
    end
    f:SetHeight(y + 20)
end

local function check(page, textKey, key)
    local c = ns.UI.Check(page, L[textKey], function(v)
        local o = opts()
        if o then o[key] = v end
        changed(key == "craft", true)
    end)
    c.key = key
    return c
end

local function bonusTip(self)
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(L.WRIT_BONUS_TIP, 1, 1, 1, true)
    t:Show()
end

-- champ de recherche : texte indicatif court (place), le detail ici
local function searchTip(self)
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(L.WRIT_SEARCH_TIP, 1, 1, 1, true)
    t:Show()
end

-- compteur du bonus : chaque cran (molette comprise) recalcule seulement
-- la reputation de la derniere liste ; sans liste a jour, tout est refait
local function setBonus(v)
    local o = opts()
    if not o then return end
    o.bonus = v
    if W.Rebonus(o) then changed(false, false) else changed(true, false) end
end

-- liste deroulante « Regrouper » (db.writs.group)
local function groupOptions()
    return { { value = "none", text = L.WRIT_GROUP_NONE }, { value = "npc", text = L.WRIT_GROUP_NPC },
             { value = "zone", text = L.WRIT_GROUP_ZONE } }
end
local function groupGet()
    local o = opts()
    return o and o.group or "none"
end
local function groupSet(v)
    local o = opts()
    if not o or o.group == v then return end
    o.group = v
    changed(false, true)
end
local function groupAfter() if ui.group then ui.group:Refresh() end end

local function buildFilters(page)
    local f = CreateFrame("Frame", nil, page)
    f:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -44 - BAR_H - GAP)
    f:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -44 - BAR_H - GAP)
    f:SetHeight(20)
    ui.filters = f
    ui.search = ns.UI.SearchBox(page, SEARCH_W, function(txt)
        ui.query = txt
        changed(false, true)
    end, L.WRIT_SEARCH)
    ui.search:HookScript("OnEnter", searchTip)
    ui.search:HookScript("OnLeave", function() ns.HideTooltip() end)
    local bl = AH.Label(page, L.WRIT_BONUS, "GameFontHighlightSmall")
    bl:SetTextColor(C.text[1], C.text[2], C.text[3])
    ui.bonusLabel = bl
    ui.bonus = AH.Stepper(page, STEP_W, function()
        local o = opts()
        return o and o.bonus or 0
    end, setBonus, 0, 100, 1, "%d")
    ui.bonus.edit:HookScript("OnEnter", bonusTip)
    ui.bonus.edit:HookScript("OnLeave", function() ns.HideTooltip() end)
    ui.craft = check(page, "WRIT_CRAFT", "craft")
    ui.hideDone = check(page, "WRIT_HIDE_DONE", "hideDone")
    ui.all = check(page, "WRIT_SHOW_ALL", "all")
    local gl = AH.Label(page, L.WRIT_GROUP, "GameFontHighlightSmall")
    gl:SetTextColor(C.text[1], C.text[2], C.text[3])
    ui.groupLabel = gl
    ui.group = ns.UI.Select(page, GROUP_W, groupOptions, groupGet, groupSet, groupAfter)
    local function checkW(c) return function() return 24 + textW(c.label, 80) end end
    ui.flow = {
        { frame = ui.search, gap = 12 },
        { frame = bl, gap = 4, right = true, w = function() return math.ceil(textW(bl, 60)) + 2 end },
        { frame = ui.bonus, gap = 12, w = function() return STEP_W end },
        { frame = ui.craft, gap = 8, w = checkW(ui.craft) },
        { frame = ui.hideDone, gap = 8, w = checkW(ui.hideDone) },
        { frame = ui.all, gap = 12, w = checkW(ui.all) },
        { frame = gl, gap = 4, right = true, w = function() return math.ceil(textW(gl, 60)) + 2 end },
        { frame = ui.group, gap = 0, w = function() return GROUP_W end },
    }
    flowFilters()
end

local function build(page)
    ui.page = page
    buildHeader(page)
    buildFilters(page)
    buildTable(page)
    page:HookScript("OnSizeChanged", flowFilters)
end

local function paintHeader(s, fid, rs)
    ui.faction:SetText(s and s.name or factionName(fid))
    ui.standingText:SetText(W.StandingShort(s))
    local w = AH.TextWidth and AH.TextWidth(ui.standingText)
    placeStanding(w and math.max(1, math.min(STAND_MAX, math.ceil(w) + 2)) or STAND_W)
    ui.planText = W.PlanText(s, rs)
    ui.plan:SetText(ui.planText)
    local v = 0
    if s then v = s.missing and (s.max > 0 and s.cur / s.max or 0) or 1 end
    ui.bar:SetValue(math.max(0, math.min(1, v)))
end

local function refresh()
    if not ui.page then return end
    local o = opts()
    if not o then return end
    local rs = W.Rows()
    local s, fid = W.Standing()
    ui.standing = s
    paintHeader(s, fid, rs)
    ui.bonus:Refresh()
    ui.craft:SetChecked(o.craft)
    ui.hideDone:SetChecked(o.hideDone)
    ui.all:SetChecked(o.all)
    ui.group:Refresh()
    if ui.need or ui.seen ~= stamp then
        local top = ui.top
        ui.need, ui.top, ui.seen = false, false, stamp
        local shown = W.Shown(rs, o, ui.query)
        -- groupes poses AVANT SetData : les cles de tri les lisent
        if o.group ~= "none" then
            ui.groups = W.Groups(shown, o.group)
            ui.table:SetData(W.Flat(ui.groups), top)
        else
            ui.groups = nil
            ui.table:SetData(shown, top)
        end
    end
    if ui.focus ~= nil then
        local id = ui.focus
        ui.focus = nil
        ui.table:Select(id)
    end
end

-- sous-entree choisie : niveau (garde dans db.writs.tier)
local function show(page, sub)
    local o = opts()
    if o then
        local t = SUB_TIER[sub] or 0
        if o.tier ~= t then ui.top = true end
        o.tier = t
    end
    ui.need = true
    flowFilters()
end

-- menu : nombre de commissions montrees (page et niveaux)
local function counts()
    local o = opts()
    if not o then return nil end
    local _, n = W.Shown(W.Rows(false, not AH.Shown or not AH.Shown("writs")), o)
    return n
end

-- badge du menu : nombre de commissions (gris) ; rien a 0, comme les
-- autres pages (les sous-entrees gardent leur 0)
local function badge()
    local n = counts()
    if not (n and (n[0] or 0) > 0) then return nil end
    return tostring(n[0])
end

local function subs()
    local n = counts() or {}
    local out = {}
    for t = 0, 3 do
        out[#out + 1] = { key = TIER_SUB[t], label = t == 0 and L.WRIT_ALL or tierName(t), badge = tostring(n[t] or 0) }
    end
    return out
end

-- ouvre la page sur une commission (Accueil) : toutes, sans recherche
function W.Focus(id)
    ui.focus = id
    ui.query = ""
    if ui.search then ui.search:SetText("") end
    ui.need, ui.top = true, true
    if AH.ShowFull then AH.ShowFull(true, "writs", "all") end
end

if AH.AddPage then
    AH.AddPage({ key = "writs", order = 30, label = function() return L.AHP_TAB_WRITS end,
                 badge = badge, subs = subs, build = build, show = show, refresh = refresh })
end

-- Accueil : meilleur prix pour 100 rep. du jour, et la moins chere a faire
function W.Tile()
    if not opts() or #W.List() == 0 then return nil end
    local best = W.Best()
    local s = W.Standing()
    return { label = L.WRIT_TILE, value = best and M(best.per) or "—", sub = s and W.StandingShort(s) or nil,
             color = best and C.gold or GRAY }
end

function W.Todo()
    if not opts() then return {} end
    local best = W.Best()
    local s = W.Standing()
    if not best or (s and not s.missing) then return {} end
    local id = best.id
    -- clic sur la ligne (Accueil.lua) : la page sur Toutes, comme le bouton
    -- (le bouton efface aussi la recherche et choisit la ligne : W.Focus)
    return { { text = string.format(L.WRIT_TODO, label(best)),
               sub = string.format(L.WRIT_TODO_SUB, M(best.per), tierName(best.tier), big(best.rep), M(best.cost)),
               button = L.WRIT_TODO_SEE, onClick = function() W.Focus(id) end, prio = 30, item = best.w.item,
               page = "writs", pageSub = "all" } }
end

if AH.AddSummary then
    AH.AddSummary({ key = "writs", order = 40, page = "writs", tile = W.Tile, todo = W.Todo })
end

-- prix changes (scan, recherches), sacs ou quetes : liste a refaire
if ns.AHListen then ns.AHListen(function() dirty = true end) end
-- fin d un scan complet : refaite une fois tout de suite, meme hors de la
-- page (badge, Accueil), sans attendre IDLE_DIRTY
ns.AHScanDoneHooks = ns.AHScanDoneHooks or {}
table.insert(ns.AHScanDoneHooks, function() dirty, builtAt = true, nil end)
local watch = CreateFrame("Frame")
watch:SetScript("OnEvent", function() dirty = true end)
for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "UPDATE_FACTION" }) do
    pcall(watch.RegisterEvent, watch, ev)
end

-- banc d essai
W.ui = function() return ui end
W.rows = function() return rows end
W.dirty = function() dirty = true ui.need = true end
W.flow = flowFilters
AH._writs = W
