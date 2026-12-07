--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : page « Listes d achats » de la vue plein
    format (cle shop, ordre 20)

    Listes d objets a acheter, chacune avec un prix maximum par objet (un
    montant, ou un pourcentage de la valeur marche) et une quantite
    facultative. Une liste speciale, "Courses des metiers", reprend les
    manques de la file des metiers (module Metiers) avec leur quantite
    (lecture seule).
      - menu : une sous-entree par liste (son nombre d objets a droite),
        plus les courses des metiers si le module Metiers est la ; 8 au
        plus (MAX_SUBS : le menu ne defile pas et la case d argent est en
        bas) : celles qu on peut demander par AH.ShowFull(true, "shop",
        cle) (Plein ramene une sous-entree absente a la premiere : liste
        montree, s.sel, liste du fil d achat en cours, liste du premier
        objet sous ton max), puis les premieres ; badge vert de la page :
        objets de toutes les listes sous ton max ;
      - en haut : titre « Listes d achats · <liste> », resume a droite ;
        s il y a plus de listes que de place dans le menu, lien « Toutes
        les listes (N) > » a droite (menu deroulant de toutes les listes,
        comme l ancienne liste deroulante) ;
      - barre de la liste : son nom (Entree ou « Renommer » ; Echap
        annule), « Nouvelle liste », « Supprimer » (deux clics en 3 s ;
        un nom en cours de saisie est annule) ; a droite, filtre par nom
        (sans casse ni accents : CaseAccentInsensitiveParse du client si
        elle repond, sinon string.lower ; le texte tel quel marche aussi) ;
      - barre d ajout : champ (nom deja vu, lien, numero ; ou objet glisse
        dessus, ou clic dessus avec un objet en main) et « Ajouter »,
        « Affiche » (l objet que montre la fenetre d achat de Blizzard) ;
        a droite, case « Sous ton max seulement » (sans effet et grisee
        sur les courses, qui n ont pas de max). Un objet ajoute que le
        filtre ou la case cacherait les retire (message) pour se montrer ;
      - tableau trie (tri garde dans db.shop.sort) : objet (xquantite),
        prix max, prix vu (vert : sous ton max, rouge : au-dessus), nombre
        d exemplaires sous ton max, etat. Prix vu et comptes : annonces
        arrivees pendant la session (sans les tiennes) si elles sont plus
        recentes que le dernier releve, sinon le releve (son echelle des
        prix ; sans echelle : 0 si le moins cher depasse ton max, « >=1 »
        sinon). Pied : l objet dont les annonces viennent d arriver, sinon
        l aide. Maj-clic : chercher ; clic droit : retirer ;
      - bandeau de la ligne choisie : prix max (champ : 12po 50pa, 3pa,
        12.5, 80% ; vide : aucun ; Echap annule ; texte inchange : rien
        n est ecrit) et quantite (compteur, 0 : libre), lignes des prix,
        boutons « Chercher » (fil d achat : AH.StartFeed avec la quantite
        et le prix max, source / page "shop", sous-entree = la liste,
        nextFn = les objets suivants du tableau ; sans Fil.lua :
        AH.Search) et « Retirer ».
      Saisies en cours (nom, prix max, quantite) : validees avant tout
      changement de ligne, de liste, avant « Chercher » et a la fermeture
      (un clic avec Maj, Ctrl ou Alt, un clic droit ou un rafraichissement
      ne retirent pas le focus sur ce client) ; prix max et quantite vont
      a l objet edite (ui.maxIt, ui.qtyIt), jamais a la ligne choisie
      ensuite.
    Accueil : AH.AddSummary "shop" (ordre 25, sans tuile) : tache « N
    objets de tes listes sous ton max » (clic sur la ligne : la liste du
    premier), bouton Chercher (fil sur ces objets), ou Voir sans fil
    d achat.
    Courses des metiers (ns.Craft.ShoppingList, couteuse) : gardees 1 s
    (CRAFT_TTL), relues a chaque affichage et refresh de la page.
    API gardee : AH.ShopDB(), AH.ShopMaxOf(it), AH.ShopAdd(id) (dans
    s.sel), AH.ShopResolve(texte). s.sel suit la liste montree ; un autre
    fichier qui change s.sel puis ouvre la page (AH.ShowFull(true, "shop"))
    y est mene, comme avec AH.ShowFull(true, "shop", index).
    Donnees : db.shop = { lists = { { name, items = { { id, max, pct, qty } } } },
    sel, sort = { sortCol, sortDesc }, onlyBuy } (sort et onlyBuy : ajouts).
    Aucun achat : ce client l interdit aux addons, le clic Acheter reste
    celui de Blizzard.
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local AH = ns.AH

local num, call, field = AH.num, AH.call, AH.field

