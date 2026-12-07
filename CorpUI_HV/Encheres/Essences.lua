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

local TIERS = {
    { key = "magic", name = "ESS_T_MAGIC", lesser = 10938, greater = 10939 },
    { key = "astral", name = "ESS_T_ASTRAL", lesser = 10998, greater = 11082 },
    { key = "mystic", name = "ESS_T_MYSTIC", lesser = 11134, greater = 11135 },
    { key = "nether", name = "ESS_T_NETHER", lesser = 11174, greater = 11175 },
    { key = "eternal", name = "ESS_T_ETERNAL", lesser = 16202, greater = 16203 },
}
-- itemID -> palier et unites (1 inferieure, 3 pour une superieure)
local ESS = {}
local TIER_IDX = {}         -- cle du palier -> rang (tri des tableaux)
for i, t in ipairs(TIERS) do
    ESS[t.lesser] = { t = t, u = 1 }
    ESS[t.greater] = { t = t, u = 3 }
    TIER_IDX[t.key] = i
end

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
    return o
end

local function tierName(t) return L[t.name] end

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
-- nBuy, nSell, buyID, sellID, cost, gain, income, roi, est }
local function evaluate(t, o)
    local vl = ns.AHValues and ns.AHValues(t.lesser)
    local vg = ns.AHValues and ns.AHValues(t.greater)
    local r = { t = t, vl = vl, vg = vg }
    if not (vl and vg) then return r end
    r.sellL, r.sellG = sellPrice(vl), sellPrice(vg)
    r.age = math.max(vl.age or 0, vg.age or 0)
    r.old = r.age > o.fresh * 60
    if not (r.sellL and r.sellG) then return r end
    r.form = r.sellG >= 3 * r.sellL and "greater" or "lesser"
    r.formGain = math.abs(r.sellG - 3 * r.sellL) * CUT
    local margin = 1 + math.max(0, o.margin) / 100
    local max = math.max(1, math.min(MAX_CAP, math.floor(o.max)))
    local n, cost, gain, est = walk(t.lesser, 3, r.sellG * CUT, margin, max)
    if n > 0 then
        r.dir, r.buyID, r.sellID, r.nBuy, r.nSell = "up", t.lesser, t.greater, 3 * n, n
    else
        n, cost, gain, est = walk(t.greater, 1, 3 * r.sellL * CUT, margin, max)
        if n > 0 then r.dir, r.buyID, r.sellID, r.nBuy, r.nSell = "down", t.greater, t.lesser, n, 3 * n end
    end
    if r.dir then
        r.n, r.cost, r.gain, r.est = n, cost, gain, est
        r.income = cost + gain
        r.roi = cost > 0 and gain / cost * 100 or 0
    end
    return r
end

