--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : page « Dez en gros » de la vue plein format
    (Plein.lua : cle bulkde, ordre 15, badge = nombre d objets trouves)

    14/12 : pour « gambler » des composants d enchantement. Les armures et
    armes qui se desenchantent (Desenchant.lua), en vente en grosse
    quantite a peu pres au prix de leur desenchantement moyen : on en
    achete beaucoup, on les desenchante (module Dez), la moyenne fait le
    reste et les resultats rares (eclats) font le gain.
    Dans les prix recents de la base (scan complet ou recherches de moins
    de N minutes, 120 par defaut), pour chaque objet desenchantable dont
    les composants ont tous un prix : les exemplaires de l echelle des prix
    du dernier releve jusqu a X % de sa valeur moyenne de desenchantement
    (100 % par defaut, de 10 a 200) ; l objet est garde s il y en a au
    moins N (10 par defaut). Valeur brute : composants au prix de vente
    actuel, sans la commission de 5 % (on les garde souvent pour
    enchanter ; Bons plans > Desenchantement compte la commission).
    Pour les exemplaires a acheter : prix moyen, % du dez, valeur totale
    et gain espere (valeur - cout, proche de 0 : c est un tirage), chance
    que le tout rembourse l achat et total atteint 3 fois sur 4
    (AH.DEChance), composants attendus en moyenne et, pour les resultats
    rares (moins d 1 fois sur 4), la chance d en avoir au moins un.
    Filtres d affichage (sans nouvelle recherche) : nom, qualite (toutes,
    vertes, bleues, violettes), composant vise (ceux que peuvent donner
    les objets trouves, le plus cher d abord). Colonne « Vise » : nombre
    moyen de ce composant ; sans composant vise, celui du resultat le plus
    precieux de l objet. Reglages de recherche (nouvelle recherche 0,6 s
    plus tard) : % du dez, quantite mini, age maxi des prix. Base :
    CorpUIDB.auction.bulkde (pct, minQty, fresh, quality, target, ignore,
    tsort).
    Tableau a colonnes triables (tri garde ; quantite d abord), bandeau
    de la ligne choisie : echelle des prix (vert = a acheter, ligne or =
    dez moyen), « Tirage », « Valeur », age des prix, boutons « Chercher
    dans l HV » (AH.StartFeed : fil d achat, les suivants du tableau en
    « Ensuite », « Ignorer celui-ci »), « Liste d achats » (liste « Dez en
    gros » : quantite et prix max), « Ignorer ». Raccourcis : Maj-clic ou
    double-clic = chercher dans l HV, clic droit = ignorer. Achat chez
    Blizzard (interdit aux addons).
    Recherche par tranches (quelques centaines d objets par image, 4 ms
    au plus, jamais en combat) a l ouverture de la page (resultats de
    plus d une minute, ou base changee), apres un scan complet, au bouton
    Actualiser et apres un changement de reglage. /corp hv : oublier les
    objets ignores.
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local AH = ns.AH
local num = AH.num

local PAGE = "bulkde"
local SLICE = 300           -- objets examines par image
local BUDGET_MS = 4         -- et au plus 4 ms par image
local MAX_ROWS = 200        -- objets gardes (les plus grosses quantites)
local DELAY = 0.6           -- reglage change : nouvelle recherche 0,6 s apres
local DOUBLE = 0.4          -- double-clic : au plus 0,4 s entre deux clics
local RARE = 0.25           -- resultat rare : chance d en avoir au moins un
local ROW_H = AH.ROW_H or 24
local TOP_TABLE = 80        -- titre (20) + deux rangees de filtres
local DETAIL_H = 172
local EXTRA_W = 300         -- echelle des prix, a droite du bandeau
local MAX_BARS = 14
local GREEN = { 0.31, 0.75, 0.40 }     -- a acheter
local IDLE = { 0.23, 0.23, 0.27 }      -- annonces plus cheres
local GRAY = "|cff9d98a8"
local GOOD_HEX = (AH.Hex and AH.TINT and AH.TINT.good and AH.Hex(AH.TINT.good)) or "|cff70e08a"
local BAD_HEX = (AH.Hex and AH.TINT and AH.TINT.bad and AH.Hex(AH.TINT.bad)) or "|cffff6b6b"
local MINUS = "\226\136\146"           -- signe moins (−)
local QUALITIES = { 0, 2, 3, 4 }       -- 0 : toutes
local Q_TEXT = { [0] = "BDE_Q_ALL", [2] = "BDE_Q_2", [3] = "BDE_Q_3", [4] = "BDE_Q_4" }

