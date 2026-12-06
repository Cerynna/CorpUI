--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : onglet Commissions du volet (06/12)

    Les commissions d artisan de Forever : des objets vendus a l HV qui
    lancent une quete journaliere, livrer un objet fabrique a un client
    (pas besoin du metier). Reputation avec l intendance du camp
    (Administration commerciale d Azeroth 2586, Transports logistiques
    Durotar 2587) selon le niveau : compagnon 75, expert 125, artisan 200
    (guides de Forever), plus un bonus de reputation (reglage de l onglet).
    Pour chaque commission du camp (CommissionsDonnees.lua, 150) :
      - la commission : la moins chere au dernier scan ; 0 si elle est dans
        les sacs ou si la quete est deja prise ;
      - l objet demande : le moins cher entre l HV (echelle des prix, n
        exemplaires) et la fabrication quand un perso du compte connait la
        recette (composants au prix de l HV ou du marchand, module Metiers,
        option de l onglet) ; 0 s il est dans les sacs ;
      - le cout pour 100 points de reputation : la liste est triee dessus.
    Un objet absent du dernier scan complet n est plus en vente : sa
    commission n a pas de prix (liste "pas en vente aussi" : en bas).
    Commissions scellees (une commission au hasard du niveau) : leur prix
    plus le cout moyen de l objet demande sur les commissions du paquet
    qui ont un prix.
    Journaliere deja rendue aujourd hui : en bas, grisee (ou cachee).
    Clic : la commission est cherchee dans l HV ; Maj-clic : l objet
    demande ; Ctrl-clic : point sur la carte chez le client ; clic droit :
    la commission et l objet (ou ses composants) dans la liste d achats
    "Commissions" (onglet Achats). Aucun achat (interdit aux addons).
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local AH = ns.AH
local issecret = issecretvalue or function() return false end

local num, str = AH.num, AH.str

local PAD = 8
local ROW_H = 34
local REP = { 75, 125, 200 }                      -- compagnon, expert, artisan
local TIER_HEX = { "1eff00", "4da6ff", "c080ff" }
local FACTION = { H = 2587, A = 2586 }            -- Durotar, Azeroth
local EXALTED = 8
local NO_GATHER = {}                              -- couts en or : pas de recolte gratuite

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

