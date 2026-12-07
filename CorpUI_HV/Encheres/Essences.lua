--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : swap d essences (page « Essences » de la vue
    plein format de l HV, et panneau /corp essences)

    Les essences d enchantement existent en inferieure et en superieure :
    3 inferieures se combinent en 1 superieure, 1 superieure se separe en
    3 inferieures (clic droit dans les sacs, sans perte). Quand les deux
    prix s ecartent, on achete la forme bon marche, on convertit et on
    revend l autre :
      - combiner : 3 inf achetees coutent moins que ce que rapporte 1 sup ;
      - separer : 1 sup achetee coute moins que ce que rapportent 3 inf.
    Ce que rapporte une vente : le prix de mise en vente (le plus bas de
    l HV, ou la valeur marche si elle est plus basse) moins la commission
    de 5 %. Ce que coute un achat : l echelle des prix du dernier releve
    (les moins chers d abord). On achete tant que chaque superieure (ou
    trio d inferieures) rapporte encore la marge mini (reglage, 10 % par
    defaut), au plus N superieures par coup (reglage, 20). Le depot n est
    pas compte (rendu a la vente, perdu si l enchere expire : le suivi
    compte les expirees). Prix plus vieux que le reglage : affiches, mais
    ni comptes ni annonces.
    Pour ses propres essences (dez) : la forme sous laquelle les vendre.
    Suivi (registre de la comptabilite, lu dans les courriers de l HV) :
    achats et ventes d essences sur 7, 30 ou 90 jours, par palier, en
    unites d inferieure (1 sup = 3 inf) : cout moyen, vente nette moyenne,
    benefice sur les unites achetees puis revendues, stock achete pas
    encore revendu, ventes sans achat (dez) ; encheres d essences en cours
    (onglet Mes encheres) ; dernieres operations.
    Aucun achat, aucune vente, aucune conversion par l addon (interdit sur
    ce client) : recherche des deux formes dans l HV (la partie commune de
    leurs noms, ce qui rafraichit leurs prix), ou fil d achat (AH.StartFeed,
    Fil.lua) sur la forme a acheter ; le clic d achat reste sur les boutons
    de Blizzard.

    Page « Essences » (AH.AddPage, cle ess, ordre 40 ; badge : la meilleure
    marge des swaps rentables aux prix recents), deux sous-entrees :
      - Swaps : reglages (compteurs marge mini au demi-point, sup par swap,
        fraicheur des prix, libelles au-dessus ; cases annonce et
        infobulle), tableau des cinq paliers (prix, sens, achat, cout, gain,
        marge ; colonnes triables, tri garde dans
        CorpUIDB.auction.essences.swapSort ; clic droit ou Maj-clic :
        chercher les deux formes ; survol : infobulle du palier), bandeau du palier choisi
        (tout ce que dit l infobulle) avec ses boutons : « Chercher les
        inferieures / superieures » (fil d achat : forme a acheter,
        quantite, prix maxi de l echelle, revente ; « Ensuite » : les autres
        swaps rentables ; grise si les prix sont trop anciens) et
        « Chercher les deux formes ».
      - Suivi : periode (liste deroulante), tuiles (achats, ventes nettes,
        benefice, pas encore revendu ; infobulles : le detail), tableau par
        palier (infobulle : detail), encheres d essences en cours,
        dernieres operations.
      - Paliers (07/12, idee d un joueur de la guilde) : les objets suivis.
        Les cinq paliers d essences se cochent ou se decochent un par un
        (coches par defaut) ; paires personnalisees (20 au plus) : petite
        forme, grande forme, rapport N (2 a 20 : N petites = 1 grande),
        sens possible en jeu (les deux, combiner seulement, separer
        seulement), nom facultatif (sinon celui de la grande forme).
        Objet : depose depuis le curseur sur sa case (ou son champ),
        numero ou nom tape (lien colle aussi) ; refuse : deux fois le meme
        objet, un objet des essences d enchantement, un objet deja suivi.
        Reglages par compte : CorpUIDB.auction.essences.off[cle] (palier
        decoche) et .custom = { { lesser, greater, ratio, dir, name } } ;
        une paire illisible ou en double est gardee mais pas suivie (grisee
        dans le tableau, la raison au survol).
    Paliers suivis (activeTiers) : les essences cochees puis les paires
    perso ; reconstruits quand les reglages changent (signature), ce qui
    refait le calcul. Le rapport remplace le 3 partout (prix de N inf,
    echelle par lots de N, revente, unites du suivi : 1 grande = N
    unites) ; un sens interdit n est jamais propose. Avec les reglages par
    defaut, tout est comme avant.
    Calcul partage (evalCached : page, badge, sous-entrees, Accueil,
    panneau) : refait quand les prix ou les reglages changent (version),
    sinon quand un palier passe « trop ancien » (30 s au plus, pour l age
    affiche). Le tableau ne recoit une nouvelle liste qu apres un calcul ;
    le bandeau relit essences possedees et encheres en cours toutes les 5 s.
    Synthese de l Accueil (AH.AddSummary, cle ess, ordre 45) : une tache,
    le meilleur swap rentable aux prix recents (« +N autres swaps » s il y
    en a d autres ; clic sur la ligne : la vue Swaps ; bouton : la page,
    sur ce palier). Annonce apres un scan complet et infobulle des
    essences : inchangees. Le panneau /corp essences garde sa vue
    (buildView) : utilisable hors de l HV (suivi, a la boite aux lettres).
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local AH = ns.AH

local issecret = issecretvalue or function() return false end
local num = AH.num
-- vert des gains (AH.TINT.good) et des badges (AH.TINT.badge), Widgets.lua
local GOOD_RGB = (AH.TINT and AH.TINT.good) or { 0.44, 0.88, 0.54 }
local GOOD_HEX = (AH.Hex and AH.Hex(GOOD_RGB)) or "|cff70e08a"
local GOOD_RRGGBB = GOOD_HEX:sub(5)     -- "rrggbb" pour "|cff" .. couleur
local BADGE_HEX = (AH.Hex and AH.TINT and AH.TINT.badge and AH.Hex(AH.TINT.badge)) or "|cff8fd16a"

local CUT = 0.95            -- commission de l HV : 5 %
local FEE = 0.05            -- la meme, pour le fil d achat
local MAX_CAP = 200         -- superieures par coup, au plus (reglage)
local ROW_H = 54
local PAD = 8
local PERIODS = { 7, 30, 90 }

-- paliers d essences d enchantement : 3 inferieures = 1 superieure, dans
-- les deux sens (les paires perso ont leur rapport et leur sens)
local TIERS = {
    { key = "magic", name = "ESS_T_MAGIC", lesser = 10938, greater = 10939, ratio = 3, dir = "both" },
    { key = "astral", name = "ESS_T_ASTRAL", lesser = 10998, greater = 11082, ratio = 3, dir = "both" },
    { key = "mystic", name = "ESS_T_MYSTIC", lesser = 11134, greater = 11135, ratio = 3, dir = "both" },
    { key = "nether", name = "ESS_T_NETHER", lesser = 11174, greater = 11175, ratio = 3, dir = "both" },
    { key = "eternal", name = "ESS_T_ETERNAL", lesser = 16202, greater = 16203, ratio = 3, dir = "both" },
}
-- paires personnalisees : au plus MAX_CUSTOM, rapport de RATIO_MIN a
-- RATIO_MAX, sens "both" / "up" (combiner seulement) / "down" (separer)
local TL = { MAX_CUSTOM = 20, RATIO_MIN = 2, RATIO_MAX = 20, NAME_MAX = 40, PANEL_ROWS = 6, PANEL_TRACK = 10,
             DIRS = { both = true, up = true, down = true } }
-- itemID -> palier et unites (1 inferieure, N pour une superieure) ; des
-- paliers SUIVIS seulement (activeTiers les reconstruit)
local ESS = {}
local TIER_IDX = {}         -- cle du palier -> rang (tri des tableaux)

local version = 1           -- change avec les donnees (prix, reglages, paliers) : vues a redessiner
local function bump() version = version + 1 end

local function opts()
    local db = AH.DB()
    if not db then return nil end
    if type(db.essences) ~= "table" then db.essences = {} end
    local o = db.essences
    if type(o.margin) ~= "number" then o.margin = 10 end
    if type(o.max) ~= "number" then o.max = 20 end
    if type(o.fresh) ~= "number" then o.fresh = 60 end
    if o.view ~= "swap" and o.view ~= "track" then o.view = "swap" end
    if o.days ~= 7 and o.days ~= 30 and o.days ~= 90 then o.days = 7 end
    if o.announce == nil then o.announce = true end
    if o.tip == nil then o.tip = true end
    -- tri des tableaux de la page (ajouts : sortCol, sortDesc)
    if type(o.swapSort) ~= "table" then o.swapSort = {} end
    if type(o.trackSort) ~= "table" then o.trackSort = {} end
    -- paliers decoches (cle -> true) et paires perso (ajouts du 07/12)
    if type(o.off) ~= "table" then o.off = {} end
    if type(o.custom) ~= "table" then o.custom = {} end
    return o
end

-- une paire perso lisible -> palier (sinon nil) ; l entree sauvegardee
-- n est jamais modifiee ici
local function readCustom(c)
    if type(c) ~= "table" then return nil end
    local l, g = num(c.lesser), num(c.greater)
    if not (l and g) or l < 1 or g < 1 or l % 1 ~= 0 or g % 1 ~= 0 or l == g then return nil end
    local k = num(c.ratio) or 3
    k = math.max(TL.RATIO_MIN, math.min(TL.RATIO_MAX, math.floor(k)))
    local name = AH.str(c.name)
    if name then
        name = strtrim(name)
        if name == "" then name = nil end
    end
    return { key = "c" .. l .. "_" .. g, lesser = l, greater = g, ratio = k,
             dir = TL.DIRS[c.dir] and c.dir or "both", label = name, custom = true }
end

