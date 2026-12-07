--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : page « Bons plans » de la vue plein format
    (Plein.lua : cle deals, ordre 10, badge = nombre de bons plans)

    Dans les prix recents de la base (scan complet ou recherches de moins
    de N minutes), les objets en vente nettement sous ce qu ils valent, en
    trois listes separees (sous-entrees de la page, avec leur nombre) :
      - Revente (resale) :
          sous X % de leur valeur marche (au moins 2 jours de valeurs) :
          profit = revente a la valeur marche apres la commission de 5 % ;
          sous leur prix marchand (case « Prix marchand aussi ») : revente
          au PNJ, profit sur ;
      - Desenchantement (de) : sous Y % de leur valeur de desenchantement
        (armures et armes, composants tous avec un prix) : profit estime
        sur la valeur moyenne apres la commission de 5 % (on revend les
        composants). Le desenchantement est un tirage (09/11) : pour les
        exemplaires a acheter, chance que le total rembourse l achat
        (AH.DEChance) ; sous la chance mini (o.deSafe, 60 % par defaut,
        /corp hv) l affaire est ecartee.
      - Fab. pour marchand (fab, 12/11, AffairesFab.lua) : recettes dont
        les composants achetes (HV, marchand) coutent moins que ce que paie
        un marchand pour l objet fabrique. Parcourues apres les objets.
    Chaque liste a son seuil, ses objets ignores et ses 150 places. Pour
    chaque objet : les exemplaires a acheter (echelle des prix du dernier
    releve), le profit et la rentabilite (profit net / depense, 12/10 :
    43 po pour en gagner 8 valent moins que 3 po pour en gagner 2).

    Page : titre et resume (nombre, a investir, profit, rentabilite ; ou
    avancement de la recherche), filtres (nom, « Trier par » = tri du
    tableau, « Sous N % valeur » ou « % du dez », case « Prix marchand
    aussi » (revente) ou « Mes metiers seulement » (fab.), profit mini,
    age maxi des prix, Actualiser), tableau a colonnes triables (tri garde
    par liste dans db.deals.tsort), bandeau de la ligne choisie : echelle
    des prix (AH.Bars : vert = a acheter, ligne or pointillee = valeur
    marche, prix marchand ou valeur de dez), « Pourquoi », « Revendre »,
    boutons « Chercher dans l HV » (AH.StartFeed : fil d achat, les bons
    plans suivants en « Ensuite », « Ignorer celui-ci »), « Liste
    d achats » (liste « Bons plans » de Listes d achats : quantite et prix
    max ; fab. : liste des composants, F.Shop), « Ignorer ». Raccourcis :
    Maj-clic sur une ligne = chercher dans l HV (geste commun des pages ;
    fab. : les composants) ; double-clic = chercher (fab. : liste
    d achats) ; clic droit = ignorer ; survol = infobulle detaillee
    (resultats possibles du dez, composants d une recette...). Achat chez
    Blizzard (interdit aux addons).
    Recherche par tranches (quelques centaines d objets par image) a
    l ouverture de la page (resultats de plus d une minute, ou base
    changee), apres un scan complet (annonce dans le chat, option), au
    bouton Actualiser et apres un changement de reglage (0,6 s plus tard).
    Accueil (AH.AddSummary) : tuile « Bons plans » (nombre, meilleur
    profit) et tache « Chercher » pour le meilleur (clic sur la ligne : sa
    liste ; icone : l objet a acheter, fab. : l objet fabrique sans clic).
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local AH = ns.AH

local num = AH.num

local SLICE = 300           -- objets examines par image
local MAX_DEALS = 150       -- par liste
local CUT = 0.95
local CATS = { "resale", "de", "craft" }
-- sous-entrees de la page (cles du contrat) <-> listes (cles sauvees)
local CAT_OF = { resale = "resale", de = "de", fab = "craft" }
local SUB_OF = { resale = "resale", de = "de", craft = "fab" }
local F = AH.Fab            -- fabrication -> marchand (AffairesFab.lua)

local GRAY = "|cff9d98a8"
-- vert des gains et vert des badges du menu (Widgets.lua : AH.TINT), en code
local GOOD_HEX = (AH.Hex and AH.TINT and AH.Hex(AH.TINT.good)) or "|cff70e08a"
local GOOD_RGB = (AH.TINT and AH.TINT.good) or { 0.44, 0.88, 0.54 }
local BADGE_HEX = (AH.Hex and AH.TINT and AH.TINT.badge and AH.Hex(AH.TINT.badge)) or "|cff8fd16a"
local ROW_H = AH.ROW_H or 24   -- ligne commune des tableaux
local TOP_TABLE = 80        -- titre (20) + deux rangees de filtres
local DETAIL_H = 172        -- 8 lignes de 24 : 492 - 80 - 172 - 8 = 232 (en-tete 20, aide 18, liseres 2)
local EXTRA_W = 300         -- echelle des prix, a droite du bandeau
local MAX_BARS = 14
local DOUBLE = 0.4          -- double-clic : au plus 0,4 s entre deux clics
local DELAY = 0.6           -- reglage change : nouvelle recherche 0,6 s apres
local GREEN = { 0.31, 0.75, 0.40 }     -- a acheter (AH.TINT.up)
local IDLE = { 0.23, 0.23, 0.27 }      -- annonces plus cheres

local function fabReady() return F ~= nil and F.Ready() end

local function opts()
    local db = AH.DB()
    if not db then return nil end
    if type(db.deals) ~= "table" then db.deals = {} end
    local o = db.deals
    if type(o.pct) ~= "number" then o.pct = 70 end
    if type(o.dePct) ~= "number" then o.dePct = 90 end
    if type(o.deSafe) ~= "number" then o.deSafe = 60 end
    if type(o.minProfit) ~= "number" then o.minProfit = 10000 end
    if type(o.fresh) ~= "number" then o.fresh = 60 end
    if o.vendor == nil then o.vendor = true end
    if o.announce == nil then o.announce = true end
    if type(o.ignore) ~= "table" then o.ignore = {} end
    if type(o.ignoreDE) ~= "table" then o.ignoreDE = {} end
    if type(o.ignoreCraft) ~= "table" then o.ignoreCraft = {} end
    if o.craftMine == nil then o.craftMine = false end
    if o.cat ~= "resale" and o.cat ~= "de" and o.cat ~= "craft" then o.cat = "resale" end
    if o.sort ~= "profit" and o.sort ~= "roi" then o.sort = "roi" end
    -- tri des tableaux, par liste (AH.Table : sortCol / sortDesc)
    if type(o.tsort) ~= "table" then o.tsort = {} end
    for _, c in ipairs(CATS) do
        if type(o.tsort[c]) ~= "table" then o.tsort[c] = {} end
    end
    o.de = nil   -- ancienne case "Desenchantement" (remplacee par la liste dez)
    return o
end
AH.DealOpts = opts

---------------------------------------------------------------------------
-- Calcul
---------------------------------------------------------------------------