-- recettes (module Metiers) qui fabriquent les objets demandes
local function recipesFor(item)
    if not producers then
        producers = {}
        local want = {}
        for _, w in ipairs(W.List()) do want[w.item] = true end
        local data = ns.CraftData and ns.CraftData.recipes
        if type(data) == "table" then
            for rid, raw in pairs(data) do
                local out = type(raw) == "string" and tonumber(raw:match("^[^,]*,[^,]*,[^,]*,[^,]*,(%d+),"))
                if out and want[out] then
                    local t = producers[out] or {}
                    t[#t + 1] = rid
                    producers[out] = t
                end
            end
        end
    end
    return producers[item]
end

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

-- achat de n exemplaires a l HV (echelle du dernier releve) : cout et prix
-- du plus cher pris ; nil (et le dernier prix vu) si l objet n etait pas
-- dans le dernier scan complet ou s il n y en a pas assez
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
    if got < n then return nil, v.min end
    return cost, top
end
W.AHBuy = ahBuy

-- fabrication la moins chere de n exemplaires par un perso qui connait la
-- recette : { cost, spell, who, n (fabrications), recipe, parts } ou nil
local function craftOf(item, n, ctx)
    local S = ns.CraftSkill
    if not (ctx and S and S.Recipe and S.Cost) then return nil end
    local best
    for _, rid in ipairs(recipesFor(item) or {}) do
        local who = ctx.known[rid]
        local r = who and S.Recipe(rid)
        if r then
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
    return best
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

-- une commission : { w, id, tier, rep, done, writCost, writSrc, writTop,
-- writLast, itemCost, itemSrc, itemTop, itemLast, itemAh, itemBuy, craft,
-- cost, per } ; itemBuy = cout pour l obtenir (HV ou fabrication), sans les sacs
-- writSrc : ah, bags, active (quete prise) ; itemSrc : ah, craft, bags
local function evaluate(w, o, lastScan, ctx)
    local r = { w = w, id = w.writ, tier = w.tier, rep = W.Rep(w.tier, o), done = questDone(w.quest) }
    if inLog(w.quest) then
        r.writCost, r.writSrc = 0, "active"
    elseif ns.ItemCount(w.writ) > 0 then
        r.writCost, r.writSrc = 0, "bags"
    else
        local c, top = ahBuy(w.writ, 1, lastScan)
        if c then r.writCost, r.writSrc, r.writTop = c, "ah", top else r.writLast = top end
    end
    local c, top = ahBuy(w.item, w.qty, lastScan)
    if c then r.itemAh, r.itemBuy, r.itemSrc, r.itemTop = c, c, "ah", top else r.itemLast = top end
    local craft = o.craft and craftOf(w.item, w.qty, ctx)
    if craft and (not r.itemBuy or craft.cost < r.itemBuy) then
        r.itemBuy, r.itemSrc, r.craft = craft.cost, "craft", craft
    end
    r.itemCost = r.itemBuy
    if ns.ItemCount(w.item) >= w.qty then r.itemCost, r.itemSrc = 0, "bags" end
    if r.writCost and r.itemCost and r.rep > 0 then
        r.cost = r.writCost + r.itemCost
        r.per = r.cost * 100 / r.rep
    end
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
        local c, top = ahBuy(id, 1, lastScan)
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
    if r.writCost and r.itemCost and r.rep > 0 then
        r.cost = r.writCost + r.itemCost
        r.per = r.cost * 100 / r.rep
    end
    return r
end

local ctxCache, ctxAt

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
    local rows, pools, sizes = {}, { {}, {}, {} }, { 0, 0, 0 }
    for _, w in ipairs(W.List()) do
        local r = evaluate(w, o, lastScan, ctx)
        -- paquet scelle : toutes les commissions du niveau, les deux camps
        sizes[w.tier] = (sizes[w.tier] or 0) + 1
        if r.itemBuy and pools[w.tier] then table.insert(pools[w.tier], r.itemBuy) end
        if not w.side or not side or w.side == side then rows[#rows + 1] = r end
    end
    for id, tier in pairs((ns.WritData and ns.WritData.sealed) or {}) do
        if pools[tier] then rows[#rows + 1] = evaluateSealed(id, tier, o, lastScan, pools[tier], sizes[tier]) end
    end
    local function rank(r)
        if not r.per then return 3 end
        if r.done then return 2 end
        return 1
    end
    for _, r in ipairs(rows) do r.rank = rank(r) end
    table.sort(rows, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.per and b.per and a.per ~= b.per then return a.per < b.per end
        if a.tier ~= b.tier then return a.tier < b.tier end
        return a.id < b.id
    end)
    return rows
end

-- lignes montrees : filtres de l onglet (niveau, faites, sans prix)
function W.Shown(rows, o)
    local out, counts = {}, { [0] = 0, 0, 0, 0 }
    for _, r in ipairs(rows) do
        local keep = (r.per or o.all) and not (r.done and o.hideDone)
        if keep then
            counts[0] = counts[0] + 1
            counts[r.tier] = (counts[r.tier] or 0) + 1
            if o.tier == 0 or o.tier == r.tier then out[#out + 1] = r end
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

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------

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

-- point sur la carte chez le client (Ctrl-clic)
function W.Waypoint(r)
    local w = r.w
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

-- clic droit : ce qu il faut acheter a l HV dans la liste "Commissions"
-- (onglet Achats) ; composants d une fabrication ; marchand : dans le chat
function W.AddToList(r)
    local s = AH.ShopDB and AH.ShopDB()
    if not s then return end
    local name = L.WRIT_LIST
    local target
    for _, l in ipairs(s.lists) do
        if l.name == name then target = l break end
    end
    local items = target and target.items or {}
    local function has(id)
        for _, it in ipairs(items) do
            if it.id == id then return true end
        end
    end
    if r.writSrc == "ah" and has(r.id) then
        ns.Say(string.format(L.WRIT_LIST_ALREADY, label(r), name))
        return
    end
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
    if #add == 0 then
        ns.Say(string.format(L.WRIT_LIST_NOTHING, label(r)))
        return
    end
    if not target then
        target = { name = name, items = items }
        s.lists[#s.lists + 1] = target
    end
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
    local msg = string.format(L.WRIT_LIST_DONE, label(r), name)
    if #vendor > 0 then msg = msg .. " " .. string.format(L.WRIT_LIST_VENDOR, table.concat(vendor, ", ")) end
    ns.Say(msg)
    if AH.Refresh then AH.Refresh("buy") end
end

---------------------------------------------------------------------------
-- Onglet
---------------------------------------------------------------------------

local ui = {}
local rows = {}                -- derniere liste calculee
local builtAt, dirty = nil, true
local lastPaint = 0

local function M(c) return AH.Money(c) end

local function tierTag(t)
    return "|cff" .. (TIER_HEX[t] or "ffffff") .. (L["WRIT_TIER" .. t] or "?") .. "|r"
end

local function big(n)
    n = math.floor((n or 0) + 0.5)
    return str(AH.call(BreakUpLargeNumbers, n)) or tostring(n)
end

-- cout pour 100 rep. : vert sous 3/4 de la mediane, jaune jusqu a 5/4, orange
local median
local function perText(r)
    if not r.per then return "|cff9d9d9d—|r" end
    local col = "ffd100"
    if median and median > 0 then
        if r.per <= median * 0.75 then col = "6be070" elseif r.per > median * 1.25 then col = "ff9a40" end
    end
    return "|cff" .. col .. string.format(L.WRIT_PER, M(r.per)) .. "|r"
end

-- detail court : reputation, commission, objet (ou l etat)
local function subText(r)
    local parts = { string.format(L.WRIT_REP, big(r.rep)) }
    if r.done then parts[#parts + 1] = L.WRIT_DONE end
    if r.sealed then
        parts[#parts + 1] = L.WRIT_SEALED
        if r.writSrc == "ah" then parts[#parts + 1] = string.format(L.WRIT_S_AH, M(r.writCost))
        elseif r.writSrc == "bags" then parts[#parts + 1] = L.WRIT_C_BAGS
        else parts[#parts + 1] = L.WRIT_C_NONE end
        if r.itemCost then parts[#parts + 1] = string.format(L.WRIT_S_MEAN, M(r.itemCost)) end
        return "|cff9d9d9d" .. table.concat(parts, " · ") .. "|r"
    end
    if r.writSrc == "ah" then parts[#parts + 1] = string.format(L.WRIT_C_AH, M(r.writCost))
    elseif r.writSrc == "bags" then parts[#parts + 1] = L.WRIT_C_BAGS
    elseif r.writSrc == "active" then parts[#parts + 1] = L.WRIT_C_ACTIVE
    else parts[#parts + 1] = L.WRIT_C_NONE end
    if r.itemSrc == "bags" then parts[#parts + 1] = L.WRIT_I_BAGS
    elseif r.itemSrc == "craft" then parts[#parts + 1] = string.format(L.WRIT_I_CRAFT, M(r.itemCost))
    elseif r.itemSrc == "ah" then parts[#parts + 1] = string.format(L.WRIT_I_AH, M(r.itemCost))
    else parts[#parts + 1] = L.WRIT_I_NONE end
    return "|cff9d9d9d" .. table.concat(parts, " · ") .. "|r"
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
    elseif r.writSrc == "bags" then out[#out + 1] = { L.WRIT_TIP_WRIT_BAGS, 0.42, 0.88, 0.46 }
    elseif r.writSrc == "active" then out[#out + 1] = { L.WRIT_TIP_WRIT_ACTIVE, 0.42, 0.88, 0.46 }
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
        if have > 0 then out[#out + 1] = { string.format(L.WRIT_TIP_ITEM_BAGS, have), 0.42, 0.88, 0.46 } end
        if r.itemAh then
            out[#out + 1] = { string.format(L.WRIT_TIP_ITEM_AH, M(r.itemAh)), 1, 1, 1 }
        elseif r.itemLast then
            out[#out + 1] = { string.format(L.WRIT_TIP_ITEM_GONE, M(r.itemLast)), 1, 0.6, 0.25 }
        end
        if r.craft then
            out[#out + 1] = { string.format(L.WRIT_TIP_ITEM_CRAFT, M(r.craft.cost), table.concat(r.craft.who, ", ")), 0.42, 0.88, 0.46 }
        end
        if w.map and w.x then
            out[#out + 1] = { string.format(L.WRIT_TIP_PLACE, zoneName(w.map), coords(w)), 0.8, 0.8, 0.8 }
        else
            out[#out + 1] = { L.WRIT_TIP_NOPLACE, 0.6, 0.6, 0.6 }
        end
    end
    if r.per then
        out[#out + 1] = { string.format(L.WRIT_TIP_TOTAL, M(r.cost), M(r.per)), 0.42, 0.88, 0.46 }
    end
    if r.done then out[#out + 1] = { L.WRIT_TIP_DONE, 1, 0.6, 0.25 } end
    out[#out + 1] = { r.sealed and L.WRIT_TIP_CLICK_SEALED or L.WRIT_TIP_CLICK, 0.7, 0.7, 0.7 }
    return out
end

local function makeRow(lst, i)
    local row = AH.ItemRow(lst, ROW_H)
    row.per = AH.Text(row, "GameFontNormal", "RIGHT")
    row.per:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -2, 2)
    row.sub:SetPoint("RIGHT", row.per, "LEFT", -6, 0)
    row:SetScript("OnClick", function(self, button)
        local r = self.d
        if not r then return end
        if button == "RightButton" then W.AddToList(r) return end
        if IsControlKeyDown and IsControlKeyDown() then
            if not r.sealed then W.Waypoint(r) end
            return
        end
        if IsShiftKeyDown and IsShiftKeyDown() and not r.sealed then AH.Search(r.w.item) return end
        AH.Search(r.id)
    end)
    row:SetScript("OnEnter", function(self)
        local r = self.d
        if not r then return end
        AH.ItemTip(self, r.id, W.TipLines(r, ui.standing))
    end)
    return row
end

local function fillRow(row, r, i)
    row.d = r
    row.stripe:SetShown(i % 2 == 0)
    local shown = r.sealed and r.id or r.w.item
    -- nom de la commission demande au client tout de suite (clic = recherche par nom)
    if not r.sealed then AH.ItemLabel(r.id) end
    row.icon:SetTexture(ns.ItemIcon(shown))
    row.icon:SetDesaturated(r.done or not r.per)
    local qty = (not r.sealed and r.w.qty > 1) and ("|cffffffff x" .. r.w.qty .. "|r") or ""
    row.name:SetText(tierTag(r.tier) .. " " .. AH.QualityHex(shown) .. AH.ItemLabel(shown) .. "|r" .. qty)
    row.right:SetText(r.cost and ("|cffffffff" .. M(r.cost) .. "|r") or "|cff9d9d9d—|r")
    row.sub:SetText(subText(r))
    row.per:SetText(perText(r))
    row:SetAlpha((r.done or not r.per) and 0.55 or 1)
end

-- bouton de niveau (Toutes / Compagnon / Expert / Artisan)
local function tierButton(page, tier, w)
    local b = ns.UI.Button(page, "", w, function()
        local o = opts()
        if not o or o.tier == tier then return end
        o.tier = tier
        ui.list.offset = 0
        lastPaint = 0
        AH.Refresh("writs")
    end)
    b:SetSize(w, 22)
    b:SetNormalFontObject("GameFontHighlightSmall")
    b:SetHighlightFontObject("GameFontHighlightSmall")
    b.cuiText:SetFontObject("GameFontHighlightSmall")
    b.cuiText:SetWidth(w - 6)
    b.cuiText:SetWordWrap(false)
    b.line = b:CreateTexture(nil, "OVERLAY")
    b.line:SetHeight(2)
    b.line:SetPoint("BOTTOMLEFT", 1, 1)
    b.line:SetPoint("BOTTOMRIGHT", -1, 1)
    b.line:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.9)
    b.tier = tier
    return b
end

local function check(page, text, key)
    local c = ns.UI.Check(page, text, function(v)
        local o = opts()
        if o then o[key] = v end
        dirty = true
        ui.list.offset = 0
        lastPaint = 0
        AH.Refresh("writs")
    end)
    c.key = key
    return c
end

local function build(page)
    ui.page = page
    local quarter = (AH.W - 2 * PAD - 18) / 4
    ui.tiers = {}
    for t = 0, 3 do
        local b = tierButton(page, t, quarter)
        if t == 0 then b:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, -4)
        else b:SetPoint("LEFT", ui.tiers[t - 1], "RIGHT", 6, 0) end
        ui.tiers[t] = b
    end
    ui.standingText = AH.Text(page, "GameFontHighlightSmall", "LEFT")
    ui.standingText:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, -32)
    ui.standingText:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)
    ui.plan = AH.Text(page, "GameFontDisableSmall", "LEFT")
    ui.plan:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, -46)
    ui.plan:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)
    -- bonus de reputation (%)
    local fs = AH.Text(page, "GameFontDisableSmall", "LEFT")
    fs:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, -64)
    fs:SetText(L.WRIT_BONUS)
    local e = ns.UI.EditBox(page, 40, 18)
    e:SetPoint("LEFT", fs, "RIGHT", 6, 0)
    e:SetJustifyH("RIGHT")
    local function commit(self)
        local v, o = tonumber(((self:GetText() or ""):gsub("%%", ""))), opts()
        if v and o and v >= 0 and v <= 100 then
            o.bonus = v
            dirty = true
            lastPaint = 0
        end
        self:SetText(tostring(o and o.bonus or 0))
    end
    e:SetScript("OnEnterPressed", function(self) commit(self) self:ClearFocus() end)
    e:HookScript("OnEditFocusLost", commit)
    e:SetScript("OnEnter", function(self)
        local t = ns.Tooltip(self, "ANCHOR_TOP")
        t:AddLine(L.WRIT_BONUS_TIP, 1, 1, 1, true)
        t:Show()
    end)
    e:SetScript("OnLeave", function() ns.HideTooltip() end)
    ui.bonus = e
    ui.craft = check(page, L.WRIT_CRAFT, "craft")
    ui.craft:SetPoint("LEFT", e, "RIGHT", 10, 0)
    ui.hideDone = check(page, L.WRIT_HIDE_DONE, "hideDone")
    ui.hideDone:SetPoint("TOPLEFT", page, "TOPLEFT", PAD - 4, -84)
    ui.all = check(page, L.WRIT_SHOW_ALL, "all")
    ui.all:SetPoint("TOPLEFT", page, "TOPLEFT", PAD + 150, -84)
    ui.list = AH.List(page, ROW_H, makeRow, fillRow)
    ui.list:SetPoint("TOPLEFT", page, "TOPLEFT", PAD - 2, -110)
    ui.list:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -PAD + 2, 50)
    ui.empty = AH.Text(page, "GameFontDisableSmall", "LEFT")
    ui.empty:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, -116)
    ui.empty:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)
    ui.empty:SetHeight(44)
    ui.empty:SetWordWrap(true)
    ui.empty:SetJustifyV("TOP")
    ui.hint = AH.Text(page, "GameFontDisableSmall", "LEFT")
    ui.hint:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", PAD, 6)
    ui.hint:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)
    ui.hint:SetHeight(40)
    ui.hint:SetWordWrap(true)
    ui.hint:SetJustifyV("BOTTOM")
    ui.hint:SetText(L.WRIT_HINT)
end

local function standingLine(s, fid)
    if not s then
        return string.format(L.WRIT_STANDING_NONE, fid == FACTION.A and L.WRIT_FACTION_A or L.WRIT_FACTION_H)
    end
    if not s.missing then return string.format(L.WRIT_STANDING_MAX, s.name, s.label) end
    return string.format(L.WRIT_STANDING, s.name, s.label, big(s.cur), big(s.max))
end

local function refresh(page)
    if not ui.page then return end
    local now = GetTime()
    if now - lastPaint < 1 then return end
    lastPaint = now
    local o = opts()
    if not o then return end
    if dirty or not builtAt or now - builtAt > 5 then
        rows = W.Compute(o)
        builtAt, dirty = now, false
        -- mediane des couts pour 100 rep. (couleurs)
        local pers = {}
        for _, r in ipairs(rows) do
            if r.rank == 1 then pers[#pers + 1] = r.per end
        end
        table.sort(pers)
        median = pers[math.max(1, math.ceil(#pers / 2))]
    end
    local shown, counts = W.Shown(rows, o)
    local TL = { [0] = L.WRIT_ALL, L.WRIT_TIER1, L.WRIT_TIER2, L.WRIT_TIER3 }
    for t = 0, 3 do
        local b = ui.tiers[t]
        b:SetText(string.format("%s (%d)", TL[t], counts[t] or 0))
        local on = t == o.tier
        b.line:SetShown(on)
        if on then b.cuiText:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) else b.cuiText:SetTextColor(0.75, 0.75, 0.75) end
    end
    local s, fid = W.Standing()
    ui.standing = s
    ui.standingText:SetText(standingLine(s, fid))
    if s and s.missing and s.missing > 0 then
        local n, rep, cost = W.Plan(rows, s.missing)
        if n == 0 then
            ui.plan:SetText(string.format(L.WRIT_PLAN_NONE, big(s.missing), s.next))
        elseif rep >= s.missing then
            ui.plan:SetText(string.format(L.WRIT_PLAN, big(s.missing), s.next, n, M(cost)))
        else
            ui.plan:SetText(string.format(L.WRIT_PLAN_PART, big(s.missing), s.next, big(rep), n, M(cost)))
        end
    else
        ui.plan:SetText("")
    end
    if not ui.bonus:HasFocus() then ui.bonus:SetText(tostring(o.bonus)) end
    ui.craft:SetChecked(o.craft)
    ui.hideDone:SetChecked(o.hideDone)
    ui.all:SetChecked(o.all)
    ui.list:SetData(shown)
    ui.empty:SetText(#W.List() == 0 and L.WRIT_NO_DATA or L.WRIT_EMPTY)
    ui.empty:SetShown(#shown == 0)
end

AH.AddTab({ key = "writs", order = 4.7, label = function() return L.AHP_TAB_WRITS end, build = build, refresh = refresh,
            show = function() lastPaint = 0 end })

-- prix changes (scan, recherches), sacs ou quetes : liste a refaire
if ns.AHListen then ns.AHListen(function() dirty = true end) end
local watch = CreateFrame("Frame")
watch:SetScript("OnEvent", function() dirty = true end)
for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "UPDATE_FACTION" }) do
    pcall(watch.RegisterEvent, watch, ev)
end

-- banc d essai
W.ui = function() return ui end
W.rows = function() return rows end
W.dirty = function() dirty = true lastPaint = 0 end
AH._writs = W