-- les cinq paliers ; nombre de swaps rentables (prix recents) et leur gain
local function evaluateAll(o)
    local list, n, sum, best = {}, 0, 0, nil
    for i, t in ipairs(TIERS) do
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
    local by, ops = {}, {}
    for _, t in ipairs(TIERS) do
        by[t.key] = { t = t, buyU = 0, buyC = 0, saleU = 0, saleNet = 0, expired = 0, bq = { 0, 0 }, sq = { 0, 0 } }
    end
    for _, tx in ipairs(r and r.tx or {}) do
        if type(tx) == "table" and (num(tx.t) or 0) >= since then
            local id = (tx.id and ESS[tx.id] and tx.id) or (type(tx.item) == "string" and idx[tx.item])
            local e = id and ESS[id]
            if e then
                local s = by[e.t.key]
                local q = math.max(1, num(tx.q) or 1)
                local form = e.u == 3 and 2 or 1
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
    for _, t in ipairs(TIERS) do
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
    if r.sellL and r.sellG then
        add(string.format(L.ESS_TIP_SELL, M(r.sellL), M(r.sellG)), SOFT)
        if r.dir then
            local fmt = r.dir == "up" and L.ESS_TIP_UP or L.ESS_TIP_DOWN
            add(string.format(fmt, r.nBuy, M(r.cost), r.nSell, M(r.income)), GOOD)
            add(string.format(L.ESS_TIP_PROFIT, M(r.gain), math.floor(r.roi + 0.5), margin), GOOD)
            if r.est then add(L.ESS_TIP_EST, WARN) end
        else
            add(string.format(L.ESS_TIP_NONE, margin), SOFT)
            if r.form then add(string.format(r.form == "greater" and L.ESS_FORM_G or L.ESS_FORM_L, M(r.formGain)), SOFT) end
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
    add(L.ESS_TT_UNIT, DIM)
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
local version = 1           -- change avec les donnees (prix, reglages) : vues a redessiner
local function bump() version = version + 1 end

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
    local prices = string.format(L.ESS_PRICES, M(3 * r.vl.min), M(r.vg.min))
    if r.old then prices = prices .. "  |cffff9a40" .. ns.FormatAgo(time() - r.age) .. "|r" end
    row.prices:SetText(prices)
    if r.dir then
        local col = r.old and "ff9a40" or GOOD_RRGGBB
        row.right:SetText("|cff" .. col .. string.format(L.ESS_GAIN, M(r.gain), math.floor(r.roi + 0.5)) .. "|r")
        local fmt = r.dir == "up" and L.ESS_UP or L.ESS_DOWN
        row.action:SetText("|cff" .. col .. string.format(fmt, r.nBuy, M(r.cost), r.nSell) .. "|r")
    else
        row.right:SetText("|cff9d9d9d" .. L.ESS_NONE .. "|r")
        if r.form then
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
    for i = 1, #TIERS do
        local row = makeTierRow(sw)
        row:SetPoint("TOPLEFT", sw, "TOPLEFT", PAD - 2, -54 - (i - 1) * ROW_H)
        row:SetPoint("RIGHT", sw, "RIGHT", -PAD + 2, 0)
        v.rows[i] = row
    end
    v.hint = AH.Text(sw, "GameFontDisableSmall", "LEFT")
    v.hint:SetPoint("TOPLEFT", sw, "TOPLEFT", PAD, -58 - #TIERS * ROW_H)
    v.hint:SetPoint("RIGHT", sw, "RIGHT", -PAD, 0)
    v.hint:SetHeight(40)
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
    local y = -30
    local labW = 74
    local colW = math.floor((w - PAD * 2 - labW) / 3)
    local heads = { L.ESS_COL_BUY, L.ESS_COL_SALE, L.ESS_COL_PROFIT }
    local h0 = AH.Text(tr, "GameFontNormalSmall", "LEFT")
    h0:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD, y)
    h0:SetText(L.ESS_COL_TIER)
    for c = 1, 3 do
        local fs = AH.Text(tr, "GameFontNormalSmall", "RIGHT")
        fs:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD + labW + (c - 1) * colW, y)
        fs:SetWidth(colW)
        fs:SetText(heads[c])
    end
    y = y - 16
    v.trows = {}
    for i = 1, #TIERS + 1 do
        local row = CreateFrame("Frame", nil, tr)
        row:SetHeight(15)
        row:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD, y)
        row:SetPoint("RIGHT", tr, "RIGHT", -PAD, 0)
        row:EnableMouse(true)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.06)
        row.label = AH.Text(row, i > #TIERS and "GameFontNormalSmall" or "GameFontHighlightSmall", "LEFT")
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
        v.trows[i] = row
        y = y - 15
        if i == #TIERS then y = y - 3 end
    end
    y = y - 4
    v.stock = AH.Text(tr, "GameFontDisableSmall", "LEFT")
    v.stock:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD, y)
    v.stock:SetPoint("RIGHT", tr, "RIGHT", -PAD, 0)
    y = y - 20
    AH.Header(tr, L.ESS_SEC_POSTED, y)
    y = y - 22
    v.posted = {}
    for i = 1, 4 do
        local fs = AH.Text(tr, "GameFontHighlightSmall", "LEFT")
        fs:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD, y)
        fs:SetPoint("RIGHT", tr, "RIGHT", -PAD, 0)
        v.posted[i] = fs
        y = y - 14
    end
    y = y - 6
    AH.Header(tr, L.ESS_SEC_LAST, y)
    y = y - 22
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
    v.list:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD, y)
    v.list:SetPoint("BOTTOMRIGHT", tr, "BOTTOMRIGHT", -PAD, 8)
    v.empty = AH.Text(tr, "GameFontDisableSmall", "LEFT")
    v.empty:SetPoint("TOPLEFT", tr, "TOPLEFT", PAD, y)
    v.empty:SetPoint("RIGHT", tr, "RIGHT", -PAD, 0)
    v.empty:SetHeight(44)
    v.empty:SetWordWrap(true)
    v.empty:SetJustifyV("TOP")
    v.empty:SetText(L.ESS_EMPTY)
    views[#views + 1] = v
    return v
end

local function postedLine(g)
    return g.qty .. " × " .. AH.QualityHex(g.id) .. AH.ItemLabel(g.id) .. "|r " .. M(g.price) .. "  " .. postedStatus(g)
end

local function paintSwap(v)
    local list, n, sum = evalCached()
    if not list then return end
    for i, r in ipairs(list) do fillTierRow(v.rows[i], r, i) end
    if n > 0 then
        v.summary:SetText(string.format(L.ESS_SUMMARY, n, M(sum)))
    else
        v.summary:SetText("|cff9d9d9d" .. L.ESS_SUMMARY_NONE .. "|r")
    end
    for _, e in ipairs(v.fields) do
        if not e:HasFocus() then e:SetText(e.get()) end
    end
end

local function paintTrack(v, o)
    for _, b in ipairs(v.periods) do paintTab(b, b.days == o.days) end
    local list, total, ops = track(time() - o.days * 86400)
    for i, s in ipairs(list) do
        local row = v.trows[i]
        row.s = s
        row.label:SetText(tierName(s.t))
        row.label:SetAlpha(s.active and 1 or 0.45)
        row.cells[1]:SetText(s.buyC > 0 and M(s.buyC) or "|cff9d9d9d—|r")
        row.cells[2]:SetText(s.saleNet > 0 and M(s.saleNet) or "|cff9d9d9d—|r")
        row.cells[3]:SetText((s.buyU > 0 and s.saleU > 0) and signed(s.profit) or "|cff9d9d9d—|r")
    end
    local trow = v.trows[#TIERS + 1]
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
-- revente par exemplaire achete (1/3 de sup, ou 3 inf) ; « Ensuite » : les
-- autres swaps rentables, relus a la demande
local feedOf

local function nextFeeds(t)
    local out = {}
    for _, r in ipairs(goodSwaps((evalCached()))) do
        if r.t ~= t then out[#out + 1] = feedOf(r) end
    end
    return out
end

feedOf = function(r)
    local t, up = r.t, r.dir == "up"
    return {
        id = r.buyID, text = searchText(t), qty = r.nBuy, max = lastUnit(r.buyID, r.nBuy),
        resale = up and r.sellG / 3 or 3 * r.sellL, cut = FEE, profit = r.gain,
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

local function swapCols()
    return {
        { key = "tier", title = L.ESS_COL_TIER, width = 0, min = 80,
          item = function(r) return r.t.greater end, text = function(r) return tierName(r.t) end,
          sortKey = function(r) return r.i end, firstDesc = false },
        { key = "lesser", title = L.ESS_COL_LESSER, width = 72, align = "RIGHT",
          text = function(r) if r.vl then return M(3 * r.vl.min), oldColor(r) end return DASH end,
          sortKey = function(r) return r.vl and 3 * r.vl.min end },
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
        dim = noPrice, foot = L.ESS_FOOT,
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
    if not s then return L.ESS_TT_UNIT end
    local lines = {}
    if s.stockU > 0 then lines[#lines + 1] = { string.format(L.ESS_TT_STOCK, s.stockU, M(s.stockC)), GOLDEN } end
    if s.expired > 0 then lines[#lines + 1] = { string.format(L.ESS_TT_EXPIRED, s.expired), WARN } end
    lines[#lines + 1] = { L.ESS_TT_UNIT, DIM }
    return joinInfo(lines)
end
local function unitTip() return L.ESS_TT_UNIT end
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
        store = o and o.trackSort, key = rowKey, autoSelect = false, dim = inactive, onEnter = trackEnter })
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
-- Page : rappels de Plein.lua
---------------------------------------------------------------------------

local function buildPage(page)
    P.page = page
    P.swap = buildSwap(page)
    P.track = buildTrack(page)
    P.track:Hide()
end

local function showPage(page, sub)
    P.view = sub == "track" and "track" or "swap"
    P.swap:SetShown(P.view == "swap")
    P.track:SetShown(P.view == "track")
    P.trackAt, P.shownList = nil, nil
end

local function refreshPage()
    if not P.swap then return end
    if P.view == "track" then refreshTrack() else refreshSwap() end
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

-- infobulle d une essence : ce que valent 3 inferieures et 1 superieure
ns.tipItemProviders = ns.tipItemProviders or {}
table.insert(ns.tipItemProviders, function(tip, link, out)
    local o = opts()
    if not (o and o.tip) or issecret(link) or type(link) ~= "string" then return end
    local id = tonumber(link:match("item:(%d+)"))
    local e = id and ESS[id]
    if not (e and ns.AHValues) then return end
    local sl, sg = sellPrice(ns.AHValues(e.t.lesser)), sellPrice(ns.AHValues(e.t.greater))
    if not (sl and sg) then return end
    local form = sg >= 3 * sl and L.ESS_TIP_SELL_G or L.ESS_TIP_SELL_L
    out[#out + 1] = "|cffffd100" .. L.ESS_TIP_SWAP .. "|r " .. string.format(L.ESS_PRICES, M(3 * sl), M(sg))
        .. " |cff9d9d9d(" .. form .. ")|r"
end)


-- banc d essai
AH._ess = { evaluate = evaluate, evaluateAll = evaluateAll, track = track, common = common, sellPrice = sellPrice,
            opts = opts, views = function() return views end, paint = paint, search = searchTier, tiers = TIERS,
            owned = owned, toggle = toggle, lastUnit = lastUnit, feedOf = feedOf, evalCached = evalCached,
            page = function() return P end, openTier = openTier, cache = function() return cache end,
            pctText = pctText, fmtMin = fmtMin, tileW = TILE_W,
            layout = { block = STEP_BLOCK, label = STEP_LBL_W, stepper = STEP_W, pageW = PAGE_W } }