-- meilleures affaires d un objet : revente (marche / marchand) et
-- desenchantement, chacune nil ou { id, kind, q, cost, profit, ref, min,
-- market, top (prix unitaire le plus cher a acheter), seen (heure du
-- releve), days (jours de valeurs marche), roi ... }
local function evaluate(id, o)
    local wantResale, wantDE = not o.ignore[id], not o.ignoreDE[id] and AH.DEDist
    if not wantResale and not wantDE then return nil, nil end
    local v = ns.AHValues and ns.AHValues(id, true)
    if not v or v.age > o.fresh * 60 then return nil, nil end
    local lad = v.lad or { { v.min, v.qty } }
    local function under(limit, value, kind, best)
        local q, cost, profit, top = 0, 0, 0, 0
        for _, lv in ipairs(lad) do
            if lv[1] > limit then break end
            q, cost, profit, top = q + lv[2], cost + lv[1] * lv[2], profit + (value - lv[1]) * lv[2], lv[1]
        end
        if q > 0 and profit > 0 and profit >= o.minProfit and (not best or profit > best.profit) then
            return { id = id, kind = kind, q = q, cost = cost, profit = profit, ref = value, min = v.min, market = v.market,
                     top = top, seen = v.seen, days = v.marketDays, roi = cost > 0 and profit / cost * 100 or 0 }
        end
        return best
    end
    local resale, de
    if wantResale then
        if v.market and (v.marketDays or 0) >= 2 then
            resale = under(v.market * o.pct / 100, v.market * CUT, "market", resale)
        end
        if o.vendor and ns.AHVendorPrice then
            local vp = ns.AHVendorPrice("item:" .. id)
            if vp then resale = under(vp - 0.5, vp, "vendor", resale) end
        end
    end
    if wantDE then
        local dist = AH.DEDist("item:" .. id)
        if dist and dist.missing == 0 and dist.mean > 0 then
            local net = dist.mean * CUT
            de = under(net * o.dePct / 100, net, "de", nil)
            if de then
                -- tirage : chance que les exemplaires achetes remboursent
                -- l achat (composants revendus), total atteint 3 fois sur 4
                local chance, low = AH.DEChance(dist, de.q, de.cost / CUT)
                de.chance, de.low = chance, low * CUT
                if chance * 100 < o.deSafe then de = nil end
            end
        end
    end
    return resale, de
end
AH.DealOf = evaluate

local deals = { resale = {}, de = {}, craft = {} }   -- resultat de la derniere recherche
-- recherche en cours { phase ("items" puis "craft"), prev, found = { resale,
-- de, craft }, seen, ctx (contexte des recettes), retry }
local job
local builtAt                 -- fin de la derniere recherche (GetTime)
local dirty = true            -- base changee depuis
local announceNext = false
local version = 0             -- change a chaque nouvelle liste (tableau a redessiner)
local pendingAt               -- reglage change : nouvelle recherche a cette heure