local function opts()
    local db = AH.DB()
    if not db then return nil end
    if type(db.bulkde) ~= "table" then db.bulkde = {} end
    local o = db.bulkde
    if type(o.pct) ~= "number" then o.pct = 100 end
    if type(o.minQty) ~= "number" then o.minQty = 10 end
    if type(o.fresh) ~= "number" then o.fresh = 120 end
    if not Q_TEXT[o.quality] then o.quality = 0 end
    if type(o.target) ~= "number" then o.target = 0 end
    if type(o.ignore) ~= "table" then o.ignore = {} end
    if type(o.tsort) ~= "table" then o.tsort = {} end
    return o
end
AH.BulkDEOpts = opts

---------------------------------------------------------------------------
-- Calcul
---------------------------------------------------------------------------

local function qualityOf(id)
    local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if type(info) ~= "function" then return nil end
    local ok, name, _, q = pcall(info, id)
    if ok and name then return num(q) end
end

-- un objet : exemplaires a acheter jusqu a X % du dez moyen, au moins N ;
-- mats = { [composant] = { n = nombre moyen, p = chance par dez } }, order
-- = composants du plus probable au moins probable, jack = le plus precieux
local function evaluate(id, o)
    if o.ignore[id] then return nil end
    local v = ns.AHValues and ns.AHValues(id, true)
    if not v or (num(v.age) or math.huge) > o.fresh * 60 then return nil end
    local dist = AH.DEDist and AH.DEDist("item:" .. id)
    if not (dist and dist.missing == 0 and dist.mean > 0) then return nil end
    local limit = dist.mean * o.pct / 100
    local q, cost, top = 0, 0, 0
    for _, lv in ipairs(v.lad or { { v.min, v.qty } }) do
        local p, n = num(lv[1]), num(lv[2])
        if not (p and n) or p > limit then break end
        q, cost, top = q + n, cost + p * n, p
    end
    if q <= 0 or q < o.minQty then return nil end
    local mats, order, jack, jackV = {}, {}, nil, -1
    for _, part in ipairs(dist.parts or {}) do
        local mid, pr, mq = num(part[1]), num(part[2]), num(part[3])
        if mid and pr and mq and pr > 0 then
            if not mats[mid] then
                mats[mid] = { n = 0, p = 0 }
                order[#order + 1] = mid
            end
            mats[mid].n = mats[mid].n + q * pr * mq
            mats[mid].p = mats[mid].p + pr
            local per = (num(part.value) or 0) * mq
            if per > jackV then jack, jackV = mid, per end
        end
    end
    local value = q * dist.mean
    local chance, low = AH.DEChance(dist, q, cost)
    return { id = id, q = q, cost = cost, top = top, avg = cost / q, mean = dist.mean,
             ratio = cost / q / dist.mean * 100, value = value, gain = value - cost,
             chance = chance or 0, low = low or 0, seen = v.seen, quality = qualityOf(id),
             mats = mats, order = order, jack = jack }
end
AH.BulkDEOf = evaluate

local found = {}              -- resultat de la derniere recherche
local job                     -- recherche en cours { ids, i, found }
local builtAt                 -- fin de la derniere recherche (GetTime)
local dirty = true            -- base changee depuis
local version = 0             -- change a chaque nouvelle liste
local pendingAt               -- reglage change : nouvelle recherche a cette heure
local total = 0

-- objets de la base, figes au debut (la base change pendant la recherche)
local function itemIds()
    local ids, id = {}, ns.AHNextItem and ns.AHNextItem(nil)
    while id do
        ids[#ids + 1] = id
        id = ns.AHNextItem(id)
    end
    return ids
end

local function startSearch()
    local o = opts()
    if not o or not ns.AHNextItem then return end
    local ids = itemIds()
    job = { ids = ids, i = 0, found = {} }
    total = #ids
    pendingAt = nil
    dirty = false
end
AH.BulkDESearch = startSearch

local function progress()
    if not job then return 100 end
    return total > 0 and math.min(100, math.floor(job.i * 100 / total)) or 0
end

local function finish()
    local list = job.found
    table.sort(list, function(a, b)
        if a.q ~= b.q then return a.q > b.q end
        return a.id < b.id
    end)
    while #list > MAX_ROWS do table.remove(list) end
    found = list
    job = nil
    builtAt = GetTime()
    version = version + 1
    AH.Refresh(PAGE)
end

local function stepSearch()
    if not job then return end
    local o = opts()
    if not o then job = nil return end
    local clock = debugprofilestop
    local t0 = clock and clock()
    for _ = 1, SLICE do
        if t0 and clock() - t0 > BUDGET_MS then return end
        job.i = job.i + 1
        local id = job.ids[job.i]
        if id == nil then finish() return end
        local d = evaluate(id, o)
        if d then job.found[#job.found + 1] = d end
    end
end

local function schedule()
    dirty = true
    pendingAt = GetTime() + DELAY
end

---------------------------------------------------------------------------
-- Filtres d affichage
---------------------------------------------------------------------------

local ui = { filter = "" }

-- minuscules UTF-8 des majuscules courantes des 10 langues (string.lower
-- ne change que l ASCII), puis casse et accents si le client sait le faire
local function lowerLatin(b)
    local n = b:byte()
    if n == 151 then return nil end                             -- × : garde
    return "\195" .. string.char(n + 32)
end
local function lowerCyr(b)
    local n = b:byte()
    if n < 144 then return "\209" .. string.char(n + 16) end
    if n < 160 then return "\208" .. string.char(n + 32) end
    return "\209" .. string.char(n - 32)
end
local function normName(s)
    s = string.lower(AH.str(s) or "")
    s = s:gsub("\195([\128-\158])", lowerLatin)
    s = s:gsub("\197\146", "\197\147")
    s = s:gsub("\208([\128-\175])", lowerCyr)
    local f = ui.caip
    if f then
        local ok, r = pcall(f, s)
        if ok and type(r) == "string" then return r end
    end
    return s
end
local function probeAccents()
    ui.caip = false
    local f = CaseAccentInsensitiveParse
    if type(f) ~= "function" then return end
    local ok1, a = pcall(f, "\195\137toffe")
    local ok2, b = pcall(f, "etoffe")
    if ok1 and ok2 and type(a) == "string" and a ~= "" and a == b then ui.caip = f end
end

-- liste montree : qualite, composant vise, nom
local function shown(o)
    local out, pat = {}, ui.filter
    for _, d in ipairs(found) do
        if (o.quality == 0 or d.quality == o.quality) and (o.target == 0 or d.mats[o.target])
            and (pat == "" or normName(AH.ItemLabel(d.id) or ""):find(pat, 1, true)) then
            out[#out + 1] = d
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Textes
---------------------------------------------------------------------------

local function topOf(d) return math.ceil(d.top or 0) end
local function ratioOf(d) return math.floor((d.ratio or 0) + 0.5) end
local function chanceOf(d) return math.floor((d.chance or 0) * 100 + 0.5) end

local function decimal(v)
    local sep = DECIMAL_SEPARATOR
    if type(sep) ~= "string" or (issecretvalue and issecretvalue(sep)) or sep == "" then sep = "." end
    return (string.format("%.1f", v):gsub("%.", function() return sep end))
end

-- nombre moyen : entier a partir de 10, sinon une decimale ("0,4")
local function countText(n)
    if n >= 10 then return tostring(math.floor(n + 0.5)) end
    local t = decimal(n)
    return (t:gsub("[%.,]0$", ""))
end

-- pourcentage d une chance : "99", "0,5", "100" seulement si sur
local function pctText(p)
    local v = p * 100
    if v >= 99.5 and p < 1 then return "99" end
    if v >= 1 or v == 0 then return tostring(math.floor(v + 0.5)) end
    return decimal(v)
end

local function signedMoney(c)
    if c >= 0 then return GOOD_HEX .. "+" .. AH.Money(c) .. "|r" end
    return BAD_HEX .. MINUS .. AH.Money(-c) .. "|r"
end

local function matName(mid) return (ns.ItemName and ns.ItemName(mid)) or AH.ItemLabel(mid) end

-- composant de la colonne « Vise » : le composant choisi, sinon le plus precieux
local function targetOf(d)
    local o = opts()
    local mid = (o and o.target ~= 0) and o.target or d.jack
    local e = mid and d.mats[mid]
    if e then return e, mid end
end

-- chance d avoir au moins un composant mid sur les q desenchantements
local function atLeastOne(d, e) return 1 - (1 - math.min(1, e.p)) ^ d.q end

-- « ~90 Poussiere etrange, ~24 Essence..., ~6 Eclat... (au moins 1 : 99 %) »
local function drawText(d)
    local parts = {}
    for _, mid in ipairs(d.order) do
        local e = d.mats[mid]
        local t = string.format(L.BDE_DRAW_PART, countText(e.n), matName(mid))
        if e.p < RARE then t = string.format(L.BDE_DRAW_RARE, t, pctText(atLeastOne(d, e))) end
        parts[#parts + 1] = t
    end
    return table.concat(parts, ", ")
end

-- age court d un releve : "12 min", "3 h", "2 j" (DEAL_SEEN porte le « il y a »)
local function ageText(seen)
    seen = num(seen)
    local now = time and num(time())
    if not (seen and now) then return "?" end
    local dt = math.max(0, now - seen)
    if dt < 3600 then return string.format(L.DEAL_AGE_MIN, math.max(1, math.floor(dt / 60))) end
    if dt < 86400 then return string.format(L.DEAL_AGE_H, math.floor(dt / 3600)) end
    return string.format(L.DEAL_AGE_D, math.floor(dt / 86400))
end

local function safeHex(p) return p >= 80 and GOOD_HEX or p >= 50 and "|cffffd100" or "|cffff9a40" end

local function emptyText()
    local o = opts()
    if job then return string.format(L.DEAL_SCANNING, progress()) end
    if #found > 0 and o and #shown(o) == 0 then return L.DEAL_EMPTY_FILTER end
    return L.BDE_EMPTY
end

-- infobulle d une ligne : resultats possibles, puis ce que donnent les
-- exemplaires a acheter
local function rowTip(owner, d)
    if type(d) ~= "table" then return end
    local M = AH.Money
    local extra = { { "|cffc080ff" .. string.format(L.BDE_TIP_DE, M(d.mean)) .. "|r" } }
    for _, l in ipairs(AH.DELines and AH.DELines("item:" .. d.id) or {}) do extra[#extra + 1] = l end
    extra[#extra + 1] = { string.format(L.BDE_TIP_BUY, d.q, M(topOf(d)), M(d.avg), ratioOf(d)), 1, 0.82, 0 }
    extra[#extra + 1] = { string.format(L.BDE_TIP_DRAW, d.q), 0.85, 0.85, 0.85 }
    for _, mid in ipairs(d.order) do
        local e = d.mats[mid]
        local t = string.format(L.BDE_DRAW_PART, countText(e.n), matName(mid))
        if e.p < RARE then t = string.format(L.BDE_DRAW_RARE, t, pctText(atLeastOne(d, e))) end
        extra[#extra + 1] = { "  " .. t, 0.85, 0.85, 0.85 }
    end
    extra[#extra + 1] = { string.format(L.BDE_VALUE_TEXT, M(d.value), signedMoney(d.gain), M(d.low), chanceOf(d)), 1, 1, 1 }
    extra[#extra + 1] = { L.BDE_TIP_CLICK, 0.7, 0.7, 0.7 }
    AH.ItemTip(owner, d.id, extra)
end

---------------------------------------------------------------------------
-- Actions : ignorer, fil d achat, liste d achats
---------------------------------------------------------------------------

local function ignoreRow(d)
    if type(d) ~= "table" then return end
    local o = opts()
    if o then o.ignore[d.id] = true end
    for k = #found, 1, -1 do
        if found[k].id == d.id then table.remove(found, k) end
    end
    version = version + 1
    ns.Say(string.format(L.BDE_IGNORED, AH.ItemLabel(d.id)))
    AH.Refresh(PAGE)
end

local nextFeeds

local function feedOf(d)
    return { id = d.id, qty = d.q, max = topOf(d), resale = d.mean, cut = 0,
             label = string.format(L.BDE_FEED, ratioOf(d), chanceOf(d)), profit = d.gain,
             source = PAGE, page = PAGE,
             nextFn = function() return nextFeeds(d) end,
             onIgnore = function() ignoreRow(d) end }
end

-- les suivants de d dans l ordre du tableau (objets de la derniere
-- recherche : un objet disparu depuis n y est plus), 10 au plus
nextFeeds = function(d)
    local o = opts()
    if not o then return {} end
    local cur = {}
    for _, x in ipairs(found) do cur[x.id] = x end
    local rows = (ui.table and #ui.table:GetRows() > 0) and ui.table:GetRows() or shown(o)
    local out, after = {}, false
    for _, x in ipairs(rows) do
        local now = cur[x.id]
        if after and now and #out < 10 then out[#out + 1] = feedOf(now) end
        if x.id == d.id then after = true end
    end
    if not after then
        for _, x in ipairs(rows) do
            local now = cur[x.id]
            if now and x.id ~= d.id and #out < 10 then out[#out + 1] = feedOf(now) end
        end
    end
    return out
end

local function findRow(d)
    if type(d) ~= "table" then return end
    local f = feedOf(d)
    if AH.StartFeed then AH.StartFeed(f) elseif AH.Search then AH.Search(f.id) end
end

-- liste d achats « Dez en gros » (creee au besoin) : quantite et prix max
local function shopRow(d)
    if type(d) ~= "table" then return end
    local s = AH.ShopDB and AH.ShopDB()
    if not (s and type(s.lists) == "table") then return end
    local name, idx = L.BDE_SHOP_LIST, nil
    for i, l in ipairs(s.lists) do
        if l.name == name then idx = i break end
    end
    if not idx then
        s.lists[#s.lists + 1] = { name = name, items = {} }
        idx = #s.lists
    end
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

---------------------------------------------------------------------------
-- Bandeau de detail
---------------------------------------------------------------------------

local function detailLines(d)
    return { GRAY .. L.BDE_DRAW .. "|r " .. drawText(d),
             GRAY .. L.BDE_VALUE .. "|r " .. string.format(L.BDE_VALUE_TEXT, AH.Money(d.value), signedMoney(d.gain),
                                                            AH.Money(d.low), chanceOf(d)),
             GRAY .. string.format(L.DEAL_SEEN, ageText(d.seen)) .. "|r" }
end

-- echelle des prix du dernier releve : vertes jusqu au prix max
local function paintBars(d)
    if ui.barsFor == d then return end
    ui.barsFor = d
    local v = ns.AHValues and ns.AHValues(d.id, true)
    local lad = v and (v.lad or { { v.min, v.qty } }) or {}
    local top, list, sumQ, hi, buys = d.top or 0, {}, 0, 0, 0
    for _, lv in ipairs(lad) do
        local p, q = num(lv[1]), num(lv[2])
        if not (p and q) or #list >= MAX_BARS then break end
        local buy = p <= top
        if not buy and (#list >= buys + 6 or p > d.mean * 3) then break end
        if buy then buys = buys + 1 end
        list[#list + 1] = { v = p, q = q, color = buy and GREEN or IDLE, tip = string.format(L.DEAL_BAR_TIP, q, AH.Money(p)) }
        sumQ = sumQ + q
        if p > hi then hi = p end
    end
    local minW = sumQ / 30
    for _, e in ipairs(list) do e.w = math.max(e.q, minW) end
    local right = string.format(L.DEAL_BARS_DE, AH.Money(d.mean))
    ui.bars:SetValues(list, { min = 0, max = math.max(d.mean, hi) * 1.08, line = d.mean, lineTip = right })
    ui.caption:SetText(L.DEAL_BARS_CAPTION)
    ui.legLeft:SetText(string.format(L.DEAL_BARS_BUY, AH.Money(topOf(d))))
    ui.legRight:SetText("|cffffd140- -|r " .. right)
end

local function ignoreAndNext(d)
    local t = ui.table
    local _, idx = nil, nil
    if t then _, idx = t:GetSelected() end
    ignoreRow(d)
    if not t then return end
    ui.paint(true)
    local rows = t:GetRows()
    local nxt = idx and (rows[idx] or rows[#rows])
    if nxt then t:Select(nxt.id) end
end

local function buttons()
    if not ui.btns then
        ui.btns = {
            { text = L.DEAL_BTN_FIND, tip = L.DEAL_BTN_FIND_TIP, onClick = function() findRow(ui.cur) end },
            { text = L.DEAL_BTN_SHOP, tip = string.format(L.DEAL_BTN_SHOP_TIP, L.BDE_SHOP_LIST),
              onClick = function() shopRow(ui.cur) end },
            { text = L.DEAL_BTN_IGNORE, tip = L.BDE_IGNORE_TIP,
              onClick = function() if ui.cur then ignoreAndNext(ui.cur) end end },
        }
    end
    return ui.btns
end

local function paintDetail(d)
    local det = ui.detail
    if not det then return end
    ui.cur = type(d) == "table" and d or nil
    if not ui.cur then
        ui.barsFor = nil
        det:SetEmpty(emptyText())
        return
    end
    det:SetItem(d.id, nil, string.format(L.BDE_SUB, d.q, AH.Money(topOf(d)), ratioOf(d), AH.Money(d.mean)))
    det:SetLines(detailLines(d))
    paintBars(d)
    det:SetButtons(buttons())
end

---------------------------------------------------------------------------
-- Tableau
---------------------------------------------------------------------------

local function targetCell(d)
    local e, mid = targetOf(d)
    if not e then return "" end
    local icon = ns.ItemIcon and ns.ItemIcon(mid)
    local t = "~" .. countText(e.n)
    if icon then t = "|T" .. icon .. ":14:14|t " .. t end
    return t
end

local function cols()
    return {
        { key = "name", title = L.DEAL_COL_ITEM, width = 0, min = 110,
          item = function(d) return d.id end, sortKey = function(d) return AH.ItemLabel(d.id) end },
        { key = "qty", title = L.DEAL_COL_BUY, width = 96, firstDesc = true, headTip = L.BDE_QTY_HEAD,
          text = function(d) return string.format(L.DEAL_BUY_CELL, d.q, AH.Money(topOf(d))) end,
          sortKey = function(d) return d.q end },
        { key = "avg", title = L.BDE_COL_AVG, width = 64, align = "RIGHT", firstDesc = false,
          text = function(d) return AH.Money(d.avg) end, sortKey = function(d) return d.avg end },
        { key = "de", title = L.DEAL_COL_DE, width = 64, align = "RIGHT", headTip = L.BDE_DE_HEAD,
          text = function(d) return AH.Money(d.mean) end, sortKey = function(d) return d.mean end },
        { key = "ratio", title = L.BDE_COL_RATIO, width = 44, align = "RIGHT", firstDesc = false, headTip = L.BDE_RATIO_HEAD,
          text = function(d)
              local r = ratioOf(d)
              local hex = r <= 90 and GOOD_HEX or r <= 100 and "|cffffd100" or "|cffff9a40"
              return hex .. string.format(L.DEAL_ROI, r) .. "|r"
          end,
          sortKey = function(d) return d.ratio end },
        { key = "gain", title = L.BDE_COL_GAIN, width = 68, align = "RIGHT", headTip = L.BDE_GAIN_HEAD,
          text = function(d) return signedMoney(d.gain) end, sortKey = function(d) return d.gain end },
        { key = "chance", title = L.BDE_COL_CHANCE, width = 46, align = "RIGHT", headTip = L.BDE_CHANCE_HEAD,
          text = function(d) local p = chanceOf(d) return safeHex(p) .. string.format(L.DEAL_ROI, p) .. "|r" end,
          sortKey = function(d) return d.chance end },
        { key = "target", title = L.BDE_COL_TARGET, width = 56, align = "RIGHT", headTip = L.BDE_TARGET_HEAD,
          text = targetCell, sortKey = function(d) local e = targetOf(d) return e and e.n or 0 end },
    }
end

-- clic droit = ignorer, Maj-clic ou double-clic = chercher dans l HV
local function rowClick(d, button)
    if button == "RightButton" then
        ignoreAndNext(d)
        return
    end
    if IsShiftKeyDown and IsShiftKeyDown() then
        ui.lastAt = 0
        findRow(d)
        return
    end
    local now = GetTime()
    if ui.lastKey == d.id and now - (ui.lastAt or 0) <= DOUBLE then
        ui.lastAt = 0
        findRow(d)
    else
        ui.lastKey, ui.lastAt = d.id, now
    end
end

local function makeTable(page)
    local o = opts()
    local t = AH.Table(page, {
        rowH = ROW_H,
        cols = cols(),
        sort = { col = "qty", desc = true },
        store = o and o.tsort or nil,
        key = function(d) return d.id end,
        onSelect = function(row) paintDetail(row) end,
        onClick = rowClick,
        onEnter = rowTip,
        empty = emptyText,
        foot = L.BDE_FOOT,
    })
    t:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -TOP_TABLE)
    t:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, DETAIL_H + 8)
    ui.table = t
end

-- nouvelles donnees si la liste, le filtre, la qualite ou le composant
-- vise ont change (sinon rien : le tri reste)
local function paintList(force)
    local t, o = ui.table, opts()
    if not (t and o) then return end
    local sig = version .. "|" .. ui.filter .. "|" .. o.quality .. "|" .. o.target
    if force or sig ~= ui.sig then
        ui.sig = sig
        t:SetData(shown(o))
        paintDetail((t:GetSelected()))
    elseif #t:GetRows() == 0 then
        t:Refresh()
        paintDetail(nil)
    elseif ui.cur then
        paintDetail(ui.cur)
    end
end
ui.paint = paintList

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

local function qualityOptions()
    local out = {}
    for _, q in ipairs(QUALITIES) do out[#out + 1] = { value = q, text = L[Q_TEXT[q]] } end
    return out
end
local function qualityGet() local o = opts() return o and o.quality or 0 end
local function qualitySet(v)
    local o = opts()
    if o and Q_TEXT[v] then o.quality = v end
    paintList()
end

-- composants que peuvent donner les objets trouves (le plus cher d abord),
-- et le composant choisi meme s il n y est plus
local function targetOptions()
    local o, seen, mats = opts(), {}, {}
    for _, d in ipairs(found) do
        for _, mid in ipairs(d.order) do
            if not seen[mid] then
                seen[mid] = true
                mats[#mats + 1] = mid
            end
        end
    end
    if o and o.target ~= 0 and not seen[o.target] then mats[#mats + 1] = o.target end
    local val = {}
    for _, mid in ipairs(mats) do val[mid] = (ns.AHSource and num(ns.AHSource(mid, "sell"))) or 0 end
    table.sort(mats, function(a, b)
        if val[a] ~= val[b] then return val[a] > val[b] end
        return a < b
    end)
    local out = { { value = 0, text = L.BDE_T_ALL } }
    for _, mid in ipairs(mats) do out[#out + 1] = { value = mid, text = matName(mid) } end
    return out
end
local function targetGet() local o = opts() return o and o.target or 0 end
local function targetSet(v)
    local o = opts()
    if o and type(v) == "number" then o.target = v end
    paintList()
    if ui.table then ui.table:Refresh() end
end

local function pctGet() local o = opts() return o and o.pct or 100 end
local function pctSet(v)
    local o = opts()
    if o then o.pct = math.floor(v) end
    schedule()
end
local function minGet() local o = opts() return o and o.minQty or 10 end
local function minSet(v)
    local o = opts()
    if o then o.minQty = math.max(1, math.floor(v)) end
    schedule()
end
local function freshGet() local o = opts() return o and o.fresh or 120 end
local function freshSet(v)
    local o = opts()
    if o then o.fresh = math.max(1, math.floor(v)) end
    schedule()
end

local function label(page, text)
    local fs = AH.Label(page, text, "GameFontHighlightSmall")
    fs:SetTextColor(C.text[1], C.text[2], C.text[3])
    fs:SetJustifyV("MIDDLE")
    return fs
end

local function buildFilters(page)
    ui.name = (AH.SearchField or AH.Field)(page, AH.FILTER_W or 150, L.DEAL_FILTER_HINT, onFilter)
    ui.quality = ns.UI.Select(page, 120, qualityOptions, qualityGet, qualitySet, function() ui.quality:Refresh() end)
    ui.target = ns.UI.Select(page, 180, targetOptions, targetGet, targetSet, function() ui.target:Refresh() end)
    ui.refresh = ns.UI.Button(page, L.DEAL_REFRESH, 84, function() startSearch() end)
    ui.refresh:SetHeight(22)
    ui.refresh:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -26)
    ui.upPre = label(page, L.BDE_UPTO)
    ui.pct = AH.Stepper(page, 64, pctGet, pctSet, 10, 200, 5, "%d")
    ui.upPost = label(page, L.DEAL_UNDER_DE)
    ui.minPre = label(page, L.BDE_MIN_PRE)
    ui.min = AH.Stepper(page, 64, minGet, minSet, 1, 1000, 1, "%d")
    ui.minPost = label(page, L.BDE_MIN_POST)
    ui.freshPre = label(page, L.DEAL_FRESH_PRE)
    ui.fresh = AH.Stepper(page, 64, freshGet, freshSet, 5, 2880, 5, "%d")
    ui.freshPost = label(page, L.DEAL_FRESH_POST)
end

-- place un controle (texte : boite de w x 22) ; rend son bord droit
local function put(w, x, y, width, isText)
    w:ClearAllPoints()
    w:SetPoint("TOPLEFT", ui.page, "TOPLEFT", x, y)
    if isText then w:SetPoint("BOTTOMRIGHT", ui.page, "TOPLEFT", x + width, y - 22) end
    return x + width
end

local function textW(fs) return math.ceil((AH.TextWidth(fs) or 40) + 2) end

-- deux rangees de filtres (textes mesures : les langues n ont pas la meme
-- longueur)
local function layoutFilters()
    local y1, y2 = -26, -52
    local x = put(ui.name, 0, y1 - 1, AH.FILTER_W or 150) + 14
    x = put(ui.quality, x, y1, 120) + 10
    put(ui.target, x, y1, 180)
    x = put(ui.upPre, 0, y2, textW(ui.upPre), true) + 6
    x = put(ui.pct, x, y2 - 1, 64) + 6
    x = put(ui.upPost, x, y2, textW(ui.upPost), true) + 18
    x = put(ui.minPre, x, y2, textW(ui.minPre), true) + 6
    x = put(ui.min, x, y2 - 1, 64) + 6
    x = put(ui.minPost, x, y2, textW(ui.minPost), true) + 18
    x = put(ui.freshPre, x, y2, textW(ui.freshPre), true) + 6
    x = put(ui.fresh, x, y2 - 1, 64) + 6
    put(ui.freshPost, x, y2, textW(ui.freshPost), true)
end

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------

local function buildHead(page)
    local title = page:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    if ns.UI.HeadFont then ns.UI.HeadFont(title, AH.TITLE_SIZE or 16) end
    title:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText(L.BDE_PAGE)
    ui.title = title
    ui.sum = AH.Label(page, "", "GameFontHighlightSmall")
    ui.sum:SetJustifyH("RIGHT")
end

local function layoutHead()
    local tw = math.min(textW(ui.title), 300)
    ui.title:ClearAllPoints()
    ui.title:SetPoint("TOPLEFT", ui.page, "TOPLEFT", 0, 0)
    ui.title:SetPoint("BOTTOMRIGHT", ui.page, "TOPLEFT", tw, -20)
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
    makeTable(page)
    local det = AH.Detail(page, DETAIL_H)
    det:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
    det:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    det:SetExtraWidth(EXTRA_W)
    ui.detail = det
    buildExtra(det)
end

local function paintHead()
    if job then
        ui.sum:SetText(string.format(L.DEAL_SCANNING, progress()))
    else
        local rows = ui.table and ui.table:GetRows() or {}
        local q, cost, value = 0, 0, 0
        for _, d in ipairs(rows) do
            q, cost, value = q + d.q, cost + d.cost, value + d.value
        end
        ui.sum:SetText(string.format(L.BDE_HEAD, #rows, q, AH.Money(cost), AH.Money(value)))
    end
    ui.refresh:SetEnabled(not job)
end

local function refresh()
    if not ui.page then return end
    local o = opts()
    if not o then return end
    ui.pct:Refresh()
    ui.min:Refresh()
    ui.fresh:Refresh()
    ui.quality:Refresh()
    ui.target:Refresh()
    paintList()
    paintHead()
end

local function show()
    ui.sig = nil
    ui.barsFor = nil
    layoutHead()
    layoutFilters()
    if not job and (dirty or not builtAt or GetTime() - builtAt > 60) then startSearch() end
end

-- badge du menu : nombre d objets trouves ; rien a 0
local function badge()
    if not builtAt or #found == 0 then return nil end
    return tostring(#found)
end

if AH.AddPage then
    AH.AddPage({ key = PAGE, order = 15, label = function() return L.BDE_PAGE end,
                 badge = badge, build = build, show = show, refresh = refresh })
end

---------------------------------------------------------------------------
-- Recherche en fond, reglages /corp hv
---------------------------------------------------------------------------

if ns.AHListen then ns.AHListen(function() dirty = true end) end

-- apres un scan complet : nouvelle recherche (sans annonce)
ns.AHScanDoneHooks = ns.AHScanDoneHooks or {}
table.insert(ns.AHScanDoneHooks, function() startSearch() end)

local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function()
    if InCombatLockdown() then return end
    if pendingAt and not job and GetTime() >= pendingAt then startSearch() end
    if job then stepSearch() end
end)

ns.AHPanelHooks = ns.AHPanelHooks or {}
table.insert(ns.AHPanelHooks, function(panel, form)
    form:Header(L.BDE_PAGE)
    local btn = ns.UI.Button(panel, "", 200, function(self)
        local o = opts()
        if o then wipe(o.ignore) end
        dirty = true
        self:SetText(string.format(L.DEAL_RESET_IGNORE, 0))
    end)
    btn:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, form.y - 2)
    form.y = form.y - 30
    table.insert(form.refreshers, function()
        local o = opts()
        local n = 0
        for _ in pairs(o and o.ignore or {}) do n = n + 1 end
        btn:SetText(string.format(L.DEAL_RESET_IGNORE, n))
        btn:SetEnabled(n > 0)
    end)
end)

-- banc d essai
AH._bulkde = { step = stepSearch, list = function() return found end, job = function() return job end,
               ui = function() return ui end, feed = feedOf, shop = shopRow, find = findRow, ignore = ignoreRow,
               pending = function() return pendingAt end, shown = function() return shown(opts()) end,
               targets = targetOptions, draw = drawText, target = targetCell }
