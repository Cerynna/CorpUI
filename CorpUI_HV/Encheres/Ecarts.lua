--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : page « Ecarts entre HV » de la vue plein
    format (Plein.lua : cle gap, ordre 16, badge = nombre d objets)

    15/12 : les objets dont le prix est tres different entre l HV de la
    faction et l HV neutre (Baie-du-Butin, Gadgetzan, Long-guet) : acheter
    du cote le moins cher, revendre de l autre. Il faut un scan des deux
    HV (Encheres.lua : une base par HV ; ns.AHValuesIn, ns.AHNextItemIn).
    Pour chaque objet vu dans les deux bases, prix de moins de N heures
    (48 par defaut, /corp hv) des deux cotes, dans les deux sens :
      - revente = plus bas actuel de l HV cher, borne par sa valeur marche
        (on se met au prix de ceux qui y vendent deja) ;
      - a acheter = les exemplaires de l echelle des prix de l HV pas cher
        dont la revente est au moins X % plus chere (50 % par defaut), N au
        plus par objet (20 : l autre HV n en absorbe pas plus d un coup) ;
      - profit = revente apres la commission de l HV ou l on revend (5 %
        a l HV de faction, 15 % a l HV neutre, regles de Classic) moins
        l achat ; garde si au moins le profit mini (1 po). Sans les depots
        des mises en vente ni le trajet.
    Le meilleur des deux sens (au profit) ; les 200 meilleurs objets.
    Filtres d affichage : nom, sens (les deux, acheter a l HV neutre,
    acheter a l HV de faction). Reglages de recherche (nouvelle recherche
    0,6 s plus tard) : ecart mini, profit mini, exemplaires au plus.
    Base : CorpUIDB.auction.gap (pct, minProfit, maxQty, fresh, dir,
    ignore, tsort).
    Tableau a colonnes triables (profit d abord), bandeau de la ligne
    choisie : echelle des prix de l HV ou acheter (vert = a acheter,
    ligne or = revente apres commission), « Acheter », « Revendre », age
    des prix des deux HV ; boutons « Chercher dans l HV » (fil d achat,
    seulement a l HV ou l objet s achete : sinon grise, et dit ou aller ;
    « Ensuite » : les suivants qui s achetent au meme HV), « Liste
    d achats » (une liste par HV : « Ecarts : HV neutre »...), « Ignorer ».
    Raccourcis : Maj-clic ou double-clic = chercher, clic droit = ignorer.
    Recherche par tranches (4 ms par image au plus, jamais en combat) a
    l ouverture de la page (resultats de plus d une minute ou base
    changee), apres un scan complet, au bouton Actualiser et apres un
    changement de reglage.
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local AH = ns.AH
local num = AH.num

local PAGE = "gap"
local SLICE = 300           -- objets examines par image
local BUDGET_MS = 4
local MAX_ROWS = 200
local DELAY = 0.6
local DOUBLE = 0.4
local CUT = { home = 0.05, neutral = 0.15 }   -- commission de l HV ou l on revend
local ROW_H = AH.ROW_H or 24
local TOP_TABLE = 80
local DETAIL_H = 172
local EXTRA_W = 300
local MAX_BARS = 14
local GREEN = { 0.31, 0.75, 0.40 }
local IDLE = { 0.23, 0.23, 0.27 }
local GRAY = "|cff9d98a8"
local DIRS = { "all", "n2h", "h2n" }          -- n2h : acheter a l HV neutre, revendre a l HV de faction
local BUY_OF = { n2h = "neutral", h2n = "home" }
local SELL_OF = { n2h = "home", h2n = "neutral" }

local function opts()
    local db = AH.DB()
    if not db then return nil end
    if type(db.gap) ~= "table" then db.gap = {} end
    local o = db.gap
    if type(o.pct) ~= "number" then o.pct = 50 end
    if type(o.minProfit) ~= "number" then o.minProfit = 10000 end
    if type(o.maxQty) ~= "number" then o.maxQty = 20 end
    if type(o.fresh) ~= "number" then o.fresh = 48 end
    if o.dir ~= "all" and o.dir ~= "n2h" and o.dir ~= "h2n" then o.dir = "all" end
    if type(o.ignore) ~= "table" then o.ignore = {} end
    if type(o.tsort) ~= "table" then o.tsort = {} end
    return o