local total = 0
-- objets de la base, figes au debut de la recherche : elle dure plusieurs
-- images, et la capture des recherches de l HV ajoute des cles a la base
-- entre-temps (parcours par next() alors indefini : objets sautes ou vus
-- deux fois). Un objet efface entre-temps est simplement sans valeur.
local function itemIds()
    local ids, id = {}, ns.AHNextItem and ns.AHNextItem(nil)
    while id do
        ids[#ids + 1] = id
        id = ns.AHNextItem(id)
    end
    return ids
end

-- retry : seconde recherche apres la demande au client des objets
-- fabriques pas encore connus (une seule fois)
local function startSearch(announce, retry)
    local o = opts()
    if not o or not ns.AHNextItem then return end
    local ids = itemIds()
    job = { phase = "items", ids = ids, i = 0, prev = nil, found = { resale = {}, de = {}, craft = {} }, seen = 0, retry = retry }
    total = #ids + (fabReady() and F.Count() or 0)
    announceNext = announce or false
    pendingAt = nil
    -- ici et non a la fin : un changement de la base pendant la recherche
    -- (objets ajoutes, absents de la liste figee) la fera refaire
    dirty = false
end
AH.DealSearch = startSearch

-- avancement de la recherche en cours (0 a 100)
local function progress()
    if not job then return 100 end
    return total > 0 and math.floor(job.seen * 100 / total) or 0
end

-- critere d ordre de la liste c : la colonne rentabilite / profit choisie
-- dans son tableau (clic sur l en-tete ou « Trier par » : AH.Table
-- l ecrit dans o.tsort[c], meme page fermee), sinon le dernier choix
-- rentabilite / profit de « Trier par » (o.sort)
local function sortBy(o, c)
    local st = o and o.tsort and c and o.tsort[c]
    local col = type(st) == "table" and st.sortCol or nil
    if col == "roi" or col == "profit" then return col end
    return o and o.sort or "roi"
end

-- ordre d une liste (annonce, Accueil) : rentabilite (defaut) ou profit,
-- toujours le meilleur d abord
local function sortDeals(list, o, c)
    if sortBy(o, c) == "profit" then
        table.sort(list, function(a, b)
            if a.profit ~= b.profit then return a.profit > b.profit end
            return (a.roi or 0) > (b.roi or 0)
        end)
    else
        table.sort(list, function(a, b)
            if (a.roi or 0) ~= (b.roi or 0) then return (a.roi or 0) > (b.roi or 0) end
            return a.profit > b.profit
        end)
    end
end

local function announce()
    local o = opts()
    if not (announceNext and o and o.announce) then return end
    local r, d, c = deals.resale, deals.de, deals.craft
    if #r > 0 then ns.Say(string.format(L.DEAL_FOUND, #r, AH.ItemLabel(r[1].id), AH.Money(r[1].profit))) end
    if #d > 0 then ns.Say(string.format(L.DEAL_FOUND_DE, #d, AH.ItemLabel(d[1].id), AH.Money(d[1].profit))) end
    if #c > 0 then ns.Say(string.format(L.DEAL_FOUND_CRAFT, #c, AH.ItemLabel(c[1].id), AH.Money(c[1].profit))) end
end

local function finish()
    for _, cat in ipairs(CATS) do
        local found = job.found[cat]
        -- les 150 meilleures au profit, puis l ordre choisi
        table.sort(found, function(a, b) return a.profit > b.profit end)
        while #found > MAX_DEALS do table.remove(found) end
        sortDeals(found, opts(), cat)
        deals[cat] = found
    end
    -- objets fabriques demandes au client : seconde recherche, une fois
    local again = job.ctx and job.ctx.loading > 0 and not job.retry
    job = nil
    builtAt = GetTime()
    version = version + 1
    announce()
    announceNext = false
    AH.Refresh("deals")
    AH.Refresh("home")
    if again and C_Timer and C_Timer.After then
        C_Timer.After(3, function() if not job then startSearch(false, true) end end)
    end
end

-- au plus SLICE objets par image, et au plus BUDGET_MS millisecondes
local BUDGET_MS = 4
local function stepSearch()
    if not job then return end
    local o = opts()
    if not o then job = nil return end
    local clock = debugprofilestop
    local t0 = clock and clock()
    for _ = 1, SLICE do
        if t0 and clock() - t0 > BUDGET_MS then return end
        if job.phase == "items" then
            job.i = job.i + 1
            local id = job.ids[job.i]
            if id == nil then
                -- objets de la base faits : les recettes (module Metiers)
                job.ids = nil
                if not fabReady() then finish() return end
                job.phase, job.prev, job.ctx = "craft", nil, F.Context()
            else
                job.seen = job.seen + 1
                local r, d = evaluate(id, o)
                if r then job.found.resale[#job.found.resale + 1] = r end
                if d then job.found.de[#job.found.de + 1] = d end
            end
        else
            local id = F.Next(job.prev)
            if id == nil then finish() return end
            job.prev = id
            job.seen = job.seen + 1
            local c = F.Of(id, o, job.ctx)
            if c then job.found.craft[#job.found.craft + 1] = c end
        end
    end
end

-- reglage de recherche change : nouvelle recherche un peu plus tard (un
-- compteur qu on fait defiler ne relance pas a chaque pas)
local function schedule()
    dirty = true
    pendingAt = GetTime() + DELAY
end

---------------------------------------------------------------------------
-- Listes, actions (communes a la page et a l Accueil)
---------------------------------------------------------------------------

local ui = { tables = {}, cat = "resale", filter = "" }

local function listOf(d) return (d.kind == "de" or d.kind == "craft") and d.kind or "resale" end
-- identite d une ligne : la recette (fab.), sinon l objet
local function keyOf(d) return d.kind == "craft" and d.spell or d.id end

-- liste montree (fab. : option « mes metiers seulement »)
local function shown(c, o)
    local l = deals[c] or {}
    if c == "craft" and o and o.craftMine then
        local f = {}
        for _, d in ipairs(l) do
            if d.mine then f[#f + 1] = d end
        end
        l = f
    end
    return l
end

-- filtre par nom sans tenir compte de la casse : string.lower ne change
-- que l ASCII (« étoffe » ne trouvait pas « Étoffe runique », ni
-- « железная » « Железная руда ») ; minuscules UTF-8 des majuscules
-- courantes des 10 langues : latin-1 (À-Þ sauf ×), Œ, cyrillique (Ѐ-Я)
local function lowerLatin(b)
    local n = b:byte()
    if n == 151 then return nil end                             -- × : garde
    return "\195" .. string.char(n + 32)
end
local function lowerCyr(b)
    local n = b:byte()
    if n < 144 then return "\209" .. string.char(n + 16) end    -- Ѐ-Џ -> ѐ-џ
    if n < 160 then return "\208" .. string.char(n + 32) end    -- А-П -> а-п
    return "\209" .. string.char(n - 32)                        -- Р-Я -> р-я
end
local function foldCase(s)
    s = string.lower(s)
    s = s:gsub("\195([\128-\158])", lowerLatin)
    s = s:gsub("\197\146", "\197\147")                          -- Œ -> œ
    s = s:gsub("\208([\128-\175])", lowerCyr)
    return s
end

-- en plus, si le client l a : CaseAccentInsensitiveParse (casse et
-- accents : « etoffe » trouve aussi « Étoffe »). Essayee a chaque saisie
-- du filtre (pcall), gardee seulement si elle rend le meme texte non vide
-- pour « Étoffe » et « etoffe » : sinon les minuscules seules. Appliquee
-- des deux cotes (saisie et noms), apres les minuscules.
local function probeAccents()
    ui.caip = false
    local f = CaseAccentInsensitiveParse
    if type(f) ~= "function" then return end
    local ok1, a = pcall(f, "\195\137toffe")
    local ok2, b = pcall(f, "etoffe")
    if ok1 and ok2 and type(a) == "string" and a ~= "" and a == b then ui.caip = f end
end

local function normName(s)
    s = foldCase(AH.str(s) or "")
    local f = ui.caip
    if f then
        local ok, r = pcall(f, s)
        if ok and type(r) == "string" then return r end
    end
    return s
end

-- et le filtre par nom de la page (ui.filter : deja normalise)
local function filtered(c, o)
    local l = shown(c, o)
    local pat = ui.filter
    if pat == nil or pat == "" then return l end
    local f = {}
    for _, d in ipairs(l) do
        local name = normName(AH.ItemLabel(d.id) or "")
        if name:find(pat, 1, true) then f[#f + 1] = d end
    end
    return f
end

local function roundRoi(d) return math.floor((d.roi or 0) + 0.5) end
local function chanceOf(d) return math.floor((d.chance or 0) * 100 + 0.5) end
local function topOf(d) return math.ceil(d.top or d.min or 0) end

local function ignoreDeal(d)
    if type(d) ~= "table" then return end
    local o = opts()
    local c = listOf(d)
    if o then
        if c == "craft" then o.ignoreCraft[d.spell] = true
        else (c == "de" and o.ignoreDE or o.ignore)[d.id] = true end
    end
    -- par cle : d peut venir d une recherche precedente (fil d achat)
    local key, list = keyOf(d), deals[c]
    for k = #list, 1, -1 do
        if keyOf(list[k]) == key then table.remove(list, k) end
    end
    version = version + 1
    ns.Say(string.format(L.DEAL_IGNORED, AH.ItemLabel(d.id)))
    AH.Refresh("deals")
    AH.Refresh("home")
end

local FEED_KEY = { market = "DEAL_FEED_MARKET", vendor = "DEAL_FEED_VENDOR" }
local nextFeeds

-- fil d achat (AH.StartFeed, Fil.lua) d un bon plan revente ou dez :
-- quantite, prix max, revente prevue (prix unitaire, commission)
local function itemFeed(d)
    local resale, cut = d.ref, 0
    if d.kind == "market" then resale, cut = d.market, 1 - CUT
    elseif d.kind == "de" then resale, cut = d.ref / CUT, 1 - CUT end
    local label
    if d.kind == "de" then
        label = string.format(L.DEAL_FEED_DE, chanceOf(d))
    else
        label = string.format(L[FEED_KEY[d.kind] or "DEAL_FEED_MARKET"], roundRoi(d))
    end
    return { id = d.id, qty = d.q, max = topOf(d), resale = resale, cut = cut, label = label, profit = d.profit,
             source = "deals", page = "deals", sub = SUB_OF[listOf(d)], deal = d,
             nextFn = function() return nextFeeds(d) end,
             onIgnore = function() ignoreDeal(d) end }
end

-- nextFeeds (les bons plans qui suivent d) : plus bas, apres les colonnes

local function startFeed(f)
    if type(f) ~= "table" then return false end
    if AH.StartFeed then AH.StartFeed(f) elseif AH.Search then AH.Search(f.id) end
    return true
end

-- « Chercher dans l HV » : fil d achat de l objet (fab. : des composants)
local function findDeal(d)
    if type(d) ~= "table" then return end
    if d.kind == "craft" then
        if not (F and startFeed(F.Feeds(d)[1])) and F then F.Shop(d) end
    else
        startFeed(itemFeed(d))
    end
end

-- « Liste d achats » : liste « Bons plans » (creee au besoin), quantite et
-- prix max du bon plan (AH.ShopAdd n ajoute que l objet : quantite et prix
-- max ecrits ensuite dans l entree) ; fab. : liste des composants (F.Shop)
local function shopDeal(d)
    if type(d) ~= "table" then return end
    if d.kind == "craft" then
        if F then F.Shop(d) end
        return
    end
    local s = AH.ShopDB and AH.ShopDB()
    if not (s and type(s.lists) == "table") then return end
    local name, idx = L.DEAL_SHOP_LIST, nil
    for i, l in ipairs(s.lists) do
        if l.name == name then idx = i break end
    end
    if not idx then
        s.lists[#s.lists + 1] = { name = name, items = {} }
        idx = #s.lists
    end
    -- dans cette liste (la liste choisie de Listes d achats ne change pas)
    if AH.ShopAdd then AH.ShopAdd(d.id, idx) end
    local items = s.lists[idx].items
    local it
    for _, x in ipairs(items) do
        if x.id == d.id then it = x break end
    end
    if not it then
        it = { id = d.id }
        items[#items + 1] = it
    end
    it.qty, it.max, it.pct = d.q, topOf(d), nil
    ns.Say(string.format(L.DEAL_SHOP_DONE, AH.ItemLabel(d.id), name, d.q, AH.Money(it.max)))
    AH.Refresh("shop")
end

-- double-clic : chercher (fab. : liste d achats, comme l ancien clic)
local function act(d)
    if type(d) ~= "table" then return end
    if d.kind == "craft" then
        if F then F.Shop(d) end
    else
        findDeal(d)
    end
end

---------------------------------------------------------------------------
-- Textes
---------------------------------------------------------------------------

local function kindText(d)
    local M = AH.Money
    if d.kind == "vendor" then return GOOD_HEX .. string.format(L.DEAL_K_VENDOR, M(d.ref)) .. "|r" end
    if d.kind == "de" then return "|cffc080ff" .. string.format(L.DEAL_K_DE, M(d.ref)) .. "|r" end
    local pct = d.market and d.market > 0 and math.floor((1 - d.min / d.market) * 100 + 0.5) or 0
    return "|cffffd100" .. string.format(L.DEAL_K_MARKET, pct, M(d.market or 0)) .. "|r"
end

-- rentabilite : vert vif au-dela de 100 %, vert de 50, jaune de 25, orange
local function roiText(d)
    local p = roundRoi(d)
    local col = p >= 100 and "|cff40ff80" or p >= 50 and GOOD_HEX or p >= 25 and "|cffffd100" or "|cffff9a40"
    return col .. string.format(L.DEAL_ROI, p) .. "|r"
end

-- chance de rembourser l achat (dez) : vert des 80 %, jaune des 60, orange
local function safeColor(p) return p >= 80 and GOOD_HEX or p >= 60 and "|cffffd100" or "|cffff9a40" end

local function safeCell(d)
    local p = chanceOf(d)
    return safeColor(p) .. string.format(L.DEAL_ROI, p) .. "|r"
end

-- age court d un releve (horodatage time()) : "12 min", "3 h", "2 j",
-- pour la colonne « Prix vu » (50 px) et DEAL_SEEN, qui porte deja le
-- « il y a » / « ago » a sa place dans chaque langue. Pas ns.FormatAgo :
-- il rend "il y a 12 min" (AGO_MIN du noyau), d ou « il y a il y a ».
-- Memes seuils que lui.
local function ageText(seen)
    seen = num(seen)
    local now = time and num(time())
    if not (seen and now) then return "?" end
    local d = math.max(0, now - seen)
    if d < 3600 then return string.format(L.DEAL_AGE_MIN, math.max(1, math.floor(d / 60))) end
    if d < 86400 then return string.format(L.DEAL_AGE_H, math.floor(d / 3600)) end
    return string.format(L.DEAL_AGE_D, math.floor(d / 86400))
end

local function plainMoney(c)
    local t = AH.Money(c)
    t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return t
end

local function sumOf(list)
    local sum, cost = 0, 0
    for _, d in ipairs(list) do
        sum = sum + d.profit
        cost = cost + (d.cost or 0)
    end
    return sum, cost
end

-- texte du vide (tableau et bandeau)
local function emptyText(c)
    local o = opts()
    if ui.filter ~= "" and #shown(c, o) > 0 then return L.DEAL_EMPTY_FILTER end
    if job then return string.format(L.DEAL_SCANNING, progress()) end
    if c == "de" then return L.DEAL_EMPTY_DE end
    if c == "craft" then return fabReady() and L.DEAL_EMPTY_CRAFT or L.DEAL_NO_CRAFT end
    return L.DEAL_EMPTY
end

-- infobulle d une ligne (survol) : detail complet, comme l ancien onglet
local function dealTip(owner, d)
    if type(d) ~= "table" then return end
    local roi = { string.format(L.DEAL_TIP_ROI, roundRoi(d), AH.Money(d.profit), AH.Money(d.cost)), GOOD_RGB[1], GOOD_RGB[2], GOOD_RGB[3] }
    if d.kind == "craft" then
        local extra = F.TipLines(d)
        extra[#extra + 1] = roi
        extra[#extra + 1] = { L.FAB_TIP_CLICK, 0.7, 0.7, 0.7 }
        AH.ItemTip(owner, d.id, extra)
        return
    end
    local extra = { { kindText(d) } }
    if d.kind == "de" then
        -- chaque resultat possible, puis ce que donnent les exemplaires a acheter
        extra[1] = { "|cffc080ff" .. string.format(L.DEAL_TIP_DE, AH.Money(d.ref)) .. "|r" }
        for _, l in ipairs(AH.DELines("item:" .. d.id)) do extra[#extra + 1] = l end
        extra[#extra + 1] = { string.format(L.DEAL_TIP_SAFE, d.q, chanceOf(d), AH.Money(d.low or 0)), 1, 0.82, 0 }
    end
    extra[#extra + 1] = roi
    extra[#extra + 1] = { L.DEAL_TIP_CLICK, 0.7, 0.7, 0.7 }
    AH.ItemTip(owner, d.id, extra)
end

---------------------------------------------------------------------------
-- Bandeau de detail
---------------------------------------------------------------------------

local KIND_SUB = { market = "DEAL_KIND_MARKET", vendor = "DEAL_KIND_VENDOR" }

local function kindSub(d)
    if d.kind == "de" then return string.format(L.DEAL_KIND_DE, roundRoi(d), chanceOf(d)) end
    return string.format(L[KIND_SUB[d.kind] or "DEAL_KIND_MARKET"], roundRoi(d))
end

-- « Pourquoi », « Revendre », age des prix
local function itemLines(d)
    local M = AH.Money
    local why, calc
    if d.kind == "market" then
        why = string.format(L.DEAL_WHY_MARKET, M(topOf(d)), M(d.market or 0), d.days or 0)
        calc = string.format(L.DEAL_CALC_MARKET, d.q, M(d.market or 0), M(d.cost + d.profit))
    elseif d.kind == "vendor" then
        why = string.format(L.DEAL_WHY_VENDOR, M(topOf(d)), M(d.ref))
        calc = string.format(L.DEAL_CALC_VENDOR, d.q, M(d.ref), M(d.cost + d.profit))
    else
        why = string.format(L.DEAL_WHY_DE, M(topOf(d)), M(d.ref))
        calc = string.format(L.DEAL_CALC_DE, d.q, M(d.cost + d.profit), M(d.low or 0), chanceOf(d))
    end
    return { GRAY .. L.DEAL_WHY .. "|r " .. why, GRAY .. L.DEAL_RESELL .. "|r " .. calc,
             GRAY .. string.format(L.DEAL_SEEN, ageText(d.seen)) .. "|r" }
end

-- ligne de reference de l echelle : valeur marche, prix marchand, dez
local function lineOf(d)
    if d.kind == "market" then return d.market or d.ref, string.format(L.DEAL_BARS_MARKET, AH.Money(d.market or d.ref)) end
    if d.kind == "vendor" then return d.ref, string.format(L.DEAL_BARS_VENDOR, AH.Money(d.ref)) end
    return d.ref, string.format(L.DEAL_BARS_DE, AH.Money(d.ref))
end

-- echelle des prix du dernier releve : les annonces les moins cheres, de
-- gauche a droite (largeur = quantite, au moins 1/30 du tout pour rester
-- visible) ; vertes jusqu au prix max du bon plan
local function ladderBars(d)
    local v = ns.AHValues and ns.AHValues(d.id, true)
    local lad = v and (v.lad or { { v.min, v.qty } }) or {}
    local line, right = lineOf(d)
    local top, list, sumQ, hi, buys = d.top or 0, {}, 0, 0, 0
    for _, lv in ipairs(lad) do
        local p, q = num(lv[1]), num(lv[2])
        if not (p and q) or #list >= MAX_BARS then break end
        local buy = p <= top
        if not buy and (#list >= buys + 6 or p > line * 3) then break end
        if buy then buys = buys + 1 end
        list[#list + 1] = { v = p, q = q, color = buy and GREEN or IDLE,
                            tip = string.format(L.DEAL_BAR_TIP, q, AH.Money(p)) }
        sumQ = sumQ + q
        if p > hi then hi = p end
    end
    local minW = sumQ / 30
    for _, e in ipairs(list) do e.w = math.max(e.q, minW) end
    return list, { min = 0, max = math.max(line or 0, hi) * 1.08, line = line, lineTip = right },
        L.DEAL_BARS_CAPTION, string.format(L.DEAL_BARS_BUY, AH.Money(topOf(d))), right
end

local function paintBars(d)
    if ui.barsFor == d then return end
    ui.barsFor = d
    local list, o, caption, left, right
    if d.kind == "craft" then
        list, o, caption, left, right = F.Bars(d)
    else
        list, o, caption, left, right = ladderBars(d)
    end
    ui.bars:SetValues(list, o)
    ui.caption:SetText(caption)
    ui.legLeft:SetText(left)
    ui.legRight:SetText("|cffffd140- -|r " .. right)
end

local BTN = {}
local function ignoreAndNext(d)
    local t = ui.tables[ui.cat]
    local _, idx = nil, nil
    if t then _, idx = t:GetSelected() end
    ignoreDeal(d)
    if not t then return end
    ui.paint(true)
    local rows = t:GetRows()
    local nxt = idx and (rows[idx] or rows[#rows])
    if nxt then t:Select(keyOf(nxt)) end
end

local function buttonsFor(d)
    if not BTN.list then
        BTN.find = { text = L.DEAL_BTN_FIND, onClick = function() findDeal(ui.cur) end }
        BTN.shop = { text = L.DEAL_BTN_SHOP, onClick = function() shopDeal(ui.cur) end }
        BTN.ignore = { text = L.DEAL_BTN_IGNORE, onClick = function() if ui.cur then ignoreAndNext(ui.cur) end end }
        BTN.list = { BTN.find, BTN.shop, BTN.ignore }
    end
    local craft = d.kind == "craft"
    BTN.find.disabled = craft and not F.HasAH(d)
    if BTN.find.disabled then
        BTN.find.tip = L.FAB_NO_AH
    else
        BTN.find.tip = craft and L.FAB_BTN_FIND_TIP or L.DEAL_BTN_FIND_TIP
    end
    BTN.shop.tip = craft and L.FAB_BTN_SHOP_TIP or string.format(L.DEAL_BTN_SHOP_TIP, L.DEAL_SHOP_LIST)
    BTN.ignore.tip = craft and L.FAB_BTN_IGNORE_TIP or L.DEAL_BTN_IGNORE_TIP
    return BTN.list
end

local function paintDetail(d)
    local det = ui.detail
    if not det then return end
    ui.cur = type(d) == "table" and d or nil
    if not ui.cur then
        ui.barsFor = nil
        det:SetEmpty(emptyText(ui.cat))
        return
    end
    if d.kind == "craft" then
        det:SetItem(d.id, F.Title(d), F.Sub(d))
        det:SetLines(F.Lines(d))
    else
        det:SetItem(d.id, nil, kindSub(d))
        det:SetLines(itemLines(d))
    end
    paintBars(d)
    det:SetButtons(buttonsFor(d))
end

---------------------------------------------------------------------------
-- Tableaux
---------------------------------------------------------------------------

local function nameCol()
    return { key = "name", title = L.DEAL_COL_ITEM, width = 0, min = 110,
        item = function(d) return d.id end,
        text = function(d)
            local t = AH.QualityHex(d.id) .. AH.ItemLabel(d.id) .. "|r"
            if (d.count or 1) > 1 then t = t .. "|cffffffff ×" .. d.count .. "|r" end
            if d.kind == "vendor" then t = t .. " |cffc9a64a" .. L.DEAL_TAG_VENDOR .. "|r" end
            return t
        end,
        sortKey = function(d) return AH.ItemLabel(d.id) end }
end

local function moneyCol(key, title, width, get, firstDesc)
    return { key = key, title = title, width = width, align = "RIGHT", firstDesc = firstDesc,
        text = function(d) return AH.Money(get(d)) end, sortKey = get }
end

local function getCost(d) return d.cost end
local function getValue(d) return d.cost + d.profit end
local function getVendor(d) return (d.ref or 0) * (d.q or 0) end

local function buyCol()
    return { key = "buy", title = L.DEAL_COL_BUY, width = 96,
        text = function(d) return string.format(L.DEAL_BUY_CELL, d.q, AH.Money(topOf(d))) end,
        sortKey = function(d) return d.q end, firstDesc = true }
end

local function profitCol(hint)
    local good = AH.TINT and AH.TINT.good or GREEN
    return { key = "profit", title = L.DEAL_COL_PROFIT, width = 68, align = "RIGHT", headTip = hint,
        text = function(d) return "+" .. AH.Money(d.profit), good[1], good[2], good[3] end,
        sortKey = function(d) return d.profit end }
end

local function roiCol()
    return { key = "roi", title = L.DEAL_COL_ROI, width = 52, align = "RIGHT", headTip = L.DEAL_ROI_HEAD,
        text = roiText, sortKey = function(d) return d.roi or 0 end }
end

local function colsResale()
    local g = AH.TINT and AH.TINT.gray
    return { nameCol(), buyCol(), moneyCol("cost", L.DEAL_COL_COST, 64, getCost, false),
        moneyCol("resale", L.DEAL_COL_RESALE, 68, getValue), profitCol(L.DEAL_HINT_RES), roiCol(),
        { key = "seen", title = L.DEAL_COL_SEEN, width = 50, align = "RIGHT", color = g,
          text = function(d) return ageText(d.seen) end, sortKey = function(d) return d.seen end } }
end

local function colsDE()
    return { nameCol(), buyCol(), moneyCol("cost", L.DEAL_COL_COST, 64, getCost, false),
        moneyCol("devalue", L.DEAL_COL_DE, 68, getValue), profitCol(L.DEAL_HINT_DE),
        { key = "safe", title = L.DEAL_COL_SAFE, width = 46, align = "RIGHT", headTip = L.DEAL_SAFE_HEAD,
          text = safeCell, sortKey = function(d) return d.chance or 0 end },
        roiCol() }
end

local function colsFab()
    return { nameCol(),
        { key = "crafts", title = L.FAB_COL_CRAFTS, width = 44, align = "RIGHT",
          text = function(d) return tostring(d.q) end, sortKey = function(d) return d.q end },
        moneyCol("cost", L.DEAL_COL_COST, 64, getCost, false),
        moneyCol("vendor", L.FAB_COL_VENDOR, 68, getVendor), profitCol(L.DEAL_HINT_CRAFT), roiCol(),
        { key = "who", title = L.FAB_COL_WHO, width = 96, firstDesc = false,
          text = function(d) return F.WhoText(d) end,
          sortKey = function(d) return d.who and table.concat(d.who, ", ") or ("~" .. F.ProfName(d.skill)) end } }
end

local COLS = { resale = colsResale, de = colsDE, craft = colsFab }

---------------------------------------------------------------------------
-- Fil d achat : les suivants (« Ensuite »)
---------------------------------------------------------------------------

-- cle de tri comparable, comme AH.Table : nombre, texte sans casse, nil
local function cmpKey(v)
    if type(v) == "boolean" then return v and 1 or 0 end
    local n = num(v)
    if n then return n end
    local s = AH.str(v)
    return s and string.lower(s) or nil
end

-- la liste c a jour (derniere recherche, sans le filtre par nom, invisible
-- pendant un fil), dans l ordre de son tableau : colonne et sens du tri
-- (AH.Table : t:GetSort ; page jamais ouverte : o.tsort[c], sinon le tri
-- de depart rentabilite / profit). Pas t:GetRows() : un tableau n a des
-- lignes que si sa liste a ete montree, et celles d une ancienne recherche
-- si elle s est faite page fermee (fil en cours, scan complet).
local function orderedList(c, o)
    local list = shown(c, o)
    local t, col, desc = ui.tables[c], nil, nil
    if t then
        col, desc = t:GetSort()
    else
        local st = o and o.tsort and o.tsort[c]
        if type(st) == "table" and st.sortCol ~= nil then
            col, desc = st.sortCol, st.sortDesc
        else
            col, desc = (o and o.sort == "profit") and "profit" or "roi", true
        end
    end
    local get
    if col ~= nil and #list > 1 then
        for _, cd in ipairs(COLS[c]()) do
            if cd.key == col then get = cd.sortKey end
        end
    end
    if not get then return list end
    local keys, order = {}, {}
    for i, d in ipairs(list) do
        local ok, v = pcall(get, d)
        if ok then keys[i] = cmpKey(v) end
        order[i] = i
    end
    -- ordre strict et total, stable (egalites : position dans la liste)
    table.sort(order, function(a, b)
        local ka, kb = keys[a], keys[b]
        if ka == nil or kb == nil then
            if ka ~= nil then return true end
            if kb ~= nil then return false end
            return a < b
        end
        local ta, tb = type(ka), type(kb)
        if ta ~= tb then return ta == "number" end
        if ka == kb then return a < b end
        if desc then return ka > kb end
        return ka < kb
    end)
    local out = {}
    for i, j in ipairs(order) do out[i] = list[j] end
    return out
end

-- les bons plans qui suivent d dans sa liste (10 au plus) ; d d une
-- recherche precedente : retrouve par sa cle, sinon la liste depuis le debut
nextFeeds = function(d)
    local rows = orderedList(listOf(d), opts())
    local out, key, after = {}, keyOf(d), false
    for _, x in ipairs(rows) do
        if after and #out < 10 then out[#out + 1] = itemFeed(x) end
        if keyOf(x) == key then after = true end
    end
    if not after then
        for _, x in ipairs(rows) do
            if #out < 10 and keyOf(x) ~= key then out[#out + 1] = itemFeed(x) end
        end
    end
    return out
end

-- clic sur une ligne (deja choisie par le tableau) : clic droit = ignorer,
-- Maj-clic = chercher dans l HV (geste commun des pages ; fab. : les
-- composants, comme le bouton), double-clic = chercher (fab. : liste
-- d achats)
local function rowClick(d, button)
    if button == "RightButton" then
        ignoreAndNext(d)
        return
    end
    if IsShiftKeyDown and IsShiftKeyDown() then
        ui.lastAt = 0
        findDeal(d)
        return
    end
    local now, k = GetTime(), keyOf(d)
    if ui.lastKey == k and now - (ui.lastAt or 0) <= DOUBLE then
        ui.lastAt = 0
        act(d)
    else
        ui.lastKey, ui.lastAt = k, now
    end
end

local function makeTable(page, c)
    local o = opts()
    local t = AH.Table(page, {
        rowH = ROW_H,
        cols = COLS[c](),
        sort = { col = (o and o.sort == "profit") and "profit" or "roi", desc = true },
        store = o and o.tsort[c] or nil,
        key = keyOf,
        onSelect = function(row) if ui.cat == c then paintDetail(row) end end,
        onClick = rowClick,
        onEnter = dealTip,
        empty = function() return emptyText(c) end,
        foot = c == "craft" and L.FAB_FOOT or L.DEAL_FOOT,
    })
    t:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -TOP_TABLE)
    t:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, DETAIL_H + 8)
    t:Hide()
    ui.tables[c] = t
end

-- tableau de la liste choisie : nouvelles donnees si la liste, le filtre
-- ou l option « mes metiers » ont change (sinon rien : le tri reste)
local function paintList(force)
    local c, o = ui.cat, opts()
    local t = ui.tables[c]
    if not (t and o) then return end
    local sig = version .. "|" .. c .. "|" .. ui.filter .. "|" .. tostring(o.craftMine)
    if force or sig ~= ui.sig then
        ui.sig = sig
        t:SetData(filtered(c, o))
        paintDetail((t:GetSelected()))
    elseif #t:GetRows() == 0 then
        -- texte du vide : avancement de la recherche
        t:Refresh()
        paintDetail(nil)
    elseif ui.cur then
        paintDetail(ui.cur)
    end
end
ui.paint = paintList

---------------------------------------------------------------------------
-- Tri (liste deroulante « Trier par »)
---------------------------------------------------------------------------

local SORTS = {
    resale = { "roi", "profit", "cost", "resale", "buy", "name", "seen" },
    de = { "roi", "profit", "cost", "devalue", "safe", "buy", "name" },
    craft = { "roi", "profit", "cost", "vendor", "crafts", "name", "who" },
}
local SORT_TEXT = { roi = "DEAL_OPT_ROI", profit = "DEAL_COL_PROFIT", cost = "DEAL_COL_COST", resale = "DEAL_COL_RESALE",
    buy = "DEAL_OPT_QTY", name = "DEAL_OPT_NAME", seen = "DEAL_COL_SEEN", devalue = "DEAL_COL_DE",
    safe = "DEAL_SORT_SAFE", vendor = "FAB_COL_VENDOR", crafts = "FAB_OPT_CRAFTS", who = "FAB_COL_WHO" }
-- sens du tri choisi dans la liste : croissant pour nom, cout, qui
local SORT_ASC = { name = true, cost = true, who = true }

local function sortOptions()
    local out = {}
    for _, k in ipairs(SORTS[ui.cat] or SORTS.resale) do
        out[#out + 1] = { value = k, text = L[SORT_TEXT[k]] }
    end
    -- menu au moins aussi large que la liste (mesuree dans layoutFilters)
    out.width = ui.sortW
    return out
end

local function sortGet()
    local t = ui.tables[ui.cat]
    return t and (t:GetSort()) or "roi"
end

local function sortSet(v)
    local t = ui.tables[ui.cat]
    if not t then return end
    t:SetSort(v, not SORT_ASC[v])
    -- rentabilite / profit : ordre des listes (annonces, Accueil) ; chaque
    -- liste suit la colonne de son tableau (sortBy), o.sort sert aux
    -- autres (tri par nom, cout...) et au tri de depart
    local o = opts()
    if o and (v == "roi" or v == "profit") then
        o.sort = v
        for _, k in ipairs(CATS) do sortDeals(deals[k], o, k) end
    end
end

---------------------------------------------------------------------------
-- Filtres
---------------------------------------------------------------------------

local function onFilter(text)
    local s = AH.str(text) or ""
    if strtrim then s = strtrim(s) end
    probeAccents()
    ui.filter = s == "" and "" or normName(s)
    paintList()
end

local function pctGet()
    local o = opts()
    if not o then return 70 end
    return ui.cat == "de" and o.dePct or o.pct
end

local function pctSet(v)
    local o = opts()
    if not o then return end
    if ui.cat == "de" then o.dePct = v else o.pct = v end
    schedule()
end

local function freshGet() local o = opts() return o and o.fresh or 60 end
local function freshSet(v)
    local o = opts()
    if o then o.fresh = math.floor(v) end
    schedule()
end

-- profit mini : montant saisi (Entree ou perte du focus)
local function minCommit()
    local f, o = ui.min, opts()
    if not (f and o) then return end
    local c = AH.ParseMoney(f:GetValue())
    if c and c >= 0 and c ~= o.minProfit then
        o.minProfit = c
        schedule()
    end
    f:SetValue(plainMoney(o.minProfit))
end

local function onVendor(v)
    local o = opts()
    if o then o.vendor = v end
    schedule()
end

local function onMine(v)
    local o = opts()
    if o then o.craftMine = v end
    paintList()
end

local function label(page, text)
    local fs = AH.Label(page, text, "GameFontHighlightSmall")
    fs:SetTextColor(C.text[1], C.text[2], C.text[3])
    fs:SetJustifyV("MIDDLE")
    return fs
end

local function buildFilters(page)
    ui.name = (AH.SearchField or AH.Field)(page, AH.FILTER_W or 150, L.DEAL_FILTER_HINT, onFilter)
    ui.sortLabel = label(page, L.DEAL_SORT_BY)
    ui.sortSel = ns.UI.Select(page, 120, sortOptions, sortGet, sortSet, function() ui.sortSel:Refresh() end)
    ui.vendor = ns.UI.Check(page, L.DEAL_VENDOR_TOO, onVendor)
    ui.mine = ns.UI.Check(page, L.DEAL_CRAFT_MINE, onMine)
    ui.refresh = ns.UI.Button(page, L.DEAL_REFRESH, 84, function() startSearch(false) end)
    ui.refresh:SetHeight(22)
    ui.refresh:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -26)
    ui.underPre = label(page, L.DEAL_UNDER)
    ui.pct = AH.Stepper(page, 64, pctGet, pctSet, 1, 99, 1, "%d")
    ui.underPost = label(page, L.DEAL_UNDER_MARKET)
    ui.minLabel = label(page, L.DEAL_MIN)
    ui.min = AH.Field(page, 80, "0", nil, minCommit)
    ui.min:HookScript("OnEditFocusLost", minCommit)
    ui.freshPre = label(page, L.DEAL_FRESH_PRE)
    ui.fresh = AH.Stepper(page, 64, freshGet, freshSet, 1, 2880, 1, "%d")
    ui.freshPost = label(page, L.DEAL_FRESH_POST)
end

-- place un controle (texte : boite de w x 22, ancree sur deux cotes) ;
-- rend la position x de son bord droit
local function put(w, x, y, width, isText)
    w:ClearAllPoints()
    w:SetPoint("TOPLEFT", ui.page, "TOPLEFT", x, y)
    if isText then w:SetPoint("BOTTOMRIGHT", ui.page, "TOPLEFT", x + width, y - 22) end
    return x + width
end

local function textW(fs) return math.ceil((AH.TextWidth(fs) or 40) + 2) end

local PAGE_W = 614          -- largeur de la page (Plein.lua) si illisible
local SORT_MIN = 120
local SORT_PAD = 30         -- texte de la liste deroulante : 8 a gauche, 20 a droite

-- largeur de « Trier par » : le plus long libelle de la liste (« Chances
-- de rembourser » ne tenait pas dans 120 px), mesure dans le texte du
-- bouton lui-meme (meme police), dans la place laissee par la case a
-- cocher et Actualiser ; au moins 120
local function sortWidth(x, check)
    local fs, need = ui.sortSel.cuiText, 0
    if fs then
        for _, o in ipairs(sortOptions()) do
            fs:SetText(o.text)
            need = math.max(need, AH.TextWidth(fs) or 0)
        end
    end
    local pw = num(ui.page:GetWidth())
    if not pw or pw <= 0 then pw = PAGE_W end
    local room = pw - 84 - 8 - x
    if check then room = room - 12 - 24 - textW(check.label) - 4 end
    return math.floor(math.max(SORT_MIN, math.min(math.ceil(need) + SORT_PAD, room)))
end

-- deux rangees de filtres, selon la liste (textes mesures : les langues
-- n ont pas la meme longueur)
local function layoutFilters()
    local c = ui.cat
    local y1, y2 = -26, -52
    local x = put(ui.name, 0, y1 - 1, AH.FILTER_W or 150) + 14
    x = put(ui.sortLabel, x, y1, textW(ui.sortLabel), true) + 6
    local check = (c == "craft" and ui.mine) or (c == "resale" and ui.vendor) or nil
    ui.sortW = sortWidth(x, check)
    ui.sortSel:SetWidth(ui.sortW)
    ui.sortSel:Refresh()
    x = put(ui.sortSel, x, y1, ui.sortW) + 12
    ui.vendor:SetShown(c == "resale")
    ui.mine:SetShown(c == "craft")
    put(c == "craft" and ui.mine or ui.vendor, x, y1 + 1, 24)
    local pctOn = c ~= "craft"
    ui.underPre:SetShown(pctOn)
    ui.pct:SetShown(pctOn)
    ui.underPost:SetShown(pctOn)
    x = 0
    if pctOn then
        ui.underPost:SetText(c == "de" and L.DEAL_UNDER_DE or L.DEAL_UNDER_MARKET)
        x = put(ui.underPre, x, y2, textW(ui.underPre), true) + 6
        x = put(ui.pct, x, y2 - 1, 64) + 6
        x = put(ui.underPost, x, y2, textW(ui.underPost), true) + 18
    end
    x = put(ui.minLabel, x, y2, textW(ui.minLabel), true) + 6
    x = put(ui.min, x, y2 - 1, 80) + 18
    x = put(ui.freshPre, x, y2, textW(ui.freshPre), true) + 6
    x = put(ui.fresh, x, y2 - 1, 64) + 6
    put(ui.freshPost, x, y2, textW(ui.freshPost), true)
end

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------

local TITLE_KEY = { resale = "DEAL_TITLE_RESALE", de = "DEAL_TITLE_DE", craft = "DEAL_TITLE_FAB" }

local function buildHead(page)
    local title = page:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    if ns.UI.HeadFont then ns.UI.HeadFont(title, AH.TITLE_SIZE or 16) end
    title:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    ui.title = title
    ui.sum = AH.Label(page, "", "GameFontHighlightSmall")
    ui.sum:SetJustifyH("RIGHT")
end

-- titre a gauche (largeur de son texte), resume a droite du reste
local function layoutHead()
    local title = ui.title
    title:SetText(L[TITLE_KEY[ui.cat]])
    local tw = math.min(textW(title), 360)
    title:ClearAllPoints()
    title:SetPoint("TOPLEFT", ui.page, "TOPLEFT", 0, 0)
    title:SetPoint("BOTTOMRIGHT", ui.page, "TOPLEFT", tw, -20)
    ui.sum:ClearAllPoints()
    ui.sum:SetPoint("TOPLEFT", ui.page, "TOPLEFT", tw + 12, -3)
    ui.sum:SetPoint("BOTTOMRIGHT", ui.page, "TOPRIGHT", 0, -20)
end

local function buildExtra(det)
    local ex = det.extra
    ui.caption = AH.Label(ex, "", "GameFontHighlightSmall")
    ui.caption:SetPoint("TOPLEFT", ex, "TOPLEFT", 0, 0)
    ui.caption:SetPoint("TOPRIGHT", ex, "TOPRIGHT", 0, 0)
    ui.bars = AH.Bars(ex)
    ui.bars:SetPoint("TOPLEFT", ex, "TOPLEFT", 0, -16)
    ui.bars:SetPoint("BOTTOMRIGHT", ex, "BOTTOMRIGHT", 0, 16)
    local base = ex:CreateTexture(nil, "BORDER")
    base:SetPoint("TOPLEFT", ui.bars, "BOTTOMLEFT", 0, 0)
    base:SetPoint("TOPRIGHT", ui.bars, "BOTTOMRIGHT", 0, 0)
    base:SetHeight(1)
    base:SetColorTexture(0.23, 0.23, 0.27, 1)
    local sw = ex:CreateTexture(nil, "ARTWORK")
    sw:SetSize(8, 8)
    sw:SetPoint("BOTTOMLEFT", ex, "BOTTOMLEFT", 0, 3)
    sw:SetColorTexture(GREEN[1], GREEN[2], GREEN[3], 1)
    ui.legLeft = AH.Label(ex, "", "GameFontHighlightSmall")
    ui.legLeft:SetPoint("BOTTOMLEFT", ex, "BOTTOMLEFT", 12, 0)
    ui.legLeft:SetPoint("TOPRIGHT", ex, "BOTTOM", -4, 14)
    ui.legRight = AH.Label(ex, "", "GameFontHighlightSmall")
    ui.legRight:SetJustifyH("RIGHT")
    ui.legRight:SetPoint("BOTTOMRIGHT", ex, "BOTTOMRIGHT", 0, 0)
    ui.legRight:SetPoint("TOPLEFT", ex, "BOTTOM", 4, 14)
end

local function build(page)
    ui.page = page
    buildHead(page)
    buildFilters(page)
    for _, c in ipairs(CATS) do makeTable(page, c) end
    local det = AH.Detail(page, DETAIL_H)
    det:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
    det:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    det:SetExtraWidth(EXTRA_W)
    ui.detail = det
    buildExtra(det)
end

local function paintHead(o)
    local c = ui.cat
    if job then
        ui.sum:SetText(string.format(L.DEAL_SCANNING, progress()))
    else
        local t = ui.tables[c]
        local list = t and t:GetRows() or shown(c, o)
        local sum, cost = sumOf(list)
        local roi = cost > 0 and math.floor(sum / cost * 100 + 0.5) or 0
        ui.sum:SetText(string.format(c == "craft" and L.FAB_HEAD or L.DEAL_HEAD, #list, AH.Money(cost), AH.Money(sum), roi))
    end
    ui.refresh:SetEnabled(not job)
end

local function paintFilters(o)
    ui.vendor:SetChecked(o.vendor)
    ui.mine:SetChecked(o.craftMine)
    ui.pct:Refresh()
    ui.fresh:Refresh()
    local ok, focus = pcall(ui.min.HasFocus, ui.min)
    if not (ok and focus == true) then ui.min:SetValue(plainMoney(o.minProfit)) end
    ui.sortSel:Refresh()
end

local function refresh(page)
    if not ui.page then return end
    local o = opts()
    if not o then return end
    paintFilters(o)
    paintList()
    paintHead(o)
end

local function show(page, sub)
    local c = CAT_OF[sub] or "resale"
    local o = opts()
    if o then o.cat = c end
    if ui.cat ~= c then ui.lastKey = nil end
    ui.cat = c
    for k, t in pairs(ui.tables) do t:SetShown(k == c) end
    ui.sig = nil
    ui.barsFor = nil
    layoutHead()
    layoutFilters()
    if not job and (dirty or not builtAt or GetTime() - builtAt > 60) then startSearch(false) end
end

local function countOf(c)
    return #shown(c, opts())
end

local function subs()
    return {
        { key = "resale", label = L.DEAL_SUB_RESALE, badge = tostring(countOf("resale")) },
        { key = "de", label = L.DEAL_SUB_DE, badge = tostring(countOf("de")) },
        { key = "fab", label = L.DEAL_SUB_FAB, badge = tostring(countOf("craft")) },
    }
end

-- badge du menu : nombre de bons plans en vert ; rien a 0 (comme les
-- autres pages)
local function badge()
    if not builtAt then return nil end
    local n = countOf("resale") + countOf("de") + countOf("craft")
    if n == 0 then return nil end
    return BADGE_HEX .. n .. "|r"
end

if AH.AddPage then
    AH.AddPage({ key = "deals", order = 10, label = function() return L.DEAL_PAGE end,
                 badge = badge, subs = subs, build = build, show = show, refresh = refresh })
end

---------------------------------------------------------------------------
-- Accueil : tuile et tache
---------------------------------------------------------------------------

-- le meilleur bon plan (profit), toutes listes montrees
local function best()
    local o, top = opts(), nil
    for _, c in ipairs(CATS) do
        for _, d in ipairs(shown(c, o)) do
            if not top or d.profit > top.profit then top = d end
        end
    end
    return top
end

local function tile()
    -- jamais cherche (ou base changee depuis longtemps) : la recherche part
    if not job and (not builtAt or (dirty and GetTime() - builtAt > 60)) then startSearch(false) end
    local n = countOf("resale") + countOf("de") + countOf("craft")
    local b = best()
    local sub
    if b then
        sub = string.format(L.DEAL_TILE_BEST, GOOD_HEX .. "+" .. AH.Money(b.profit) .. "|r")
    elseif job then
        sub = string.format(L.DEAL_SCANNING, progress())
    else
        sub = L.DEAL_TILE_NONE
    end
    return { label = L.DEAL_PAGE, value = tostring(n), sub = sub }
end

-- tache : le meilleur bon plan. Clic sur la ligne : sa liste (sous-entree
-- du bon plan, pas la derniere vue). Icone : l objet a acheter (fil
-- d achat) ; fabrication : l objet fabrique, sans clic (l acheter n est
-- pas le bon plan : le bouton, comme le texte, vise les composants)
local function todo()
    local b = best()
    if not b then return {} end
    local name = AH.QualityHex(b.id) .. AH.ItemLabel(b.id) .. "|r"
    local sub
    if b.kind == "craft" then
        sub = string.format(L.FAB_TODO_SUB, b.q, AH.Money(b.cost), roundRoi(b))
    else
        sub = string.format(L.DEAL_TODO_SUB, b.q, AH.Money(topOf(b)), roundRoi(b))
    end
    local e = { text = string.format(L.DEAL_TODO, name, GOOD_HEX .. "+" .. AH.Money(b.profit) .. "|r"), sub = sub,
                button = L.DEAL_TODO_BTN, onClick = function() findDeal(b) end, prio = 50,
                page = "deals", pageSub = SUB_OF[listOf(b)] }
    if b.kind == "craft" then
        e.icon = ns.ItemIcon and ns.ItemIcon(b.id) or nil
    else
        e.item = b.id
    end
    return { e }
end

if AH.AddSummary then
    AH.AddSummary({ key = "deals", order = 30, page = "deals", tile = tile, todo = todo })
end

---------------------------------------------------------------------------
-- Recherche en fond, annonce, reglages /corp hv
---------------------------------------------------------------------------

-- la base change (scan, recherches) : la liste sera refaite a l ouverture
if ns.AHListen then ns.AHListen(function() dirty = true end) end

-- apres un scan complet : recherche et annonce
ns.AHScanDoneHooks = ns.AHScanDoneHooks or {}
table.insert(ns.AHScanDoneHooks, function() startSearch(true) end)

-- recherche par tranches, meme page fermee ; reglage change : relance
local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function()
    if InCombatLockdown() then return end
    if pendingAt and not job and GetTime() >= pendingAt then startSearch(false) end
    if job then stepSearch() end
end)

-- case dans le panneau /corp hv
ns.AHPanelHooks = ns.AHPanelHooks or {}
table.insert(ns.AHPanelHooks, function(panel, form)
    form:Header(L.DEAL_SEC)
    form:Check(L.DEAL_OPT_ANNOUNCE, function() local o = opts() return o and o.announce end, function(v)
        local o = opts()
        if o then o.announce = v end
    end)
    -- dez : chance mini que les exemplaires achetes remboursent l achat
    form:Number(L.DEAL_OPT_SAFE, function() local o = opts() return o and o.deSafe or 60 end, function(v)
        local o = opts()
        if o then o.deSafe = v end
        dirty = true
    end, 0, 95, 5)
    local btn = ns.UI.Button(panel, "", 200, function(self)
        local o = opts()
        if o then
            wipe(o.ignore)
            wipe(o.ignoreDE)
            wipe(o.ignoreCraft)
        end
        dirty = true
        self:SetText(string.format(L.DEAL_RESET_IGNORE, 0))
    end)
    btn:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, form.y - 2)
    form.y = form.y - 30
    table.insert(form.refreshers, function()
        local o = opts()
        local n = 0
        for _ in pairs(o and o.ignore or {}) do n = n + 1 end
        for _ in pairs(o and o.ignoreDE or {}) do n = n + 1 end
        for _ in pairs(o and o.ignoreCraft or {}) do n = n + 1 end
        btn:SetText(string.format(L.DEAL_RESET_IGNORE, n))
        btn:SetEnabled(n > 0)
    end)
end)

-- banc d essai
AH._deals = { step = stepSearch, list = function(c) return deals[c or "resale"] end, job = function() return job end,
              ui = function() return ui end, best = best, feed = itemFeed, shop = shopDeal, find = findDeal,
              ignore = ignoreDeal, pending = function() return pendingAt end, tile = tile, todo = todo }