local PAGE = "shop"
local CRAFT = "craft"          -- cle de la liste des courses des metiers
local BAR_Y, ADD_Y = -26, -54  -- barre de la liste, barre d ajout
local TABLE_Y = -82            -- haut du tableau
local DETAIL_H = 140           -- bandeau de detail (en bas de la page)
local SUM_W = 230              -- resume a droite du titre
local EXTRA_W = 206            -- prix max et quantite, a droite du bandeau
-- vert du badge du menu (maquette #8fd16a, AH.TINT.badge de Widgets.lua)
local BADGE = (AH.Hex and AH.TINT and AH.TINT.badge and AH.Hex(AH.TINT.badge)) or "|cff8fd16a"
local DIM = "|cff9d98a8"       -- gris des quantites
-- sous-entrees du menu au plus (courses comprises) : 8 pages + 8 sous-
-- entrees tiennent au-dessus de la case d argent la plus haute (70 px)
local MAX_SUBS = 8
local CRAFT_TTL = 1            -- courses des metiers gardees 1 s
local RANK = { buy = 1, dear = 2, nomax = 3, unknown = 4, none = 5 }
local TINT = AH.TINT or {}
local GOOD = TINT.good or { 0.44, 0.88, 0.54 }
local BAD = TINT.bad or { 1.00, 0.54, 0.49 }
local GRAY = TINT.gray or { 0.62, 0.60, 0.66 }

-- etat de la page : cadres, liste montree, filtre, champ en cours...
local ui = { filter = "", fLow = "", fFold = "" }
local live = {}     -- itemID -> { rows = { { prix, qte } }, at, stamp, kind, key }
local paint, repaint, blurFields   -- (plus bas)

---------------------------------------------------------------------------
-- Donnees : db.shop = { lists = { { name, items = { { id, max, pct, qty } } } }, sel }
---------------------------------------------------------------------------

local function shopDB()
    local db = AH.DB()
    if not db then return nil end
    if type(db.shop) ~= "table" then db.shop = {} end
    local s = db.shop
    if type(s.lists) ~= "table" then s.lists = {} end
    if #s.lists == 0 then s.lists[1] = { name = L.BUY_LIST_DEFAULT, items = {} } end
    for _, l in ipairs(s.lists) do
        if type(l.items) ~= "table" then l.items = {} end
        if type(l.name) ~= "string" then l.name = L.BUY_LIST_DEFAULT end
    end
    if s.sel ~= CRAFT and (type(s.sel) ~= "number" or not s.lists[s.sel]) then s.sel = 1 end
    if type(s.sort) ~= "table" then s.sort = {} end
    -- liste choisie a la premiere lecture : un changement de s.sel fait
    -- ailleurs ensuite (autre fichier) se voit au refresh de la page
    if ui.seen == nil then ui.seen = s.sel end
    return s
end
AH.ShopDB = shopDB

local function craftOn()
    return ns.Craft and type(ns.Craft.ShoppingList) == "function" and ns.Craft.DB and ns.Craft.DB() ~= nil
end

-- courses des metiers : { id, qty, craft }. ShoppingList recalcule toute la
-- file (sacs, banque, rerolls, echelle de l HV) : gardees CRAFT_TTL s (fil
-- d achat chaque seconde, badge du menu, chaque resultat de l HV), oubliees
-- a l affichage et au refresh de la page (craftForget). Lecture seule.
local craftCache, craftAt
local function craftItems()
    if not craftOn() then
        craftCache = nil
        return {}
    end
    local now = GetTime()
    if craftCache and craftAt and now >= craftAt and now - craftAt < CRAFT_TTL then return craftCache end
    local out = {}
    local ok, list = pcall(ns.Craft.ShoppingList)
    if ok and type(list) == "table" then
        for _, it in ipairs(list) do
            if type(it) == "table" and it.state == "buy" and (num(it.missing) or 0) > 0 then
                out[#out + 1] = { id = it.id, qty = it.missing, craft = true }
            end
        end
    end
    craftCache, craftAt = out, now
    return out
end

local function craftForget() craftCache, craftAt = nil, nil end

-- objets d une liste (index ou CRAFT) : les tables sauvees, sauf les courses
local function listItems(key)
    local s = shopDB()
    if not s then return {} end
    if key == CRAFT then return craftItems() end
    local l = s.lists[key]
    return l and l.items or {}
end

local function currentItems()
    local s = shopDB()
    return listItems(s and s.sel)
end

local function validKey(key)
    if key == CRAFT then return craftOn() and true or false end
    local s = shopDB()
    return s ~= nil and type(key) == "number" and s.lists[key] ~= nil
end

local function listName(key)
    if key == CRAFT then return L.BUY_LIST_CRAFT end
    local s = shopDB()
    local l = s and s.lists[key]
    return l and l.name or ""
end

-- prix max d une ligne (cuivre) : montant, ou pourcentage de la valeur marche
local function maxOf(it)
    if num(it.max) then return it.max end
    if num(it.pct) then
        local m = ns.AHSource and ns.AHSource(it.id, "market")
        if m then return m * it.pct / 100 end
    end
end
AH.ShopMaxOf = maxOf

-- ajout dans une liste (s.sel par defaut) ; faux si deja la ou impossible
local function addItem(id, key)
    local s = shopDB()
    if not (s and id) then return false end
    if key == nil then key = s.sel end
    if key == CRAFT then ns.Say(L.BUY_CRAFT_RO) return false end
    local l = s.lists[key]
    if not l then return false end
    for _, it in ipairs(l.items) do
        if it.id == id then return false end
    end
    l.items[#l.items + 1] = { id = id }
    return true
end
AH.ShopAdd = addItem

local function removeItem(id, key)
    local s = shopDB()
    if not s then return end
    if key == nil then key = s.sel end
    local l = key ~= CRAFT and s.lists[key]
    if not l then return end
    for i, it in ipairs(l.items) do
        if it.id == id then table.remove(l.items, i) return end
    end
end

local function findIn(key, id)
    for _, it in ipairs(listItems(key)) do
        if it.id == id then return it end
    end
end

-- objet d apres un texte : lien, numero, ou nom deja vu (cache des noms du
-- module Persos, base de prix et objets des listes)
local function resolve(text)
    text = AH.str(text)
    if not text then return nil end
    local id = tonumber(text:match("item:(%d+)") or text:match("^%s*(%d+)%s*$"))
    if id then return id end
    local name = strtrim(text):gsub("^%[", ""):gsub("%]$", "")
    if name == "" then return nil end
    local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if info then
        local okI, iid = pcall(info, name)
        if okI and num(iid) then return iid end
    end
    local low = name:lower()
    local root = ns.InitRoot and ns.InitRoot()
    local names = root and root.itemNames
    if type(names) == "table" then
        for iid, n in pairs(names) do
            if type(n) == "string" and n:lower() == low then return tonumber(iid) end
        end
    end
    return nil
end
AH.ShopResolve = resolve

-- objet que montre la fenetre d achat de Blizzard (fiche ouverte), ou nil
local function shownItem()
    local ahf = ns.AHFrame and ns.AHFrame()
    if not ahf then return nil end
    local cb = field(ahf, "CommoditiesBuyFrame")
    if AH.visible(cb) then
        local id = num(field(field(cb, "ItemList"), "itemID"))
        if id then return id end
    end
    local ib = field(ahf, "ItemBuyFrame")
    if AH.visible(ib) then
        local key = field(ib, "itemKey")
        return type(key) == "table" and num(field(key, "itemID")) or nil
    end
end

---------------------------------------------------------------------------
-- Annonces arrivees et prix vus
---------------------------------------------------------------------------

-- un objet de nos listes : la liste montree d abord, puis les autres,
-- puis les courses des metiers (gardees CRAFT_TTL s : un resultat de l HV
-- pour un objet hors des listes ne refait pas toute la file a chaque fois)
local function findItem(id)
    local s = shopDB()
    if not s then return nil end
    local it = findIn(s.sel, id)
    if it then return it end
    for i, l in ipairs(s.lists) do
        if i ~= s.sel then
            for _, x in ipairs(l.items) do
                if x.id == id then return x end
            end
        end
    end
    if s.sel ~= CRAFT and craftOn() then return findIn(CRAFT, id) end
end

local function byPrice(a, b) return a[1] < b[1] end

-- annonces de Blizzard pour un objet de nos listes (sans les tiennes),
-- gardees pour la session : comptees a chaque dessin avec le max du moment
local function readLive(kind, id, key)
    if not findItem(id) then return end
    local ah = AH.api()
    if not ah then return end
    local rows = {}
    if kind == "commodity" then
        local n = num(call(ah.GetNumCommoditySearchResults, id)) or 0
        for i = 1, n do
            local r = call(ah.GetCommoditySearchResultInfo, id, i)
            if type(r) == "table" then
                local u, q, own = num(r.unitPrice), num(r.quantity) or 0, num(r.numOwnerItems) or 0
                if u and q - own > 0 then rows[#rows + 1] = { u, q - own } end
            end
        end
    else
        local n = num(call(ah.GetNumItemSearchResults, key)) or 0
        for i = 1, n do
            local r = call(ah.GetItemSearchResultInfo, key, i)
            if type(r) == "table" and r.containsOwnerItem ~= true then
                local u = num(r.buyoutAmount)
                if u then rows[#rows + 1] = { u, num(r.quantity) or 1 } end
            end
        end
    end
    table.sort(rows, byPrice)
    live[id] = { rows = rows, at = GetTime(), stamp = time(), kind = kind, key = key }
    repaint()
end

if ns.AHResultsListen then
    ns.AHResultsListen(function(kind, id, key)
        if kind ~= "browse" and id then readLive(kind, id, key) end
    end)
end

-- prix le plus bas connu : annonces arrivees si elles sont au moins aussi
-- recentes que le dernier releve, sinon le releve. Rend prix, horodatage
-- (time()), echelle { { prix, qte } } (ou nil), vrai si annonces
local function seenOf(id, v)
    local lv = live[id]
    if lv and (not v or (lv.stamp or 0) >= (num(v.seen) or 0)) then
        local first = lv.rows[1]
        return first and first[1], lv.stamp, lv.rows, true
    end
    if v then return num(v.min), num(v.seen), v.lad, false end
end

-- exemplaires sous le max (n, cost) et cout des need moins chers
local function tally(rows, cap, need)
    local t = { n = 0, cost = 0, needCost = 0, needGot = 0 }
    for _, lv in ipairs(rows) do
        local p, q = num(lv[1]), num(lv[2]) or 0
        if p then
            if cap and p <= cap + 0.005 then t.n, t.cost = t.n + q, t.cost + p * q end
            if need and t.needGot < need then
                local take = math.min(q, need - t.needGot)
                t.needGot, t.needCost = t.needGot + take, t.needCost + take * p
            end
        end
    end
    return t
end

-- ligne du tableau d un objet d une liste
local function rowOf(it, key)
    local id = it.id
    local v = ns.AHValues and ns.AHValues(id)
    local price, stamp, rows, isLive = seenOf(id, v)
    local r = { it = it, id = id, key = key, qty = num(it.qty), craft = it.craft and true or false,
                cap = maxOf(it), seen = price, seenAt = stamp, live = isLive }
    r.name = AH.ItemLabel(id)
    if rows then r.t = tally(rows, r.cap, r.qty) end
    if not price then
        r.state = (isLive and rows) and "none" or "unknown"
    elseif not r.cap then
        r.state = "nomax"
    elseif price <= r.cap + 0.005 then
        r.state = "buy"
    else
        r.state = "dear"
    end
    return r
end

-- texte sans casse ni accents : fonction du client (cyrillique et
-- majuscules accentuees comprises), sinon string.lower (ASCII seulement :
-- Lua compare des octets). Une reponse vide pour un texte non vide est
-- ecartee (elle ferait tout correspondre).
local function fold(text)
    text = AH.str(text) or ""
    local f = CaseAccentInsensitiveParse
    if type(f) == "function" and text ~= "" then
        local ok, r = pcall(f, text)
        r = ok and AH.str(r) or nil
        if r and r ~= "" then return r end
    end
    return string.lower(text)
end

-- filtre tape : tel quel, en minuscules, et sans casse ni accents
local function setFilter(text)
    local raw = strtrim(AH.str(text) or "")
    ui.filter, ui.fLow, ui.fFold = raw, string.lower(raw), fold(raw)
end

local function nameMatch(name)
    local raw = ui.filter or ""
    if raw == "" then return true end
    name = AH.str(name) or ""
    if string.find(name, raw, 1, true) or string.find(string.lower(name), ui.fLow, 1, true) then return true end
    return string.find(fold(name), ui.fFold, 1, true) ~= nil
end

-- lignes d une liste : toutes (all), affichees (filtre, case), sous le max.
-- La case est sans effet sur les courses (jamais de max).
local function buildRows(key)
    local s = shopDB()
    local rows, all, under = {}, {}, 0
    local only = s and s.onlyBuy and key ~= CRAFT
    for _, it in ipairs(listItems(key)) do
        if type(it) == "table" and num(it.id) then
            local r = rowOf(it, key)
            all[#all + 1] = r
            if r.state == "buy" then under = under + 1 end
            if (not only or r.state == "buy") and nameMatch(r.name) then rows[#rows + 1] = r end
        end
    end
    return rows, all, under
end

-- objets de toutes les listes (pas les courses : sans max) sous ton max,
-- un par objet : { { key, id, it }, ... } ; limit : on s arrete la
local function underAll(limit)
    local s = shopDB()
    local out, seen = {}, {}
    if not s then return out end
    for key, l in ipairs(s.lists) do
        for _, it in ipairs(l.items) do
            local id = type(it) == "table" and num(it.id)
            local cap = id and not seen[id] and maxOf(it)
            if cap then
                local price = seenOf(id, ns.AHValues and ns.AHValues(id))
                if price and price <= cap + 0.005 then
                    seen[id] = true
                    out[#out + 1] = { key = key, id = id, it = it }
                    if limit and #out >= limit then return out end
                end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Fil d achat (Fil.lua) : l objet choisi, puis les suivants
---------------------------------------------------------------------------

local feedsFrom
-- fil de l entree i d une liste figee { { key, id }, ... } ; nil si
-- l objet a quitte sa liste depuis (il est saute)
local function feedAt(snap, i)
    local e = snap[i]
    local it = e and findIn(e.key, e.id)
    if not it then return nil end
    local cap = maxOf(it)
    local f = { id = e.id, qty = num(it.qty), max = cap and math.floor(cap + 1e-6) or nil,
                label = string.format(L.BUYP_FEED_LABEL, listName(e.key)),
                source = PAGE, page = PAGE, sub = e.key }
    if i < #snap then f.nextFn = function() return feedsFrom(snap, i + 1) end end
    return f
end

feedsFrom = function(snap, i)
    local out = {}
    for j = i, #snap do
        local f = feedAt(snap, j)
        if f then out[#out + 1] = f end
    end
    return out
end

-- dans un clic : fil d achat de la premiere entree encore la (repli :
-- recherche simple)
local function startFeed(snap, i)
    local f
    for j = i or 1, #snap do
        f = feedAt(snap, j)
        if f then break end
    end
    if not f then return end
    if AH.StartFeed then AH.StartFeed(f) else AH.Search(f.id) end
end

-- l objet choisi puis ceux qui le suivent dans le tableau (ordre affiche).
-- Saisies en cours validees d abord : un Maj-clic ne retire pas le focus
-- sur ce client, et le fil fige le prix max et la quantite (seuls r.id et
-- r.key servent ensuite : le tableau a pu etre redessine)
local function searchFrom(r)
    blurFields()
    local snap, from = {}, nil
    local rows = ui.tbl and ui.tbl:GetRows() or {}
    for i, x in ipairs(rows) do
        if not from and x.id == r.id then from = i end
        if from then snap[#snap + 1] = { key = x.key, id = x.id } end
    end
    if not from then snap[1] = { key = r.key, id = r.id } end
    startFeed(snap, 1)
end

---------------------------------------------------------------------------
-- Textes des cellules et du bandeau
---------------------------------------------------------------------------

local function plainMoney(c)
    local t = AH.Money(c)
    t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return t
end

local function maxText(it)
    if not it then return "" end
    if num(it.pct) then return it.pct .. "%" end
    if num(it.max) then return plainMoney(it.max) end
    return ""
end

local function nameText(r)
    local q = r.qty and (" " .. DIM .. "×" .. r.qty .. "|r") or ""
    return AH.QualityHex(r.id) .. r.name .. "|r" .. q
end

local STATE_KEY = { buy = "BUYP_ST_BUY", dear = "BUYP_ST_DEAR", nomax = "BUYP_ST_NOMAX",
                    unknown = "BUYP_ST_UNKNOWN", none = "BUYP_ST_NONE" }
local function stateColor(state)
    if state == "buy" then return GOOD end
    if state == "dear" then return BAD end
    if state == "nomax" then return C.text end
    return GRAY
end

local function colSeen(r)
    if not r.seen then return "?", GRAY[1], GRAY[2], GRAY[3] end
    local c = (r.state == "buy" and GOOD) or (r.state == "dear" and BAD) or C.text
    return plainMoney(r.seen), c[1], c[2], c[3]
end

-- exemplaires sous le max : l echelle ; sans echelle (liste de resultats
-- de Blizzard, vieux releve) : 0 si le moins cher depasse le max, au moins
-- 1 sinon (2e valeur vraie) ; nil sans max ou sans prix
local function underCount(r)
    if not r.cap then return nil end
    if r.t then return r.t.n end
    if r.state == "dear" then return 0 end
    if r.state == "buy" then return 1, true end
end

local function colUnder(r)
    local n, atLeast = underCount(r)
    if not n then return nil end
    local c = n > 0 and GOOD or GRAY
    return atLeast and L.BUYP_ATLEAST1 or tostring(n), c[1], c[2], c[3]
end

local function colState(r)
    local c = stateColor(r.state)
    return L[STATE_KEY[r.state]], c[1], c[2], c[3]
end

local function makeCols()
    return {
        { key = "name", title = L.BUYP_COL_ITEM, width = 0, min = 150,
          item = function(r) return r.id end, text = nameText,
          sortKey = function(r) return r.name end },
        { key = "max", title = L.BUY_MAX, width = 80, align = "RIGHT",
          text = function(r) return maxText(r.it) end, sortKey = function(r) return r.cap end },
        { key = "seen", title = L.BUYP_COL_SEEN, width = 84, align = "RIGHT",
          text = colSeen, sortKey = function(r) return r.seen end },
        { key = "under", title = L.BUYP_COL_UNDER, width = 76, align = "RIGHT",
          text = colUnder, sortKey = function(r) return (underCount(r)) end },
        { key = "state", title = L.BUYP_COL_STATE, width = 92,
          text = colState, sortKey = function(r) return RANK[r.state] end },
    }
end

-- lignes du bandeau : prix max, prix vu, sous le max, les moins chers
local function detailLines(r)
    local it, t = r.it, r.t
    local out = {}
    local m
    if num(it.pct) then
        m = string.format(L.BUYP_PCT_OF, tostring(it.pct), r.cap and AH.Money(r.cap) or "?")
    elseif r.cap then
        m = AH.Money(r.cap)
    else
        m = L.BUYP_NO_MAX
    end
    out[1] = { L.BUY_MAX, m }
    local seen
    if r.seen then
        seen = AH.Money(r.seen) .. " · " .. string.format(L.BUY_SEEN, ns.FormatAgo(r.seenAt))
    else
        seen = L[STATE_KEY[r.state]]
    end
    out[2] = { L.BUYP_COL_SEEN, seen }
    if r.cap then
        local u = L.BUY_UNKNOWN
        local n, atLeast = underCount(r)
        if atLeast then
            u = L.BUYP_UNDER_ATLEAST
        elseif n and n > 0 then
            u = string.format(L.BUYP_UNDER_VAL, t.n, AH.Money(t.cost), AH.Money(t.cost / t.n))
        elseif n then
            u = L.BUYP_NONE
        end
        out[#out + 1] = { L.BUYP_COL_UNDER, u }
    end
    if r.qty and t then
        out[#out + 1] = { L.BUYP_NEED, string.format(L.BUYP_NEED_VAL, t.needGot, AH.Money(t.needCost)) }
    end
    return out
end

-- pied du tableau : l objet de la liste dont les annonces viennent
-- d arriver (combien sous ton max), sinon l aide
local function footText()
    local best, bestAt
    for _, r in ipairs(ui.all or {}) do
        local lv = live[r.id]
        if lv and r.live and (not bestAt or lv.at > bestAt) then best, bestAt = r, lv.at end
    end
    local t = best and best.t
    if t then
        if best.cap then
            if t.n > 0 then return string.format(L.BUY_FOOT, best.name, t.n, AH.Money(t.cost), AH.Money(t.cost / t.n)) end
            return string.format(L.BUY_FOOT_NONE, best.name, AH.Money(best.cap))
        elseif best.qty then
            return string.format(L.BUY_FOOT_NEED, best.name, t.needGot, AH.Money(t.needCost))
        end
    end
    return L.BUYP_FOOT_HINT
end

local function emptyText()
    if ui.all and #ui.all > 0 then return L.BUYP_NO_MATCH end
    return ui.key == CRAFT and L.BUY_CRAFT_EMPTY or L.BUY_EMPTY
end

local function countText(n)
    if n == 1 then return L.BUYP_N1 end
    return string.format(L.BUYP_N, n)
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------

-- liste montree : s.sel et la sous-entree du menu. Saisies en cours
-- validees d abord (Plein ne rappelle pas show si la sous-entree ne
-- change pas, apres une suppression par exemple)
local function goList(k)
    local s = shopDB()
    if not s then return end
    blurFields()
    s.sel, ui.seen, ui.sub = k, k, k
    if AH.ShowFull then AH.ShowFull(true, PAGE, k) end
    paint(true)
end

-- filtre par nom et case « Sous ton max seulement » retires
local function unfilter()
    local s = shopDB()
    if s then s.onlyBuy = false end
    setFilter("")
    if ui.filterBox then ui.filterBox:SetValue("") end
    paint()
end

-- objet ajoute (ou deja la) : choisi ; si le filtre ou la case le cache,
-- ils sont retires pour le montrer
local function addId(id)
    if not id then return end
    if ui.key == CRAFT then ns.Say(L.BUY_CRAFT_RO) return end
    if not addItem(id, ui.key) and findIn(ui.key, id) then
        ns.Say(string.format(L.BUYP_ALREADY, AH.ItemLabel(id)))
    end
    repaint()
    if ui.tbl and not ui.tbl:Select(id) and findIn(ui.key, id) then
        unfilter()
        ns.Say(string.format(L.BUYP_UNFILTERED, AH.ItemLabel(id)))
        ui.tbl:Select(id)
    end
end

local function addFromBox(text)
    text = AH.str(text) or (ui.add and ui.add:GetValue()) or ""
    if strtrim(text) == "" then return end
    local id = resolve(text)
    if not id then ns.Say(L.BUY_NOT_FOUND) return end
    ui.add:SetValue("")
    ui.add:ClearFocus()
    addId(id)
end

-- objet tenu par le curseur, lache sur le champ d ajout
local function dropCursor()
    local kind, id = call(GetCursorInfo)
    if kind == "item" and num(id) then
        if ui.key == CRAFT then ns.Say(L.BUY_CRAFT_RO) return true end
        call(ClearCursor)
        addId(id)
        return true
    end
end

local function addShown()
    local id = shownItem()
    if not id then ns.Say(L.BUY_NO_SHOWN) return end
    addId(id)
end

-- retire une ligne ; la suivante (ou la precedente) est choisie
local function removeRow(r)
    if not r or r.craft then return end
    local rows = ui.tbl and ui.tbl:GetRows() or {}
    local nextId
    for i, x in ipairs(rows) do
        if x.id == r.id then
            local n = rows[i + 1] or rows[i - 1]
            nextId = n and n.id
            break
        end
    end
    removeItem(r.id, r.key)
    repaint()
    if nextId and ui.tbl then ui.tbl:Select(nextId) end
end

local function renameTo(text)
    local s = shopDB()
    local key = ui.nameKey or ui.key
    text = AH.str(text) and strtrim(text) or ""
    local l = s and key ~= CRAFT and s.lists[key]
    if not l or text == "" or l.name == text then return false end
    l.name = text
    return true
end

local function newList()
    local s = shopDB()
    if not s then return end
    s.lists[#s.lists + 1] = { name = string.format(L.BUY_LIST_N, #s.lists + 1), items = {} }
    goList(#s.lists)
    if ui.name then
        ui.name:SetFocus()
        ui.name:HighlightText()
    end
end

local function disarm()
    ui.armed, ui.armTok = nil, nil
    if ui.del then ui.del:SetText(L.BUYP_DELETE) end
end

local function hasFocus(e)
    if not e then return false end
    local ok, f = pcall(e.HasFocus, e)
    return ok and f == true
end

-- deux clics en 3 s : la liste montree est supprimee. Un nom en cours de
-- saisie est annule (avec Maj, Ctrl ou Alt, le clic ne retire pas le focus :
-- valide plus tard, il renommerait la liste qui prend la place)
local function deleteClick(self)
    local s = shopDB()
    local key = ui.key
    if not s or key == CRAFT or #s.lists <= 1 or not s.lists[key] then return end
    if ui.armed ~= key then
        local tok = {}
        ui.armed, ui.armTok = key, tok
        self:SetText(L.AH_SURE)
        C_Timer.After(3, function() if ui.armTok == tok then disarm() end end)
        return
    end
    disarm()
    if hasFocus(ui.name) then
        ui.name.cuiCancel = true
        ui.name:ClearFocus()
    end
    ui.nameKey = nil
    table.remove(s.lists, key)
    goList(math.min(key, #s.lists))
end

-- prix max tape (champ du bandeau) : ecrit dans l objet edite ; vrai si
-- quelque chose a change (texte illisible : rien). Texte inchange : rien
-- (le champ montre AH.Money, sans le cuivre des qu il y a de l or : relu,
-- il baisserait le max)
local function commitMax()
    local it = ui.maxIt
    if not (it and ui.max) or it.craft then return false end
    local txt = ui.max:GetValue() or ""
    if strtrim(txt) == strtrim(maxText(it)) then return false end
    local c, pct = AH.ParseMoney(txt)
    local oldMax, oldPct = it.max, it.pct
    if pct then
        it.pct, it.max = pct, nil
    elseif c then
        it.max, it.pct = c, nil
    elseif strtrim(txt) == "" then
        it.max, it.pct = nil, nil
    end
    return it.max ~= oldMax or it.pct ~= oldPct
end

-- quantite : l objet edite (pris quand le compteur prend le focus), sinon
-- celui de la ligne choisie
local function qtyItem()
    if ui.qtyIt then return ui.qtyIt end
    local r = ui.selRow
    return r and r.it
end

local function qtyGet()
    local it = qtyItem()
    return it and num(it.qty) or 0
end

local function qtySet(v)
    local it = qtyItem()
    if not it or it.craft then return end
    v = math.floor((num(v) or 0) + 0.5)
    it.qty = v > 0 and v or nil
    repaint()
end

local function qtyFmt(v)
    if (num(v) or 0) <= 0 then return L.BUYP_QTY_FREE end
    return tostring(v)
end

-- apres le crochet du compteur (stepFocusGained) : l objet edite
local function qtyFocusGained()
    local r = ui.selRow
    ui.qtyIt = r and not r.craft and r.it or nil
end

-- apres la validation (stepFocusLost) : la ligne choisie de nouveau
local function qtyFocusLost()
    ui.qtyIt = nil
    if ui.qty then ui.qty:Refresh() end
end

-- prix max et quantite en cours : valides (a l objet edite) ; ClearFocus
-- declenche la validation tout de suite. Vrai si un champ etait en saisie
local function blurItemFields()
    local any = false
    if hasFocus(ui.max) then
        any = true
        ui.max:ClearFocus()
    end
    if ui.qty and hasFocus(ui.qty.edit) then
        any = true
        ui.qty.edit:ClearFocus()
    end
    return any
end

-- champs en cours (nom, prix max, quantite) : valides avant un changement
-- de liste, une recherche, la fermeture
blurFields = function()
    if hasFocus(ui.name) then ui.name:ClearFocus() end
    blurItemFields()
end

---------------------------------------------------------------------------
-- Bandeau de detail
---------------------------------------------------------------------------

local BTN_SEARCH = { onClick = function() if ui.selRow then searchFrom(ui.selRow) end end }
local BTN_REMOVE = { onClick = function() removeRow(ui.selRow) end }
local BTNS = { BTN_SEARCH, BTN_REMOVE }

local function paintDetail(r)
    local d = ui.det
    if not d then return end
    ui.selRow = r
    if not r then
        d:SetEmpty((ui.all and #ui.all > 0) and L.BUYP_PICK or "")
        if not hasFocus(ui.max) then ui.maxIt = nil end
        return
    end
    d:SetItem(r.id, nil, listName(r.key))
    d:SetLines(detailLines(r))
    BTN_REMOVE.disabled = r.craft
    BTN_REMOVE.tip = r.craft and L.BUYP_CRAFT_TIP or L.BUYP_REMOVE_TIP
    d:SetButtons(BTNS)
    if not hasFocus(ui.max) then
        ui.maxIt = r.it
        ui.max:SetValue(r.craft and "" or maxText(r.it))
    end
    ui.max:SetEnabled(not r.craft)
    ui.qty:SetEnabled(not r.craft)
    ui.qty:Refresh()
end

-- ligne choisie : un prix max ou une quantite en cours de saisie va a
-- l objet d avant, AVANT que ui.selRow change (Maj-clic, clic droit, ligne
-- disparue a un rafraichissement : le focus reste sinon). La validation
-- redessine le tableau ici meme : Widgets ne rappelle pas onSelect pendant
-- son propre appel
local function onSelect(r, index, keyChanged)
    ui.selFired = true
    if keyChanged ~= false and blurItemFields() and ui.tbl then
        -- la validation a pu redessiner : la ligne choisie, recreee
        r = (ui.tbl:GetSelected())
    end
    paintDetail(r)
end

local function onRowClick(r, button)
    if button == "RightButton" then
        removeRow(r)
    elseif IsShiftKeyDown and IsShiftKeyDown() then
        searchFrom(r)
    end
end

local function onRowEnter(frame, r)
    local extra = { { L.BUYP_TIP_SHIFT, 0.7, 0.7, 0.7 } }
    if not r.craft then extra[2] = { L.BUY_TIP_REMOVE, 0.7, 0.7, 0.7 } end
    AH.ItemTip(frame, r.id, extra)
end

---------------------------------------------------------------------------
-- Construction
---------------------------------------------------------------------------

-- infobulle d un de nos cadres : titre et texte
local function tipOn(f, title, text)
    f:HookScript("OnEnter", function(self)
        local t = ns.Tooltip(self, "ANCHOR_TOP")
        t:AddLine(title)
        if text then t:AddLine(text, 1, 1, 1, true) end
        t:Show()
    end)
    f:HookScript("OnLeave", function() ns.HideTooltip() end)
end

-- champ valide a la perte du focus (Entree aussi) ; Echap annule
local function editable(e, commit, restore)
    e:SetScript("OnEscapePressed", function(self)
        self.cuiCancel = true
        self:ClearFocus()
    end)
    e:HookScript("OnEditFocusLost", function(self)
        if self.cuiCancel then
            self.cuiCancel = false
            restore(self)
            return
        end
        if commit(self) then repaint() else restore(self) end
    end)
end

-- toutes les listes (menu deroulant du lien « Toutes les listes ») : nom
-- et nombre d objets, comme l ancienne liste deroulante
local function listOptions()
    local s = shopDB()
    local out = { width = 220 }
    for i, l in ipairs(s and s.lists or {}) do out[#out + 1] = { value = i, text = l.name .. " (" .. #l.items .. ")" } end
    if craftOn() then out[#out + 1] = { value = CRAFT, text = L.BUY_LIST_CRAFT .. " (" .. #craftItems() .. ")" } end
    return out
end

local function shownKey() return ui.key end

local function pickList(v)
    if validKey(v) then goList(v) end
end

local function allListsClick(self)
    if ns.UI.OpenMenu then ns.UI.OpenMenu(self, listOptions, shownKey, pickList) end
end

-- resume : a droite de la page, ou a gauche du lien quand il est la
local function placeSum(withLink)
    if ui.sumLinked == withLink then return end
    ui.sumLinked = withLink
    local s = ui.sum
    s:ClearAllPoints()
    if withLink then
        s:SetPoint("TOPLEFT", ui.allLink, "TOPLEFT", -(SUM_W + 10), 2)
        s:SetPoint("TOPRIGHT", ui.allLink, "TOPLEFT", -10, 2)
    else
        s:SetPoint("TOPLEFT", ui.page, "TOPRIGHT", -SUM_W, 0)
        s:SetPoint("TOPRIGHT", ui.page, "TOPRIGHT", 0, 0)
    end
end

-- titre (jusqu au resume), resume, lien « Toutes les listes » (cache tant
-- que le menu montre toutes les listes)
local function buildHead(page)
    local link = AH.LinkButton(page, "", allListsClick)
    link:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -2)
    link:SetTip(L.BUYP_ALL_TIP)
    link:Hide()
    ui.allLink = link
    local s = AH.Text(page, "GameFontHighlightSmall", "RIGHT")
    s:SetTextColor(GRAY[1], GRAY[2], GRAY[3])
    s:SetHeight(20)
    ui.sum = s
    placeSum(false)
    local t = AH.Text(page, "GameFontNormalLarge", "LEFT")
    pcall(ns.UI.HeadFont, t, AH.TITLE_SIZE or 16)
    t:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    t:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    t:SetPoint("TOPRIGHT", s, "TOPLEFT", 0, 0)
    t:SetHeight(20)
    ui.title = t
end

-- barre de la liste : nom, Renommer, Nouvelle liste, Supprimer ; filtre
local function buildBar(page)
    local name = AH.Field(page, 150, L.BUY_NAME)
    name:SetPoint("TOPLEFT", page, "TOPLEFT", 0, BAR_Y - 1)
    name:HookScript("OnEditFocusGained", function() ui.nameKey = ui.key end)
    editable(name, function(self) return renameTo(self:GetValue()) end,
             function(self) self:SetValue(listName(ui.key)) end)
    name:HookScript("OnEditFocusLost", function() ui.nameKey = nil end)
    ui.name = name
    local ren = ns.UI.Button(page, L.BUYP_RENAME, 64, function()
        if renameTo(ui.name:GetValue()) then repaint() end
        ui.name:ClearFocus()
    end)
    ren:SetPoint("LEFT", name, "RIGHT", 4, 0)
    tipOn(ren, L.BUYP_RENAME, L.BUYP_RENAME_TIP)
    ui.rename = ren
    local new = ns.UI.Button(page, L.BUYP_NEW_LIST, 64, newList)
    new:SetPoint("LEFT", ren, "RIGHT", 4, 0)
    tipOn(new, L.BUYP_NEW_LIST, L.BUYP_NEW_TIP)
    ui.new = new
    local del = ns.UI.Button(page, L.BUYP_DELETE, 64, deleteClick)
    del:SetPoint("LEFT", new, "RIGHT", 4, 0)
    tipOn(del, L.BUYP_DELETE, L.BUYP_DELETE_TIP)
    ui.del = del
    ui.filterBox = (AH.SearchField or AH.Field)(page, AH.FILTER_W or 150, L.BUYP_FILTER, function(text)
        setFilter(text)
        paint(true)
    end)
    ui.filterBox:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, BAR_Y - 1)
end

-- barre d ajout : champ (glisser-deposer), Ajouter, Affiche ; case a droite
local function buildAdd(page)
    local add = AH.Field(page, 210, L.BUY_ADD_HINT, nil, addFromBox)
    add:SetPoint("TOPLEFT", page, "TOPLEFT", 0, ADD_Y - 1)
    add:SetScript("OnReceiveDrag", dropCursor)
    add:HookScript("OnMouseDown", function() dropCursor() end)
    ui.add = add
    local btn = ns.UI.Button(page, L.BUY_ADD, 60, function() addFromBox(ui.add:GetValue()) end)
    btn:SetPoint("LEFT", add, "RIGHT", 4, 0)
    ui.addBtn = btn
    local shown = ns.UI.Button(page, L.BUY_SHOWN, 60, addShown)
    shown:SetPoint("LEFT", btn, "RIGHT", 4, 0)
    tipOn(shown, L.BUY_SHOWN, L.BUY_SHOWN_TIP)
    ui.shown = shown
    local only = ns.UI.Check(page, L.BUYP_ONLY_BUY, function(v)
        local s = shopDB()
        if s then s.onlyBuy = v and true or false end
        paint(true)
    end)
    local lw = (AH.TextWidth and only.label and AH.TextWidth(only.label)) or 120
    only:SetPoint("TOPRIGHT", page, "TOPRIGHT", -(lw + 4), ADD_Y + 1)
    ui.only = only
end

local function buildTable(page)
    local s = shopDB()
    local t = AH.Table(page, {
        rowH = AH.ROW_H or 24,
        cols = makeCols(),
        sort = { col = "state", desc = false },
        store = s and s.sort,
        key = function(r) return r.id end,
        onSelect = onSelect,
        onClick = onRowClick,
        onEnter = onRowEnter,
        empty = emptyText,
        foot = footText,
    })
    t:SetPoint("TOPLEFT", page, "TOPLEFT", 0, TABLE_Y)
    t:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, DETAIL_H + 8)
    ui.tbl = t
end

-- bandeau : prix max (champ) et quantite (compteur) a droite des lignes
local function buildDetail(page)
    local d = AH.Detail(page, DETAIL_H)
    d:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
    d:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    d:SetExtraWidth(EXTRA_W)
    ui.det = d
    local x = d.extra
    local max = AH.Field(x, 120, L.BUYP_MAX_HINT)
    max:SetPoint("TOPRIGHT", x, "TOPRIGHT", 0, 0)
    editable(max, commitMax, function(self) self:SetValue(maxText(ui.maxIt)) end)
    tipOn(max, L.BUY_MAX, L.BUY_MAX_TIP)
    ui.max = max
    local l1 = AH.Label(x, L.BUY_MAX)
    l1:SetPoint("LEFT", x, "TOPLEFT", 0, -10)
    l1:SetPoint("RIGHT", max, "LEFT", -6, 0)
    local qty = AH.Stepper(x, 120, qtyGet, qtySet, 0, 9999, 1, qtyFmt)
    qty:SetPoint("TOPRIGHT", max, "BOTTOMRIGHT", 0, -6)
    -- poses apres ceux du compteur : passent apres eux
    qty.edit:HookScript("OnEditFocusGained", qtyFocusGained)
    qty.edit:HookScript("OnEditFocusLost", qtyFocusLost)
    tipOn(qty.edit, L.BUYP_QTY, L.BUYP_QTY_TIP)
    ui.qty = qty
    local l2 = AH.Label(x, L.BUYP_QTY)
    l2:SetPoint("LEFT", x, "TOPLEFT", 0, -36)
    l2:SetPoint("RIGHT", qty, "LEFT", -6, 0)
    BTN_SEARCH.text, BTN_SEARCH.tip = L.BUYP_SEARCH, L.BUYP_SEARCH_TIP
    BTN_REMOVE.text = L.BUYP_REMOVE
end

local function build(page)
    ui.page = page
    buildHead(page)
    buildBar(page)
    buildAdd(page)
    buildTable(page)
    buildDetail(page)
end

---------------------------------------------------------------------------
-- Dessin
---------------------------------------------------------------------------

-- une liste gardee dans le menu (si elle existe et s il reste de la place)
local function keepOne(s, keep, k, room)
    if room > 0 and type(k) == "number" and s.lists[k] and not keep[k] then
        keep[k] = true
        return room - 1
    end
    return room
end

-- listes montrees dans le menu (MAX_SUBS sous-entrees, courses comprises) :
-- toutes s il y a la place. Sinon, d abord celles qu on peut demander par
-- AH.ShowFull(true, "shop", cle) (Plein ramene une sous-entree absente a la
-- premiere) : la liste montree, s.sel (AffairesFab le pose puis ouvre la
-- page), celle du fil d achat en cours (son lien « ‹ Listes d achats »),
-- celle du premier objet sous ton max (tache de l Accueil) ; puis les
-- premieres. Rend { [index] = true }, vrai s il en manque
local function menuKeep(s)
    local n = #s.lists
    local room = MAX_SUBS - (craftOn() and 1 or 0)
    local keep = {}
    if n <= room then
        for i = 1, n do keep[i] = true end
        return keep, false
    end
    room = keepOne(s, keep, ui.sub, room)
    room = keepOne(s, keep, s.sel, room)
    local feed = AH.Feed and AH.Feed()
    if type(feed) == "table" and feed.page == PAGE then room = keepOne(s, keep, feed.sub, room) end
    local first = underAll(1)[1]
    if first then room = keepOne(s, keep, first.key, room) end
    for i = 1, n do
        if room <= 0 then break end
        room = keepOne(s, keep, i, room)
    end
    return keep, true
end

-- lien « Toutes les listes (N) » : seulement quand le menu ne les montre
-- pas toutes
local function paintAllLink(s)
    local _, over = menuKeep(s)
    if over then
        ui.allLink:SetLabel(string.format(L.BUYP_ALL_LISTS, #s.lists + (craftOn() and 1 or 0)))
        ui.allLink:Show()
    else
        ui.allLink:Hide()
    end
    placeSum(over)
end

-- titre, resume, controles de la liste (courses : lecture seule, case
-- « Sous ton max seulement » sans effet)
local function paintBars(s, key, nAll, nUnder)
    local craft = key == CRAFT
    ui.title:SetText(string.format(L.BUYP_TITLE, listName(key)))
    local sum = countText(nAll)
    if nUnder > 0 then sum = sum .. " · " .. string.format(L.BUYP_N_UNDER, nUnder) end
    ui.sum:SetText(sum)
    paintAllLink(s)
    if not hasFocus(ui.name) then ui.name:SetValue(listName(key)) end
    ui.name:SetEnabled(not craft)
    ui.rename:SetEnabled(not craft)
    ui.del:SetEnabled(not craft and #s.lists > 1)
    if ui.armed ~= nil and ui.armed ~= key then disarm() end
    ui.add:SetEnabled(not craft)
    ui.addBtn:SetEnabled(not craft)
    ui.shown:SetEnabled(not craft)
    ui.only:SetChecked(s.onlyBuy and true or false)
    ui.only:SetEnabled(not craft)
    ui.only:SetAlpha(craft and 0.5 or 1)
end

paint = function(top)
    if not ui.tbl then return end
    local s = shopDB()
    if not s then return end
    local key = ui.sub
    if not validKey(key) then key = s.sel end
    ui.key = key
    local rows, all, under = buildRows(key)
    ui.all = all
    paintBars(s, key, #all, under)
    ui.selFired = false
    ui.tbl:SetData(rows, top)
    if not ui.selFired then paintDetail((ui.tbl:GetSelected())) end
end

-- apres un changement : la page si elle est affichee, et le menu
repaint = function()
    if ui.tbl and AH.Shown and AH.Shown(PAGE) then paint() end
    if AH.FullShown and AH.FullShown() and AH.NavRefresh then AH.NavRefresh() end
end

local function show(page, sub)
    blurFields()
    disarm()
    craftForget()
    local s = shopDB()
    ui.sub = sub
    -- s.sel suit la sous-entree, sauf si un autre fichier vient de le
    -- changer (refresh nous y mene)
    if s and s.sel == ui.seen and validKey(sub) then s.sel, ui.seen = sub, sub end
    paint(true)
end

local function refresh(page)
    craftForget()
    local s = shopDB()
    if s and s.sel ~= ui.seen and validKey(s.sel) then
        ui.seen = s.sel
        if s.sel ~= ui.sub and AH.ShowFull then AH.ShowFull(true, PAGE, s.sel) end
    end
    paint()
end

local function hide(page)
    blurFields()
    disarm()
end

-- menu : une sous-entree par liste (MAX_SUBS au plus : menuKeep), son
-- nombre d objets ; les cles restent les index de s.lists
local function subs()
    local s = shopDB()
    local out = {}
    if not s then return out end
    local keep = menuKeep(s)
    for i, l in ipairs(s.lists) do
        if keep[i] then out[#out + 1] = { key = i, label = l.name, badge = tostring(#l.items) } end
    end
    if craftOn() then out[#out + 1] = { key = CRAFT, label = L.BUY_LIST_CRAFT, badge = tostring(#craftItems()) } end
    return out
end

local function badge()
    local n = #underAll()
    if n > 0 then return BADGE .. n .. "|r" end
end

-- Accueil : objets de tes listes sous ton max (pas de tuile)
local function todo()
    local list = underAll()
    local n = #list
    if n == 0 then return {} end
    local names = {}
    for i = 1, math.min(3, n) do
        local e = list[i]
        local q = num(e.it.qty)
        names[i] = AH.ItemLabel(e.id) .. (q and (" ×" .. q) or "")
    end
    local sub = table.concat(names, " · ")
    if n > 3 then sub = sub .. " · " .. string.format(L.BUYP_MORE, n - 3) end
    -- clic sur la ligne : la liste du premier objet (pas la derniere vue)
    local e = { text = n == 1 and L.BUYP_TODO1 or string.format(L.BUYP_TODO, n), sub = sub, prio = 40, item = list[1].id,
                page = PAGE, pageSub = list[1].key }
    if AH.StartFeed then
        e.button = L.BUYP_TODO_BTN
        e.onClick = function() startFeed(list, 1) end
    else
        e.button = L.BUYP_SEE
        e.onClick = function() if AH.ShowFull then AH.ShowFull(true, PAGE, list[1].key) end end
    end
    return { e }
end

AH.AddPage({ key = PAGE, order = 20, label = function() return L.BUYP_PAGE end, badge = badge, subs = subs,
             build = build, show = show, refresh = refresh, hide = hide })
AH.AddSummary({ key = PAGE, order = 25, page = PAGE, tile = nil, todo = todo })

-- banc d essai
AH._shop = { ui = ui, live = live, read = readLive, items = currentItems, rows = buildRows,
             under = underAll, feedAt = feedAt, todo = todo, badge = badge, subs = subs,
             fold = fold, maxSubs = MAX_SUBS, options = listOptions }