end
AH.GapOpts = opts

local function houseName(which)
    return (ns.AHHouseName and ns.AHHouseName(which)) or which
end

---------------------------------------------------------------------------
-- Calcul
---------------------------------------------------------------------------

-- revente : plus bas actuel de l HV cher, borne par sa valeur marche
local function resaleOf(v)
    local m = num(v.market)
    if m and m < v.min then return m end
    return v.min
end

-- un sens : exemplaires de l HV pas cher dont la revente est au moins
-- pct % plus chere, maxQty au plus
local function oneWay(id, dir, buyV, sellV, o)
    local ref = resaleOf(sellV)
    if not (ref and ref > 0) then return nil end
    local cut = CUT[SELL_OF[dir]]
    local net = ref * (1 - cut)
    local limit = ref / (1 + o.pct / 100)
    local q, cost, top = 0, 0, 0
    for _, lv in ipairs(buyV.lad or { { buyV.min, buyV.qty } }) do
        local p, n = num(lv[1]), num(lv[2])
        if not (p and n) or p > limit or q >= o.maxQty then break end
        local take = math.min(n, o.maxQty - q)
        q, cost, top = q + take, cost + p * take, p
    end
    if q <= 0 then return nil end
    local profit = q * net - cost
    if profit <= 0 or profit < o.minProfit then return nil end
    local avg = cost / q
    return { id = id, dir = dir, q = q, cost = cost, top = top, avg = avg, ref = ref, net = net, cut = cut,
             gap = (ref / avg - 1) * 100, profit = profit, roi = profit / cost * 100,
             buyQty = buyV.qty, buyMin = buyV.min, sellMin = sellV.min, sellMarket = sellV.market, sellQty = sellV.qty,
             buySeen = buyV.seen, sellSeen = sellV.seen }
end

local function evaluate(id, o)
    if o.ignore[id] or not ns.AHValuesIn then return nil end
    local vh, vn = ns.AHValuesIn(id, "home"), ns.AHValuesIn(id, "neutral")
    if not (vh and vn) then return nil end
    local maxAge = o.fresh * 3600
    if (num(vh.age) or math.huge) > maxAge or (num(vn.age) or math.huge) > maxAge then return nil end
    local a = oneWay(id, "n2h", vn, vh, o)
    local b = oneWay(id, "h2n", vh, vn, o)
    if a and b then return a.profit >= b.profit and a or b end
    return a or b
end
AH.GapOf = evaluate

local found = {}
local job
local builtAt
local dirty = true
local version = 0
local pendingAt
local total = 0