-- signature des reglages des paliers : reconstruits si elle change
local function tierSig(o)
    if not o then return "-" end
    local parts = { tostring(o) }
    for _, t in ipairs(TIERS) do parts[#parts + 1] = o.off[t.key] and "0" or "1" end
    for _, c in ipairs(o.custom) do
        if type(c) == "table" then
            parts[#parts + 1] = tostring(c.lesser) .. ":" .. tostring(c.greater) .. ":" .. tostring(c.ratio)
                .. ":" .. tostring(c.dir) .. ":" .. tostring(c.name)
        else
            parts[#parts + 1] = "?"
        end
    end
    return table.concat(parts, "|")
end

-- paliers suivis : essences cochees, puis paires perso lisibles dont aucun
-- objet n est deja pris (essences comprises, meme decochees) ; ESS et
-- TIER_IDX suivent ; un changement refait le calcul (bump)
local function activeTiers()
    local o = opts()
    local sig = tierSig(o)
    if sig == TL.sig then return TL.active end
    local list, ess, idx, taken = {}, {}, {}, {}
    for _, t in ipairs(TIERS) do
        taken[t.lesser], taken[t.greater] = true, true
        if not (o and o.off[t.key]) then list[#list + 1] = t end
    end
    for _, c in ipairs(o and o.custom or {}) do
        local t = readCustom(c)
        if t and not taken[t.lesser] and not taken[t.greater] then
            taken[t.lesser], taken[t.greater] = true, true
            list[#list + 1] = t
        end
    end
    for i, t in ipairs(list) do
        ess[t.lesser] = { t = t, u = 1 }
        ess[t.greater] = { t = t, u = t.ratio, g = true }
        idx[t.key] = i
    end
    TL.sig, TL.active, ESS, TIER_IDX = sig, list, ess, idx
    bump()
    return list
end

-- un rapport autre que 3 parmi les paliers suivis (en-tete « N inf »,
-- unite du suivi)
local function mixedRatios()
    for _, t in ipairs(activeTiers()) do
        if t.ratio ~= 3 then return true end
    end
    return false
end

local function tierName(t)
    if t.custom then return t.label or AH.ItemLabel(t.greater) end
    return L[t.name]
end

---------------------------------------------------------------------------
-- Calcul
---------------------------------------------------------------------------

-- prix de mise en vente : le plus bas de l HV, ou la valeur marche si elle
-- est plus basse (on vend maintenant, sans attendre une remontee)
local function sellPrice(v)
    if not v then return nil end
    local p = v.min
    if v.market and v.market < p then p = v.market end
    if p and p > 0 then return p end
end

-- achats successifs sur l echelle de buyID, par lots de `per` exemplaires
-- (3 inferieures ou 1 superieure, de quoi faire une superieure), tant que
-- chaque lot rapporte `out` (vente apres commission) avec la marge :
-- nombre de lots, cout total, gain net, cout estime (pas d echelle)
local function walk(buyID, per, out, margin, max)
    local n, cost, gain, est = 0, 0, 0, false
    if not ns.AHCost then return 0, 0, 0, false end
    while n < max do
        local c, got, _, e = ns.AHCost(buyID, (n + 1) * per)
        if not c or got < (n + 1) * per then break end
        local step = c - cost
        if step <= 0 or out < step * margin then break end
        n, cost, gain = n + 1, c, gain + out - step
        est = est or e == true
    end
    return n, cost, gain, est
end

-- prix du dernier des `count` exemplaires les moins chers (le plus cher
-- paye sur l echelle) : prix maxi du fil d achat
local function lastUnit(id, count)
    if not ns.AHCost or type(count) ~= "number" or count < 1 then return nil end
    local a = ns.AHCost(id, count)
    local b = ns.AHCost(id, count - 1)
    if a and b and a > b then return a - b end
end

-- un palier : { t, vl, vg (valeurs HV), sellL, sellG (prix de vente), age,
-- old, form ("greater" / "lesser" : forme a vendre), formGain (par
-- superieure), dir ("up" combiner, "down" separer, nil), n (superieures),
-- nBuy, nSell, buyID, sellID, cost, gain, income, roi, est }. Rapport k
-- du palier (3 pour les essences) ; un sens interdit (t.dir) n est pas
-- essaye
local function evaluate(t, o)
    local vl = ns.AHValues and ns.AHValues(t.lesser)
    local vg = ns.AHValues and ns.AHValues(t.greater)
    local r = { t = t, vl = vl, vg = vg }
    if not (vl and vg) then return r end
    r.sellL, r.sellG = sellPrice(vl), sellPrice(vg)
    r.age = math.max(vl.age or 0, vg.age or 0)
    r.old = r.age > o.fresh * 60
    if not (r.sellL and r.sellG) then return r end
    local k, dir = t.ratio or 3, t.dir or "both"
    r.form = r.sellG >= k * r.sellL and "greater" or "lesser"
    r.formGain = math.abs(r.sellG - k * r.sellL) * CUT
    local margin = 1 + math.max(0, o.margin) / 100
    local max = math.max(1, math.min(MAX_CAP, math.floor(o.max)))
    local n, cost, gain, est = 0, 0, 0, false
    if dir ~= "down" then n, cost, gain, est = walk(t.lesser, k, r.sellG * CUT, margin, max) end
    if n > 0 then
        r.dir, r.buyID, r.sellID, r.nBuy, r.nSell = "up", t.lesser, t.greater, k * n, n
    elseif dir ~= "up" then
        n, cost, gain, est = walk(t.greater, 1, k * r.sellL * CUT, margin, max)
        if n > 0 then r.dir, r.buyID, r.sellID, r.nBuy, r.nSell = "down", t.greater, t.lesser, n, k * n end
    end
    if r.dir then
        r.n, r.cost, r.gain, r.est = n, cost, gain, est
        r.income = cost + gain
        r.roi = cost > 0 and gain / cost * 100 or 0
    end
    return r
end

-- les paliers suivis ; nombre de swaps rentables (prix recents) et leur gain
local function evaluateAll(o)
    local list, n, sum, best = {}, 0, 0, nil
    for i, t in ipairs(activeTiers()) do
        local r = evaluate(t, o)
        r.i = i                 -- rang du palier (tri de la page)
        list[i] = r
        if r.dir and not r.old then
            n, sum = n + 1, sum + r.gain
            if not best or r.gain > best.gain then best = r end
        end
    end
    return list, n, sum, best
end

-- essences possedees, tous les persos (sacs et banque ; perso courant :
-- ses sacs en direct) ; id2 facultatif : les deux formes en une lecture
local function ownedCount(t, k) return (type(t) == "table" and num(t[k])) or 0 end

local function owned(id, id2)
    local root = ns.InitRoot and ns.InitRoot()
    local alts = type(root) == "table" and root.alts
    local me = ns.CharKey and ns.CharKey()
    local a1, a2, seenMe = 0, 0, false
    if type(alts) == "table" then
        for key, a in pairs(alts) do
            if type(a) == "table" then
                local bags = a.bags
                if key == me then
                    seenMe, bags = true, nil
                    a1 = a1 + ns.ItemCount(id)
                    if id2 then a2 = a2 + ns.ItemCount(id2) end
                end
                a1 = a1 + ownedCount(bags, id) + ownedCount(a.bank, id)
                if id2 then a2 = a2 + ownedCount(bags, id2) + ownedCount(a.bank, id2) end
            end
        end
    end
    if not seenMe then
        a1 = a1 + ns.ItemCount(id)
        if id2 then a2 = a2 + ns.ItemCount(id2) end
    end
    if id2 then return a1, a2 end
    return a1
end

-- encheres d essences en cours (onglet Mes encheres : lu HV ouvert)
local function posted()
    local out = {}
    activeTiers()
    if not AH.MineGroups then return out end
    local ok, groups = pcall(AH.MineGroups)
    if not ok or type(groups) ~= "table" then return out end
    for _, g in ipairs(groups) do
        if ESS[g.id] then out[#out + 1] = g end
    end
    return out
end

-- exemplaires en vente (hors vendues) des deux formes d un palier : une
-- seule lecture des encheres en cours
local function postedCounts(t)
    local l, g = 0, 0
    for _, p in ipairs(posted()) do
        if not p.sold then
            if p.id == t.lesser then
                l = l + (num(p.qty) or 0)
            elseif p.id == t.greater then
                g = g + (num(p.qty) or 0)
            end
        end
    end
    return l, g
end

---------------------------------------------------------------------------
-- Suivi : registre de la comptabilite
---------------------------------------------------------------------------

-- noms des essences (les ventes ne donnent que le nom)
local function namesIndex()
    local m = {}
    activeTiers()
    for id in pairs(ESS) do
        local n = ns.ItemName(id)
        if n then m[n] = id else AH.ItemLabel(id) end
    end
    return m
end

local SUMS = { "buyU", "buyC", "saleU", "saleNet", "profit", "stockU", "stockC", "expired", "extraU", "extraNet", "matched" }

-- bilan depuis `since` : liste par palier, total, operations (recentes d abord)
local function track(since)
    local r = AH.Ledger and AH.Ledger()
    local idx = namesIndex()
    local tiers = activeTiers()
    local by, ops = {}, {}
    for _, t in ipairs(tiers) do
        by[t.key] = { t = t, buyU = 0, buyC = 0, saleU = 0, saleNet = 0, expired = 0, bq = { 0, 0 }, sq = { 0, 0 } }
    end
    for _, tx in ipairs(r and r.tx or {}) do
        if type(tx) == "table" and (num(tx.t) or 0) >= since then
            local id = (tx.id and ESS[tx.id] and tx.id) or (type(tx.item) == "string" and idx[tx.item])
            local e = id and ESS[id]
            if e then
                local s = by[e.t.key]
                local q = math.max(1, num(tx.q) or 1)
                local form = e.g and 2 or 1
                if tx.k == "buy" then
                    s.buyU, s.buyC = s.buyU + q * e.u, s.buyC + (num(tx.p) or 0)
                    s.bq[form] = s.bq[form] + q
                elseif tx.k == "sale" then
                    s.saleU, s.saleNet = s.saleU + q * e.u, s.saleNet + (num(tx.p) or 0) - (num(tx.fee) or 0)
                    s.sq[form] = s.sq[form] + q
                elseif tx.k == "expired" or tx.k == "cancel" then
                    s.expired = s.expired + 1
                end
                ops[#ops + 1] = tx
            end
        end
    end
    local list, total = {}, {}
    for _, k in ipairs(SUMS) do total[k] = 0 end
    for _, t in ipairs(tiers) do
        local s = by[t.key]
        s.costU = s.buyU > 0 and s.buyC / s.buyU or nil
        s.saleUnit = s.saleU > 0 and s.saleNet / s.saleU or nil
        s.matched = math.min(s.buyU, s.saleU)
        s.profit = (s.costU and s.saleUnit) and s.matched * (s.saleUnit - s.costU) or 0
        s.stockU = math.max(0, s.buyU - s.saleU)
        s.stockC = s.costU and s.stockU * s.costU or 0
        s.extraU = math.max(0, s.saleU - s.buyU)
        s.extraNet = s.saleUnit and s.extraU * s.saleUnit or 0
        s.active = s.buyU > 0 or s.saleU > 0 or s.expired > 0
        for _, k in ipairs(SUMS) do total[k] = total[k] + s[k] end
        list[#list + 1] = s
    end
    table.sort(ops, function(a, b) return (num(a.t) or 0) > (num(b.t) or 0) end)
    return list, total, ops
end

---------------------------------------------------------------------------
-- Recherche dans l HV : la partie commune des deux noms ("Essence du
-- neant", "Nether Essence") ramene les deux formes d un coup
---------------------------------------------------------------------------

-- plus longue sous-chaine commune, sans mot coupe aux bords ("Lesser" et
-- "Greater" finissent tous deux par "er", "하급" et "상급" par "급") ni
-- caractere UTF-8 coupe (langues sans espaces)
local function common(a, b)
    local best = ""
    for i = 1, #a do
        local j = i + #best
        while j <= #a and b:find(a:sub(i, j), 1, true) do
            best = a:sub(i, j)
            j = j + 1
        end
    end
    if best:find(" ", 1, true) then
        local cutStart, cutEnd = false, false
        for _, s in ipairs({ a, b }) do
            local p = s:find(best, 1, true)
            if p > 1 and s:sub(p - 1, p - 1) ~= " " then cutStart = true end
            local after = s:sub(p + #best, p + #best)
            if after ~= "" and after ~= " " then cutEnd = true end
        end
        if cutStart and best:sub(1, 1) ~= " " then best = best:gsub("^[^ ]*", "") end
        if cutEnd and best:sub(-1) ~= " " then best = best:gsub("[^ ]*$", "") end
    end
    best = best:gsub("^[\128-\191]+", "")
    local i = #best
    while i > 0 and best:byte(i) >= 128 and best:byte(i) < 192 do i = i - 1 end
    if i > 0 then
        local c = best:byte(i)
        local need = c >= 240 and 4 or c >= 224 and 3 or c >= 192 and 2 or 1
        if #best - i + 1 < need then best = best:sub(1, i - 1) end
    end
    return strtrim(best)
end

-- texte cherche : la partie commune des deux noms (nil si trop courte)
local function searchText(t)
    local a, b = ns.ItemName(t.lesser), ns.ItemName(t.greater)
    local text = a and b and common(a, b)
    if text and #text < 4 then text = nil end
    return text
end

local function searchTier(t)
    if not (ns.AHFrame and ns.AHFrame()) then
        ns.Say(L.ESS_OPEN_AH)
        return
    end
    -- les deux formes a l ecran : un fil d achat de l une ou l autre reste
    AH.Search(t.greater, searchText(t), t.lesser)
end

---------------------------------------------------------------------------
-- Textes communs : infobulles (panneau /corp, page) et bandeau de detail
---------------------------------------------------------------------------

local function M(c) return AH.Money(c) end

local function signed(c)
    if c < 0 then return "|cffff6060-" .. M(-c) .. "|r" end
    if c > 0 then return GOOD_HEX .. "+" .. M(c) .. "|r" end
    return M(0)
end

-- couleurs des lignes d information
local LIGHT, GOOD, GOLDEN = { 0.85, 0.85, 0.85 }, GOOD_RGB, { 1, 0.82, 0 }
local SOFT, DIM, WARN = { 0.7, 0.7, 0.7 }, { 0.6, 0.6, 0.6 }, { 1, 0.6, 0.25 }

local function hex(c)
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

-- { texte, couleur } -> texte colore (bandeau, infobulle d une tuile)
local function colored(e) return hex(e[2]) .. e[1] .. "|r" end

local function joinInfo(lines)
    local out = {}
    for i, e in ipairs(lines) do out[i] = colored(e) end
    return table.concat(out, "\n")
end

-- nombre lisible : entier, sinon une decimale avec le separateur de la
-- langue ("7,5") : marge mini reglee au demi-point
local function numText(v)
    local r = math.floor(v + 0.5)
    if math.abs(v - r) < 0.05 then return tostring(r) end
    local sep = DECIMAL_SEPARATOR
    if type(sep) ~= "string" or issecret(sep) or sep == "" then sep = "." end
    return (string.format("%.1f", v):gsub("%.", function() return sep end))
end

-- pourcentage au format de la langue (L.ESS_PCT, "%d %%" ou "%d%%"),
-- decimale comprise
local function pctText(v)
    return string.format((L.ESS_PCT:gsub("%%d", "%%s")), numText(v))
end

-- ce qu on sait d un palier : { texte, couleur } par ligne. detail faux :
-- infobulle du panneau /corp, ou un clic sur la ligne cherche ; detail
-- vrai : page plein format (bandeau et infobulle des lignes), ou le clic
-- gauche choisit seulement : les prix trop anciens renvoient au bouton
-- « Chercher les deux formes »
local function tierInfo(r, detail)
    local t, o = r.t, opts()
    local margin = numText(o and o.margin or 10)
    local out = {}
    local function add(text, c) out[#out + 1] = { text, c } end
    local function itemLine(id, v)
        if v then
            add(string.format(L.ESS_TIP_ITEM, AH.ItemLabel(id), M(v.min), v.qty or 0, M(v.market or v.min)), LIGHT)
        else
            add(AH.ItemLabel(id) .. " : ?", DIM)
        end
    end
    itemLine(t.lesser, r.vl)
    itemLine(t.greater, r.vg)
    -- paire perso (ou rapport autre que 3) : le rapport et le sens permis
    if t.custom or t.ratio ~= 3 or t.dir ~= "both" then
        local only = (t.dir == "up" and L.ESS_ONLY_UP) or (t.dir == "down" and L.ESS_ONLY_DOWN) or nil
        add(string.format(L.ESS_TIP_RATIO, t.ratio) .. (only and (" · " .. only) or ""), SOFT)
    end
    if r.sellL and r.sellG then
        add(string.format(L.ESS_TIP_SELL, M(r.sellL), M(r.sellG)), SOFT)
        if r.dir then
            local fmt = r.dir == "up" and L.ESS_TIP_UP or L.ESS_TIP_DOWN
            add(string.format(fmt, r.nBuy, M(r.cost), r.nSell, M(r.income)), GOOD)
            add(string.format(L.ESS_TIP_PROFIT, M(r.gain), math.floor(r.roi + 0.5), margin), GOOD)
            if r.est then add(L.ESS_TIP_EST, WARN) end
        else
            add(string.format(L.ESS_TIP_NONE, margin), SOFT)
            -- forme a vendre : pas si elle demande un sens interdit
            local forbid = r.form == "greater" and "down" or "up"
            if r.form and t.dir ~= forbid then
                add(string.format(r.form == "greater" and L.ESS_FORM_G or L.ESS_FORM_L, M(r.formGain)), SOFT)
            end
        end
    end
    if r.age then
        add(string.format(L.ESS_TIP_AGE, ns.FormatAgo(time() - r.age)), DIM)
        if r.old then add(detail and L.ESS_OLD_D or L.ESS_TIP_OLD, WARN) end
    end
    local hl, hg = owned(t.lesser, t.greater)
    if hl + hg > 0 then add(string.format(L.ESS_TIP_OWNED, hl, hg), GOLDEN) end
    local pl, pg = postedCounts(t)
    if pl + pg > 0 then add(string.format(L.ESS_TIP_POSTED, pl, pg), GOLDEN) end
    return out
end

-- ce que vaut une unite : 1 inferieure ; 1 superieure = rapport du palier
-- (t), ou, pour un total, 3 sauf si un palier suivi a un autre rapport
local function unitText(t)
    if t and t.ratio ~= 3 then return string.format(L.ESS_TT_UNIT_N, t.ratio) end
    if not t and mixedRatios() then return L.ESS_TT_UNIT_MIX end
    return L.ESS_TT_UNIT
end

-- bilan d un palier (ou du total) sur la periode : { texte, couleur }
local function trackInfo(s)
    local out = {}
    local function add(text, c) out[#out + 1] = { text, c } end
    if s.bq then
        if s.buyU > 0 then
            add(string.format(L.ESS_TT_BUY, s.bq[1], s.bq[2], s.buyU, M(s.buyC), M(s.costU)), LIGHT)
        end
        if s.saleU > 0 then
            add(string.format(L.ESS_TT_SALE, s.sq[1], s.sq[2], s.saleU, M(s.saleNet), M(s.saleUnit)), LIGHT)
        end
    end
    if s.buyU > 0 and s.saleU > 0 then
        add(string.format(L.ESS_TT_PROFIT, s.matched or math.min(s.buyU, s.saleU), signed(s.profit)), GOOD)
    end
    if s.stockU > 0 then add(string.format(L.ESS_TT_STOCK, s.stockU, M(s.stockC)), GOLDEN) end
    if s.extraU > 0 then add(string.format(L.ESS_TT_EXTRA, s.extraU, M(s.extraNet)), SOFT) end
    if s.expired > 0 then add(string.format(L.ESS_TT_EXPIRED, s.expired), WARN) end
    add(unitText(s.t), DIM)
    return out
end

-- infobulle : titre or, lignes, ligne d aide grise
local function linesTip(owner, title, lines, help)
    local tip = ns.Tooltip(owner, "ANCHOR_RIGHT")
    tip:AddLine(title, C.gold[1], C.gold[2], C.gold[3])
    for _, e in ipairs(lines) do tip:AddLine(e[1], e[2][1], e[2][2], e[2][3], true) end
    if help then tip:AddLine(help, 0.7, 0.7, 0.7, true) end
    tip:Show()
end

-- etat d une enchere d essence en cours (onglet Mes encheres)
local function postedStatus(g)
    if g.sold then
        return "|cffffd100" .. L.MINE_SOLD .. "|r"
    elseif g.status == "under" and g.info and g.info.low then
        return "|cffff6060" .. string.format(L.MINE_UNDER, M(g.price - g.info.low)) .. "|r"
    elseif g.status == "maybe" and g.info and g.info.min then
        return "|cffffa040" .. string.format(L.MINE_MAYBE, M(g.info.min)) .. "|r"
    elseif g.status == "best" then
        return GOOD_HEX .. L.MINE_BEST .. "|r"
    elseif g.status == "alone" then
        return GOOD_HEX .. L.MINE_ALONE .. "|r"
    end
    return "|cff9d9d9d" .. L.MINE_UNKNOWN .. "|r"
end

---------------------------------------------------------------------------
-- Vue du panneau /corp essences (buildView : onglets Swaps / Suivi)
---------------------------------------------------------------------------

local views = {}

-- evaluation partagee (page, badge, sous-entrees, Accueil, panneau) :
-- refaite si les prix ou les reglages changent (version), sinon quand un
-- palier aux prix recents passe « trop ancien », au plus tard apres
-- DUE_MAX (age affiche dans le bandeau et les infobulles)
local DUE_MIN, DUE_MAX = 1, 30
local cache = {}

local function nextDue(list, o)
    local wait, limit = DUE_MAX, o.fresh * 60
    for _, r in ipairs(list) do
        if r.age and not r.old and limit - r.age + 1 < wait then wait = limit - r.age + 1 end
    end
    return math.max(DUE_MIN, wait)
end

local function evalCached()
    local o = opts()
    if not o then return nil end
    activeTiers()           -- paliers changes : version changee, calcul refait
    local now = GetTime()
    if cache.ver ~= version or not cache.due or now >= cache.due then
        cache.list, cache.n, cache.sum, cache.best = evaluateAll(o)
        cache.ver, cache.at = version, now
        cache.due = now + nextDue(cache.list, o)
    end
    return cache.list, cache.n, cache.sum, cache.best
end

local function numField(page, label, x, y, w, get, set)
    local fs = AH.Text(page, "GameFontDisableSmall", "LEFT")
    fs:SetPoint("TOPLEFT", page, "TOPLEFT", x, y)
    fs:SetText(label)
    local e = ns.UI.EditBox(page, w, 18)
    e:SetPoint("TOPLEFT", page, "TOPLEFT", x, y - 13)
    e:SetJustifyH("RIGHT")
    local function commit(self)
        set(self:GetText() or "")
        e:SetText(get())
        bump()
    end
    e:SetScript("OnEnterPressed", function(self) commit(self) self:ClearFocus() end)
    e:HookScript("OnEditFocusLost", commit)
    e.get = get
    return e
end

-- bouton a filet d or (vue choisie, periode choisie)
local function tabButton(parent, w, onClick)
    local b = ns.UI.Button(parent, "", w, onClick)
    b.line = b:CreateTexture(nil, "OVERLAY")
    b.line:SetHeight(2)
    b.line:SetPoint("BOTTOMLEFT", 1, 1)
    b.line:SetPoint("BOTTOMRIGHT", -1, 1)
    b.line:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.9)
    return b
end

local function paintTab(b, on)
    b.line:SetShown(on)
    if on then b.cuiText:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) else b.cuiText:SetTextColor(0.75, 0.75, 0.75) end
end

local function repaintAll()
    bump()
    for _, v in ipairs(views) do v.paintedAt = nil end
end

-- infobulle d un palier (clic : chercher les deux formes)
local function tierTip(row)
    local r = row.r
    if not r then return end
    linesTip(row, tierName(r.t), tierInfo(r), L.ESS_TIP_CLICK)
end

local function makeTierRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    ns.UI.Gradient(hl, "HORIZONTAL", C.violet[1], C.violet[2], C.violet[3], 0.25, C.violet[1], C.violet[2], C.violet[3], 0.02)
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.03)
    -- la superieure, et l inferieure posee en bas a droite
    local function icon(size, x, y, sub)
        local f = row:CreateTexture(nil, "ARTWORK", nil, sub)
        f:SetSize(size, size)
        f:SetPoint("TOPLEFT", row, "TOPLEFT", x, y)
        f:SetColorTexture(0, 0, 0, 1)
        local tex = row:CreateTexture(nil, "ARTWORK", nil, sub + 1)
        tex:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
        tex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        return tex
    end
    row.iconG = icon(28, 2, -4, 1)
    row.iconL = icon(20, 18, -26, 3)
    row.right = AH.Text(row, "GameFontHighlightSmall", "RIGHT")
    row.right:SetPoint("TOPRIGHT", row, "TOPRIGHT", -2, -6)
    row.name = AH.Text(row, "GameFontNormal", "LEFT")
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 46, -4)
    row.name:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
    row.prices = AH.Text(row, "GameFontHighlightSmall", "LEFT")
    row.prices:SetPoint("TOPLEFT", row, "TOPLEFT", 46, -22)
    row.prices:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    row.action = AH.Text(row, "GameFontDisableSmall", "LEFT")
    row.action:SetPoint("TOPLEFT", row, "TOPLEFT", 46, -37)
    row.action:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    row:SetScript("OnClick", function(self) if self.r then searchTier(self.r.t) end end)
    row:SetScript("OnEnter", tierTip)
    row:SetScript("OnLeave", function() ns.HideTooltip() end)
    return row
end

local function fillTierRow(row, r, i)
    local t = r.t
    row.r = r
    row.stripe:SetShown(i % 2 == 0)
    row.iconG:SetTexture(ns.ItemIcon(t.greater))
    row.iconL:SetTexture(ns.ItemIcon(t.lesser))
    row.name:SetText(tierName(t))
    if not (r.vl and r.vg) then
        row.prices:SetText("|cff9d9d9d—|r")
        row.right:SetText("")
        row.action:SetText("|cffff9a40" .. L.ESS_NOPRICE .. "|r")
        return
    end
    local prices = string.format(L.ESS_PRICES, t.ratio, M(t.ratio * r.vl.min), M(r.vg.min))
    if r.old then prices = prices .. "  |cffff9a40" .. ns.FormatAgo(time() - r.age) .. "|r" end
    row.prices:SetText(prices)
    if r.dir then
        local col = r.old and "ff9a40" or GOOD_RRGGBB
        row.right:SetText("|cff" .. col .. string.format(L.ESS_GAIN, M(r.gain), math.floor(r.roi + 0.5)) .. "|r")
        local fmt = r.dir == "up" and L.ESS_UP or L.ESS_DOWN
        row.action:SetText("|cff" .. col .. string.format(fmt, r.nBuy, M(r.cost), r.nSell) .. "|r")
    else
        row.right:SetText("|cff9d9d9d" .. L.ESS_NONE .. "|r")
        -- forme a vendre : pas si elle demande un sens interdit
        if r.form and t.dir ~= (r.form == "greater" and "down" or "up") then
            local fmt = r.form == "greater" and L.ESS_FORM_G or L.ESS_FORM_L
            row.action:SetText(string.format(fmt, M(r.formGain)))
        else
            row.action:SetText("")
        end
    end
end

-- une ligne du tableau de suivi : palier, achats, ventes, benefice
local function trackRowTip(self)
    local s = self.s
    if not s then return end
    linesTip(self, s.t and tierName(s.t) or L.ESS_TOTAL, trackInfo(s))
end

local KIND = { sale = { "BOOK_K_SALE", GOOD_RRGGBB }, buy = { "BOOK_K_BUY", "ff9060" }, expired = { "BOOK_K_EXPIRED", "9d9d9d" },
               cancel = { "BOOK_K_CANCEL", "9d9d9d" } }

-- ligne de palier du panneau : les cinq de depart, puis a la demande
-- (paires perso), TL.PANEL_ROWS au plus
local function panelRow(v, i)
    local row = v.rows[i]
    if row then return row end
    row = makeTierRow(v.sw)
    row:SetPoint("TOPLEFT", v.sw, "TOPLEFT", PAD - 2, -54 - (i - 1) * ROW_H)
    row:SetPoint("RIGHT", v.sw, "RIGHT", -PAD + 2, 0)
    v.rows[i] = row
    return row
end

-- ligne du suivi du panneau : un palier, ou le total (police doree)
local function makeTrackRow(tr, labW, colW, total)
    local row = CreateFrame("Frame", nil, tr)
    row:SetHeight(15)
    row:EnableMouse(true)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.06)
    row.label = AH.Text(row, total and "GameFontNormalSmall" or "GameFontHighlightSmall", "LEFT")
    row.label:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.label:SetWidth(labW)
    row.cells = {}
    for c = 1, 3 do
        local fs = AH.Text(row, "GameFontHighlightSmall", "RIGHT")
        fs:SetPoint("LEFT", row, "LEFT", labW + (c - 1) * colW, 0)
        fs:SetWidth(colW)
        row.cells[c] = fs
    end
    row:SetScript("OnEnter", trackRowTip)
    row:SetScript("OnLeave", function() ns.HideTooltip() end)
    return row
end

-- intertitre du suivi (texte et filet d AH.Header) replace a y
local function headerAt(h, tr, y)
    h.fs:ClearAllPoints()
    h.fs:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD, y)
    if h.line then
        h.line:ClearAllPoints()
        h.line:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD, y - 16)
        h.line:SetPoint("TOPRIGHT", tr, "TOPRIGHT", -PAD, y - 16)
    end
end

-- suivi du panneau pour n paliers : leurs lignes, le total, puis le
-- stock, les encheres en cours et les operations, a la suite (memes
-- positions qu avant pour les cinq paliers)
local function placeTrack(v, n)
    if v.placedN == n then return end
    v.placedN = n
    local tr = v.tr
    local function at(f, y)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD, y)
        f:SetPoint("RIGHT", tr, "RIGHT", -PAD, 0)
    end
    local y = -46
    for i = 1, n do
        local row = v.trows[i] or makeTrackRow(tr, v.labW, v.colW, false)
        v.trows[i] = row
        at(row, y)
        row:Show()
        y = y - 15
    end
    for i = n + 1, #v.trows do
        v.trows[i]:Hide()
        v.trows[i].s = nil
    end
    y = y - 3
    at(v.ttotal, y)
    y = y - 19
    at(v.stock, y)
    y = y - 20
    headerAt(v.hPosted, tr, y)
    y = y - 22
    for _, fs in ipairs(v.posted) do
        at(fs, y)
        y = y - 14
    end
    y = y - 6
    headerAt(v.hLast, tr, y)
    y = y - 22
    v.list:ClearAllPoints()
    v.list:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD, y)
    v.list:SetPoint("BOTTOMRIGHT", tr, "BOTTOMRIGHT", -PAD, 8)
    at(v.empty, y)
end

local function buildView(page, w, top)
    local v = { page = page, w = w }
    -- deux vues : swaps et suivi
    local half = (w - 2 * PAD - 6) / 2
    v.tabs = {
        swap = tabButton(page, half, function() local o = opts() if o then o.view = "swap" end repaintAll() end),
        track = tabButton(page, half, function() local o = opts() if o then o.view = "track" end repaintAll() end),
    }
    v.tabs.swap:SetSize(half, 22)
    v.tabs.swap:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, top)
    v.tabs.swap:SetText(L.ESS_VIEW_SWAP)
    v.tabs.track:SetSize(half, 22)
    v.tabs.track:SetPoint("LEFT", v.tabs.swap, "RIGHT", 6, 0)
    v.tabs.track:SetText(L.ESS_VIEW_TRACK)

    -- Swaps
    local sw = CreateFrame("Frame", nil, page)
    sw:SetPoint("TOPLEFT", page, "TOPLEFT", 0, top - 28)
    sw:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    v.sw = sw
    v.summary = AH.Text(sw, "GameFontHighlightSmall", "LEFT")
    v.summary:SetPoint("TOPLEFT", sw, "TOPLEFT", PAD, -2)
    v.summary:SetPoint("RIGHT", sw, "RIGHT", -PAD, 0)
    v.fields = {
        numField(sw, L.ESS_MARGIN, PAD, -18, 44, function() local o = opts() return tostring(o and o.margin or 10) end, function(s)
            local n, o = tonumber((s:gsub("%%", ""))), opts()
            if n and o and n >= 0 and n <= 500 then o.margin = n end
        end),
        numField(sw, L.ESS_MAX, PAD + 96, -18, 44, function() local o = opts() return tostring(o and o.max or 20) end, function(s)
            local n, o = tonumber(s), opts()
            if n and o and n >= 1 then o.max = math.min(MAX_CAP, math.floor(n)) end
        end),
        numField(sw, L.ESS_FRESH, PAD + 192, -18, 44, function() local o = opts() return tostring(o and o.fresh or 60) end, function(s)
            local n, o = tonumber(s), opts()
            if n and o and n >= 1 and n <= 2880 then o.fresh = math.floor(n) end
        end),
    }
    v.rows = {}
    for i = 1, #TIERS do panelRow(v, i) end
    v.hint = AH.Text(sw, "GameFontDisableSmall", "LEFT")
    v.hint:SetPoint("TOPLEFT", sw, "TOPLEFT", PAD, -58 - #TIERS * ROW_H)
    v.hint:SetPoint("RIGHT", sw, "RIGHT", -PAD, 0)
    v.hint:SetHeight(52)
    v.hint:SetWordWrap(true)
    v.hint:SetJustifyV("TOP")
    v.hint:SetText(L.ESS_HINT)

    -- Suivi
    local tr = CreateFrame("Frame", nil, page)
    tr:SetPoint("TOPLEFT", page, "TOPLEFT", 0, top - 28)
    tr:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    v.tr = tr
    v.periods = {}
    for i, d in ipairs(PERIODS) do
        local b = tabButton(tr, 50, function()
            local o = opts()
            if o then o.days = d end
            repaintAll()
        end)
        b:SetSize(50, 20)
        b:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD + (i - 1) * 54, -2)
        b:SetText(string.format(L.ESS_PERIOD, d))
        b.days = d
        v.periods[i] = b
    end
    local labW = 74
    local colW = math.floor((w - PAD * 2 - labW) / 3)
    v.labW, v.colW = labW, colW
    local heads = { L.ESS_COL_BUY, L.ESS_COL_SALE, L.ESS_COL_PROFIT }
    local h0 = AH.Text(tr, "GameFontNormalSmall", "LEFT")
    h0:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD, -30)
    h0:SetText(L.ESS_COL_TIER)
    for c = 1, 3 do
        local fs = AH.Text(tr, "GameFontNormalSmall", "RIGHT")
        fs:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD + labW + (c - 1) * colW, -30)
        fs:SetWidth(colW)
        fs:SetText(heads[c])
    end
    -- lignes des paliers (placeTrack les cree et les place), total
    v.trows = {}
    v.ttotal = makeTrackRow(tr, labW, colW, true)
    v.stock = AH.Text(tr, "GameFontDisableSmall", "LEFT")
    local hfs, hline = AH.Header(tr, L.ESS_SEC_POSTED, -163)
    v.hPosted = { fs = hfs, line = hline }
    v.posted = {}
    for i = 1, 4 do v.posted[i] = AH.Text(tr, "GameFontHighlightSmall", "LEFT") end
    hfs, hline = AH.Header(tr, L.ESS_SEC_LAST, -247)
    v.hLast = { fs = hfs, line = hline }
    v.list = AH.List(tr, 16, function(list)
        local row = CreateFrame("Frame", nil, list)
        row.when = AH.Text(row, "GameFontDisableSmall", "LEFT")
        row.when:SetPoint("LEFT", 0, 0)
        row.when:SetWidth(34)
        row.kind = AH.Text(row, "GameFontHighlightSmall", "LEFT")
        row.kind:SetPoint("LEFT", row.when, "RIGHT", 2, 0)
        row.kind:SetWidth(54)
        row.amount = AH.Text(row, "GameFontHighlightSmall", "RIGHT")
        row.amount:SetPoint("RIGHT", 0, 0)
        row.item = AH.Text(row, "GameFontHighlightSmall", "LEFT")
        row.item:SetPoint("LEFT", row.kind, "RIGHT", 2, 0)
        row.item:SetPoint("RIGHT", row.amount, "LEFT", -4, 0)
        return row
    end, function(row, tx)
        row.when:SetText(date and date("%d/%m", tx.t) or "")
        local k = KIND[tx.k] or { "", "ffffff" }
        row.kind:SetText("|cff" .. k[2] .. (L[k[1]] or tx.k) .. "|r")
        local item = tx.item or ""
        if tx.q and tx.q > 1 then item = item .. " x" .. tx.q end
        row.item:SetText(item)
        local a
        if tx.k == "sale" then a = (tx.p or 0) - (tx.fee or 0) elseif tx.k == "buy" then a = -(tx.p or 0) end
        row.amount:SetText(a and signed(a) or "")
    end)
    v.empty = AH.Text(tr, "GameFontDisableSmall", "LEFT")
    v.empty:SetHeight(44)
    v.empty:SetWordWrap(true)
    v.empty:SetJustifyV("TOP")
    v.empty:SetText(L.ESS_EMPTY)
    placeTrack(v, #TIERS)
    views[#views + 1] = v
    return v
end

local function postedLine(g)
    return g.qty .. " × " .. AH.QualityHex(g.id) .. AH.ItemLabel(g.id) .. "|r " .. M(g.price) .. "  " .. postedStatus(g)
end

-- swaps du panneau : les paliers suivis, TL.PANEL_ROWS au plus (les autres :
-- page Essences de l HV, dit l aide sous la derniere ligne)
local function paintSwap(v)
    local list, n, sum = evalCached()
    if not list then return end
    local shown = math.min(#list, TL.PANEL_ROWS)
    for i = 1, shown do
        local row = panelRow(v, i)
        fillTierRow(row, list[i], i)
        row:Show()
    end
    for i = shown + 1, #v.rows do
        v.rows[i]:Hide()
        v.rows[i].r = nil
    end
    v.hint:ClearAllPoints()
    v.hint:SetPoint("TOPLEFT", v.sw, "TOPLEFT", PAD, -58 - shown * ROW_H)
    v.hint:SetPoint("RIGHT", v.sw, "RIGHT", -PAD, 0)
    if #list == 0 then
        v.hint:SetText(L.ESS_NO_TIERS)
    elseif #list > shown then
        v.hint:SetText(L.ESS_HINT .. " " .. string.format(L.ESS_PANEL_MORE, #list - shown))
    else
        v.hint:SetText(L.ESS_HINT)
    end
    if n > 0 then
        v.summary:SetText(string.format(L.ESS_SUMMARY, n, M(sum)))
    else
        v.summary:SetText("|cff9d9d9d" .. L.ESS_SUMMARY_NONE .. "|r")
    end
    for _, e in ipairs(v.fields) do
        if not e:HasFocus() then e:SetText(e.get()) end
    end
end

-- suivi du panneau : TL.PANEL_TRACK paliers au plus (le total les compte
-- tous)
local function paintTrack(v, o)
    for _, b in ipairs(v.periods) do paintTab(b, b.days == o.days) end
    local list, total, ops = track(time() - o.days * 86400)
    local shown = math.min(#list, TL.PANEL_TRACK)
    placeTrack(v, shown)
    for i = 1, shown do
        local s, row = list[i], v.trows[i]
        row.s = s
        row.label:SetText(tierName(s.t))
        row.label:SetAlpha(s.active and 1 or 0.45)
        row.cells[1]:SetText(s.buyC > 0 and M(s.buyC) or "|cff9d9d9d—|r")
        row.cells[2]:SetText(s.saleNet > 0 and M(s.saleNet) or "|cff9d9d9d—|r")
        row.cells[3]:SetText((s.buyU > 0 and s.saleU > 0) and signed(s.profit) or "|cff9d9d9d—|r")
    end
    local trow = v.ttotal
    trow.s = total
    trow.label:SetText(L.ESS_TOTAL)
    trow.cells[1]:SetText(M(total.buyC))
    trow.cells[2]:SetText(M(total.saleNet))
    trow.cells[3]:SetText(signed(total.profit))
    v.stock:SetText(string.format(L.ESS_STOCK, M(total.stockC), total.expired))
    local p = posted()
    for i, fs in ipairs(v.posted) do
        local g = p[i]
        if g then
            fs:SetText(postedLine(g))
        elseif i == 1 then
            fs:SetText("|cff9d9d9d" .. L.ESS_POSTED_NONE .. "|r")
        else
            fs:SetText("")
        end
    end
    v.list:SetData(ops)
    v.empty:SetShown(#ops == 0)
end

local function paint(v, force)
    if not v then return end
    local now = GetTime()
    -- swaps : au plus une fois par seconde ; suivi : toutes les 3 s
    local o = opts()
    if not o then return end
    local every = o.view == "track" and 3 or 1
    if not force and v.ver == version and v.paintedAt and now - v.paintedAt < every then return end
    v.paintedAt = now
    paintTab(v.tabs.swap, o.view == "swap")
    paintTab(v.tabs.track, o.view == "track")
    v.sw:SetShown(o.view == "swap")
    v.tr:SetShown(o.view == "track")
    if o.view == "swap" then paintSwap(v) else paintTrack(v, o) end
    v.ver = version
end

---------------------------------------------------------------------------
-- Page « Essences » de la vue plein format (Plein.lua) : calcul partage,
-- fil d achat, synthese de l Accueil
---------------------------------------------------------------------------

local PAGE_W, PAGE_H = 614, 492       -- cadre d une page (Plein.lua)
local DASH = "|cff9d9d9d—|r"
local P = { view = "swap" }           -- etat de la page : cadres, vue, palier voulu

-- swaps rentables aux prix recents, le plus gros gain d abord
local function byGain(a, b)
    if a.gain ~= b.gain then return a.gain > b.gain end
    return a.i < b.i
end

local function goodSwaps(list)
    local out = {}
    for _, r in ipairs(list or {}) do
        if r.dir and not r.old then out[#out + 1] = r end
    end
    table.sort(out, byGain)
    return out
end

local function pct(roi) return string.format(L.ESS_PCT, math.floor(roi + 0.5)) end
local function dirWord(r) return r.dir == "up" and L.ESS_DIR_UP or L.ESS_DIR_DOWN end

-- reglage change (page ou panneau) : tout se redessine
local function changed()
    repaintAll()
    if AH.Refresh then AH.Refresh("ess") end
end

-- fil d achat d un swap : la forme a acheter, cherchee avec l autre (partie
-- commune des noms) ; prix maxi = le dernier exemplaire de l echelle ;
-- revente par exemplaire achete (1/N de sup, ou N inf ; N = rapport du
-- palier) ; « Ensuite » : les autres swaps rentables, relus a la demande
-- (palier compare par sa cle : une paire perso est refaite quand les
-- reglages changent)
local feedOf

local function nextFeeds(t)
    local out = {}
    for _, r in ipairs(goodSwaps((evalCached()))) do
        if r.t.key ~= t.key then out[#out + 1] = feedOf(r) end
    end
    return out
end

feedOf = function(r)
    local t, up = r.t, r.dir == "up"
    local k = t.ratio or 3
    return {
        id = r.buyID, text = searchText(t), qty = r.nBuy, max = lastUnit(r.buyID, r.nBuy),
        resale = up and r.sellG / k or k * r.sellL, cut = FEE, profit = r.gain,
        label = string.format(L.ESS_FEED, tierName(t), dirWord(r), pct(r.roi)),
        source = "ess", page = "ess", sub = "swap",
        nextFn = function() return nextFeeds(t) end,
    }
end

-- clic (evenement materiel) : fil d achat, sinon simple recherche ; pas
-- de fil sur des prix trop anciens (max et revente lus sur une echelle
-- perimee) : le bouton est grise, et un palier devenu ancien entre le
-- dessin du bandeau et le clic renvoie a « Chercher les deux formes »
local function startFeed(r)
    if not (r and r.dir) then return end
    if r.old then
        ns.Say(L.ESS_OLD_D)
        return
    end
    if not (ns.AHFrame and ns.AHFrame()) then
        ns.Say(L.ESS_OPEN_AH)
        return
    end
    local f = feedOf(r)
    if AH.StartFeed then AH.StartFeed(f) else AH.Search(f.id, f.text) end
end

-- ouvre la page sur un palier (Accueil)
local function openTier(key)
    P.want = key
    if AH.ShowFull then AH.ShowFull(true, "ess", "swap") end
    if P.tbl and P.want and P.tbl:Select(P.want) then P.want = nil end
end

-- badge du menu : la meilleure marge (« +14 % »), nil sans swap rentable
local function pageBadge()
    local best
    for _, r in ipairs(goodSwaps((evalCached()))) do
        if not best or r.roi > best then best = r.roi end
    end
    if best then return BADGE_HEX .. "+" .. pct(best) .. "|r" end
end

local function pageSubs()
    local _, n = evalCached()
    return {
        { key = "swap", label = L.ESS_VIEW_SWAP, badge = (n or 0) > 0 and tostring(n) or nil },
        { key = "track", label = L.ESS_VIEW_TRACK },
        { key = "tiers", label = L.ESS_VIEW_TIERS },
    }
end

-- Accueil : une seule tache, le meilleur swap rentable aux prix recents
-- (« +N autres swaps » s il y en a d autres), comme les autres pages qui
-- regroupent leurs elements ; clic sur la ligne : la vue Swaps (pas la
-- derniere sous-entree, qui peut etre le Suivi) ; bouton : ce palier
local function summaryTodo()
    local list = goodSwaps((evalCached()))
    local r = list[1]
    if not r then return {} end
    local key = r.t.key
    local fmt = r.dir == "up" and L.ESS_TODO_UP or L.ESS_TODO_DOWN
    local sub = string.format(fmt, r.nBuy, M(lastUnit(r.buyID, r.nBuy) or 0), r.nSell, M(r.gain))
    if #list == 2 then
        sub = sub .. " · " .. L.ESS_TODO_MORE1
    elseif #list > 2 then
        sub = sub .. " · " .. string.format(L.ESS_TODO_MORE, #list - 1)
    end
    return { {
        text = string.format(L.ESS_TODO, tierName(r.t), dirWord(r), GOOD_HEX .. "+" .. pct(r.roi) .. "|r"),
        -- icone : la forme a ACHETER (son clic lance le fil d achat de cet
        -- objet, celui du sous-texte : r.nBuy au prix de r.buyID)
        sub = sub, button = L.ESS_SEE, onClick = function() openTier(key) end, prio = 50, item = r.buyID,
        page = "ess", pageSub = "swap",
    } }
end

---------------------------------------------------------------------------
-- Page : vue Swaps (reglages, tableau des paliers, bandeau)
---------------------------------------------------------------------------

-- reglages : trois blocs de STEP_BLOCK (libelle sur toute la largeur du
-- bloc, compteur dessous), puis la rangee des cases, puis le tableau
local STEP_BLOCK, STEP_LBL_W, STEP_W = 204, 194, 124
local STEP_LBL_Y, STEP_Y, CHECK_Y = -22, -36, -68
local SWAP_TOP = 84                         -- haut du tableau des paliers
local SWAP_ROW_H = AH.ROW_H or 24          -- ligne commune des tableaux
local SWAP_TBL_H = 20 + 5 * SWAP_ROW_H + 18 + 2   -- en-tete, 5 lignes, aide, liseres
local DETAIL_EVERY = 5                      -- bandeau : possedees, en vente relues

local function rowKey(row) return row.t.key end
local function noPrice(r) return not (r.vl and r.vg) end
local function gainColor(r)
    if r.old then return WARN[1], WARN[2], WARN[3] end
    return GOOD[1], GOOD[2], GOOD[3]
end
local function oldColor(r)
    if r.old then return WARN[1], WARN[2], WARN[3] end
end

local function dirCell(r)
    if not r.dir then return DASH end
    return r.dir == "up" and L.ESS_SENS_UP or L.ESS_SENS_DOWN, gainColor(r)
end

local function qtyCell(r)
    if not r.dir then return DASH end
    return string.format(r.dir == "up" and L.ESS_QTY_L or L.ESS_QTY_G, r.nBuy)
end

-- colonne des inferieures : prix de N inferieures (N = rapport du palier,
-- 3 pour les essences) ; titre « 3 inf », ou « N inf » si un palier suivi
-- a un autre rapport (lesserTitle)
local function swapCols()
    P.colLesser = { key = "lesser", title = L.ESS_COL_LESSER, width = 72, align = "RIGHT",
          headTip = L.ESS_COL_LESSER_TIP,
          text = function(r) if r.vl then return M(r.t.ratio * r.vl.min), oldColor(r) end return DASH end,
          sortKey = function(r) return r.vl and r.t.ratio * r.vl.min end }
    return {
        { key = "tier", title = L.ESS_COL_TIER, width = 0, min = 80,
          item = function(r) return r.t.greater end, text = function(r) return tierName(r.t) end,
          sortKey = function(r) return r.i end, firstDesc = false },
        P.colLesser,
        { key = "greater", title = L.ESS_COL_GREATER, width = 72, align = "RIGHT",
          text = function(r) if r.vg then return M(r.vg.min), oldColor(r) end return DASH end,
          sortKey = function(r) return r.vg and r.vg.min end },
        { key = "dir", title = L.ESS_COL_DIR, width = 70, text = dirCell, sortKey = function(r) return r.dir end },
        { key = "qty", title = L.ESS_COL_QTY, width = 58, align = "RIGHT", text = qtyCell,
          sortKey = function(r) return r.nBuy end },
        { key = "cost", title = L.ESS_COL_COST, width = 72, align = "RIGHT",
          text = function(r) if r.dir then return M(r.cost) end return DASH end, sortKey = function(r) return r.cost end },
        { key = "gain", title = L.ESS_COL_GAIN, width = 72, align = "RIGHT",
          text = function(r) if r.dir then return "+" .. M(r.gain), gainColor(r) end return DASH end,
          sortKey = function(r) return r.gain end },
        { key = "roi", title = L.ESS_COL_ROI, width = 46, align = "RIGHT",
          text = function(r) if r.dir then return pct(r.roi), gainColor(r) end return DASH end,
          sortKey = function(r) return r.roi end },
    }
end

-- titre de la page (or) et texte gris a droite, sur toute la largeur
local function header(f, text)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    if ns.UI.HeadFont then pcall(ns.UI.HeadFont, title, AH.TITLE_SIZE or 16) end
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    title:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    title:SetText(text)
    local right = AH.Label(f, "", "GameFontHighlightSmall")
    right:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -4)
    right:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -4)
    right:SetJustifyH("RIGHT")
    return title, right
end

local function setOpt(key, v)
    local o = opts()
    if not o then return end
    if key ~= "margin" then v = math.floor(v) end
    o[key] = v
    changed()
end

local function fmtPct(v) return pctText(v) end
local function fmtMin(v) return string.format(L.ESS_MIN_FMT, math.floor(v + 0.5)) end

-- compteurs : marge mini (%, au demi-point : l ancien champ acceptait les
-- decimales, le panneau /corp aussi), superieures par swap, fraicheur des
-- prix (min). Libelle au-dessus, sur toute la largeur du bloc (aucune
-- langue coupee) ; compteur assez large pour « 2880 min » (unite comprise)
local function buildSteppers(f)
    local specs = {
        { L.ESS_L_MARGIN, "margin", 0, 500, 0.5, fmtPct },
        { L.ESS_L_MAX, "max", 1, MAX_CAP, 1 },
        { L.ESS_L_FRESH, "fresh", 1, 2880, 1, fmtMin },
    }
    P.steps, P.stepLabels = {}, {}
    for i, s in ipairs(specs) do
        local x, key = (i - 1) * STEP_BLOCK, s[2]
        local fs = AH.Label(f, s[1])
        fs:SetPoint("TOPLEFT", f, "TOPLEFT", x, STEP_LBL_Y)
        fs:SetPoint("TOPRIGHT", f, "TOPLEFT", x + STEP_LBL_W, STEP_LBL_Y)
        local st = AH.Stepper(f, STEP_W, function() local o = opts() return o and o[key] end,
            function(v) setOpt(key, v) end, s[3], s[4], s[5], s[6])
        st:SetPoint("TOPLEFT", f, "TOPLEFT", x, STEP_Y)
        P.steps[i], P.stepLabels[i] = st, fs
    end
end

-- cases : annonce apres un scan, swap dans les infobulles des essences ;
-- la 2e suit la fin du libelle de la 1re (longueur de chaque langue :
-- pas de chevauchement, ni du texte ni des zones de clic, que
-- ns.UI.Check etend sur tout le libelle + 4 px)
local function buildChecks(f)
    local specs = { { "announce", L.ESS_OPT_ANNOUNCE }, { "tip", L.ESS_OPT_TIP } }
    P.checks = {}
    for i, s in ipairs(specs) do
        local key = s[1]
        local c = ns.UI.Check(f, s[2], function(v)
            local o = opts()
            if o then o[key] = v and true or false end
        end)
        if i == 1 then
            c:SetPoint("LEFT", f, "TOPLEFT", -5, CHECK_Y)
        else
            c:SetPoint("LEFT", P.checks[1].label, "RIGHT", 16, 0)
        end
        c.key = key
        P.checks[i] = c
    end
end

-- boutons du bandeau : toujours sur le palier choisi au moment du clic
local function selected() return P.tbl and (P.tbl:GetSelected()) end
local function feedClick() startFeed(selected()) end
local function bothClick()
    local r = selected()
    if r then searchTier(r.t) end
end

local function detailSub(r)
    if noPrice(r) then return "|cffff9a40" .. L.ESS_NOPRICE_D .. "|r" end
    if r.dir then
        local col = r.old and "ff9a40" or GOOD_RRGGBB
        local dir = r.dir == "up" and L.ESS_SENS_UP or L.ESS_SENS_DOWN
        return "|cff" .. col .. tierName(r.t) .. " · " .. dir .. " · "
            .. string.format(L.ESS_GAIN, M(r.gain), math.floor(r.roi + 0.5)) .. "|r"
    end
    return "|cff9d9d9d" .. tierName(r.t) .. " · " .. L.ESS_NONE .. "|r"
end

-- fil d achat : grise (meme texte, infobulle ESS_OLD_D) sur des prix trop
-- anciens, comme partout ailleurs (ni comptes ni annonces)
local function detailButtons(r)
    local list = {}
    if r.dir then
        local up = r.dir == "up"
        local tip = r.old and L.ESS_OLD_D or string.format(up and L.ESS_BTN_UP_TIP or L.ESS_BTN_DOWN_TIP, r.nBuy,
            M(lastUnit(r.buyID, r.nBuy) or 0), r.nSell)
        list[1] = { text = up and L.ESS_BTN_BUY_L or L.ESS_BTN_BUY_G, onClick = feedClick,
            disabled = r.old and true or nil, tip = tip }
    end
    list[#list + 1] = { text = L.ESS_BTN_BOTH, onClick = bothClick, tip = L.ESS_BTN_BOTH_TIP }
    return list
end

-- bandeau du palier choisi (onSelect du tableau, et relecture lente de
-- refreshSwap : possedees et en vente ne changent pas la version)
local function fillDetail(r)
    local d = P.detail
    if not d then return end
    P.detailAt = GetTime()
    if not r then
        d:SetEmpty(L.ESS_PICK)
        return
    end
    d:SetItem(r.t.greater, searchText(r.t) or tierName(r.t), detailSub(r))
    local lines = {}
    for i, e in ipairs(tierInfo(r, true)) do lines[i] = colored(e) end
    d:SetLines(lines)
    d:SetButtons(detailButtons(r))
end

-- clic droit ou Maj-clic : chercher les deux formes (meme geste que les
-- autres tableaux de l HV)
local function swapClick(r, button)
    if not r then return end
    if button == "RightButton" or (IsShiftKeyDown and IsShiftKeyDown()) then searchTier(r.t) end
end

-- infobulle d une ligne : comme le bandeau (detail vrai : ici le clic
-- gauche choisit seulement, prix anciens -> « Chercher les deux formes »),
-- puis l aide du Maj-clic et du clic droit
local function swapEnter(rowFrame, r)
    if r then linesTip(rowFrame, tierName(r.t), tierInfo(r, true), L.ESS_TIP_RCLICK) end
end

local function place(w, f, y, h)
    w:SetPoint("TOPLEFT", f, "TOPLEFT", 0, y)
    w:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, y)
    w:SetHeight(h)
end

local function buildSwap(page)
    local f = CreateFrame("Frame", nil, page)
    f:SetAllPoints(page)
    local _, right = header(f, L.MOD_ESS)
    P.summary = right
    buildSteppers(f)
    buildChecks(f)
    local o = opts()
    local t = AH.Table(f, {
        rowH = SWAP_ROW_H, cols = swapCols(), sort = { col = "gain", desc = true }, store = o and o.swapSort,
        key = rowKey, onSelect = fillDetail, onClick = swapClick, onEnter = swapEnter,
        dim = noPrice, foot = L.ESS_FOOT, empty = L.ESS_NO_TIERS,
    })
    place(t, f, -SWAP_TOP, SWAP_TBL_H)
    P.tbl = t
    local d = AH.Detail(f)
    d:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -8)
    d:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    d:SetEmpty(L.ESS_PICK)
    P.detail = d
    return f
end

-- le tableau ne recoit une liste qu apres un nouveau calcul (sinon memes
-- objets : ni onSelect, ni infobulle refaits chaque seconde) ; le bandeau
-- est relu toutes les DETAIL_EVERY s (essences possedees, encheres)
local function refreshSwap()
    local list, n, sum = evalCached()
    if not list then return end
    if list ~= P.shownList then
        P.shownList = list
        P.tbl:SetData(list)
    elseif not P.detailAt or GetTime() - P.detailAt >= DETAIL_EVERY then
        fillDetail((P.tbl:GetSelected()))
    end
    if P.want and P.tbl:Select(P.want) then P.want = nil end
    -- titre de la colonne des inferieures : « 3 inf », ou « N inf » quand
    -- un palier suivi a un autre rapport
    local mixed = mixedRatios()
    if P.mixed ~= mixed then
        P.mixed = mixed
        P.colLesser.title = mixed and L.ESS_COL_LESSER_N or L.ESS_COL_LESSER
        local h = P.tbl.heads and P.tbl.heads[2]
        if h and h.text then h.text:SetText(P.colLesser.title) end
    end
    if n > 0 then
        P.summary:SetText(string.format(L.ESS_SUMMARY, n, M(sum)))
    else
        P.summary:SetText("|cff9d9d9d" .. L.ESS_SUMMARY_NONE .. "|r")
    end
    for _, s in ipairs(P.steps) do s:Refresh() end
    local o = opts()
    for _, c in ipairs(P.checks) do c:SetChecked(o and o[c.key] and true or false) end
end

---------------------------------------------------------------------------
-- Page : vue Suivi (periode, tuiles, paliers, encheres, operations)
---------------------------------------------------------------------------

local TILE_W = math.floor((PAGE_W - 30) / 4)
local TRACK_TOP = 104                       -- haut du tableau des paliers
local TRACK_TBL_H = 20 + 5 * 20 + 2
local POSTED_TOP, POSTED_H = 256, 20 + 3 * 18 + 2
local OPS_TOP = 362

local function money0(c) if c and c > 0 then return M(c) end return DASH end
local function inactive(s) return not s.active end
local function trackEnter(rowFrame, s) if s then linesTip(rowFrame, tierName(s.t), trackInfo(s)) end end

local function trackCols()
    return {
        { key = "tier", title = L.ESS_COL_TIER, width = 0, min = 90,
          item = function(s) return s.t.greater end, text = function(s) return tierName(s.t) end,
          sortKey = function(s) return TIER_IDX[s.t.key] end, firstDesc = false },
        { key = "buy", title = L.ESS_COL_BUY, width = 84, align = "RIGHT",
          text = function(s) return money0(s.buyC) end, sortKey = function(s) return s.buyC end },
        { key = "sale", title = L.ESS_COL_SALE, width = 84, align = "RIGHT",
          text = function(s) return money0(s.saleNet) end, sortKey = function(s) return s.saleNet end },
        { key = "profit", title = L.ESS_COL_PROFIT, width = 84, align = "RIGHT",
          text = function(s) if s.buyU > 0 and s.saleU > 0 then return signed(s.profit) end return DASH end,
          sortKey = function(s) return s.profit end },
        { key = "stock", title = L.ESS_COL_STOCK, width = 84, align = "RIGHT",
          text = function(s) return money0(s.stockC) end, sortKey = function(s) return s.stockC end },
        { key = "expired", title = L.ESS_COL_EXPIRED, width = 60, align = "RIGHT",
          text = function(s) if s.expired > 0 then return tostring(s.expired) end return DASH end,
          sortKey = function(s) return s.expired end },
    }
end

local function postedCols()
    return {
        { key = "item", title = L.ESS_COL_ITEM, width = 0, min = 120, item = function(g) return g.id end,
          sortKey = function(g) return AH.ItemLabel(g.id) end },
        { key = "qty", title = L.ESS_COL_QTYN, width = 44, align = "RIGHT",
          text = function(g) return tostring(g.qty or 0) end, sortKey = function(g) return g.qty end },
        { key = "price", title = L.ESS_COL_PRICE, width = 84, align = "RIGHT",
          text = function(g) return M(g.price or 0) end, sortKey = function(g) return g.price end },
        { key = "state", title = L.ESS_COL_STATE, width = 200, text = postedStatus },
    }
end

-- montant d une operation : + vente nette, - achat
local function opAmount(tx)
    if tx.k == "sale" then return (num(tx.p) or 0) - (num(tx.fee) or 0) end
    if tx.k == "buy" then return -(num(tx.p) or 0) end
end

local function opsCols()
    return {
        { key = "when", title = L.ESS_COL_DATE, width = 44,
          text = function(o) local t = num(o.tx.t) return (t and date) and date("%d/%m", t) or "" end,
          sortKey = function(o) return num(o.tx.t) end },
        { key = "kind", title = L.ESS_COL_KIND, width = 70,
          text = function(o)
              local k = KIND[o.tx.k] or { "", "ffffff" }
              return "|cff" .. k[2] .. (L[k[1]] or tostring(o.tx.k)) .. "|r"
          end, sortKey = function(o) return o.tx.k end },
        { key = "item", title = L.ESS_COL_ITEM, width = 0, min = 120, item = function(o) return o.id end,
          text = function(o)
              local q = num(o.tx.q)
              local s = AH.str(o.tx.item) or (o.id and AH.ItemLabel(o.id)) or ""
              if q and q > 1 then s = s .. " x" .. q end
              return s
          end, sortKey = function(o) return AH.str(o.tx.item) end },
        { key = "amount", title = L.ESS_COL_AMOUNT, width = 90, align = "RIGHT",
          text = function(o) local a = opAmount(o.tx) return a and signed(a) or "" end,
          sortKey = function(o) return opAmount(o.tx) end },
    }
end

-- operations du registre, avec l essence reconnue (icone)
local function opsRows(ops)
    local idx = namesIndex()
    local out = {}
    for i, tx in ipairs(ops) do
        local id = (tx.id and ESS[tx.id] and tx.id) or (type(tx.item) == "string" and idx[tx.item]) or nil
        out[i] = { tx = tx, id = id }
    end
    return out
end

local function totalTip() return P.total and joinInfo(trackInfo(P.total)) or nil end

-- tuile « Pas encore revendu » : le detail que son sous-texte court ne dit
-- pas (stock en unites, encheres expirees ou annulees, depot perdu)
local function stockTip()
    local s = P.total
    if not s then return unitText(nil) end
    local lines = {}
    if s.stockU > 0 then lines[#lines + 1] = { string.format(L.ESS_TT_STOCK, s.stockU, M(s.stockC)), GOLDEN } end
    if s.expired > 0 then lines[#lines + 1] = { string.format(L.ESS_TT_EXPIRED, s.expired), WARN } end
    lines[#lines + 1] = { unitText(nil), DIM }
    return joinInfo(lines)
end
local function unitTip() return unitText(nil) end
local TILE_TIPS = { unitTip, unitTip, totalTip, stockTip }

local function periodOptions()
    local out = {}
    for _, d in ipairs(PERIODS) do out[#out + 1] = { value = d, text = string.format(L.ESS_PERIOD_LONG, d) } end
    return out
end
local function periodGet() local o = opts() return o and o.days or 7 end
local function periodSet(v) local o = opts() if o then o.days = v end end
local function periodAfter()
    repaintAll()
    P.trackAt = nil
    if AH.Refresh then AH.Refresh("ess") end
end

local function buildTrackHead(f)
    header(f, L.ESS_TRACK_TITLE)
    local sel = ns.UI.Select(f, 150, periodOptions, periodGet, periodSet, periodAfter)
    sel:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 1)
    local fs = AH.Label(f, L.ESS_PERIOD_L)
    fs:SetPoint("LEFT", f, "TOPRIGHT", -300, -10)
    fs:SetPoint("RIGHT", sel, "LEFT", -6, 0)
    fs:SetJustifyH("RIGHT")
    P.period = sel
    P.tiles = {}
    for i = 1, 4 do
        local tile = AH.Tile(f)
        tile:SetPoint("TOPLEFT", f, "TOPLEFT", (i - 1) * (TILE_W + 10), -30)
        tile:SetWidth(TILE_W)
        tile:SetTip(TILE_TIPS[i])
        P.tiles[i] = tile
    end
end

local function buildTrackTables(f)
    local o = opts()
    local tt = AH.Table(f, { rowH = 20, cols = trackCols(), sort = { col = "tier", desc = false },
        store = o and o.trackSort, key = rowKey, autoSelect = false, dim = inactive, onEnter = trackEnter,
        empty = L.ESS_NO_TIERS })
    place(tt, f, -TRACK_TOP, TRACK_TBL_H)
    P.ttbl = tt
    place(AH.Section(f, L.ESS_SEC_POSTED), f, -(POSTED_TOP - 22), 18)
    local pt = AH.Table(f, { rowH = 18, cols = postedCols(), sort = { col = "item", desc = false },
        autoSelect = false, empty = L.ESS_POSTED_NONE })
    place(pt, f, -POSTED_TOP, POSTED_H)
    P.ptbl = pt
    place(AH.Section(f, L.ESS_SEC_LAST), f, -(OPS_TOP - 22), 18)
    local ot = AH.Table(f, { rowH = 18, cols = opsCols(), sort = { col = "when", desc = true },
        autoSelect = false, empty = L.ESS_EMPTY })
    place(ot, f, -OPS_TOP, PAGE_H - OPS_TOP)
    P.otbl = ot
end

local function buildTrack(page)
    local f = CreateFrame("Frame", nil, page)
    f:SetAllPoints(page)
    buildTrackHead(f)
    buildTrackTables(f)
    return f
end

local function fillTiles(total)
    local t, p = P.tiles, total.profit
    t[1]:Set(L.ESS_COL_BUY, M(total.buyC), string.format(L.ESS_UNITS, total.buyU))
    t[2]:Set(L.ESS_COL_SALE, M(total.saleNet), string.format(L.ESS_UNITS, total.saleU))
    local value = (p > 0 and "+" or p < 0 and "-" or "") .. M(math.abs(p))
    local color = (p > 0 and AH.TINT and AH.TINT.good) or (p < 0 and AH.TINT and AH.TINT.bad) or nil
    t[3]:Set(L.ESS_COL_PROFIT, value, string.format(L.ESS_UNITS_MATCHED, total.matched), color)
    t[4]:Set(L.ESS_TILE_STOCK, M(total.stockC), string.format(L.ESS_TILE_EXPIRED, total.expired))
end

-- suivi : relu toutes les 3 s au plus (registre entier), tout de suite
-- apres un changement (periode, donnees) ou a l affichage
local function refreshTrack()
    local o = opts()
    if not o then return end
    local now = GetTime()
    if P.trackVer == version and P.trackAt and now - P.trackAt < 3 then return end
    P.trackVer, P.trackAt = version, now
    local list, total, ops = track(time() - o.days * 86400)
    P.total = total
    P.ttbl:SetData(list)
    fillTiles(total)
    P.ptbl:SetData(posted())
    P.otbl:SetData(opsRows(ops))
    P.period:Refresh()
end

---------------------------------------------------------------------------
-- Page : vue Paliers (essences suivies, paires personnalisees)
---------------------------------------------------------------------------

-- 3e sous-entree plutot qu une section des Swaps : la vue Swaps est pleine
-- (compteurs, cases, tableau, bandeau) et ces choix changent rarement.
-- Essences : une case chacune (cochee = suivie). Paires perso : tableau
-- dans l ordre de la sauvegarde (la 1re paire qui prend un objet gagne ;
-- ligne grisee = gardee mais pas suivie, raison en infobulle), puis
-- l editeur : deux cases d objet (objet lache du curseur, ou ID, nom, lien
-- colle dans le champ), rapport, sens, nom. Le Maj-clic d un objet ne
-- remplit pas nos champs : le jeu n insere un lien que dans les siens, et
-- un crochet sur ChatFrameUtil.InsertLink serait du taint.
local PT = { CHECK_W = 204, CHECK_Y = { -58, -82 }, TBL_Y = 122, TBL_H = 20 + 4 * SWAP_ROW_H + 2,
             ED_Y = 252, ITEM_W = 270, HALF = 307, ids = {}, slots = {}, fields = {}, ratio = 3, dir = "both" }

function PT.dirText(d)
    if d == "up" then return L.ESS_ONLY_UP elseif d == "down" then return L.ESS_ONLY_DOWN end
    return L.ESS_BOTH
end

function PT.dirOptions()
    return { { value = "both", text = L.ESS_BOTH }, { value = "up", text = L.ESS_ONLY_UP },
             { value = "down", text = L.ESS_ONLY_DOWN } }
end

-- ID d un lien (colle) ou d un nombre tape, sans rien chercher (saisie)
function PT.quick(text)
    text = AH.str(text)
    if not text then return nil end
    local id = tonumber(text:match("item:(%d+)") or text:match("^%s*(%d+)%s*$"))
    if id and id >= 1 and id % 1 == 0 then return id end
end

-- texte d un champ -> ID : lien, nombre, ou nom (comme les listes d achats)
function PT.resolve(text)
    local id = PT.quick(text)
    if id then return id end
    if AH.ShopResolve and AH.str(text) then
        local okR, rid = pcall(AH.ShopResolve, text)
        rid = okR and num(rid)
        if rid and rid >= 1 and rid % 1 == 0 then return rid end
    end
end

-- objet connu du jeu (donnees immediates), ou deja nomme
function PT.known(id)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not fn then return true end
    local okI, iid = pcall(fn, id)
    return not okI or iid ~= nil or (ns.ItemName and ns.ItemName(id)) ~= nil
end

function PT.say(text, bad)
    local c = bad and ((AH.TINT and AH.TINT.bad) or { 1, 0.4, 0.4 }) or GOOD_RGB
    PT.status:SetText(text or "")
    PT.status:SetTextColor(c[1], c[2], c[3])
end

-- icone d une case d objet (nil : vide)
function PT.icon(which, id)
    local ic = PT.slots[which].icon
    local tex = id and ns.ItemIcon and ns.ItemIcon(id)
    if tex then
        ic:SetTexture(tex)
        ic:Show()
    else
        ic:Hide()
    end
    if which == "g" then PT.name:SetHint(id and AH.ItemLabel(id) or L.ESS_NAME_HINT) end
end

-- objet choisi (lache, Entree, ligne chargee) : case, champ (son nom)
function PT.setItem(which, id)
    PT.ids[which] = id
    PT.icon(which, id)
    PT.fields[which]:SetValue(id and AH.ItemLabel(id) or "")
end

-- saisie dans un champ : l objet sera relu a l enregistrement
function PT.typed(which, text, user)
    if not user then return end
    PT.ids[which] = nil
    PT.icon(which, PT.quick(text))
end

function PT.entered(which, text)
    local id = PT.resolve(text)
    if id then
        PT.setItem(which, id)
    elseif strtrim(text or "") ~= "" then
        PT.say(string.format(L.ESS_ERR_ITEM, strtrim(text)), true)
    end
end

-- objet tenu par le curseur, lache sur une case ou un champ
function PT.take(which)
    if not GetCursorInfo then return false end
    local okC, kind, id = pcall(GetCursorInfo)
    if not (okC and kind == "item" and num(id)) then return false end
    if ClearCursor then pcall(ClearCursor) end
    PT.setItem(which, id)
    return true
end

function PT.slotDrop(self) PT.take(self.which) end

-- clic gauche : lache l objet du curseur (sinon le champ prend la main) ;
-- clic droit : vide la case
function PT.slotClick(self, button)
    if button == "RightButton" then
        PT.setItem(self.which, nil)
    elseif not PT.take(self.which) then
        PT.fields[self.which]:SetFocus()
    end
end

function PT.slotEnter(self)
    local id = PT.ids[self.which]
    if id then
        AH.ItemTip(self, id, { { L.ESS_SLOT_TIP, 0.7, 0.7, 0.7 } })
    else
        linesTip(self, self.which == "l" and L.ESS_L_SMALL or L.ESS_L_BIG, {}, L.ESS_SLOT_TIP)
    end
end

function PT.slotLeave() ns.HideTooltip() end

function PT.slot(f, which, x, y)
    local b = CreateFrame("Button", nil, f)
    b:SetSize(22, 22)
    b:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
    AH.Box(b)
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    ic:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    ic:Hide()
    b.icon, b.which = ic, which
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnReceiveDrag", PT.slotDrop)
    b:SetScript("OnClick", PT.slotClick)
    b:SetScript("OnEnter", PT.slotEnter)
    b:SetScript("OnLeave", PT.slotLeave)
    return b
end

-- objet deja pris -> message : essence (meme decochee), ou une autre paire
-- perso (skip : la paire modifiee)
function PT.conflict(l, g, skip)
    local o = opts()
    for _, id in ipairs({ l, g }) do
        for _, t in ipairs(TIERS) do
            if id == t.lesser or id == t.greater then
                return string.format(L.ESS_ERR_BUILTIN, AH.ItemLabel(id), L[t.name])
            end
        end
        for i, c in ipairs(o and o.custom or {}) do
            local t = i ~= skip and readCustom(c)
            if t and (id == t.lesser or id == t.greater) then
                return string.format(L.ESS_ERR_TAKEN, AH.ItemLabel(id), tierName(t))
            end
        end
    end
end

-- lignes du tableau, dans l ordre sauve ; meme regle que activeTiers :
-- illisible, ou objet deja pris (essence, paire plus haut) = pas suivie
function PT.rows()
    local o = opts()
    local out, taken = {}, {}
    for _, t in ipairs(TIERS) do
        local by = { L.ESS_ERR_BUILTIN, L[t.name] }
        taken[t.lesser], taken[t.greater] = by, by
    end
    for i, c in ipairs(o and o.custom or {}) do
        local t, why = readCustom(c), nil
        if not t then
            why = L.ESS_BAD_ENTRY
        else
            local id = (taken[t.lesser] and t.lesser) or (taken[t.greater] and t.greater)
            if id then
                why = string.format(taken[id][1], AH.ItemLabel(id), taken[id][2])
            else
                local by = { L.ESS_ERR_TAKEN, tierName(t) }
                taken[t.lesser], taken[t.greater] = by, by
            end
        end
        out[#out + 1] = { i = i, c = c, t = t, active = why == nil, why = why }
    end
    return out
end

function PT.rowKey(r) return r.i end
function PT.inactive(r) return not r.active end

function PT.cols()
    return {
        { key = "pair", title = L.ESS_COL_PAIR, min = 120, item = function(r) return r.t and r.t.greater end,
          text = function(r) if r.t then return tierName(r.t) end return L.ESS_BAD_ENTRY end },
        { key = "small", title = L.ESS_COL_SMALL, width = 170, item = function(r) return r.t and r.t.lesser end },
        { key = "ratio", title = L.ESS_COL_RATIO, width = 64, align = "RIGHT",
          text = function(r) if r.t then return string.format(L.ESS_RATIO_FMT, r.t.ratio) end return DASH end },
        { key = "dir", title = L.ESS_L_DIR, width = 120,
          text = function(r) if r.t then return PT.dirText(r.t.dir) end return DASH end },
    }
end

function PT.rowEnter(rowFrame, r)
    if not r then return end
    local lines = {}
    if r.t then
        lines[1] = { AH.ItemLabel(r.t.lesser) .. " → " .. AH.ItemLabel(r.t.greater), LIGHT }
        lines[2] = { string.format(L.ESS_TIP_RATIO, r.t.ratio) .. " · " .. PT.dirText(r.t.dir), SOFT }
    end
    if r.why then lines[#lines + 1] = { r.why, WARN } end
    linesTip(rowFrame, r.t and tierName(r.t) or L.ESS_BAD_ENTRY, lines, L.ESS_ROW_TIP)
end

-- editeur : titre de section, boutons, compteur et liste a jour
function PT.paintEditor()
    local r = PT.edit and PT.list and PT.list[PT.edit]
    if PT.edit and r then
        PT.sec:SetText(string.format(L.ESS_SEC_EDIT, r.t and tierName(r.t) or L.ESS_BAD_ENTRY))
    else
        PT.sec:SetText(L.ESS_SEC_ADD)
    end
    PT.saveBtn:SetText(PT.edit and L.ESS_BTN_SAVE or L.ESS_BTN_ADD)
    PT.del:SetEnabled(PT.edit ~= nil)
    PT.step:Refresh()
    PT.sel:Refresh()
end

-- liste relue ; deselect : plus de ligne choisie (nouvelle paire)
function PT.fill(deselect)
    activeTiers()
    PT.sig = TL.sig
    PT.list = PT.rows()
    PT.busy = true
    if deselect then PT.tbl:SetData({}) end
    PT.tbl:SetData(PT.list)
    PT.busy = false
end

function PT.new()
    PT.edit, PT.ratio, PT.dir = nil, 3, "both"
    PT.setItem("l", nil)
    PT.setItem("g", nil)
    PT.name:SetValue("")
    PT.say("")
    PT.fill(true)
    PT.paintEditor()
end

-- ligne choisie : dans l editeur (pas si c est deja elle : saisie gardee)
function PT.load(r)
    if PT.busy or not r or r.i == PT.edit then return end
    local t, c = r.t, r.c
    PT.edit = r.i
    PT.ratio, PT.dir = t and t.ratio or 3, t and t.dir or "both"
    PT.setItem("l", t and t.lesser or (type(c) == "table" and PT.quick(tostring(c.lesser))) or nil)
    PT.setItem("g", t and t.greater or (type(c) == "table" and PT.quick(tostring(c.greater))) or nil)
    PT.name:SetValue(t and t.label or "")
    PT.say("")
    PT.paintEditor()
end

-- Ajouter / Enregistrer : deux objets connus, differents, pas deja suivis
function PT.save()
    local o = opts()
    if not o then return end
    local ids, err = {}, nil
    for _, w in ipairs({ "l", "g" }) do
        local text = strtrim(PT.fields[w]:GetValue() or "")
        local id = PT.ids[w] or PT.resolve(text)
        if not err and not id then
            err = text == "" and L.ESS_ERR_BOTH or string.format(L.ESS_ERR_ITEM, text)
        elseif not err and not PT.known(id) then
            err = string.format(L.ESS_ERR_ITEM, text ~= "" and text or tostring(id))
        end
        ids[w] = id
    end
    if not err and ids.l == ids.g then err = L.ESS_ERR_SAME end
    err = err or PT.conflict(ids.l, ids.g, PT.edit)
    if not err and not PT.edit and #o.custom >= TL.MAX_CUSTOM then err = string.format(L.ESS_ERR_FULL, TL.MAX_CUSTOM) end
    if err then
        PT.say(err, true)
        return
    end
    local name = strtrim(PT.name:GetValue() or "")
    local entry = { lesser = ids.l, greater = ids.g, ratio = PT.ratio, dir = PT.dir, name = name ~= "" and name or nil }
    local fmt = L.ESS_ADDED
    if PT.edit and o.custom[PT.edit] then
        o.custom[PT.edit], fmt = entry, L.ESS_SAVED
    else
        o.custom[#o.custom + 1] = entry
    end
    changed()
    PT.new()
    PT.say(string.format(fmt, tierName(readCustom(entry))))
end

function PT.delete()
    local o = opts()
    local i = PT.edit
    if not (o and i and o.custom[i] ~= nil) then return end
    local t = readCustom(o.custom[i])
    table.remove(o.custom, i)
    changed()
    PT.new()
    PT.say(string.format(L.ESS_DELETED, t and tierName(t) or L.ESS_BAD_ENTRY))
end

-- case d une essence : decochee = ni swaps, ni suivi, ni annonce, ni infobulle
function PT.check(f, t, i)
    local c = ns.UI.Check(f, L[t.name], function(v)
        local o = opts()
        if not o then return end
        o.off[t.key] = (not v) and true or nil
        changed()
    end)
    local col, row = (i - 1) % 3, math.floor((i - 1) / 3) + 1
    c:SetPoint("LEFT", f, "TOPLEFT", col * PT.CHECK_W - 5, PT.CHECK_Y[row])
    c:HookScript("OnEnter", function(self)
        linesTip(self, L[t.name], { { AH.ItemLabel(t.lesser), LIGHT }, { AH.ItemLabel(t.greater), LIGHT } }, L.ESS_CHECK_TIP)
    end)
    c:HookScript("OnLeave", PT.slotLeave)
    c.key = t.key
    return c
end

function PT.label(f, text, x1, x2, y)
    local fs = AH.Label(f, text)
    fs:SetPoint("TOPLEFT", f, "TOPLEFT", x1, y)
    fs:SetPoint("TOPRIGHT", f, "TOPLEFT", x2, y)
    return fs
end

function PT.getRatio() return PT.ratio end
function PT.setRatio(v) PT.ratio = math.max(TL.RATIO_MIN, math.min(TL.RATIO_MAX, math.floor(v + 0.5))) end
function PT.ratioFmt(v) return string.format(L.ESS_RATIO_FMT, math.floor(v + 0.5)) end
function PT.getDir() return PT.dir end
function PT.setDir(v) if TL.DIRS[v] then PT.dir = v end end
function PT.after() PT.sel:Refresh() end

-- editeur : objets (case + champ), rapport, sens, nom, boutons, etat, aide
function PT.buildEditor(f)
    local y = -PT.ED_Y
    PT.sec = AH.Section(f, L.ESS_SEC_ADD)
    place(PT.sec, f, y, 18)
    PT.name = AH.Field(f, 284, L.ESS_NAME_HINT)
    PT.name:SetMaxLetters(TL.NAME_MAX)
    PT.name:SetPoint("TOPLEFT", f, "TOPLEFT", 322, y - 82)
    for _, s in ipairs({ { "l", 0, L.ESS_L_SMALL }, { "g", PT.HALF, L.ESS_L_BIG } }) do
        local which, x = s[1], s[2]
        PT.label(f, s[3], x, x + 298, y - 24)
        PT.slots[which] = PT.slot(f, which, x, y - 38)
        local e = AH.Field(f, PT.ITEM_W, L.ESS_ITEM_HINT, function(text, user) PT.typed(which, text, user) end,
            function(text) PT.entered(which, text) end)
        e:SetPoint("TOPLEFT", f, "TOPLEFT", x + 28, y - 39)
        e:SetScript("OnReceiveDrag", function() PT.take(which) end)
        e:HookScript("OnMouseDown", function() PT.take(which) end)
        PT.fields[which] = e
    end
    PT.label(f, L.ESS_L_RATIO, 0, 136, y - 68)
    PT.label(f, L.ESS_L_DIR, 140, 316, y - 68)
    PT.label(f, L.ESS_L_NAME, 322, PAGE_W, y - 68)
    PT.step = AH.Stepper(f, 124, PT.getRatio, PT.setRatio, TL.RATIO_MIN, TL.RATIO_MAX, 1, PT.ratioFmt)
    PT.step:SetPoint("TOPLEFT", f, "TOPLEFT", 0, y - 82)
    PT.sel = ns.UI.Select(f, 166, PT.dirOptions, PT.getDir, PT.setDir, PT.after)
    PT.sel:SetPoint("TOPLEFT", f, "TOPLEFT", 140, y - 81)
    PT.saveBtn = ns.UI.Button(f, L.ESS_BTN_ADD, 130, function() PT.save() end)
    PT.saveBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 0, y - 114)
    PT.newBtn = ns.UI.Button(f, L.ESS_BTN_NEW, 130, function() PT.new() end)
    PT.newBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 136, y - 114)
    PT.del = ns.UI.Button(f, L.ESS_BTN_DEL, 130, function() PT.delete() end)
    PT.del:SetPoint("TOPLEFT", f, "TOPLEFT", 272, y - 114)
    PT.status = AH.Label(f, "")
    place(PT.status, f, y - 144, 14)
    local help = AH.Label(f, L.ESS_CUSTOM_HELP)
    help:SetPoint("TOPLEFT", f, "TOPLEFT", 0, y - 164)
    help:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    help:SetWordWrap(true)
    help:SetJustifyV("TOP")
    PT.help = help
end

function PT.build(page)
    local f = CreateFrame("Frame", nil, page)
    f:SetAllPoints(page)
    local _, right = header(f, L.ESS_TIERS_TITLE)
    PT.summary = right
    place(AH.Section(f, L.ESS_SEC_BUILTIN), f, -26, 18)
    PT.checks = {}
    for i, t in ipairs(TIERS) do PT.checks[i] = PT.check(f, t, i) end
    PT.secC = AH.Section(f, L.ESS_SEC_CUSTOM)
    place(PT.secC, f, -100, 18)
    PT.tbl = AH.Table(f, { rowH = SWAP_ROW_H, cols = PT.cols(), key = PT.rowKey, autoSelect = false,
        onSelect = PT.load, onEnter = PT.rowEnter, dim = PT.inactive, empty = L.ESS_CUSTOM_EMPTY })
    place(PT.tbl, f, -PT.TBL_Y, PT.TBL_H)
    PT.buildEditor(f)
    PT.new()
    return f
end

-- cases et compteurs a jour ; liste refaite quand les reglages changent
-- (une ligne choisie le reste : sa saisie aussi), noms relus toutes les 2 s
function PT.refresh()
    local o = opts()
    if not (o and PT.tbl) then return end
    local active = activeTiers()
    for _, c in ipairs(PT.checks) do c:SetChecked(not o.off[c.key]) end
    PT.summary:SetText(string.format(L.ESS_TIERS_SUMMARY, #active))
    PT.secC:SetRight(string.format("%d / %d", #o.custom, TL.MAX_CUSTOM))
    if PT.sig ~= TL.sig then
        PT.fill(false)
        PT.paintEditor()
    elseif not PT.at or GetTime() - PT.at >= 2 then
        PT.at = GetTime()
        PT.tbl:Refresh()
        for w, e in pairs(PT.fields) do
            local id = PT.ids[w]
            if id and not e:HasFocus() and e:GetValue() == "item:" .. id then e:SetValue(AH.ItemLabel(id)) end
        end
    end
end

---------------------------------------------------------------------------
-- Page : rappels de Plein.lua
---------------------------------------------------------------------------

local function buildPage(page)
    P.page = page
    P.swap = buildSwap(page)
    P.track = buildTrack(page)
    P.track:Hide()
    P.tiers = PT.build(page)
    P.tiers:Hide()
end

local function showPage(page, sub)
    P.view = (sub == "track" or sub == "tiers") and sub or "swap"
    P.swap:SetShown(P.view == "swap")
    P.track:SetShown(P.view == "track")
    P.tiers:SetShown(P.view == "tiers")
    P.trackAt, P.shownList, PT.sig = nil, nil, nil
end

local function refreshPage()
    if not P.swap then return end
    if P.view == "track" then
        refreshTrack()
    elseif P.view == "tiers" then
        PT.refresh()
    else
        refreshSwap()
    end
end

if AH.AddPage then
    AH.AddPage({
        key = "ess", order = 40,
        label = function() return L.AHP_TAB_ESS end,
        badge = pageBadge, subs = pageSubs,
        build = buildPage, show = showPage, refresh = refreshPage,
    })
end

if AH.AddSummary then
    AH.AddSummary({ key = "ess", order = 45, page = "ess", todo = summaryTodo })
end

---------------------------------------------------------------------------
-- Panneau /corp essences (fenetre principale)
---------------------------------------------------------------------------

local panel

local function buildPanel()
    panel = ns.UI.Window("CorpUIEssencesOptions", ns.TITLE .. " - " .. L.MOD_ESS, nil, 440, 574)
    -- ses reglages en tete de sa section (avant : dans celle de l Hotel des ventes)
    local form = ns.UI.Form(panel, -34)
    form:Check(L.ESS_OPT_ANNOUNCE, function() local o = opts() return o and o.announce end, function(val)
        local o = opts()
        if o then o.announce = val end
    end)
    form:Check(L.ESS_OPT_TIP, function() local o = opts() return o and o.tip end, function(val)
        local o = opts()
        if o then o.tip = val end
    end)
    panel:HookScript("OnShow", function() form:Refresh() end)
    panel.view = buildView(panel, 440, form.y - 4)
    panel:HookScript("OnShow", function() paint(panel.view, true) end)
    local acc = 0
    panel:HookScript("OnUpdate", function(_, elapsed)
        acc = acc + (elapsed or 0)
        if acc < 0.5 then return end
        acc = 0
        paint(panel.view)
    end)
end

local function toggle()
    if not AH.DB() then return end
    if not panel then buildPanel() end
    ns.ShowPanel(panel)
end

ns.RegisterModule({
    command = "essences",
    alias = "swap",
    panelName = "CorpUIEssencesOptions",
    icon = "Interface\\Icons\\INV_Enchant_EssenceMagicLarge",
    title = function() return L.MOD_ESS end,
    desc = function() return L.ESS_DESC end,
    Slash = function() toggle() end,
    Open = toggle,
})

---------------------------------------------------------------------------
-- Donnees qui changent, annonce apres un scan, infobulles, reglages
---------------------------------------------------------------------------

if ns.AHListen then ns.AHListen(function() bump() end) end

ns.AHScanDoneHooks = ns.AHScanDoneHooks or {}
table.insert(ns.AHScanDoneHooks, function()
    bump()
    local o = opts()
    if not (o and o.announce) then return end
    local _, n, _, best = evalCached()      -- refait (bump) et garde pour la page
    if n > 0 and best then
        local dir = best.dir == "up" and L.ESS_DIR_UP or L.ESS_DIR_DOWN
        ns.Say(string.format(L.ESS_FOUND, n, tierName(best.t), dir, M(best.gain)))
    end
end)

-- infobulle d un objet suivi : ce que valent N inferieures et 1 superieure
-- (N : rapport du palier) ; la forme a vendre seulement si le sens qu elle
-- demande est permis (sup : combiner, inf : separer)
ns.tipItemProviders = ns.tipItemProviders or {}
table.insert(ns.tipItemProviders, function(tip, link, out)
    local o = opts()
    if not (o and o.tip) or issecret(link) or type(link) ~= "string" then return end
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return end
    activeTiers()
    local e = ESS[id]
    if not (e and ns.AHValues) then return end
    local t = e.t
    local k = t.ratio or 3
    local sl, sg = sellPrice(ns.AHValues(t.lesser)), sellPrice(ns.AHValues(t.greater))
    if not (sl and sg) then return end
    local up = sg >= k * sl
    local line = "|cffffd100" .. L.ESS_TIP_SWAP .. "|r " .. string.format(L.ESS_PRICES, k, M(k * sl), M(sg))
    if t.dir ~= (up and "down" or "up") then
        line = line .. " |cff9d9d9d(" .. (up and L.ESS_TIP_SELL_G or L.ESS_TIP_SELL_L) .. ")|r"
    end
    out[#out + 1] = line
end)


-- banc d essai
AH._ess = { evaluate = evaluate, evaluateAll = evaluateAll, track = track, common = common, sellPrice = sellPrice,
            opts = opts, views = function() return views end, paint = paint, search = searchTier, tiers = TIERS,
            owned = owned, toggle = toggle, lastUnit = lastUnit, feedOf = feedOf, evalCached = evalCached,
            page = function() return P end, openTier = openTier, cache = function() return cache end,
            pctText = pctText, fmtMin = fmtMin, tileW = TILE_W, active = activeTiers, readCustom = readCustom,
            mixed = mixedRatios, tiersPage = PT, limits = TL, unitText = unitText, tierName = tierName,
            tierInfo = tierInfo, summaryTodo = summaryTodo,
            layout = { block = STEP_BLOCK, label = STEP_LBL_W, stepper = STEP_W, pageW = PAGE_W } }
