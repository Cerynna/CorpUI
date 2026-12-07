--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : vente (prix conseille), compagnon « Vente »
    et page « Reglages de vente »

    1) Calcul, facon TSM. Objet pose dans l onglet Vendre de Blizzard (lu
       dans sa fenetre, jamais ecrit) : la concurrence (resultats que
       Blizzard vient de demander pour cet objet, sans nos propres
       annonces), la valeur marche, l historique, le cout de fabrication
       (module Metiers), le prix marchand. Prix conseille :
         - le moins cher de la concurrence moins la sous-cote ;
         - jamais sous le plancher (pourcentage de la base, au moins le
           cout de fabrication et le prix marchand apres la commission de
           5 %) : concurrence plus basse -> prix plancher, et l alerte le dit ;
         - jamais au-dessus du plafond ;
         - personne n en vend : prix normal ;
         - ta propre annonce est deja la moins chere : son prix.

    2) Compagnon « Vente » (AH.AddCompanion, cle "sell"), a droite de l HV
       quand Blizzard est sur Vendre : l objet pose (exemplaires dans les
       sacs et sur le compte), le prix conseille en grand et sa raison
       (« X vend a ... : 1 pc de moins », ou « N vendeurs a ... » s ils
       sont plusieurs a ce prix), la concurrence, le prix tape dans
       le champ de Blizzard relu (vert, rouge sous le plancher : tu perds de
       l argent, orange au-dessus du plafond), plancher / normal / plafond,
       les reperes (valeur marche des 14 jours, ou dernier prix vu et son
       age si rien de plus recent, historique, plus bas d hier, prix
       marchand, cout de fabrication, ta derniere vente : AH.LastSale de
       Compta.lua) et les plus bas des 14 derniers jours (AH.Bars, ligne du
       prix conseille) : bloc repliable, replie par defaut (titre, chevron,
       premier repere en bout de ligne ; infobulle : tous les reperes ; un
       clic le deplie, garde dans marksOpen), la liste « Groupe de
       reglages » de l objet et le lien « Reglages de l objet › » (page
       ci-dessous, l objet choisi). Dessous, jusqu au bas du compagnon : la
       liste « Tes sacs » (VenteSacs.lua : objets des sacs a vendre,
       bouton Suivant, objets ignores) ; sans objet pose, elle suit le
       message d accueil et la ligne « Mettre en vente reste a Blizzard ».
       Bouton « Appliquer » (experimental, coupe par defaut) : ecrit le prix
       dans le champ de Blizzard. C est notre code qui touche leur champ :
       si la mise en vente se bloque en jeu, couper l option.

    3) Page « Reglages de vente » (AH.AddPage, cle "sellcfg", ordre 70) de
       la vue plein format, deux sous-entrees, tableau a colonnes triables
       et bandeau de detail editable (compteurs, champs, listes, cases) :
         "groups"  1re ligne (gardee en tete quel que soit le tri), les
                   reglages par defaut (pourcentages, sous-cote, base ;
                   cases « jamais sous le cout de fabrication / le prix
                   marchand », bouton « Appliquer ») ; puis les groupes :
                   creer, nommer, categorie suivie, reglages, voir ses
                   objets, supprimer (deux clics) ;
         "items"   objets qui ont des reglages a eux ou un groupe choisi,
                   l objet pose dans Vendre et ceux ajoutes ici (nom, lien
                   ou objet glisse) : choix des reglages (automatique,
                   propres, un groupe), leurs valeurs (ou celles de leur
                   groupe), chercher a l HV (AH.StartFeed), revenir a
                   l automatique (l objet reste dans la liste). Filtres :
                   texte ; tous, reglages propres, places dans un groupe,
                   automatiques, pose dans Vendre, chaque groupe.
       Une saisie en cours (sous-cote, compteur, nom) va a la ligne ou
       elle a commence, meme si une autre ligne est choisie entre-temps.
       Le menu /corp hv garde les reglages par defaut et les groupes.

    Donnees (CorpUIDB.auction.sell, format inchange ; ajouts : view = tris
    des tableaux de la page, marksOpen = reperes deplies, bags = liste
    « Tes sacs » de VenteSacs.lua) : defauts, items[id] (propres a un objet),
    groups { id, name, floor, normal, ceil, base, undercut, class, sub },
    member[id] = id du groupe choisi pour un objet.

    API (ns.AH) : AH.SellDB(), AH.SellSettings(id) -> reglages, source
    ("own" | "group" | "default"), groupe ; AH.SellGroup(gid),
    AH.SellGroupOf(id) -> groupe, "member" | "class" ; AH.SellNewGroup(nom),
    AH.SellDeleteGroup(gid), AH.SellGroupCount(gid), AH.SellMode(id) ->
    "auto" | "own" | gid, AH.SellSetMode(id, mode), AH.SellPlan(id, live),
    AH.SellItem(), AH.SellLive(it), AH.LiveCommodity(id), AH.LiveItems(cle)
    (-> { low, mine, count, owner, sellers, full } ; owner : seulement si
    un seul vendeur est le moins cher ; sellers : vendeurs a ce prix),
    AH.CraftCost(id), AH.ItemClass(id), AH.ClassOptions(),
    AH.SellHistory(id) -> { [jour] = plus bas du jour } (jour = time()/86400).
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local AH = ns.AH
local K = {}     -- constantes, couleurs et textes (garde le bloc principal loin des 200 locales)
local COL = {}   -- fonctions des colonnes des tableaux

K.CUT = 0.95          -- part du vendeur apres la commission de l HV
K.PAD = 10            -- marge du compagnon (12 / 1,25)

local num, field, call = AH.num, AH.field, AH.call

local ui = { last = { at = 0 } }   -- compagnon
local P = { extra = {}, filter = "all", search = "" }   -- page Reglages de vente

---------------------------------------------------------------------------
-- Reglages : db.sell (defauts), db.sell.items[id] (propres a un objet),
-- db.sell.groups (groupes de reglages, facon "operations" de TSM) :
-- { id, name, floor, normal, ceil, base, undercut, class, sub } ; un objet
-- suit un groupe choisi pour lui (db.sell.member[id] = id du groupe) ou,
-- sinon, le premier groupe de sa categorie (classe d objet, sous-classe
-- facultative). Ordre : reglages propres > groupe choisi > groupe de la
-- categorie > defauts.
---------------------------------------------------------------------------

local DEFAULTS = { floor = 80, normal = 120, ceil = 250, base = "market", undercut = 1,
                   craftFloor = true, vendorFloor = true, apply = false }
K.KEYS = { "floor", "normal", "ceil", "base", "undercut" }

local function sellDB()
    local db = AH.DB()
    if not db then return nil end
    if type(db.sell) ~= "table" then db.sell = {} end
    local s = db.sell
    for k, v in pairs(DEFAULTS) do
        if s[k] == nil then s[k] = v end
    end
    if type(s.items) ~= "table" then s.items = {} end
    if type(s.groups) ~= "table" then s.groups = {} end
    if type(s.member) ~= "table" then s.member = {} end
    return s
end
AH.SellDB = sellDB

-- classe et sous-classe d un objet (infos instantanees du client)
local function itemClass(id)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if type(fn) ~= "function" or not id then return nil end
    local ok, _, _, _, _, _, classID, subID = pcall(fn, id)
    if ok then return num(classID), num(subID) end
end
AH.ItemClass = itemClass

local function groupById(s, gid)
    for _, g in ipairs(s.groups) do
        if g.id == gid then return g end
    end
end
AH.SellGroup = function(gid) local s = sellDB() return s and groupById(s, gid) end

-- premier groupe de la categorie d un objet, ou nil
local function classGroup(s, id)
    local classID, subID = itemClass(id)
    if not classID then return nil end
    for _, g in ipairs(s.groups) do
        if g.class == classID and (g.sub == nil or g.sub == subID) then return g end
    end
end

-- groupe d un objet : choisi pour lui ("member"), sinon celui de sa
-- categorie ("class"), sinon nil
local function groupOf(id)
    local s = sellDB()
    if not (s and id) then return nil end
    local gid = s.member[id]
    if gid then
        local g = groupById(s, gid)
        if g then return g, "member" end
    end
    local g = classGroup(s, id)
    if g then return g, "class" end
end
AH.SellGroupOf = groupOf

-- reglages d un objet ; second resultat : "own", "group" ou "default" ;
-- troisieme : le groupe suivi
local function settingsOf(id)
    local s = sellDB()
    if not s then return DEFAULTS, "default" end
    local own = id and s.items[id]
    local src, g = "default", nil
    if type(own) == "table" then
        src = "own"
    else
        g = groupOf(id)
        if g then src = "group" end
    end
    local out = {}
    for _, k in ipairs(K.KEYS) do
        local v
        if src == "own" and own[k] ~= nil then v = own[k]
        elseif g and g[k] ~= nil then v = g[k] end
        if v == nil then v = s[k] end
        out[k] = v
    end
    out.craftFloor, out.vendorFloor = s.craftFloor, s.vendorFloor
    return out, src, g
end
AH.SellSettings = settingsOf

-- nouveau groupe (reglages par defaut actuels), renvoie le groupe
function AH.SellNewGroup(name)
    local s = sellDB()
    if not s then return nil end
    s.nextGroup = (tonumber(s.nextGroup) or 0) + 1
    local g = { id = "g" .. s.nextGroup, name = name or string.format(L.GRP_NEW_NAME, s.nextGroup) }
    for _, k in ipairs(K.KEYS) do g[k] = s[k] end
    table.insert(s.groups, g)
    return g
end

-- supprime un groupe ; ses objets reviennent a la categorie / aux defauts
function AH.SellDeleteGroup(gid)
    local s = sellDB()
    if not s then return end
    for i, g in ipairs(s.groups) do
        if g.id == gid then table.remove(s.groups, i) break end
    end
    for id, m in pairs(s.member) do
        if m == gid then s.member[id] = nil end
    end
end

-- nombre d objets choisis pour un groupe
function AH.SellGroupCount(gid)
    local s = sellDB()
    local n = 0
    for _, m in pairs(s and s.member or {}) do
        if m == gid then n = n + 1 end
    end
    return n
end

-- choix des reglages d un objet : "auto" (groupe de sa categorie ou
-- defauts), "own" (propres) ou l id du groupe choisi pour lui
local function modeOf(id)
    local s = sellDB()
    if not (s and id) then return "auto" end
    if type(s.items[id]) == "table" then return "own" end
    if s.member[id] and groupById(s, s.member[id]) then return s.member[id] end
    return "auto"
end
AH.SellMode = modeOf

-- change le choix (voir modeOf) ; "own" part des reglages suivis jusque-la
function AH.SellSetMode(id, v)
    local s = sellDB()
    if not (s and id) then return end
    if v == "own" then
        if type(s.items[id]) ~= "table" then
            local cur = settingsOf(id)
            s.items[id] = { floor = cur.floor, normal = cur.normal, ceil = cur.ceil, base = cur.base, undercut = cur.undercut }
        end
        s.member[id] = nil
    elseif v == "auto" then
        s.items[id], s.member[id] = nil, nil
    elseif groupById(s, v) then
        s.items[id], s.member[id] = nil, v
    end
end

-- table que modifient les reglages d un objet : ses reglages propres, ou
-- son groupe ; nil : les defauts
local function editTarget(id)
    local s = sellDB()
    if not (s and id) then return nil end
    if type(s.items[id]) == "table" then return s.items[id] end
    return (groupOf(id))
end

---------------------------------------------------------------------------
-- Calcul
---------------------------------------------------------------------------

-- cout de fabrication d un exemplaire (module Metiers : recette connue du
-- personnage, tous les composants avec un prix HV), sinon nil
local function craftCost(id)
    local M = ns.Craft
    if not (M and M.Producer and M.Profit) then return nil end
    local rid = call(M.Producer, id)
    if not rid then return nil end
    local pr = call(M.Profit, rid, 1, true)
    if type(pr) == "table" and (pr.missing or 0) == 0 and not pr.est and num(pr.cost) and pr.cost > 0 then
        return pr.cost / math.max(1, pr.yield or 1)
    end
end
AH.CraftCost = craftCost

local function roundUp(v, step) return math.ceil(v / step - 1e-9) * step end
local function roundDown(v, step) return math.floor(v / step + 1e-9) * step end
local function roundNear(v, step) return math.floor(v / step + 0.5) * step end