-- objets de l HV neutre (la plus petite base), figes au debut
local function itemIds()
    local ids = {}
    if not ns.AHNextItemIn then return ids end
    local id = ns.AHNextItemIn("neutral", nil)
    while id do
        ids[#ids + 1] = id
        id = ns.AHNextItemIn("neutral", id)
    end
    return ids
end

local function startSearch()
    local o = opts()
    if not o then return end
    local ids = itemIds()
    job = { ids = ids, i = 0, found = {} }
    total = #ids
    pendingAt = nil
    dirty = false
end
AH.GapSearch = startSearch

local function progress()
    if not job then return 100 end
    return total > 0 and math.min(100, math.floor(job.i * 100 / total)) or 0
end

local function finish()
    local list = job.found
    table.sort(list, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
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

-- base de l HV neutre jamais remplie : il manque un scan la-bas
local function hasNeutral()
    return ns.AHNextItemIn ~= nil and ns.AHNextItemIn("neutral", nil) ~= nil
end

---------------------------------------------------------------------------
-- Filtres d affichage
---------------------------------------------------------------------------

local ui = { filter = "" }

local function lowerLatin(b)
    local n = b:byte()
    if n == 151 then return nil end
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

local function shown(o)
    local out, pat = {}, ui.filter
    for _, d in ipairs(found) do
        if (o.dir == "all" or d.dir == o.dir)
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
local function gapOf(d) return math.floor((d.gap or 0) + 0.5) end

-- « HV neutre → HV Alliance »
local function dirText(d)
    return string.format(L.GAP_DIR, houseName(BUY_OF[d.dir]), houseName(SELL_OF[d.dir]))
end

local function ageText(seen)
    seen = num(seen)
    local now = time and num(time())
    if not (seen and now) then return "?" end
    local dt = math.max(0, now - seen)
    if dt < 3600 then return string.format(L.DEAL_AGE_MIN, math.max(1, math.floor(dt / 60))) end
    if dt < 86400 then return string.format(L.DEAL_AGE_H, math.floor(dt / 3600)) end
    return string.format(L.DEAL_AGE_D, math.floor(dt / 86400))
end

local function plainMoney(c)
    local t = AH.Money(c)
    t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return t
end

local function emptyText()
    local o = opts()
    if job then return string.format(L.DEAL_SCANNING, progress()) end
    if #found > 0 and o and #shown(o) == 0 then return L.DEAL_EMPTY_FILTER end
    if not hasNeutral() then return L.GAP_EMPTY_NONE end
    return L.GAP_EMPTY
end

-- l HV ouvert est celui ou l objet s achete
local function here(d)
    return ns.AHHouse ~= nil and ns.AHHouse() == BUY_OF[d.dir]
end

local function buyLine(d)
    return string.format(L.GAP_BUY_TEXT, d.q, houseName(BUY_OF[d.dir]), AH.Money(topOf(d)), AH.Money(d.avg), d.buyQty or 0)
end

local function sellLine(d)
    return string.format(L.GAP_SELL_TEXT, houseName(SELL_OF[d.dir]), AH.Money(d.ref), AH.Money(d.sellMin or 0),
        AH.Money(d.sellMarket or 0), d.sellQty or 0, math.floor(d.cut * 100 + 0.5), AH.Money(d.net))
end

local function seenLine(d)
    return string.format(L.GAP_SEEN, houseName(BUY_OF[d.dir]), ageText(d.buySeen), houseName(SELL_OF[d.dir]), ageText(d.sellSeen))
end

local function rowTip(owner, d)
    if type(d) ~= "table" then return end
    local extra = {
        { "|cffc080ff" .. dirText(d) .. "|r" },
        { buyLine(d), 0.85, 0.85, 0.85 },
        { sellLine(d), 0.85, 0.85, 0.85 },
        { string.format(L.GAP_TIP_PROFIT, AH.Money(d.profit), AH.Money(d.cost), gapOf(d)), 0.44, 0.88, 0.54 },
        { seenLine(d), 0.6, 0.6, 0.6 },
        { L.GAP_TIP_CLICK, 0.7, 0.7, 0.7 },
    }
    AH.ItemTip(owner, d.id, extra)
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------

local function ignoreRow(d)
    if type(d) ~= "table" then return end
    local o = opts()
    if o then o.ignore[d.id] = true end
    for k = #found, 1, -1 do
        if found[k].id == d.id then table.remove(found, k) end
    end
    version = version + 1
    ns.Say(string.format(L.GAP_IGNORED, AH.ItemLabel(d.id)))
    AH.Refresh(PAGE)
end

local nextFeeds

local function feedOf(d)
    return { id = d.id, qty = d.q, max = topOf(d), resale = d.ref, cut = d.cut,
             label = string.format(L.GAP_FEED, gapOf(d), houseName(SELL_OF[d.dir])), profit = d.profit,
             source = PAGE, page = PAGE,
             nextFn = function() return nextFeeds(d) end,
             onIgnore = function() ignoreRow(d) end }
end

-- les suivants qui s achetent au meme HV, dans l ordre du tableau
nextFeeds = function(d)
    local o = opts()
    if not o then return {} end
    local cur = {}
    for _, x in ipairs(found) do cur[x.id] = x end
    local rows = (ui.table and #ui.table:GetRows() > 0) and ui.table:GetRows() or shown(o)
    local out, after = {}, false
    for _, x in ipairs(rows) do
        local now = cur[x.id]
        if after and now and now.dir == d.dir and #out < 10 then out[#out + 1] = feedOf(now) end
        if x.id == d.id then after = true end
    end
    if not after then
        for _, x in ipairs(rows) do
            local now = cur[x.id]
            if now and now.dir == d.dir and x.id ~= d.id and #out < 10 then out[#out + 1] = feedOf(now) end
        end
    end
    return out
end

-- chercher dans l HV : seulement a l HV ou l objet s achete
local function findRow(d)
    if type(d) ~= "table" then return end
    if not here(d) then
        ns.Say(string.format(L.GAP_ELSEWHERE, AH.ItemLabel(d.id), houseName(BUY_OF[d.dir])))
        return
    end
    local f = feedOf(d)
    if AH.StartFeed then AH.StartFeed(f) elseif AH.Search then AH.Search(f.id) end
end

-- liste d achats de l HV ou l objet s achete (« Ecarts : HV neutre »)
local function shopRow(d)
    if type(d) ~= "table" then return end
    local s = AH.ShopDB and AH.ShopDB()
    if not (s and type(s.lists) == "table") then return end
    local name, idx = string.format(L.GAP_SHOP_LIST, houseName(BUY_OF[d.dir])), nil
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
    return { GRAY .. L.GAP_BUY .. "|r " .. buyLine(d),
             GRAY .. L.GAP_SELL .. "|r " .. sellLine(d),
             GRAY .. seenLine(d) .. "|r" }
end

-- echelle des prix de l HV ou acheter : vertes jusqu au prix max
local function paintBars(d)
    if ui.barsFor == d then return end
    ui.barsFor = d
    local v = ns.AHValuesIn and ns.AHValuesIn(d.id, BUY_OF[d.dir])
    local lad = v and (v.lad or { { v.min, v.qty } }) or {}
    local top, list, sumQ, hi, buys = d.top or 0, {}, 0, 0, 0
    for _, lv in ipairs(lad) do
        local p, q = num(lv[1]), num(lv[2])
        if not (p and q) or #list >= MAX_BARS then break end
        local buy = p <= top
        if not buy and (#list >= buys + 6 or p > d.net * 3) then break end
        if buy then buys = buys + 1 end
        list[#list + 1] = { v = p, q = q, color = buy and GREEN or IDLE, tip = string.format(L.DEAL_BAR_TIP, q, AH.Money(p)) }
        sumQ = sumQ + q
        if p > hi then hi = p end
    end
    local minW = sumQ / 30
    for _, e in ipairs(list) do e.w = math.max(e.q, minW) end
    local right = string.format(L.GAP_BARS_NET, AH.Money(d.net))
    ui.bars:SetValues(list, { min = 0, max = math.max(d.net, hi) * 1.08, line = d.net, lineTip = right })
    ui.caption:SetText(string.format(L.GAP_BARS_CAPTION, houseName(BUY_OF[d.dir])))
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

local function buttons(d)
    if not ui.btns then
        ui.btns = {
            { text = L.DEAL_BTN_FIND, onClick = function() findRow(ui.cur) end },
            { text = L.DEAL_BTN_SHOP, onClick = function() shopRow(ui.cur) end },
            { text = L.DEAL_BTN_IGNORE, tip = L.GAP_IGNORE_TIP,
              onClick = function() if ui.cur then ignoreAndNext(ui.cur) end end },
        }
    end
    local find, shop = ui.btns[1], ui.btns[2]
    find.disabled = not here(d)
    find.tip = find.disabled and string.format(L.GAP_FIND_ELSEWHERE, houseName(BUY_OF[d.dir])) or L.DEAL_BTN_FIND_TIP
    shop.tip = string.format(L.DEAL_BTN_SHOP_TIP, string.format(L.GAP_SHOP_LIST, houseName(BUY_OF[d.dir])))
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
    det:SetItem(d.id, nil, string.format(L.GAP_SUB, dirText(d), gapOf(d), AH.Money(d.profit)))
    det:SetLines(detailLines(d))
    paintBars(d)
    det:SetButtons(buttons(d))
end

---------------------------------------------------------------------------
-- Tableau
---------------------------------------------------------------------------

local function cols()
    local good = AH.TINT and AH.TINT.good or GREEN
    return {
        { key = "name", title = L.DEAL_COL_ITEM, width = 0, min = 110,
          item = function(d) return d.id end, sortKey = function(d) return AH.ItemLabel(d.id) end },
        { key = "dir", title = L.GAP_COL_DIR, width = 86, headTip = L.GAP_DIR_HEAD,
          text = function(d) return string.format(L.GAP_DIR_SHORT, L[d.dir == "n2h" and "GAP_SHORT_N" or "GAP_SHORT_H"],
                                                  L[d.dir == "n2h" and "GAP_SHORT_H" or "GAP_SHORT_N"]) end,
          sortKey = function(d) return d.dir end },
        { key = "qty", title = L.DEAL_COL_BUY, width = 96, firstDesc = true,
          text = function(d) return string.format(L.DEAL_BUY_CELL, d.q, AH.Money(topOf(d))) end,
          sortKey = function(d) return d.q end },
        { key = "avg", title = L.GAP_COL_BUY, width = 64, align = "RIGHT", firstDesc = false, headTip = L.GAP_BUY_HEAD,
          text = function(d) return AH.Money(d.avg) end, sortKey = function(d) return d.avg end },
        { key = "ref", title = L.GAP_COL_SELL, width = 64, align = "RIGHT", headTip = L.GAP_SELL_HEAD,
          text = function(d) return AH.Money(d.ref) end, sortKey = function(d) return d.ref end },
        { key = "gap", title = L.GAP_COL_GAP, width = 50, align = "RIGHT", headTip = L.GAP_GAP_HEAD,
          text = function(d) return "+" .. string.format(L.DEAL_ROI, gapOf(d)) end, sortKey = function(d) return d.gap end },
        { key = "profit", title = L.DEAL_COL_PROFIT, width = 68, align = "RIGHT", headTip = L.GAP_PROFIT_HEAD,
          text = function(d) return "+" .. AH.Money(d.profit), good[1], good[2], good[3] end,
          sortKey = function(d) return d.profit end },
    }
end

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
        sort = { col = "profit", desc = true },
        store = o and o.tsort or nil,
        key = function(d) return d.id end,
        onSelect = function(row) paintDetail(row) end,
        onClick = rowClick,
        onEnter = rowTip,
        empty = emptyText,
        foot = L.GAP_FOOT,
    })
    t:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -TOP_TABLE)
    t:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, DETAIL_H + 8)
    ui.table = t
end

local function paintList(force)
    local t, o = ui.table, opts()
    if not (t and o) then return end
    local h = ns.AHHouse and ns.AHHouse() or "home"
    local sig = version .. "|" .. ui.filter .. "|" .. o.dir .. "|" .. h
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

local function dirOptions()
    local out = {}
    for _, k in ipairs(DIRS) do
        local text = L.GAP_DIR_ALL
        if k ~= "all" then text = string.format(L.GAP_DIR_BUY, houseName(BUY_OF[k])) end
        out[#out + 1] = { value = k, text = text }
    end
    return out
end
local function dirGet() local o = opts() return o and o.dir or "all" end
local function dirSet(v)
    local o = opts()
    if o and (v == "all" or BUY_OF[v]) then o.dir = v end
    paintList()
end

local function pctGet() local o = opts() return o and o.pct or 50 end
local function pctSet(v)
    local o = opts()
    if o then o.pct = math.max(5, math.floor(v)) end
    schedule()
end
local function maxGet() local o = opts() return o and o.maxQty or 20 end
local function maxSet(v)
    local o = opts()
    if o then o.maxQty = math.max(1, math.floor(v)) end
    schedule()
end

-- profit mini : montant saisi (Entree ou perte du focus)
local function minCommit()
    local f, o = ui.min, opts()
    if not (f and o) then return end
    local c = AH.ParseMoney and AH.ParseMoney(f:GetValue())
    if c and c >= 0 and c ~= o.minProfit then
        o.minProfit = c
        schedule()
    end
    f:SetValue(plainMoney(o.minProfit))
end

local function label(page, text)
    local fs = AH.Label(page, text, "GameFontHighlightSmall")
    fs:SetTextColor(C.text[1], C.text[2], C.text[3])
    fs:SetJustifyV("MIDDLE")
    return fs
end

local function buildFilters(page)
    ui.name = (AH.SearchField or AH.Field)(page, AH.FILTER_W or 150, L.DEAL_FILTER_HINT, onFilter)
    ui.dir = ns.UI.Select(page, 220, dirOptions, dirGet, dirSet, function() ui.dir:Refresh() end)
    ui.refresh = ns.UI.Button(page, L.DEAL_REFRESH, 84, function() startSearch() end)
    ui.refresh:SetHeight(22)
    ui.refresh:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -26)
    ui.pctPre = label(page, L.GAP_PCT_PRE)
    ui.pct = AH.Stepper(page, 64, pctGet, pctSet, 5, 1000, 5, "%d")
    ui.pctPost = label(page, L.GAP_PCT_POST)
    ui.minLabel = label(page, L.DEAL_MIN)
    ui.min = AH.Field(page, 80, "0", nil, minCommit)
    ui.min:HookScript("OnEditFocusLost", minCommit)
    ui.maxPre = label(page, L.GAP_MAX_PRE)
    ui.max = AH.Stepper(page, 64, maxGet, maxSet, 1, 1000, 1, "%d")
    ui.maxPost = label(page, L.GAP_MAX_POST)
end

local function put(w, x, y, width, isText)
    w:ClearAllPoints()
    w:SetPoint("TOPLEFT", ui.page, "TOPLEFT", x, y)
    if isText then w:SetPoint("BOTTOMRIGHT", ui.page, "TOPLEFT", x + width, y - 22) end
    return x + width
end

local function textW(fs) return math.ceil((AH.TextWidth(fs) or 40) + 2) end

local function layoutFilters()
    local y1, y2 = -26, -52
    local x = put(ui.name, 0, y1 - 1, AH.FILTER_W or 150) + 14
    put(ui.dir, x, y1, 220)
    x = put(ui.pctPre, 0, y2, textW(ui.pctPre), true) + 6
    x = put(ui.pct, x, y2 - 1, 64) + 6
    x = put(ui.pctPost, x, y2, textW(ui.pctPost), true) + 18
    x = put(ui.minLabel, x, y2, textW(ui.minLabel), true) + 6
    x = put(ui.min, x, y2 - 1, 80) + 18
    x = put(ui.maxPre, x, y2, textW(ui.maxPre), true) + 6
    x = put(ui.max, x, y2 - 1, 64) + 6
    put(ui.maxPost, x, y2, textW(ui.maxPost), true)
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
    title:SetText(L.GAP_PAGE)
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
        local cost, profit = 0, 0
        for _, d in ipairs(rows) do cost, profit = cost + d.cost, profit + d.profit end
        ui.sum:SetText(string.format(L.GAP_HEAD, #rows, AH.Money(cost), AH.Money(profit)))
    end
    ui.refresh:SetEnabled(not job)
end

local function refresh()
    if not ui.page then return end
    local o = opts()
    if not o then return end
    ui.pct:Refresh()
    ui.max:Refresh()
    ui.dir:Refresh()
    local ok, focus = pcall(ui.min.HasFocus, ui.min)
    if not (ok and focus == true) then ui.min:SetValue(plainMoney(o.minProfit)) end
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

local function badge()
    if not builtAt or #found == 0 then return nil end
    return tostring(#found)
end

if AH.AddPage then
    AH.AddPage({ key = PAGE, order = 16, label = function() return L.GAP_PAGE end,
                 badge = badge, build = build, show = show, refresh = refresh })
end

---------------------------------------------------------------------------
-- Recherche en fond, reglages /corp hv
---------------------------------------------------------------------------

if ns.AHListen then ns.AHListen(function() dirty = true end) end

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
    form:Header(L.GAP_PAGE)
    form:Number(L.GAP_OPT_FRESH, function() local o = opts() return o and o.fresh or 48 end, function(v)
        local o = opts()
        if o then o.fresh = math.max(1, math.floor(v)) end
        dirty = true
    end, 1, 336, 1)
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
AH._gap = { step = stepSearch, list = function() return found end, job = function() return job end,
            ui = function() return ui end, feed = feedOf, shop = shopRow, find = findRow, ignore = ignoreRow,
            pending = function() return pendingAt end, shown = function() return shown(opts()) end }