-- Plan de vente d un objet. live : concurrence lue dans les resultats de
-- Blizzard { low = prix le plus bas des autres, mine = ma moins chere,
-- full = resultats arrives } ou nil (repli : base de prix, peut contenir
-- ma propre annonce). Renvoie { rec, status, low, floor, normal, ceil,
-- floorWhy, base, live, ... } ; status : "mine", "undercut", "floor",
-- "ceil", "alone" (personne n en vend : prix normal, ou le plancher si
-- aucun prix n est connu), "nodata".
function AH.SellPlan(id, live)
    local s = settingsOf(id)
    local v = ns.AHValues and ns.AHValues(id)
    local step = AH.Step()
    local plan = { id = id, step = step, values = v, settings = s }
    local base = v and ((s.base == "hist" and v.hist) or (s.base == "min" and v.min) or v.market)
    plan.base = base
    local floor, why
    if base then floor, why = base * s.floor / 100, "pct" end
    if s.vendorFloor then
        local vp = ns.AHVendorPrice and ns.AHVendorPrice("item:" .. id)
        if vp then
            plan.vendor = vp
            if not floor or vp / K.CUT > floor then floor, why = vp / K.CUT, "vendor" end
        end
    end
    if s.craftFloor then
        local cc = craftCost(id)
        if cc then
            plan.craft = cc
            if not floor or cc / K.CUT > floor then floor, why = cc / K.CUT, "craft" end
        end
    end
    if floor then floor = math.max(step, roundUp(floor, step)) end
    local normal = base and roundNear(base * s.normal / 100, step)
    local ceil = base and roundNear(base * s.ceil / 100, step)
    if normal and floor and normal < floor then normal = floor end
    if ceil and floor and ceil < floor then ceil = floor end
    plan.floor, plan.floorWhy, plan.normal, plan.ceil = floor, why, normal, ceil
    local under = math.max(step, roundDown(tonumber(s.undercut) or step, step))
    plan.undercut = under
    plan.live = live ~= nil
    local low, mine, full = live and live.low, live and live.mine, live and live.full
    if not live and v then low = v.min end
    plan.low, plan.mine = low, mine
    local rec, status
    if mine and (not low or mine <= low) then
        rec, status = mine, "mine"
        if floor and rec < floor then rec, status = floor, "floor" end
    elseif low then
        local cand = roundDown(low - under, step)
        plan.cand = cand
        if floor and cand < floor then
            rec, status = floor, "floor"
        elseif ceil and cand > ceil then
            rec, status = ceil, "ceil"
        elseif cand >= step then
            rec, status = cand, "undercut"
        else
            rec, status = step, "undercut"
        end
    elseif full and normal then
        rec, status = normal, "alone"
    elseif full and floor then
        rec, status = floor, "alone"
    else
        status = "nodata"
    end
    plan.rec, plan.status = rec, status
    return plan
end

---------------------------------------------------------------------------
-- Lecture de la fenetre de vente de Blizzard (champs lus seulement)
---------------------------------------------------------------------------

-- objet pose : { frame, commodity, id, link, key } ; frame seule si
-- l onglet Vendre est ouvert sans objet ; nil sinon
local function sellItem()
    local ahf = ns.AHFrame and ns.AHFrame()
    if not ahf then return nil end
    for _, key in ipairs({ "CommoditiesSellFrame", "ItemSellFrame" }) do
        local f = field(ahf, key)
        if AH.visible(f) then
            local out = { frame = f, commodity = key == "CommoditiesSellFrame" }
            local loc = field(f, "itemLocation")
            if type(loc) == "table" and C_Item then
                out.id = num(call(C_Item.GetItemID, loc))
                out.link = AH.str(call(C_Item.GetItemLink, loc))
                out.count = num(call(C_Item.GetStackCount, loc))
                out.key = field(f, "listDisplayedItemKey")
            end
            return out
        end
    end
end
AH.SellItem = sellItem

-- vendeurs d une ligne de resultats, sans le joueur (mineIn : la ligne
-- contient aussi ses annonces) : nombre (totalNumberOfOwners, sinon la
-- liste) et premier nom qui n est pas « player » (nil si aucun)
local function rowSellers(res, mineIn)
    local owners = type(res.owners) == "table" and res.owners or nil
    local name
    for _, o in ipairs(owners or {}) do
        local s = AH.str(o)
        if s and s ~= "" and s ~= "player" then
            name = s
            break
        end
    end
    local n = num(res.totalNumberOfOwners) or (owners and #owners) or 0
    if mineIn and n > 0 then n = n - 1 end
    if n < 1 and name then n = 1 end
    return n, name
end

-- ligne au prix le plus bas des autres : la retenir (u < low) ou ajouter
-- ses vendeurs (u == low ; un meme vendeur seul ne compte qu une fois)
local function lowRow(lw, u, res, mineIn)
    if not lw.low or u < lw.low then
        lw.low = u
        lw.sellers, lw.owner = rowSellers(res, mineIn)
    elseif u == lw.low then
        local n, name = rowSellers(res, mineIn)
        if not (n == 1 and lw.sellers == 1 and name and name == lw.owner) then lw.sellers = lw.sellers + n end
    end
end

-- resultat de la concurrence ; owner : le vendeur le moins cher s il est
-- seul a ce prix (sinon nil : « N vendeurs », comme Blizzard) ; sellers :
-- nombre de vendeurs a ce prix (0 : inconnu)
local function liveResult(lw, mine, count)
    local owner = lw.owner
    if (lw.sellers or 0) > 1 then owner = nil end
    return { low = lw.low, mine = mine, count = count, owner = owner, sellers = lw.sellers or 0, full = true }
end

-- concurrence d une marchandise : resultats tries du moins cher au plus cher
local function liveCommodity(id)
    local ah = AH.api()
    if not ah then return nil end
    local n = num(call(ah.GetNumCommoditySearchResults, id)) or 0
    local lw, mine, count = {}, nil, 0
    for i = 1, n do
        local res = call(ah.GetCommoditySearchResultInfo, id, i)
        if type(res) == "table" then
            local u, q, own = num(res.unitPrice), num(res.quantity) or 0, num(res.numOwnerItems) or 0
            if u and u > 0 then
                if own > 0 and (not mine or u < mine) then mine = u end
                if q - own > 0 then
                    lowRow(lw, u, res, own > 0)
                    count = count + q - own
                end
            end
        end
    end
    local full = n > 0 or call(ah.HasFullCommoditySearchResults, id) == true
    if not full then return nil end
    return liveResult(lw, mine, count)
end
AH.LiveCommodity = liveCommodity

-- concurrence d un objet (fiche de l objet : une annonce par ligne)
local function liveItems(key)
    local ah = AH.api()
    if not (ah and type(key) == "table") then return nil end
    local n = num(call(ah.GetNumItemSearchResults, key)) or 0
    local lw, mine, count = {}, nil, 0
    for i = 1, n do
        local res = call(ah.GetItemSearchResultInfo, key, i)
        if type(res) == "table" then
            local u, q = num(res.buyoutAmount), num(res.quantity) or 1
            local own = res.containsOwnerItem
            if u and u > 0 then
                if own == true then
                    if not mine or u < mine then mine = u end
                else
                    lowRow(lw, u, res, false)
                    count = count + q
                end
            end
        end
    end
    local full = n > 0 or call(ah.HasFullItemSearchResults, key) == true
    if not full then return nil end
    return liveResult(lw, mine, count)
end
AH.LiveItems = liveItems

local function liveOf(it)
    if not (it and it.id) then return nil end
    if it.commodity then return liveCommodity(it.id) end
    local key = it.key
    if type(key) ~= "table" and C_AuctionHouse and C_AuctionHouse.MakeItemKey then key = call(C_AuctionHouse.MakeItemKey, it.id) end
    return liveItems(key)
end
AH.SellLive = liveOf

-- prix tape dans le champ de Blizzard (cuivre, a l unite), ou nil
local function typedPrice(f)
    local mi = field(field(f, "PriceInput"), "MoneyInputFrame")
    if type(mi) ~= "table" then return nil end
    local total, any = 0, false
    for box, mult in pairs({ GoldBox = 10000, SilverBox = 100, CopperBox = 1 }) do
        local b = field(mi, box)
        if type(b) == "table" and b.GetNumber then
            local ok, v = pcall(b.GetNumber, b)
            v = ok and num(v)
            if v then total, any = total + v * mult, true end
        end
    end
    if any then return total end
end
AH.SellTyped = typedPrice   -- VenteSacs.lua : garde-fou du plancher avant « Vendre »

---------------------------------------------------------------------------
-- Categories d objets (groupes : categorie suivie)
---------------------------------------------------------------------------

-- classes d objets proposees (consommables, conteneurs, armes, gemmes,
-- armures, composants, artisanat, recettes, quete, divers)
K.CLASSES = { 0, 1, 2, 3, 4, 5, 7, 9, 12, 15 }

-- liste gardee une fois remplie (les categories du client ne changent pas
-- en cours de session ; la liste du bandeau des groupes la relit a chaque
-- rafraichissement) ; pas gardee tant que le client n en rend aucune.
-- Lue seulement par les appelants (menus, Envoi.lua) : jamais modifiee
local classCache
local function classOptions()
    if classCache then return classCache end
    local out = { { value = "none", text = L.GRP_CLASS_NONE } }
    local info = C_Item and C_Item.GetItemClassInfo
    local subInfo = C_Item and C_Item.GetItemSubClassInfo
    local subList = C_AuctionHouse and C_AuctionHouse.GetAuctionItemSubClasses
    for _, c in ipairs(K.CLASSES) do
        local name = info and AH.str(call(info, c))
        if name then
            out[#out + 1] = { value = c .. ":", text = name }
            local subs = subList and call(subList, c)
            for _, sub in ipairs(type(subs) == "table" and subs or {}) do
                local sn = subInfo and AH.str(call(subInfo, c, sub))
                if sn then out[#out + 1] = { value = c .. ":" .. sub, text = name .. " › " .. sn } end
            end
        end
    end
    if #out > 1 then classCache = out end
    return out
end
AH.ClassOptions = classOptions

local function classKey(g)
    if not (g and g.class) then return "none" end
    return g.class .. ":" .. (g.sub or "")
end

-- nom de la categorie suivie par un groupe (nil : aucune) ; noms gardes
-- une fois trouves (le client les connait des la connexion) ; une cle
-- absente de la liste complete est notee (false) pour ne pas la relire
local classNames = {}
local function className(g)
    local k = classKey(g)
    if k == "none" then return nil end
    if classNames[k] == nil then
        for _, o in ipairs(classOptions()) do classNames[o.value] = o.text end
        if classNames[k] == nil and classCache then classNames[k] = false end
    end
    return classNames[k] or k
end

---------------------------------------------------------------------------
-- Outils d affichage
---------------------------------------------------------------------------

K.TINT = AH.TINT or {}
K.GRAY = K.TINT.gray or { 0.62, 0.60, 0.66 }
K.GOOD = K.TINT.good or { 0.44, 0.88, 0.54 }
K.BAD = K.TINT.bad or { 1, 0.54, 0.49 }
K.ORANGE = { 1, 0.63, 0.25 }
K.BLUE = { 0.45, 0.85, 1 }
K.BAR_COLOR = { 0.42, 0.29, 0.53 }   -- #6b4a86 de la maquette
K.DAYS = 14                          -- historique du compagnon

K.BASE_TEXT = { market = "AH_SRC_MARKET", hist = "AH_SRC_HIST", min = "AH_SRC_MIN" }
K.WHY_TEXT = { pct = "SELL_WHY_PCT", vendor = "SELL_WHY_VENDOR", craft = "SELL_WHY_CRAFT" }
K.STATUS_TEXT = { mine = "SELL_ST_MINE", undercut = "SELL_ST_UNDERCUT", floor = "SELL_ST_FLOOR",
                      ceil = "SELL_ST_CEIL", alone = "SELL_ST_ALONE", nodata = "SELL_ST_NODATA" }

-- texte d une table de cles (L), "" si rien
local function keyText(map, k)
    local key = k ~= nil and map[k]
    return key and L[key] or ""
end

local function setColor(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

local function hideTip() if ns.HideTooltip then ns.HideTooltip() end end

-- montant exact (le cuivre reste meme au-dessus d une piece d or : un
-- conseil a 1 pc pres doit se voir) ; sous 1 pc : AH.Money (decimales)
local function exact(c)
    c = num(c)
    if not c then return "—" end
    if c < 1 then return AH.Money(c) end
    c = math.floor(c + 0.5)
    local G, S, Cu = "g", "s", "c"
    if ns.MoneySymbols then G, S, Cu = ns.MoneySymbols() end
    local g, s, cu = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    local t = {}
    if g > 0 then t[#t + 1] = g .. G end
    if s > 0 then t[#t + 1] = s .. S end
    if cu > 0 or #t == 0 then t[#t + 1] = cu .. Cu end
    return table.concat(t, " ")
end

-- texte sans codes de couleur (champ de saisie)
local function plain(t)
    return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function pctInt(v) return math.floor((num(v) or 0) + 0.5) end
local function pctText(v) return string.format(L.SELL_PCT, pctInt(v)) end

local function today() return math.floor(time() / 86400) end

-- exemplaires possedes : sacs de ce perso, et tous les persos (sacs et
-- banque, releve du module Persos ; ce perso : ses sacs en direct)
local function owned(id)
    local bags = (ns.ItemCount and num(ns.ItemCount(id))) or 0
    local root = ns.InitRoot and ns.InitRoot()
    local alts = type(root) == "table" and root.alts
    local me = ns.CharKey and ns.CharKey()
    local total, seenMe = 0, false
    if type(alts) == "table" then
        for key, a in pairs(alts) do
            if type(a) == "table" then
                local bank = type(a.bank) == "table" and num(a.bank[id]) or 0
                if key == me then
                    seenMe = true
                    total = total + bags + bank
                else
                    total = total + (type(a.bags) == "table" and num(a.bags[id]) or 0) + bank
                end
            end
        end
    end
    if not seenMe then total = total + bags end
    return bags, total
end

-- Plus bas de chaque jour d un objet, lus dans la base de prix
-- d Encheres.lua (CorpUIDB.auction.realms[royaume].items[id], chaine
-- « prix,quantite,jour,minute,historique », historique « <ecart><prix> »
-- ou « <ecart><prix>:<marche> » en base 36, prix codes : sous 10000,
-- centiemes de cuivre, au-dela cuivre + 9900). Encheres.lua n a pas d API
-- de l historique : format relu ici, a deplacer la-bas un jour.
-- { [jour] = cuivre } ou nil.
K.CENTI_MAX = 10000
local function unpackPrice(code)
    if code < K.CENTI_MAX then return code / 100 end
    return code - (K.CENTI_MAX - 100)
end

local function dailyMins(id)
    local db = ns.AHDB and ns.AHDB()
    local key = ns.AHRealmKey and ns.AHRealmKey()
    local realms = type(db) == "table" and db.realms
    local r = type(realms) == "table" and key and realms[key]
    local items = type(r) == "table" and r.items
    local s = type(items) == "table" and items[id]
    if type(s) ~= "string" then return nil end
    local day, hist = s:match("^%w+,%w+,(%w+),%w+,([%w%.:]*)")
    day = day and tonumber(day, 36)
    if not day then return nil end
    local out = {}
    for e in hist:gmatch("[^%.]+") do
        local k = tonumber(e:sub(1, 1), 36)
        local m = tonumber(e:sub(2):match("^(%w+)") or "", 36)
        if k and m then out[day - k] = unpackPrice(m) end
    end
    return out
end
AH.SellHistory = dailyMins

local function baseOptions()
    return { { value = "market", text = L.AH_SRC_MARKET }, { value = "hist", text = L.AH_SRC_HIST },
             { value = "min", text = L.AH_SRC_MIN } }
end

-- choix des reglages d un objet (liste deroulante) : automatique (et ce
-- qu il donne), propres, un groupe
local function modeOptions(id)
    local s = sellDB()
    local cg = s and id and classGroup(s, id)
    local auto = cg and string.format(L.SELL_AUTO_GROUP, cg.name or "?") or L.SELL_AUTO_DEFAULT
    local out = { { value = "auto", text = auto }, { value = "own", text = L.GRP_OWN } }
    for _, g in ipairs(s and s.groups or {}) do out[#out + 1] = { value = g.id, text = L.GRP_PREFIX .. (g.name or "?") } end
    return out
end

-- un reglage a change : compagnon relu tout de suite, page redessinee
local function changed()
    ui.last.at = 0
    if AH.SellBagsDirty then AH.SellBagsDirty() end   -- prix de la liste « Tes sacs »
    AH.Refresh("sellcfg")
    AH.Refresh("sell")
end

-- ouvre la page des reglages (id : sur cet objet)
local function openCfg(id)
    P.pending = id
    if not (AH.ShowFull and AH.ShowFull(true, "sellcfg", id and "items" or nil)) then P.pending = nil end
end
AH.SellOpenCfg = openCfg      -- VenteSacs.lua : Ctrl-clic sur un objet de la liste

---------------------------------------------------------------------------
-- Compagnon « Vente »
---------------------------------------------------------------------------

K.HEAD_H = 26                           -- icone de l en-tete (32 / 1,25)
K.PRICE_Y = -(K.PAD + K.HEAD_H + 10)
K.PRICE_H = 118
K.TILE_Y = K.PRICE_Y - K.PRICE_H - 8
K.TILE_H, K.TILE_GAP = 44, 6
K.MARKS_Y = K.TILE_Y - K.TILE_H - 8
K.MARK_ROW, K.MARKS_MAX, K.BARS_H = 15, 6, 30
K.MARKS_HEAD = 24                       -- titre des reperes (seul quand ils sont replies)
K.GROUP_GAP = 10                        -- reperes -> liste « Groupe de reglages » (22 de haut)

local function statusText(p)
    local s = p.status
    if s == "undercut" then return string.format(L.SELL_ST_UNDERCUT, exact(p.undercut), exact(p.low)) end
    if s == "floor" then
        if p.mine and (not p.low or p.mine <= p.low) then return string.format(L.SELL_ST_FLOOR_MINE, exact(p.floor)) end
        return string.format(L.SELL_ST_FLOOR, exact(p.low or 0), exact(p.floor))
    end
    if s == "ceil" then return string.format(L.SELL_ST_CEIL, exact(p.low or 0)) end
    if s == "alone" then
        -- aucun prix connu : le conseil est le plancher (prix marchand ou fabrication)
        if not p.normal then return string.format(L.SELL_ST_ALONE_FLOOR, keyText(K.WHY_TEXT, p.floorWhy)) end
        return string.format(L.SELL_ST_ALONE, pctInt(p.settings.normal), keyText(K.BASE_TEXT, p.settings.base))
    end
    return keyText(K.STATUS_TEXT, s)
end

local function statusColor(s)
    if s == "floor" then return 1, 0.5, 0.3 end
    if s == "nodata" then return 0.6, 0.6, 0.6 end
    if s == "mine" or s == "alone" then return K.BLUE[1], K.BLUE[2], K.BLUE[3] end
    return K.GOOD[1], K.GOOD[2], K.GOOD[3]
end

-- raison du conseil : « X vend a ... : 1 pc de moins » si un seul vendeur
-- est le moins cher, « N vendeurs a ... » s ils sont plusieurs a ce prix
-- (Blizzard affiche alors « N vendeurs »), sinon le texte du statut
local function reasonText(p, live)
    if p.status == "undercut" and live and p.low then
        if live.owner then
            return string.format(L.SELL_WHY_OWNER, live.owner, exact(p.low), exact(p.undercut))
        end
        local n = num(live.sellers) or 0
        if n > 1 then return string.format(L.SELL_WHY_SELLERS, n, exact(p.low), exact(p.undercut)) end
    end
    return statusText(p)
end

-- concurrence : le moins cher (s il n est pas deja dans la raison), nombre
-- en vente, ou d ou vient le prix ; ta moins chere
local function liveText(p, live)
    local parts = {}
    if p.low and (p.status == "mine" or p.status == "nodata" or p.status == "alone") then
        parts[#parts + 1] = L.SELL_LOW .. " " .. exact(p.low)
    end
    if live then
        parts[#parts + 1] = live.low and string.format(L.SELL_COUNT, live.count or 0) or L.SELL_NOBODY
    elseif p.values then
        parts[#parts + 1] = string.format(L.SELL_FROM_SCAN, ns.FormatAgo(p.values.seen))
    else
        parts[#parts + 1] = L.SELL_WAITING
    end
    if p.mine then parts[#parts + 1] = L.SELL_MINE .. " " .. exact(p.mine) end
    return table.concat(parts, " · ")
end

local function headEnter(self)
    if ui.id then AH.ItemTip(self, ui.id) end
end

local function buildHead(page)
    local head = CreateFrame("Frame", nil, page)
    head:SetPoint("TOPLEFT", page, "TOPLEFT", K.PAD, -K.PAD)
    head:SetPoint("TOPRIGHT", page, "TOPRIGHT", -K.PAD, -K.PAD)
    head:SetHeight(K.HEAD_H)
    head:EnableMouse(true)
    head:SetScript("OnEnter", headEnter)
    head:SetScript("OnLeave", hideTip)
    local frame = head:CreateTexture(nil, "ARTWORK")
    frame:SetSize(K.HEAD_H, K.HEAD_H)
    frame:SetPoint("TOPLEFT", head, "TOPLEFT", 0, 0)
    frame:SetColorTexture(0, 0, 0, 1)
    ui.icon = head:CreateTexture(nil, "ARTWORK", nil, 1)
    ui.icon:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    ui.icon:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    ui.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    ui.name = AH.Text(head, "GameFontNormal", "LEFT")
    ui.name:SetPoint("TOPLEFT", frame, "TOPRIGHT", 8, -1)
    ui.name:SetPoint("TOPRIGHT", head, "TOPRIGHT", 0, -1)
    ui.sub = AH.Text(head, "GameFontHighlightSmall", "LEFT")
    ui.sub:SetPoint("BOTTOMLEFT", frame, "BOTTOMRIGHT", 8, 1)
    ui.sub:SetPoint("BOTTOMRIGHT", head, "BOTTOMRIGHT", 0, 1)
    setColor(ui.sub, K.GRAY)
    ui.head = head
end

local function applyClick()
    local it = sellItem()
    local p = ui.plan
    if not (it and it.frame and p and p.rec) or InCombatLockdown() then return end
    local pi = field(it.frame, "PriceInput")
    if type(pi) == "table" and type(pi.SetAmount) == "function" then pcall(pi.SetAmount, pi, p.rec) end
    ui.last.at = 0
end

local function applyEnter(self)
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(L.SELL_APPLY)
    t:AddLine(L.SELL_APPLY_TIP, 1, 0.6, 0.3, true)
    t:Show()
end

-- encadre du prix conseille : libelle, prix en grand, raison, concurrence,
-- prix tape relu ; bouton Appliquer en haut a droite
local function buildPrice(body)
    local box = CreateFrame("Frame", nil, body)
    AH.Box(box)
    box:SetPoint("TOPLEFT", body, "TOPLEFT", K.PAD, K.PRICE_Y)
    box:SetPoint("TOPRIGHT", body, "TOPRIGHT", -K.PAD, K.PRICE_Y)
    box:SetHeight(K.PRICE_H)
    local lbl = AH.Label(box, L.SELL_SEC_PRICE)
    lbl:SetPoint("TOPLEFT", box, "TOPLEFT", 10, -9)
    lbl:SetPoint("TOPRIGHT", box, "TOPRIGHT", -100, -9)
    local rec = AH.Text(box, "GameFontHighlightLarge", "LEFT")
    if ns.UI and ns.UI.HeadFont then ns.UI.HeadFont(rec, 19) end
    rec:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", 0, -4)
    rec:SetPoint("TOPRIGHT", lbl, "BOTTOMRIGHT", 0, -4)
    setColor(rec, C.gold)
    local why = AH.Text(box, "GameFontHighlightSmall", "LEFT")
    why:SetPoint("TOPLEFT", rec, "BOTTOMLEFT", 0, -5)
    why:SetPoint("TOPRIGHT", rec, "BOTTOMRIGHT", 90, -5)
    why:SetWordWrap(true)
    pcall(why.SetMaxLines, why, 2)
    local live = AH.Text(box, "GameFontHighlightSmall", "LEFT")
    live:SetPoint("TOPLEFT", why, "BOTTOMLEFT", 0, -3)
    live:SetPoint("TOPRIGHT", why, "BOTTOMRIGHT", 0, -3)
    live:SetWordWrap(true)
    pcall(live.SetMaxLines, live, 2)
    setColor(live, K.GRAY)
    local typed = AH.Text(box, "GameFontHighlightSmall", "LEFT")
    typed:SetPoint("TOPLEFT", live, "BOTTOMLEFT", 0, -4)
    typed:SetPoint("TOPRIGHT", live, "BOTTOMRIGHT", 0, -4)
    typed:SetWordWrap(true)
    pcall(typed.SetMaxLines, typed, 2)
    local apply = ns.UI.Button(box, L.SELL_APPLY, 84, applyClick)
    apply:SetPoint("TOPRIGHT", box, "TOPRIGHT", -8, -8)
    apply:HookScript("OnEnter", applyEnter)
    apply:HookScript("OnLeave", hideTip)
    apply:Hide()
    ui.rec, ui.why, ui.live, ui.typed, ui.apply = rec, why, live, typed, apply
end

local function tileEnter(self)
    local tip = self.cuiTip
    if type(tip) ~= "table" or not tip[1] then return end
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(tip[1])
    for i = 2, #tip do t:AddLine(tip[i], K.GRAY[1], K.GRAY[2], K.GRAY[3], true) end
    t:Show()
end

-- largeur des cases : celle du corps du compagnon (son cadre, pas AH.W :
-- le compagnon peut changer de largeur) ; AH.W tant qu il n est pas place
local function layoutTiles(body)
    local ok, bw = pcall(body.GetWidth, body)
    bw = ok and AH.num and AH.num(bw) or nil
    if not bw or bw <= 2 * K.PAD + 2 * K.TILE_GAP + 3 then bw = AH.W or 340 end
    local w = math.floor((bw - 2 * K.PAD - 2 * K.TILE_GAP) / 3)
    for i, t in ipairs(ui.tiles or {}) do
        t:SetSize(w, K.TILE_H)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", body, "TOPLEFT", K.PAD + (i - 1) * (w + K.TILE_GAP), K.TILE_Y)
    end
end

-- trois cases : plancher, normal, plafond (prix, pourcentage ou raison)
local function buildTiles(body)
    ui.tiles = {}
    for i = 1, 3 do
        local t = CreateFrame("Frame", nil, body)
        AH.Box(t)
        t.label = AH.Label(t, "")
        t.label:SetPoint("TOPLEFT", t, "TOPLEFT", 8, -6)
        t.label:SetPoint("TOPRIGHT", t, "TOPRIGHT", -8, -6)
        t.value = AH.Text(t, "GameFontHighlightSmall", "LEFT")
        t.value:SetPoint("TOPLEFT", t.label, "BOTTOMLEFT", 0, -3)
        t.value:SetPoint("TOPRIGHT", t.label, "BOTTOMRIGHT", 0, -3)
        t.sub = AH.Label(t, "")
        t.sub:SetPoint("TOPLEFT", t.value, "BOTTOMLEFT", 0, -3)
        t.sub:SetPoint("TOPRIGHT", t.value, "BOTTOMRIGHT", 0, -3)
        t:EnableMouse(true)
        t:SetScript("OnEnter", tileEnter)
        t:SetScript("OnLeave", hideTip)
        ui.tiles[i] = t
    end
    layoutTiles(body)
    body:SetScript("OnSizeChanged", layoutTiles)
end

-- Reperes replies ou deplies (titre cliquable, chevron ; replies par
-- defaut : la place va a la liste « Tes sacs » de VenteSacs.lua) ;
-- CorpUIDB.auction.sell.marksOpen
local function marksOpen()
    local s = sellDB()
    return (s and s.marksOpen == true) and true or false
end

-- titre replie : les reperes en infobulle (rien ne disparait)
local function marksEnter(self)
    local m = ui.marks
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(L.SELL_MARKS)
    if m and not m.open then
        for i = 1, math.max(0, m.n) do
            local row = m.rows[i]
            t:AddDoubleLine(row.l:GetText() or "", row.r:GetText() or "", K.GRAY[1], K.GRAY[2], K.GRAY[3], 1, 1, 1)
        end
    end
    t:AddLine(m and m.open and L.SELL_MARKS_TIP_CLOSE or L.SELL_MARKS_TIP_OPEN, K.GRAY[1], K.GRAY[2], K.GRAY[3], true)
    t:Show()
end

local function marksClick(self)
    local s = sellDB()
    if not s then return end
    s.marksOpen = not (s.marksOpen == true)
    ui.last.at = 0
    AH.Refresh("sell")
    if self:IsMouseOver() then marksEnter(self) end
end

-- reperes : libelle gris a gauche, valeur a droite ; historique dessous
local function buildMarks(body)
    local box = CreateFrame("Frame", nil, body)
    AH.Box(box)
    box:SetPoint("TOPLEFT", body, "TOPLEFT", K.PAD, K.MARKS_Y)
    box:SetPoint("TOPRIGHT", body, "TOPRIGHT", -K.PAD, K.MARKS_Y)
    box:SetHeight(120)
    local hdr = CreateFrame("Button", nil, box)
    hdr:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", box, "TOPRIGHT", -1, -1)
    hdr:SetHeight(K.MARKS_HEAD - 2)
    hdr:RegisterForClicks("LeftButtonUp")
    hdr:SetScript("OnClick", marksClick)
    hdr:SetScript("OnEnter", marksEnter)
    hdr:SetScript("OnLeave", hideTip)
    local chev = ns.UI.Chevron(hdr, 12, "RIGHT")
    chev:SetPoint("LEFT", hdr, "LEFT", 8, 0)
    local title = AH.Text(hdr, "GameFontNormal", "LEFT")
    title:SetPoint("LEFT", chev, "RIGHT", 4, 0)
    setColor(title, C.gold)
    title:SetText(L.SELL_MARKS)
    -- replies : la valeur marche (1re ligne) a droite du titre
    local peek = AH.Text(hdr, "GameFontHighlightSmall", "RIGHT")
    peek:SetPoint("LEFT", title, "RIGHT", 8, 0)
    peek:SetPoint("RIGHT", hdr, "RIGHT", -9, 0)
    local m = { box = box, rows = {}, n = -1, list = {}, opts = { min = 0 }, chev = chev, peek = peek, hdr = hdr }
    for i = 1, K.MARKS_MAX do
        m.rows[i] = { l = AH.Label(box, ""), r = AH.Text(box, "GameFontHighlightSmall", "RIGHT") }
    end
    m.bars = AH.Bars(box)
    m.none = AH.Label(box, L.SELL_NOVALUE)
    m.none:SetJustifyH("CENTER")
    ui.marks = m
end

-- n lignes de reperes visibles : places, historique dessous, hauteur ;
-- replies : le titre seul (lignes et historique caches)
local function layoutMarks(m, n)
    local open = marksOpen()
    if m.n == n and m.open == open then return end
    m.n, m.open = n, open
    m.chev:SetDir(open and "DOWN" or "RIGHT")
    m.peek:SetShown(not open)
    if not open then
        for i = 1, K.MARKS_MAX do
            m.rows[i].l:Hide()
            m.rows[i].r:Hide()
        end
        m.bars:Hide()
        m.none:Hide()
        m.box:SetHeight(K.MARKS_HEAD)
        return
    end
    local y = -27
    for i = 1, K.MARKS_MAX do
        local row = m.rows[i]
        row.l:ClearAllPoints()
        row.r:ClearAllPoints()
        if i <= n then
            row.l:SetPoint("TOPLEFT", m.box, "TOPLEFT", 10, y)
            row.l:SetPoint("TOPRIGHT", m.box, "TOPRIGHT", -10, y)
            row.r:SetPoint("TOPLEFT", m.box, "TOPLEFT", 10, y)
            row.r:SetPoint("TOPRIGHT", m.box, "TOPRIGHT", -10, y)
            row.l:Show()
            row.r:Show()
            y = y - K.MARK_ROW
        else
            row.l:Hide()
            row.r:Hide()
        end
    end
    y = y - 4
    m.bars:ClearAllPoints()
    m.bars:SetPoint("TOPLEFT", m.box, "TOPLEFT", 10, y)
    m.bars:SetPoint("TOPRIGHT", m.box, "TOPRIGHT", -10, y)
    m.bars:SetHeight(K.BARS_H)
    m.none:ClearAllPoints()
    m.none:SetPoint("TOPLEFT", m.box, "TOPLEFT", 10, y - 10)
    m.none:SetPoint("TOPRIGHT", m.box, "TOPRIGHT", -10, y - 10)
    m.box:SetHeight(-y + K.BARS_H + 10)
end

local function groupOptions() return modeOptions(ui.id) end
local function groupGet() return modeOf(ui.id) end
local function groupSet(v)
    if not ui.id then return end
    AH.SellSetMode(ui.id, v)
    changed()
end

local function buildGroup(body)
    local sel = ns.UI.Select(body, 186, groupOptions, groupGet, groupSet)
    sel:SetPoint("TOPRIGHT", ui.marks.box, "BOTTOMRIGHT", 0, -10)
    local lbl = AH.Text(body, "GameFontHighlightSmall", "LEFT")
    lbl:SetPoint("TOPLEFT", ui.marks.box, "BOTTOMLEFT", 0, -15)
    lbl:SetPoint("TOPRIGHT", sel, "TOPLEFT", -8, -5)
    lbl:SetText(L.SELL_GROUP)
    ui.group = sel
end

-- liste « Tes sacs » (VenteSacs.lua) : sous la liste des groupes quand un
-- objet est pose, sinon sous le texte d attente ; jusqu au bas du compagnon
local function placeBags(on)
    local sec = ui.bags
    if not sec or ui.bagsOn == on then return end
    ui.bagsOn = on
    sec:ClearAllPoints()
    if on then
        local y = -(K.GROUP_GAP + 22 + K.GROUP_GAP)
        sec:SetPoint("TOPLEFT", ui.marks.box, "BOTTOMLEFT", 0, y)
        sec:SetPoint("TOPRIGHT", ui.marks.box, "BOTTOMRIGHT", 0, y)
    else
        sec:SetPoint("TOPLEFT", ui.hint, "BOTTOMLEFT", 0, -K.GROUP_GAP)
        sec:SetPoint("TOPRIGHT", ui.hint, "BOTTOMRIGHT", 0, -K.GROUP_GAP)
    end
    sec:SetPoint("BOTTOM", ui.page, "BOTTOM", 0, K.PAD)
end

local function buildCompanion(page)
    ui.page = page
    buildHead(page)
    local body = CreateFrame("Frame", nil, page)
    body:SetAllPoints()
    ui.body = body
    buildPrice(body)
    buildTiles(body)
    buildMarks(body)
    buildGroup(body)
    ui.empty = AH.Text(page, "GameFontHighlightSmall", "LEFT")
    ui.empty:SetPoint("TOPLEFT", page, "TOPLEFT", K.PAD, -K.PAD - 4)
    ui.empty:SetPoint("TOPRIGHT", page, "TOPRIGHT", -K.PAD, -K.PAD - 4)
    ui.empty:SetWordWrap(true)
    ui.empty:SetText(L.SELL_EMPTY)
    ui.empty:Hide()
    local hint = AH.Text(page, "GameFontHighlightSmall", "LEFT")
    hint:SetWordWrap(true)
    setColor(hint, K.GRAY)
    hint:SetText(L.SELL_HINT)
    ui.hint = hint
    -- liste « Tes sacs » (VenteSacs.lua) : le rappel passe sous le texte
    -- d attente (et dans l infobulle de la liste) ; sans elle, en bas
    if AH.SellBagsBuild then
        local ok, sec = pcall(AH.SellBagsBuild, page)
        if ok and type(sec) == "table" then
            ui.bags = sec
        elseif not ok then
            geterrorhandler()(sec)
        end
    end
    if ui.bags then
        hint:SetPoint("TOPLEFT", ui.empty, "BOTTOMLEFT", 0, -6)
        hint:SetPoint("TOPRIGHT", ui.empty, "BOTTOMRIGHT", 0, -6)
        placeBags(false)
    else
        hint:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", K.PAD, K.PAD)
        hint:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -K.PAD, K.PAD)
    end
end

local function fillHead(it)
    local id = it.id
    ui.icon:SetTexture(ns.ItemIcon(id))
    ui.name:SetText(AH.QualityHex(id) .. AH.ItemLabel(id) .. "|r")
    local kind = it.commodity and L.SELL_COMMODITY or L.SELL_ITEM
    if it.count and it.count > 1 then kind = kind .. " ×" .. it.count end
    local bags, total = owned(id)
    local own
    if total > bags then
        own = string.format(L.SELL_OWNED_ALL, bags, total)
    elseif bags > 0 then
        own = string.format(L.SELL_OWNED, bags)
    end
    ui.sub:SetText(own and (kind .. " · " .. own) or kind)
end

-- prix tape dans le champ de Blizzard : vert, rouge sous le plancher,
-- orange au-dessus du plafond ; blanc si aucun plancher n est connu
local function fillTyped(it, p)
    local typed = typedPrice(it.frame)
    if not (typed and typed > 0) then
        ui.typed:SetText("")
        return
    end
    if not p.floor then
        ui.typed:SetText(L.SELL_TYPED .. " " .. exact(typed))
        setColor(ui.typed, C.text)
        return
    end
    local note, col = L.SELL_TYPED_OK, K.GOOD
    if typed < p.floor then
        note, col = L.SELL_TYPED_LOW, K.BAD
    elseif p.ceil and typed > p.ceil then
        note, col = L.SELL_TYPED_HIGH, K.ORANGE
    end
    ui.typed:SetText(string.format(L.SELL_TYPED_LINE, exact(typed), note))
    setColor(ui.typed, col)
end

local function fillPrice(it, p, live)
    ui.rec:SetText(p.rec and exact(p.rec) or "—")
    ui.why:SetText(reasonText(p, live))
    ui.why:SetTextColor(statusColor(p.status))
    ui.live:SetText(liveText(p, live))
    fillTyped(it, p)
    local s = sellDB()
    ui.apply:SetShown(s and s.apply and p.rec ~= nil or false)
end

local function setTile(t, label, value, sub, tip)
    t.label:SetText(label)
    t.value:SetText(value)
    t.sub:SetText(sub)
    t.cuiTip = tip
end

local function fillTiles(p)
    local s = p.settings
    local base = keyText(K.BASE_TEXT, s.base)
    local why, tl = p.floorWhy, ui.tiles
    local ftip = { L.SELL_FLOOR, string.format(L.SELL_TIP_PCT, pctInt(s.floor), base) }
    local fsub = pctText(s.floor)
    if why == "vendor" then
        ftip[3] = string.format(L.SELL_TIP_VENDOR, exact(p.vendor))
        fsub = L.SELL_WHY_VENDOR
    elseif why == "craft" then
        ftip[3] = string.format(L.SELL_TIP_CRAFT, exact(p.craft))
        fsub = L.SELL_WHY_CRAFT
    end
    setTile(tl[1], L.SELL_FLOOR, exact(p.floor), fsub, ftip)
    setTile(tl[2], L.SELL_NORMAL, exact(p.normal), pctText(s.normal),
        { L.SELL_NORMAL, string.format(L.SELL_TIP_PCT, pctInt(s.normal), base) })
    setTile(tl[3], L.SELL_CEIL, exact(p.ceil), pctText(s.ceil),
        { L.SELL_CEIL, string.format(L.SELL_TIP_PCT, pctInt(s.ceil), base) })
end

-- plus bas des 14 derniers jours (le plus ancien a gauche), ligne du
-- prix conseille
local function fillBars(m, mins, d0, p)
    local list, any = m.list, false
    for i = 1, K.DAYS do
        local ago = K.DAYS - i
        local v = mins and mins[d0 - ago]
        local e = list[i]
        if not e then
            e = { color = K.BAR_COLOR }
            list[i] = e
        end
        e.v = v
        local val = v and exact(v) or L.SELL_DAY_NONE
        e.tip = ago == 0 and string.format(L.SELL_DAY_TODAY, val) or string.format(L.SELL_DAY_AGO, ago, val)
        if v then any = true end
    end
    m.opts.line = p.rec
    m.opts.lineTip = p.rec and string.format(L.SELL_BARS_LINE, exact(p.rec)) or nil
    m.bars:SetValues(list, m.opts)
    m.bars:SetShown(any and m.open)
    -- rien sur la fenetre : objet jamais releve (fais un scan), ou releve
    -- trop ancien (la valeur marche au-dessus est alors le dernier prix vu)
    if not any then
        m.none:SetText((mins or p.values) and string.format(L.SELL_BARS_NONE, K.DAYS) or L.SELL_NOVALUE)
    end
    m.none:SetShown(not any and m.open)
end

local function histDays()
    local db = AH.DB()
    local o = db and db.opts
    return math.floor((type(o) == "table" and num(o.days)) or 7)
end

-- derniere vente (registre de Compta.lua, par le nom de l objet)
local function lastSaleText(it)
    local name = (it.link and it.link:match("|h%[(.-)%]|h")) or ns.ItemName(it.id)
    if not (AH.LastSale and name) then return "—" end
    local lp, lt = AH.LastSale(name)
    if not lp then return "—" end
    return exact(lp) .. " · " .. ns.FormatAgo(lt)
end

-- 1re ligne des reperes : valeur marche des 14 derniers jours ; sans
-- releve sur 14 jours, ns.AHValues rend en repli l historique (deja sur
-- sa ligne : tiret) ou le dernier prix vu (libelle propre, avec son age)
local function marketMark(v)
    if not (v and v.market) then return { L.SELL_MK_MARKET, "—" } end
    local md = num(v.marketDays)
    if md == nil or md > 0 then return { L.SELL_MK_MARKET, exact(v.market) } end
    if v.hist then return { L.SELL_MK_MARKET, "—" } end
    local val = exact(v.market)
    if num(v.seen) then val = val .. " · " .. ns.FormatAgo(v.seen) end
    return { L.SELL_MK_LASTSEEN, val }
end

local function fillMarks(it, p)
    local m = ui.marks
    local id, v = p.id, p.values
    local rows = { marketMark(v) }
    if v and v.hist then rows[#rows + 1] = { string.format(L.SELL_MK_HIST, histDays()), exact(v.hist) } end
    local mins, d0 = dailyMins(id), today()
    local yd = mins and mins[d0 - 1]
    rows[#rows + 1] = { L.SELL_MK_YDAY, yd and exact(yd) or "—" }
    local vp = p.vendor or (ns.AHVendorPrice and ns.AHVendorPrice("item:" .. id))
    rows[#rows + 1] = { L.AH_OPT_VENDOR, vp and exact(vp) or "—" }
    local cc = p.craft or craftCost(id)
    if cc then rows[#rows + 1] = { L.SELL_MK_CRAFT, exact(cc) } end
    rows[#rows + 1] = { L.SELL_MK_LAST, lastSaleText(it) }
    layoutMarks(m, #rows)
    for i, r in ipairs(rows) do
        m.rows[i].l:SetText(r[1])
        m.rows[i].r:SetText(r[2])
    end
    m.peek:SetText(rows[1][2])
    fillBars(m, mins, d0, p)
end

local function refreshCompanion()
    if not ui.page then return end
    local it = sellItem()
    local id = it and it.id
    -- liste des sacs : sa propre cadence (relevee apres un changement des
    -- sacs, cadres securises replaces hors combat)
    if ui.bags and AH.SellBagsRefresh then AH.Try(AH.SellBagsRefresh, id) end
    local last = ui.last
    local now = GetTime()
    -- meme objet : relu toutes les secondes (resultats, prix tape)
    if id == last.id and now - last.at < 1 then return end
    last.id, last.at = id, now
    ui.id = id
    if not id then
        ui.plan = nil
        ui.head:Hide()
        ui.body:Hide()
        ui.empty:Show()
        if ui.bags then ui.hint:Show() end
        placeBags(false)
        return
    end
    ui.empty:Hide()
    if ui.bags then ui.hint:Hide() end
    ui.head:Show()
    ui.body:Show()
    placeBags(true)
    local live = liveOf(it)
    local p = AH.SellPlan(id, live)
    ui.plan = p
    fillHead(it)
    fillPrice(it, p, live)
    fillTiles(p)
    fillMarks(it, p)
    ui.group:Refresh()
end

local function openItemCfg() openCfg(ui.id) end
local function openAllCfg() openCfg(nil) end

if AH.AddCompanion then
    AH.AddCompanion({
        key = "sell",
        title = function() return L.AHP_TAB_SELL end,
        link = function()
            if ui.id then return L.SELL_LINK_ITEM, openItemCfg end
            return L.SELL_LINK_ALL, openAllCfg
        end,
        build = buildCompanion,
        show = function()
            ui.last.at = 0
            if AH.SellBagsShow then AH.Try(AH.SellBagsShow) end
        end,
        refresh = refreshCompanion,
        -- cadres securises de la liste « Tes sacs » : caches avec le compagnon
        hide = function() if AH.SellBagsHide then AH.Try(AH.SellBagsHide) end end,
    })
end

-- nouveaux resultats pour l objet en vente : relecture tout de suite
if ns.AHResultsListen then
    ns.AHResultsListen(function(kind, id)
        if kind ~= "browse" and id and id == ui.id then ui.last.at = 0 end
    end)
end

---------------------------------------------------------------------------
-- Page « Reglages de vente » : briques communes aux deux sous-entrees
---------------------------------------------------------------------------

K.TOP = 30                -- titre de la page
K.DETAIL_H = 150          -- bandeau de detail
K.ICON_DEFAULT = "Interface\\Icons\\INV_Misc_Note_02"
K.ICON_GROUP = "Interface\\Icons\\INV_Misc_Bag_08"
K.PCT_KEYS = { "floor", "normal", "ceil" }
K.PCT_TITLE = { floor = "SELL_FLOOR", normal = "SELL_NORMAL", ceil = "SELL_CEIL" }
-- bornes et pas des compteurs (pourcentages de la base)
K.LIMITS = { floor = { 5, 1000, 5 }, normal = { 5, 2000, 5 }, ceil = { 10, 5000, 10 } }
-- cases des reglages par defaut
K.CHECKS = { { key = "craftFloor", text = "SELL_OPT_CRAFT" }, { key = "vendorFloor", text = "SELL_OPT_VENDOR" },
                 { key = "apply", text = "SCFG_OPT_APPLY", tip = "SELL_APPLY_TIP" } }

-- tri sauve d un tableau de la page (ajout de cle : db.sell.view)
local function sortStore(k)
    local s = sellDB()
    if not s then return nil end
    if type(s.view) ~= "table" then s.view = {} end
    if type(s.view[k]) ~= "table" then s.view[k] = {} end
    return s.view[k]
end

local function fieldLabel(parent, text, x, y, w)
    local fs = AH.Label(parent, text)
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs:SetPoint("TOPRIGHT", parent, "TOPLEFT", x + w, y)
    return fs
end

-- champs de reglages : f.values() -> valeurs montrees, f.target() ->
-- table a modifier (nil : lecture seule). f.ft : table notee quand un
-- champ (sous-cote, saisie d un compteur) prend le focus ; sa validation
-- y ecrit, meme si la ligne choisie a change entre-temps (clic droit,
-- Maj-clic : Blizzard ne retire le focus qu au clic gauche sans touche)
local function fieldGet(f, k)
    local v = call(f.values)
    return type(v) == "table" and v[k] or nil
end

local function fieldSet(f, k, val)
    local t = f.ft
    if t == nil then t = call(f.target) end
    if type(t) ~= "table" then return end
    t[k] = val
    changed()
end

local function fieldFocus(self)
    local f = self.cuiFields
    f.ft = call(f.target)
    self.cuiShown = self:GetText()
end

-- apres la validation (crochets poses apres ceux des briques)
local function fieldUnfocus(self) self.cuiFields.ft = nil end

-- saisies en cours validees tout de suite, a la ligne d avant ; vrai si
-- un champ avait le focus
local function blurFields(f, name)
    local any = false
    for _, k in ipairs(K.PCT_KEYS) do
        local e = f[k].edit
        if e:HasFocus() then
            e:ClearFocus()
            any = true
        end
    end
    if f.uc:HasFocus() then
        f.uc:ClearFocus()
        any = true
    end
    if name and name:HasFocus() then
        name:ClearFocus()
        any = true
    end
    return any
end

local function refreshFields(f, on)
    f.on = on and true or false
    for _, k in ipairs(K.PCT_KEYS) do f[k]:SetEnabled(f.on) end
    local uc = f.uc
    if not uc:HasFocus() then
        local v = fieldGet(f, "undercut")
        uc:SetValue(v and plain(exact(v)) or "")
    end
    uc:SetEnabled(f.on)
    uc:SetAlpha(f.on and 1 or 0.5)
    f.base:Refresh()
    f.base:SetEnabled(f.on)
    f.base:SetAlpha(f.on and 1 or 0.5)
end

-- sous-cote tapee (12po 50pa, 1pa, 1pc ; un nombre seul : or) ; Echap
-- annule ; texte inchange depuis la prise du focus : rien n est ecrit ;
-- ecrite dans la table notee a la prise du focus (fieldFocus)
local function ucCommit(self)
    local f = self.cuiFields
    local shown = self.cuiShown
    self.cuiShown = nil
    if self.cuiCancel then
        self.cuiCancel = false
    elseif f.on or f.ft then
        local txt = self:GetText() or ""
        local c = txt ~= shown and AH.ParseMoney(txt)
        if c and c >= 0 then fieldSet(f, "undercut", c) end
    end
    f.ft = nil
    refreshFields(f, f.on)
end

local function editCancel(self)
    self.cuiCancel = true
    self:ClearFocus()
end

local function ucEnter(self)
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(L.SELL_UNDERCUT)
    t:AddLine(L.SCFG_UC_TIP, K.GRAY[1], K.GRAY[2], K.GRAY[3], true)
    t:Show()
end

local function pctFmt(v) return pctText(v) end

-- rangee : plancher, normal, plafond (compteurs), sous-cote (champ), base
-- (liste) ; y : haut des libelles
local function buildFields(parent, y, values, target)
    local f = { values = values, target = target, on = true }
    local x = 0
    for _, k in ipairs(K.PCT_KEYS) do
        local lim = K.LIMITS[k]
        fieldLabel(parent, L[K.PCT_TITLE[k]], x, y, 96)
        local st = AH.Stepper(parent, 96, function() return fieldGet(f, k) end, function(v) fieldSet(f, k, v) end,
            lim[1], lim[2], lim[3], pctFmt)
        st:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 13)
        st.edit.cuiFields = f
        st.edit:HookScript("OnEditFocusGained", fieldFocus)
        st.edit:HookScript("OnEditFocusLost", fieldUnfocus)
        f[k] = st
        x = x + 106
    end
    fieldLabel(parent, L.SELL_UNDERCUT, x, y, 84)
    local uc = AH.Field(parent, 84, L.SCFG_UC_HINT)
    uc:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 13)
    uc.cuiFields = f
    uc:SetScript("OnEscapePressed", editCancel)
    uc:HookScript("OnEditFocusGained", fieldFocus)
    uc:HookScript("OnEditFocusLost", ucCommit)
    uc:HookScript("OnEnter", ucEnter)
    uc:HookScript("OnLeave", hideTip)
    f.uc = uc
    x = x + 94
    fieldLabel(parent, L.SELL_BASE, x, y, 130)
    f.base = ns.UI.Select(parent, 130, baseOptions, function() return fieldGet(f, "base") end,
        function(v) fieldSet(f, "base", v) end)
    f.base:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 12)
    return f
end

function COL.pctCol(k) return function(r) return pctText(r.vals[k]) end end
function COL.valKey(k) return function(r) return r.vals[k] end end
function COL.colUc(r) return exact(r.vals.undercut) end
function COL.colBase(r) return keyText(K.BASE_TEXT, r.vals.base) end

-- colonnes plancher, normal, plafond, sous-cote
local function valueCols(cols, pw)
    for _, k in ipairs(K.PCT_KEYS) do
        cols[#cols + 1] = { key = k, title = L[K.PCT_TITLE[k]], width = pw, align = "RIGHT", text = COL.pctCol(k), sortKey = COL.valKey(k) }
    end
    cols[#cols + 1] = { key = "undercut", title = L.SELL_UNDERCUT, width = 62, align = "RIGHT", text = COL.colUc,
                        sortKey = COL.valKey("undercut") }
    return cols
end

local function newView(page)
    local v = CreateFrame("Frame", nil, page)
    v:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -K.TOP)
    v:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    v:Hide()
    return v
end

-- tableau sous la barre de filtres, bandeau de detail en bas
local function placeTable(v, def)
    def.rowH = def.rowH or AH.ROW_H or 24     -- ligne commune des tableaux
    v.table = AH.Table(v, def)
    v.table:SetPoint("TOPLEFT", v, "TOPLEFT", 0, -32)
    v.table:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, K.DETAIL_H + 8)
    v.detail = AH.Detail(v, K.DETAIL_H)
    v.detail:SetPoint("BOTTOMLEFT", v, "BOTTOMLEFT", 0, 0)
    v.detail:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, 0)
end

---------------------------------------------------------------------------
-- Page : groupes (1re ligne : reglages par defaut)
---------------------------------------------------------------------------

local function groupRows()
    local s = sellDB()
    local out = {}
    if not s then return out end
    local counts = {}
    for _, gid in pairs(s.member) do counts[gid] = (counts[gid] or 0) + 1 end
    out[1] = { kind = "default", key = "default", vals = s, name = L.SCFG_DEFAULT }
    for _, g in ipairs(s.groups) do
        local vals = {}
        for _, k in ipairs(K.KEYS) do
            if g[k] ~= nil then vals[k] = g[k] else vals[k] = s[k] end
        end
        out[#out + 1] = { kind = "group", key = g.id, g = g, vals = vals, name = g.name or "?", count = counts[g.id] or 0 }
    end
    return out
end

function COL.rowKey(r) return r.key end

function COL.colName(r)
    if r.kind == "default" then return r.name, C.gold[1], C.gold[2], C.gold[3] end
    return r.name
end
function COL.colNameKey(r) return r.name end
function COL.colClass(r)
    if r.kind == "default" then return L.SCFG_DEFAULT_CLASS, K.GRAY[1], K.GRAY[2], K.GRAY[3] end
    local n = className(r.g)
    if n then return n end
    return L.GRP_CLASS_NONE, K.GRAY[1], K.GRAY[2], K.GRAY[3]
end
function COL.colClassKey(r) return className(r.g) or "" end
function COL.colCount(r) if r.kind == "group" then return tostring(r.count) end end
function COL.colCountKey(r) return r.count end

-- la ligne des reglages par defaut reste en tete, quels que soient la
-- colonne et le sens du tri : un nombre passe avant les textes (dans les
-- deux sens, voir AH.Table), -inf en tete du tri croissant, +inf du
-- decroissant (sens deja pose quand les cles sont lues)
function COL.pinDefault(fn)
    return function(r)
        if r.kind == "default" then
            local t = P.gv and P.gv.table
            local desc = false
            if t then desc = select(2, t:GetSort()) end
            return desc and math.huge or -math.huge
        end
        return fn(r)
    end
end

local function groupCols()
    local cols = {
        { key = "name", title = L.SCFG_COL_NAME, width = 0, min = 90, text = COL.colName, sortKey = COL.colNameKey },
        { key = "class", title = L.GRP_CLASS, width = 0, min = 90, text = COL.colClass, sortKey = COL.colClassKey },
        { key = "count", title = L.SCFG_COL_COUNT, width = 44, align = "RIGHT", text = COL.colCount, sortKey = COL.colCountKey,
          headTip = L.SCFG_COL_COUNT_TIP },
    }
    valueCols(cols, 52)
    cols[#cols + 1] = { key = "base", title = L.SELL_BASE, width = 80, text = COL.colBase, sortKey = COL.colBase }
    for _, c in ipairs(cols) do
        if c.sortKey then c.sortKey = COL.pinDefault(c.sortKey) end
    end
    return cols
end

-- valeurs montrees et table modifiee par le bandeau des groupes
local function groupValues()
    local r = P.gsel
    if not r then return nil end
    if r.kind == "default" then return sellDB() end
    return r.vals
end

local function groupTarget()
    local r = P.gsel
    if not r then return nil end
    if r.kind == "default" then return sellDB() end
    return r.g
end

-- groupe dont le nom est en cours de saisie (note a la prise du focus :
-- la validation renomme celui-la, meme si la ligne choisie a change)
local function nameFocus(self)
    local r = P.gsel
    self.cuiG = (r and r.kind == "group") and r.g or nil
end

local function renameCommit(self)
    local g = self.cuiG
    self.cuiG = nil
    if self.cuiCancel then
        self.cuiCancel = false
    else
        local t = (self:GetText() or ""):match("^%s*(.-)%s*$")
        if g and t ~= "" and t ~= g.name then
            g.name = t
            changed()
        end
    end
    -- le champ montre le nom du groupe choisi (vide, inchange, Echap : il revient)
    local r = P.gsel
    if r and r.g then self:SetValue(r.g.name or "") end
end

local function classGet()
    local r = P.gsel
    return (r and r.g) and classKey(r.g) or "none"
end

local function classSet(v)
    local r = P.gsel
    if not (r and r.kind == "group") then return end
    local g = r.g
    if v == "none" then
        g.class, g.sub = nil, nil
    else
        local c, sb = tostring(v):match("^(%d+):(%d*)$")
        g.class, g.sub = tonumber(c), tonumber(sb)
    end
    changed()
end

local function checkSet(key, v)
    local s = sellDB()
    if s then s[key] = v and true or false end
    changed()
end

local function checkEnter(self)
    if not self.cuiTip then return end
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(self.cuiTip, 1, 0.6, 0.3, true)
    t:Show()
end

-- bandeau des groupes : nom et categorie (groupe) ou trois cases (defauts),
-- puis la rangee des reglages
local function buildGroupEditor(d)
    local ed = CreateFrame("Frame", nil, d.body)
    ed:SetAllPoints(d.body)
    ed.nameL = fieldLabel(ed, L.GRP_NAME, 0, 0, 180)
    ed.name = AH.Field(ed, 180, L.SCFG_NAME_HINT)
    ed.name:SetPoint("TOPLEFT", ed, "TOPLEFT", 0, -13)
    ed.name:SetScript("OnEscapePressed", editCancel)
    ed.name:HookScript("OnEditFocusGained", nameFocus)
    ed.name:HookScript("OnEditFocusLost", renameCommit)
    ed.classL = fieldLabel(ed, L.GRP_CLASS, 192, 0, 240)
    ed.class = ns.UI.Select(ed, 240, classOptions, classGet, classSet)
    ed.class:SetPoint("TOPLEFT", ed, "TOPLEFT", 192, -12)
    ed.checks = {}
    for i, def in ipairs(K.CHECKS) do
        local key = def.key
        local c = ns.UI.Check(ed, L[def.text], function(v) checkSet(key, v) end)
        c:SetPoint("TOPLEFT", ed, "TOPLEFT", (i - 1) * 194, -4)
        -- libelle borne a sa colonne (deux lignes au plus)
        if c.label then
            c.label:SetPoint("RIGHT", c, "RIGHT", 166, 0)
            c.label:SetJustifyH("LEFT")
            pcall(c.label.SetMaxLines, c.label, 2)
        end
        c.cuiKey = key
        if def.tip then
            c.cuiTip = L[def.tip]
            c:HookScript("OnEnter", checkEnter)
            c:HookScript("OnLeave", hideTip)
        end
        ed.checks[i] = c
    end
    ed.fields = buildFields(ed, -40, groupValues, groupTarget)
    return ed
end

local function fillGroupEditor(row)
    local ed = P.gv.ed
    local isGroup = row.kind == "group"
    ed.nameL:SetShown(isGroup)
    ed.name:SetShown(isGroup)
    ed.classL:SetShown(isGroup)
    ed.class:SetShown(isGroup)
    local s = sellDB()
    for _, c in ipairs(ed.checks) do
        c:SetShown(not isGroup)
        c:SetChecked(s and s[c.cuiKey] and true or false)
    end
    if isGroup then
        if not ed.name:HasFocus() then ed.name:SetValue(row.g.name or "") end
        ed.class:Refresh()
    end
    refreshFields(ed.fields, true)
end

local fillGroupDetail

local function newGroupClick()
    local g = AH.SellNewGroup()
    if not g then return end
    P.pendingGroup = g.id
    changed()
    local name = P.gv and P.gv.ed and P.gv.ed.name
    if name and P.gsel and P.gsel.key == g.id then
        name:SetFocus()
        name:HighlightText()
    end
end

-- bouton desarme apres 3 s : son texte revient
local function disarm()
    if not P.armed or GetTime() - (P.armedAt or 0) < 3 then return end
    P.armed = nil
    if P.gsel and P.gv and P.gv:IsShown() then fillGroupDetail(P.gsel) end
end

-- supprimer : un premier clic arme le bouton (« Sur ? » 3 s), le second supprime
local function deleteClick()
    local r = P.gsel
    if not (r and r.kind == "group") then return end
    if P.armed == r.key and GetTime() - (P.armedAt or 0) < 3 then
        P.armed = nil
        AH.SellDeleteGroup(r.key)
        P.gsel, P.pendingGroup = nil, "default"
        changed()
        return
    end
    P.armed, P.armedAt = r.key, GetTime()
    fillGroupDetail(r)
    if C_Timer and C_Timer.After then C_Timer.After(3.05, disarm) end
end

local function seeItems()
    local r = P.gsel
    if not (r and r.kind == "group") then return end
    P.filter, P.search, P.syncSearch = r.key, "", true
    AH.ShowFull(true, "sellcfg", "items")
end

fillGroupDetail = function(row)
    local v = P.gv
    local d = v.detail
    -- autre ligne : la saisie en cours va d abord a celle d avant ; sa
    -- validation redessine le tableau (onSelect pas rappele pendant son
    -- propre appel) : la ligne choisie est relue
    if P.gsel and (not row or row.key ~= P.gsel.key) and blurFields(v.ed.fields, v.ed.name) then
        row = (v.table:GetSelected())
    end
    P.gsel = row
    if not row then
        d:SetEmpty(L.SCFG_G_EMPTY)
        return
    end
    d:SetLines(nil)
    if row.kind == "default" then
        d:SetItem(nil, L.SCFG_DEFAULT, L.SCFG_DEFAULT_SUB, K.ICON_DEFAULT)
        d:SetButtons({ { text = L.SCFG_NEW, onClick = newGroupClick, tip = L.SCFG_NEW_TIP } })
    else
        local sub = string.format(L.GRP_COUNT, row.count) .. " · " .. (className(row.g) or L.GRP_CLASS_NONE)
        d:SetItem(nil, row.name, sub, K.ICON_GROUP)
        local armed = P.armed == row.key and GetTime() - (P.armedAt or 0) < 3
        d:SetButtons({
            { text = L.SCFG_SEE_ITEMS, onClick = seeItems },
            { text = L.SCFG_NEW, onClick = newGroupClick, tip = L.SCFG_NEW_TIP },
            { text = armed and L.AH_SURE or L.SCFG_DELETE, onClick = deleteClick, tip = L.SCFG_DELETE_TIP },
        })
    end
    fillGroupEditor(row)
end

local function buildGroupsView(page)
    local v = newView(page)
    P.gv = v
    local new = ns.UI.Button(v, L.SCFG_NEW, 130, newGroupClick)
    new:SetPoint("TOPLEFT", v, "TOPLEFT", 0, -2)
    local note = AH.Label(v, L.SCFG_G_NOTE)
    note:SetPoint("TOPLEFT", new, "TOPRIGHT", 10, 1)
    note:SetPoint("TOPRIGHT", v, "TOPRIGHT", 0, -1)
    note:SetWordWrap(true)
    pcall(note.SetMaxLines, note, 2)
    placeTable(v, { cols = groupCols(), key = COL.rowKey, store = sortStore("groups"),
                    onSelect = function(row) fillGroupDetail(row) end })
    v.ed = buildGroupEditor(v.detail)
end

local function refreshGroups()
    local v = P.gv
    if not v then return end
    v.table:SetData(groupRows())
    local pend = P.pendingGroup
    if pend then
        P.pendingGroup = nil
        v.table:Select(pend)
    end
    if not v.table:GetSelected() then fillGroupDetail(nil) end
end

---------------------------------------------------------------------------
-- Page : objets
---------------------------------------------------------------------------

local function itemRow(s, id, posted)
    local vals, src, g = settingsOf(id)
    local how
    if src == "group" then
        how = (s.member[id] and groupById(s, s.member[id])) and "member" or "class"
    end
    local v = ns.AHValues and ns.AHValues(id)
    return { id = id, vals = vals, src = src, g = g, how = how, mode = modeOf(id), posted = posted,
             name = AH.ItemLabel(id), market = v and v.market }
end

local function passFilter(r, f, q)
    if f == "own" then
        if r.mode ~= "own" then return false end
    elseif f == "member" then
        if r.mode == "own" or r.mode == "auto" then return false end
    elseif f == "auto" then
        if r.mode ~= "auto" then return false end
    elseif f == "posted" then
        if not r.posted then return false end
    elseif f ~= "all" then
        if not (r.g and r.g.id == f) then return false end
    end
    if q ~= "" and not r.name:lower():find(q, 1, true) then return false end
    return true
end

-- objets de la page : reglages propres, groupe choisi, ajoutes ici, pose
-- dans Vendre ; renvoie les lignes filtrees et le nombre avant filtre
local function itemRows()
    local s = sellDB()
    local out, all = {}, 0
    if not s then return out, 0 end
    local it = sellItem()
    local posted = it and it.id
    local q = (P.search or ""):lower():match("^%s*(.-)%s*$")
    local ids, seen = {}, {}
    for id in pairs(s.items) do ids[#ids + 1] = id end
    for id in pairs(s.member) do ids[#ids + 1] = id end
    for id in pairs(P.extra) do ids[#ids + 1] = id end
    if posted then ids[#ids + 1] = posted end
    for _, id in ipairs(ids) do
        id = tonumber(id)
        if id and not seen[id] then
            seen[id] = true
            all = all + 1
            local r = itemRow(s, id, id == posted)
            if passFilter(r, P.filter or "all", q) then out[#out + 1] = r end
        end
    end
    return out, all
end

-- objets qui ont des reglages a eux ou un groupe choisi
local function configuredCount()
    local s = sellDB()
    if not s then return 0 end
    local n, seen = 0, {}
    for id in pairs(s.items) do
        if not seen[id] then seen[id], n = true, n + 1 end
    end
    for id in pairs(s.member) do
        if not seen[id] then seen[id], n = true, n + 1 end
    end
    return n
end

function COL.itemKey(r) return r.id end
function COL.itemId(r) return r.id end
function COL.colItem(r)
    local t = AH.QualityHex(r.id) .. r.name .. "|r"
    if r.posted then t = t .. " |cff9d9d9d· " .. L.SCFG_POSTED .. "|r" end
    return t
end
function COL.colItemKey(r) return r.name end
function COL.colMode(r)
    if r.src == "own" then return L.SCFG_M_OWN, C.gold[1], C.gold[2], C.gold[3] end
    if r.src == "group" then
        if r.how == "member" then return L.GRP_PREFIX .. (r.g.name or "?") end
        return string.format(L.SCFG_M_CLASS, r.g.name or "?"), K.GRAY[1], K.GRAY[2], K.GRAY[3]
    end
    return L.SCFG_M_DEFAULT, K.GRAY[1], K.GRAY[2], K.GRAY[3]
end
function COL.colModeKey(r) return (COL.colMode(r)) end
function COL.colMarket(r) if r.market then return AH.Money(r.market) end end
function COL.colMarketKey(r) return r.market end

local function itemCols()
    local cols = {
        { key = "item", title = L.SELL_ITEM, width = 0, min = 130, flex = 2, item = COL.itemId, text = COL.colItem, sortKey = COL.colItemKey },
        { key = "mode", title = L.SCFG_COL_MODE, width = 0, min = 80, text = COL.colMode, sortKey = COL.colModeKey },
    }
    valueCols(cols, 52)
    cols[#cols + 1] = { key = "market", title = L.AH_SRC_MARKET, width = 76, align = "RIGHT", text = COL.colMarket, sortKey = COL.colMarketKey }
    return cols
end

local function itemValues()
    local r = P.isel
    return r and settingsOf(r.id) or nil
end

local function itemTarget()
    local r = P.isel
    return r and editTarget(r.id) or nil
end

local function itemModeOptions() return modeOptions(P.isel and P.isel.id) end
local function itemModeGet() return modeOf(P.isel and P.isel.id) end

-- nouveau choix de reglages pour l objet choisi : il reste dans la liste
-- (P.extra, le temps de la session : remis en automatique, il n a plus
-- de reglages ni de groupe a lui) et le filtre est retire s il le cachait
local function itemModeSet(v)
    local r = P.isel
    if not r then return end
    P.extra[r.id] = true
    AH.SellSetMode(r.id, v)
    local s = sellDB()
    if s and not passFilter(itemRow(s, r.id, r.posted), P.filter or "all", "") then P.filter = "all" end
    changed()
end

-- recherche a l HV : fil d achat (retour a cette page), sinon recherche simple
local function startFeed(id)
    if not id then return end
    if AH.StartFeed then
        AH.StartFeed({ id = id, label = L.SCFG_TITLE, source = "sellcfg", page = "sellcfg", sub = "items" })
    elseif AH.Search then
        AH.Search(id)
    end
end

local function searchSel()
    local r = P.isel
    if r then startFeed(r.id) end
end

-- clic droit ou Maj-clic : chercher dans l HV (meme geste que les autres
-- tableaux de l HV)
local function itemClick(row, button)
    if not row then return end
    if button == "RightButton" or (IsShiftKeyDown and IsShiftKeyDown()) then startFeed(row.id) end
end

-- « Revenir a l automatique » : l objet reste choisi dans la liste
local function resetSel() itemModeSet("auto") end

local function seeGroup()
    local r = P.isel
    if not (r and r.g) then return end
    P.pendingGroup = r.g.id
    AH.ShowFull(true, "sellcfg", "groups")
end

local function seeDefaults()
    P.pendingGroup = "default"
    AH.ShowFull(true, "sellcfg", "groups")
end

local function buildItemEditor(d)
    local ed = CreateFrame("Frame", nil, d.body)
    ed:SetAllPoints(d.body)
    fieldLabel(ed, L.SELL_GROUP, 0, 0, 220)
    ed.mode = ns.UI.Select(ed, 220, itemModeOptions, itemModeGet, itemModeSet)
    ed.mode:SetPoint("TOPLEFT", ed, "TOPLEFT", 0, -12)
    ed.target = AH.Label(ed, "")
    ed.target:SetPoint("TOPLEFT", ed, "TOPLEFT", 234, -4)
    ed.target:SetPoint("TOPRIGHT", ed, "TOPRIGHT", 0, -4)
    ed.target:SetWordWrap(true)
    pcall(ed.target.SetMaxLines, ed.target, 3)
    ed.fields = buildFields(ed, -40, itemValues, itemTarget)
    return ed
end

local function fillItemEditor(row)
    local ed = P.iv.ed
    ed.mode:Refresh()
    local t
    if row.src == "own" then
        t = L.GRP_T_OWN
    elseif row.src == "group" then
        t = string.format(row.how == "class" and L.GRP_T_CLASS or L.GRP_T_GROUP, row.g.name or "?")
    else
        t = L.SCFG_T_DEFAULT
    end
    ed.target:SetText(t)
    refreshFields(ed.fields, row.src ~= "default")
end

local function fillItemDetail(row)
    local v = P.iv
    local d = v.detail
    -- autre ligne : la saisie en cours va d abord a l objet d avant (voir
    -- fillGroupDetail), puis la ligne choisie est relue
    if P.isel and (not row or row.id ~= P.isel.id) and blurFields(v.ed.fields) then
        row = (v.table:GetSelected())
    end
    P.isel = row
    if not row then
        d:SetEmpty(L.SCFG_I_EMPTY)
        return
    end
    local sub = (COL.colMode(row))
    if row.posted then sub = sub .. " · " .. L.SCFG_POSTED end
    d:SetItem(row.id, nil, sub)
    d:SetLines(nil)
    local b = { { text = L.SCFG_SEARCH, onClick = searchSel, tip = L.SCFG_SEARCH_TIP } }
    if row.src == "group" then b[#b + 1] = { text = L.SCFG_SEE_GROUP, onClick = seeGroup } end
    if row.src == "default" then b[#b + 1] = { text = L.SCFG_SEE_DEFAULTS, onClick = seeDefaults } end
    if row.mode ~= "auto" then b[#b + 1] = { text = L.SCFG_RESET, onClick = resetSel, tip = L.SCFG_RESET_TIP } end
    d:SetButtons(b)
    fillItemEditor(row)
end

local function filterOptions()
    local s = sellDB()
    local out = { { value = "all", text = L.SCFG_F_ALL }, { value = "own", text = L.SCFG_F_OWN },
                  { value = "member", text = L.SCFG_F_MEMBER }, { value = "auto", text = L.SCFG_F_AUTO },
                  { value = "posted", text = L.SCFG_F_POSTED } }
    for _, g in ipairs(s and s.groups or {}) do out[#out + 1] = { value = g.id, text = L.GRP_PREFIX .. (g.name or "?") } end
    return out
end

local function validFilter(f)
    if f == "all" or f == "own" or f == "member" or f == "auto" or f == "posted" then return f end
    local s = sellDB()
    if s and groupById(s, f) then return f end
    return "all"
end

local function refreshItems()
    local v = P.iv
    if not v then return end
    local pend = P.pending
    if pend then
        P.pending = nil
        P.extra[pend] = true
        P.filter, P.search, P.syncSearch = "all", "", true
    end
    P.filter = validFilter(P.filter)
    if P.syncSearch then
        P.syncSearch = false
        v.search:SetValue(P.search or "")
    end
    v.filter:Refresh()
    local rows, all = itemRows()
    P.allItems = all
    v.table:SetData(rows)
    if pend then v.table:Select(pend) end
end

-- liste vide : rien de regle, ou filtre ; filtre sur un groupe qui suit
-- une categorie : ses objets le suivent sans etre listes (seuls les objets
-- regles, ajoutes ici ou poses dans Vendre le sont)
local function itemsEmpty()
    local s = sellDB()
    local g = s and P.filter and groupById(s, P.filter)
    if g and g.class and not (P.search or ""):match("%S") then return string.format(L.SCFG_EMPTY_CLASS, className(g) or "?") end
    if (P.allItems or 0) == 0 then return L.SCFG_EMPTY_ITEMS end
    return L.SCFG_EMPTY_FILTER
end

local function searchChanged(text, user)
    if not user then return end
    P.search = text or ""
    refreshItems()
end

local function filterGet() return P.filter or "all" end
local function filterSet(v)
    P.filter = v
    refreshItems()
end

-- objet tape (lien, numero, nom deja vu) : Achats.lua s il est la
local function resolveItem(text)
    if AH.ShopResolve then
        local id = AH.ShopResolve(text)
        if id then return id end
    end
    text = AH.str(text)
    if not text then return nil end
    local id = tonumber(text:match("item:(%d+)") or text:match("^%s*(%d+)%s*$"))
    if id then return id end
    local name = text:match("^%s*%[?(.-)%]?%s*$")
    local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if name and name ~= "" and info then
        local ok, iid = pcall(info, name)
        if ok and num(iid) then return iid end
    end
end

local function addItem(id)
    P.pending = id
    refreshItems()
end

local function addFromText(text)
    local t = AH.str(text)
    if not t or t:match("^%s*$") then return end   -- Entree dans le champ vide : rien
    local id = resolveItem(t)
    if not id then
        if ns.Say then ns.Say(L.SCFG_NOT_FOUND) end
        return
    end
    P.iv.add:SetValue("")
    addItem(id)
end

local function addFromCursor()
    local kind, id = call(GetCursorInfo)
    if kind == "item" and num(id) then
        call(ClearCursor)
        addItem(id)
        return true
    end
end

local function addEnter(self)
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(L.SCFG_ADD_TIP, 1, 1, 1, true)
    t:Show()
end

local function buildItemsView(page)
    local v = newView(page)
    P.iv = v
    local fw = AH.FILTER_W or 150
    v.search = (AH.SearchField or AH.Field)(v, fw, L.SCFG_SEARCH_HINT, searchChanged)
    v.search:SetPoint("TOPLEFT", v, "TOPLEFT", 0, -3)
    v.filter = ns.UI.Select(v, 170, filterOptions, filterGet, filterSet)
    v.filter:SetPoint("TOPLEFT", v, "TOPLEFT", fw + 8, -2)
    v.add = AH.Field(v, 210, L.SCFG_ADD_HINT, nil, addFromText)
    v.add:SetPoint("TOPRIGHT", v, "TOPRIGHT", 0, -3)
    v.add:SetScript("OnReceiveDrag", addFromCursor)
    v.add:HookScript("OnMouseDown", addFromCursor)
    v.add:HookScript("OnEnter", addEnter)
    v.add:HookScript("OnLeave", hideTip)
    placeTable(v, { cols = itemCols(), key = COL.itemKey, store = sortStore("items"), sort = { col = "item", desc = false },
                    onSelect = fillItemDetail, onClick = itemClick, empty = itemsEmpty, foot = L.SCFG_FOOT_ITEMS })
    v.ed = buildItemEditor(v.detail)
end

---------------------------------------------------------------------------
-- Page : coque
---------------------------------------------------------------------------

local function buildPage(page)
    P.page = page
    local title = AH.Text(page, "GameFontNormalLarge", "LEFT")
    if ns.UI and ns.UI.HeadFont then ns.UI.HeadFont(title, AH.TITLE_SIZE or 16) end
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -2)
    title:SetPoint("TOPRIGHT", page, "TOPRIGHT", -270, -2)
    setColor(title, C.gold)
    title:SetText(L.SCFG_TITLE)
    local desc = AH.Label(page, L.SCFG_DESC)
    desc:SetJustifyH("RIGHT")
    desc:SetPoint("TOPLEFT", page, "TOPRIGHT", -270, -6)
    desc:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -6)
    buildGroupsView(page)
    buildItemsView(page)
end

local function showPage(page, sub)
    P.sub = sub == "items" and "items" or "groups"
    P.armed = nil
    P.gv:SetShown(P.sub == "groups")
    P.iv:SetShown(P.sub == "items")
    if P.sub == "items" then P.syncSearch = true end
end

local function refreshPage()
    if not P.page then return end
    if P.sub == "items" then refreshItems() else refreshGroups() end
end

local function pageSubs()
    local s = sellDB()
    local ng = s and #s.groups or 0
    local ni = configuredCount()
    return { { key = "groups", label = L.SCFG_SUB_GROUPS, badge = ng > 0 and tostring(ng) or nil },
             { key = "items", label = L.SCFG_SUB_ITEMS, badge = ni > 0 and tostring(ni) or nil } }
end

if AH.AddPage then
    AH.AddPage({
        key = "sellcfg", order = 70,
        label = function() return L.SCFG_TITLE end,
        subs = pageSubs,
        build = buildPage,
        show = showPage,
        refresh = refreshPage,
        hide = function() P.armed = nil end,
    })
end

---------------------------------------------------------------------------
-- Reglages par defaut (panneau /corp hv)
---------------------------------------------------------------------------

-- liste « Sous-cote » du menu : quatre choix ; une autre valeur (tapee
-- dans la page « Reglages de vente ») est montree en clair (2pa 5pc), pas
-- en cuivre brut. Refresh du bouton remplace (les refreshers du menu
-- l appellent par sel:Refresh())
local function ucCycle(form, get, set)
    local names = { [1] = L.SELL_UC_1C, [100] = L.SELL_UC_1S, [1000] = L.SELL_UC_10S, [10000] = L.SELL_UC_1G }
    local sel = form:Cycle(L.SELL_OPT_UNDERCUT, { 1, 100, 1000, 10000 }, names, get, set)
    if type(sel) == "table" and type(sel.Refresh) == "function" then
        local base = sel.Refresh
        sel.Refresh = function(self)
            local v = num(get())
            if v and not names[v] then
                self:SetText(plain(exact(v)))
            else
                base(self)
            end
        end
    end
    return sel
end

ns.AHPanelHooks = ns.AHPanelHooks or {}
table.insert(ns.AHPanelHooks, function(panel, form)
    local function S() return sellDB() or DEFAULTS end
    form:Header(L.SELL_SEC_DEFAULTS)
    form:Columns(3)
    form:Number(L.SELL_OPT_FLOOR, function() return S().floor end, function(v) S().floor = v end, 10, 300, 5)
    form:Number(L.SELL_OPT_NORMAL, function() return S().normal end, function(v) S().normal = v end, 50, 500, 5)
    form:Number(L.SELL_OPT_CEIL, function() return S().ceil end, function(v) S().ceil = v end, 100, 1000, 10)
    form:EndColumns()
    form:Columns(2)
    ucCycle(form, function() return S().undercut end, function(v) S().undercut = v end)
    form:Cycle(L.SELL_OPT_BASE, { "market", "hist", "min" }, { market = L.AH_SRC_MARKET, hist = L.AH_SRC_HIST, min = L.AH_SRC_MIN },
        function() return S().base end, function(v) S().base = v end)
    form:EndColumns()
    form:Columns(2)
    form:Check(L.SELL_OPT_CRAFT, function() return S().craftFloor end, function(v) S().craftFloor = v end)
    form:Check(L.SELL_OPT_VENDOR, function() return S().vendorFloor end, function(v) S().vendorFloor = v end)
    form:EndColumns()
    form:Check(L.SELL_OPT_APPLY, function() return S().apply end, function(v) S().apply = v end)
end)

---------------------------------------------------------------------------
-- Groupes de vente (panneau /corp hv) : choisir, creer, nommer, supprimer ;
-- categorie suivie (classe d objet, sous-classe facultative) ; leurs
-- pourcentages, sous-cote et base. Un objet rejoint un groupe depuis le
-- compagnon de la vente ou la page « Reglages de vente ».
---------------------------------------------------------------------------

table.insert(ns.AHPanelHooks, function(panel, form)
    local cur          -- id du groupe affiche
    local function G()
        local s = sellDB()
        if not s then return nil end
        local g = cur and groupById(s, cur)
        if not g then
            g = s.groups[1]
            cur = g and g.id
        end
        return g
    end
    local function V(k) local g = G() return (g and g[k]) or (sellDB() or DEFAULTS)[k] end
    local function W(k, v) local g = G() if g then g[k] = v end end
    form:Header(L.GRP_SEC)
    if form.Note then
        form:Note(L.SCFG_GRP_HINT)
    else
        local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        hint:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, form.y)
        hint:SetWidth(form.width - 16)
        hint:SetJustifyH("LEFT")
        hint:SetText(L.SCFG_GRP_HINT)
        form.y = form.y - 40
    end
    local sel = form:Select(nil, function()
        local out = {}
        for _, g in ipairs((sellDB() or {}).groups or {}) do out[#out + 1] = { value = g.id, text = g.name } end
        if #out == 0 then out[1] = { value = "", text = L.GRP_NONE } end
        return out
    end, function() local g = G() return g and g.id or "" end, function(v) if v ~= "" then cur = v end end, 200)
    local new = ns.UI.Button(panel, L.SCFG_NEW, 110, function()
        local g = AH.SellNewGroup()
        if g then cur = g.id end
        form.Changed()
    end)
    new:SetPoint("LEFT", sel, "RIGHT", 6, 0)
    local del = ns.UI.Button(panel, L.SCFG_DELETE, 80, function(self)
        local g = G()
        if not g then return end
        if not self.armed then
            self.armed = true
            self:SetText(L.AH_SURE)
            C_Timer.After(3, function() if self.armed then self.armed = nil self:SetText(L.SCFG_DELETE) end end)
            return
        end
        self.armed = nil
        self:SetText(L.SCFG_DELETE)
        AH.SellDeleteGroup(g.id)
        cur = nil
        form.Changed()
    end)
    del:SetPoint("LEFT", new, "RIGHT", 4, 0)
    -- nom du groupe
    local nameLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, form.y)
    nameLabel:SetText(L.GRP_NAME)
    local name = ns.UI.EditBox(panel, 200, 20)
    name:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, form.y - 16)
    local function rename(self)
        local g = G()
        local t = strtrim(self:GetText() or "")
        if g and t ~= "" then g.name = t end
        form:Refresh()
    end
    name:SetScript("OnEnterPressed", function(self) rename(self) self:ClearFocus() end)
    name:HookScript("OnEditFocusLost", rename)
    local count = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    count:SetPoint("LEFT", name, "RIGHT", 8, 0)
    form.y = form.y - 44
    table.insert(form.refreshers, function()
        local g = G()
        if not name:HasFocus() then name:SetText(g and g.name or "") end
        name:SetEnabled(g ~= nil)
        del:SetEnabled(g ~= nil)
        count:SetText(g and string.format(L.GRP_COUNT, AH.SellGroupCount(g.id)) or "")
    end)
    form:Select(L.GRP_CLASS, classOptions, function() return classKey(G()) end, function(v)
        local g = G()
        if not g then return end
        if v == "none" then
            g.class, g.sub = nil, nil
        else
            local c, s = v:match("^(%d+):(%d*)$")
            g.class, g.sub = tonumber(c), tonumber(s)
        end
    end, 260)
    form:Columns(3)
    form:Number(L.SELL_OPT_FLOOR, function() return V("floor") end, function(v) W("floor", v) end, 10, 300, 5)
    form:Number(L.SELL_OPT_NORMAL, function() return V("normal") end, function(v) W("normal", v) end, 50, 500, 5)
    form:Number(L.SELL_OPT_CEIL, function() return V("ceil") end, function(v) W("ceil", v) end, 100, 1000, 10)
    form:EndColumns()
    form:Columns(2)
    ucCycle(form, function() return V("undercut") end, function(v) W("undercut", v) end)
    form:Cycle(L.SELL_OPT_BASE, { "market", "hist", "min" }, { market = L.AH_SRC_MARKET, hist = L.AH_SRC_HIST, min = L.AH_SRC_MIN },
        function() return V("base") end, function(v) W("base", v) end)
    form:EndColumns()
end)

-- bancs hors jeu
AH._sell = { ui = ui, page = P, exact = exact, owned = owned }
