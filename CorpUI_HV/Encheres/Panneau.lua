--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : outils communs et compagnon de l hotel des
    ventes

    1) Outils (ns.AH), pour tout le module :
         AH.num(v), AH.str(v)        valeur lue, nil si secrete ou d un autre type
         AH.call(fn, ...)            appel protege (pcall), jusqu a 4 resultats
         AH.field(t, k)              champ d une table de Blizzard, lu seulement
         AH.visible(f)               IsVisible protege
         AH.api()                    C_AuctionHouse ou nil
         AH.Step()                   pas des prix (1 pc ou 1 pa)
         AH.Money(cuivre)            "12po 34pa"
         AH.QualityHex(id)           "|cffxxxxxx" de la qualite
         AH.ItemLabel(id)            nom de l objet (ou "item:id")
         AH.DB()                     CorpUIDB.auction (nil avant la connexion)
         AH.Text(parent, police, justify), AH.Header(parent, texte, y)
         AH.List(parent, rowH, make, fill)   liste a defilement
         AH.ItemRow(parent, h), AH.ItemTip(owner, id, extra)
         AH.Search(id, texte, also)  recherche dans l HV (jamais d achat ; Blizzard
                                     sur Acheter : ferme la vue plein format ;
                                     arrete un fil d achat d un autre objet
                                     que id et also)
         AH.ParseMoney(texte)        "12po 50pa" -> cuivre (ou nil, pourcentage)
         AH.Try(fn, ...)             appel protege ; erreur -> geterrorhandler()
         AH.BlizzMode(ahf)           "sell" | "mine" | "buy" (nil : HV ferme)

    2) Hote du compagnon : notre cadre (CorpUIAuctionSide, AH.W = 340 px)
       colle a droite de la fenetre de Blizzard (sa taille, sa strate et son
       echelle sont lues, jamais changees). Il montre UN compagnon, choisi
       d apres l onglet de Blizzard :
         Vendre -> "sell", Ventes (mes encheres) -> "mine",
         Acheter -> "feed" seulement si son active() est vrai ; sinon rien.
       AH.AddCompanion({
           key = "sell",                                 -- "sell" | "mine" | "feed"
           title = function() return L.X end,            -- titre : « CorpUI · <titre> »
           link = function() return texte, onClick end,  -- facultatif : lien or a droite du titre
           active = function() return vrai end,          -- facultatif (feed : AH.Feed() ~= nil)
           build = function(page) end,                   -- une fois (page : cadre sous le titre, 340 x ~512)
           show = function(page) end,                    -- a chaque apparition (ou changement de compagnon)
           refresh = function(page) end,                 -- toutes les 0,25 s tant qu il est affiche,
                                                         -- et sur AH.Refresh(key) ; peut appeler
                                                         -- AH.Refresh sans boucler (pas de reentree)
           hide = function(page) end,                    -- facultatif
           close = function(page) end,                   -- facultatif : clic sur sa croix, avant
                                                         -- qu il se cache (fil : AH.StopFeed)
       })
       AH.Companion()       cadre du compagnon (nil tant qu il n a jamais servi)
       AH.CompanionKey()    cle du compagnon affiche (nil : rien a l ecran)
       AH.CompanionUpdate() reevalue tout de suite (Plein.lua, apres ouverture
                            ou fermeture de la vue plein format)
       AH.CompanionReset()  oublie la croix et reevalue (AH.StartFeed : le
                            nouveau fil se montre meme apres la croix)
       AH.RefreshCompanion(key)  redessine le compagnon s il est affiche
                            (nil : quel qu il soit) ; AH.Refresh (Plein.lua)
                            l appelle aussi
       AH.CompanionReserved()  reserved, span : reglage du compagnon coche,
                            et sa place a droite de l HV (4 + AH.W, en
                            unites de AuctionHouseFrame) pour les fenetres
                            qui s y collent (fenetre des courses)
       Cache tant que la vue plein format (Plein.lua) est ouverte, et pendant
       un clic sur un onglet de Blizzard qui vient de la fermer (jusqu au
       relachement : AH.CompanionHeld, Plein.lua). La croix le cache jusqu au
       prochain changement d onglet de Blizzard, a l ouverture de notre vue
       (il revient a sa fermeture), a AH.CompanionReset ou a la reouverture
       de l HV. Reglage CorpUIDB.auction.side.companion (vrai par defaut ;
       case dans la section HV des options).

    Les anciens onglets du volet sont des pages (AH.AddPage, Plein.lua) ou
    des compagnons (AH.AddCompanion) : AH.AddTab, AH.SelectTab, AH.Current
    et AH.Side ont ete retires (AH.ShowFull(true, cle), AH.CurrentPage,
    AH.CompanionKey et AH.Companion les remplacent).

    Ce client interdit aux addons de mettre en vente, d acheter, d encherir
    et d annuler : CorpUI analyse, conseille et lance des recherches ; le
    clic final se fait toujours sur les boutons de Blizzard (seule
    exception : confirmer un devis de marchandise que la fenetre de
    Blizzard refuse, Accepter.lua).
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS

local issecret = issecretvalue or function() return false end

local AH = ns.AH or {}
ns.AH = AH

local W = 340            -- largeur du compagnon
AH.W = W
local PAD = 8            -- marge interieure des pages

---------------------------------------------------------------------------
-- Outils
---------------------------------------------------------------------------

function AH.num(v)
    if not issecret(v) and type(v) == "number" and v == v then return v end
end

function AH.str(v)
    if not issecret(v) and type(v) == "string" then return v end
end

function AH.call(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end

-- champ d une table de Blizzard, lu seulement (jamais ecrit)
function AH.field(t, k)
    if type(t) ~= "table" then return nil end
    local ok, v = pcall(function() return t[k] end)
    if ok then return v end
end

function AH.visible(f)
    if type(f) ~= "table" or type(f.IsVisible) ~= "function" then return false end
    local ok, v = pcall(f.IsVisible, f)
    return ok and not issecret(v) and v == true
end

function AH.api()
    if type(C_AuctionHouse) == "table" then return C_AuctionHouse end
end

-- pas des prix de l HV : 1 pc si le client les accepte, sinon 1 pa
function AH.Step()
    local ah = AH.api()
    local ok = ah and AH.call(ah.SupportsCopperValues)
    return ok == true and 1 or 100
end

function AH.Money(c) return ns.AHMoney(c) end

-- couleur d une qualite d objet ("|cffxxxxxx") ou blanc
function AH.QualityHex(id)
    local q
    if C_Item and C_Item.GetItemQualityByID then q = AH.num(AH.call(C_Item.GetItemQualityByID, id)) end
    if not q and GetItemInfo then q = AH.num(select(3, AH.call(GetItemInfo, id))) end
    local colors = ITEM_QUALITY_COLORS
    local c = q and type(colors) == "table" and colors[q]
    local hex = c and AH.str(c.hex)
    return hex or "|cffffffff"
end

function AH.ItemLabel(id)
    local name = ns.ItemName(id)
    if name then return name end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return "item:" .. tostring(id)
end

function AH.DB()
    return ns.AHDB and ns.AHDB()
end

-- texte simple
function AH.Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- filet d or sous un intertitre
function AH.Header(parent, text, y)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, y)
    fs:SetText(text)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    ns.NoSnap(line)
    line:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, y - 16)
    line:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -PAD, y - 16)
    ns.UI.Gradient(line, "HORIZONTAL", C.gold[1], C.gold[2], C.gold[3], 0.6, C.gold[1], C.gold[2], C.gold[3], 0)
    return fs, line
end

-- Liste a defilement (molette, filet a droite) : make(liste, i) cree une
-- ligne, fill(ligne, donnee, index) la remplit. liste:SetData(t).
function AH.List(parent, rowH, make, fill)
    local l = CreateFrame("Frame", nil, parent)
    l.rows, l.data, l.offset, l.rowH = {}, {}, 0, rowH
    l:EnableMouseWheel(true)
    local track = l:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("TOPRIGHT", 0, 0)
    track:SetPoint("BOTTOMRIGHT", 0, 0)
    track:SetWidth(3)
    track:SetColorTexture(1, 1, 1, 0.05)
    local thumb = l:CreateTexture(nil, "ARTWORK")
    thumb:SetWidth(3)
    thumb:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.7)
    function l:Visible()
        return math.max(1, math.floor((self:GetHeight() or rowH) / rowH))
    end
    function l:Refresh()
        local n = self:Visible()
        local maxOff = math.max(0, #self.data - n)
        if self.offset > maxOff then self.offset = maxOff end
        for i = 1, n do
            local row = self.rows[i]
            if not row then
                row = make(self, i)
                row:SetHeight(rowH)
                row:SetPoint("TOPLEFT", self, "TOPLEFT", 0, -(i - 1) * rowH)
                row:SetPoint("RIGHT", self, "RIGHT", -6, 0)
                self.rows[i] = row
            end
            local item = self.data[self.offset + i]
            if item ~= nil then
                fill(row, item, self.offset + i)
                row:Show()
            else
                row:Hide()
            end
        end
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        if #self.data > n then
            local h = self:GetHeight() or (n * rowH)
            local th = math.max(12, h * n / #self.data)
            thumb:SetHeight(th)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, -(h - th) * self.offset / maxOff)
            thumb:Show()
            track:Show()
        else
            thumb:Hide()
            track:Hide()
        end
    end
    function l:SetData(data)
        self.data = data or {}
        self:Refresh()
    end
    l:SetScript("OnMouseWheel", function(self, d)
        local n = self:Visible()
        local maxOff = math.max(0, #self.data - n)
        local step = IsShiftKeyDown and IsShiftKeyDown() and n or 1
        self.offset = math.max(0, math.min(maxOff, self.offset - d * step))
        self:Refresh()
    end)
    return l
end

-- ligne d objet : icone, nom, texte de droite, sous-texte ; fond au survol
function AH.ItemRow(parent, h)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(h)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    ns.UI.Gradient(hl, "HORIZONTAL", C.violet[1], C.violet[2], C.violet[3], 0.25, C.violet[1], C.violet[2], C.violet[3], 0.02)
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.03)
    local frame = row:CreateTexture(nil, "ARTWORK")
    frame:SetSize(h - 6, h - 6)
    frame:SetPoint("LEFT", 2, 0)
    frame:SetColorTexture(0, 0, 0, 1)
    row.icon = row:CreateTexture(nil, "ARTWORK", nil, 1)
    row.icon:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    row.icon:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.right = AH.Text(row, "GameFontHighlightSmall", "RIGHT")
    row.right:SetPoint("TOPRIGHT", row, "TOPRIGHT", -2, -3)
    row.name = AH.Text(row, "GameFontHighlightSmall", "LEFT")
    row.name:SetPoint("TOPLEFT", frame, "TOPRIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
    row.sub = AH.Text(row, "GameFontDisableSmall", "LEFT")
    row.sub:SetPoint("BOTTOMLEFT", frame, "BOTTOMRIGHT", 6, 0)
    row.sub:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    row:SetScript("OnLeave", function() ns.HideTooltip() end)
    return row
end

-- infobulle d objet (celle du jeu, sur notre ligne)
function AH.ItemTip(owner, id, extra)
    local t = ns.Tooltip(owner, "ANCHOR_RIGHT")
    if not pcall(t.SetItemByID, t, id) then t:AddLine(AH.ItemLabel(id)) end
    for _, l in ipairs(extra or {}) do t:AddLine(l[1], l[2] or 1, l[3] or 1, l[4] or 1, true) end
    t:Show()
end

-- Recherche d un objet dans l HV : son nom dans la barre de recherche de
-- Blizzard, et une requete de liste si la liste des resultats est a
-- l ecran (sinon le joueur clique Rechercher). Aucun achat. text : texte
-- cherche a la place du nom (Essences : la partie commune des deux formes).
-- Blizzard sur Acheter : notre vue plein format se ferme (sa recherche
-- part dans l HV et se voit) ; ailleurs elle reste, avec le message.
-- also : autre itemID que la recherche montre aussi (Essences : l autre
-- forme). Un fil d achat en cours (Fil.lua) d un AUTRE objet que id (et
-- also) est arrete : il ne reste pas a cote des resultats d un autre
-- objet (le fil cherche lui-meme avec son propre id : jamais arrete)
function AH.Search(id, text, also)
    if InCombatLockdown() then ns.Say(L.COMBAT_BLOCKED) return end
    local ahf = ns.AHFrame and ns.AHFrame()
    if not ahf then return end
    local name = AH.str(text) or ns.ItemName(id)
    if not name then return end
    local sbar = AH.field(ahf, "SearchBar")
    if not AH.visible(sbar) then ns.Say(L.SHOP_AH_BUY_TAB) return end
    local feed = AH.Feed and AH.Feed()
    if type(feed) == "table" and feed.id ~= id and (also == nil or feed.id ~= also) and AH.StopFeed then
        AH.StopFeed()
    end
    -- leur barre est la (Acheter) mais peut-etre sous notre vue plein
    -- format : on la ferme pour que les resultats se voient
    if AH.FullShown and AH.FullShown() and AH.ShowFull then AH.ShowFull(false) end
    local box = AH.field(sbar, "SearchBox")
    if type(box) == "table" and box.SetText then pcall(box.SetText, box, name) end
    if not AH.visible(AH.field(ahf, "BrowseResultsFrame")) then
        ns.Say(string.format(L.SHOP_AH_TYPED, name))
        return
    end
    local ah = AH.api()
    if not (ah and ah.SendBrowseQuery) then return end
    if ah.IsThrottledMessageSystemReady and AH.call(ah.IsThrottledMessageSystemReady) == false then
        ns.Say(L.SHOP_AH_BUSY)
        return
    end
    local E = Enum and Enum.AuctionHouseSortOrder
    pcall(ah.SendBrowseQuery, {
        searchString = name,
        sorts = { { sortOrder = (E and E.Price) or 0, reverseSort = false },
                  { sortOrder = (E and E.Name) or 1, reverseSort = false } },
        filters = {}, itemClassFilters = {},
    })
end

-- Montant saisi : "12po 50pa", "12g50s", "12.5" (or), "3pa", "75pc" ;
-- nil si illisible. Pourcentage ("80%") : renvoie nil, pourcentage.
function AH.ParseMoney(text)
    text = AH.str(text)
    if not text then return nil end
    text = strtrim(text:lower()):gsub(",", ".")
    if text == "" then return nil end
    local pct = text:match("^(%d+%.?%d*)%s*%%$")
    if pct then return nil, tonumber(pct) end
    local plainNum = text:match("^(%d+%.?%d*)$")
    if plainNum then return math.floor(tonumber(plainNum) * 10000 + 0.5) end
    -- unites : celles de la langue du jeu d abord, puis g/s/c et po/pa/pc
    local units = {}
    local function add(sym, mult)
        sym = AH.str(sym)
        if sym and sym ~= "" and not units[sym:lower()] then units[sym:lower()] = mult end
    end
    add(L.MONEY_G, 10000); add(L.MONEY_S, 100); add(L.MONEY_C, 1)
    add("g", 10000); add("s", 100); add("c", 1)
    add("po", 10000); add("pa", 100); add("pc", 1)
    local total, any = 0, false
    local rest = text:gsub("(%d+%.?%d*)%s*([^%d%s%.]+)", function(n, unit)
        local mult = units[unit]
        if not mult then return nil end
        total, any = total + tonumber(n) * mult, true
        return ""
    end)
    if any and strtrim(rest) == "" then return math.floor(total + 0.5) end
end

-- appel protege d un rappel de page ou de compagnon : erreur signalee,
-- vrai si l appel a reussi
function AH.Try(fn, ...)
    if type(fn) ~= "function" then return true end
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
    return ok
end

-- mode d affichage de Blizzard, d apres ses sous-fenetres visibles (lecture)
function AH.BlizzMode(ahf)
    ahf = ahf or (ns.AHFrame and ns.AHFrame())
    if not ahf then return nil end
    if AH.visible(AH.field(ahf, "CommoditiesSellFrame")) or AH.visible(AH.field(ahf, "ItemSellFrame")) then return "sell" end
    if AH.visible(AH.field(ahf, "AuctionsFrame")) then return "mine" end
    return "buy"
end

---------------------------------------------------------------------------
-- Compagnon : AH.AddCompanion (voir l en-tete)
---------------------------------------------------------------------------

local BAND_H = 24        -- bande du titre du compagnon
local WANT = { sell = "sell", mine = "mine", buy = "feed" }

local comps = {}         -- cle -> definition
local frames = {}        -- cle -> cadre de la page du compagnon
local broken = {}        -- cle -> vrai si build a echoue
local side               -- cadre du compagnon
local shownKey           -- compagnon a l ecran (nil : aucun)
local closed = false     -- croix : cache jusqu au prochain changement de mode
local lastMode           -- dernier mode de Blizzard vu (nil : HV ferme)

function AH.AddCompanion(def)
    if type(def) ~= "table" or def.key == nil then return end
    comps[def.key] = def
end

-- CorpUIDB.auction.side : companion (vrai par defaut) ; les anciennes cles
-- (shown, tab, autoTab) restent telles quelles, plus lues ici
local function opts()
    local db = AH.DB()
    if not db then return nil end
    if type(db.side) ~= "table" then db.side = {} end
    local o = db.side
    if o.companion == nil then o.companion = true end
    return o
end

-- largeur du texte entier (AH.TextWidth de Widgets.lua, sinon GetStringWidth)
local function textWidth(fs)
    if AH.TextWidth then return AH.TextWidth(fs) end
    local ok, w = pcall(fs.GetStringWidth, fs)
    return ok and AH.num(w) or nil
end

local function textOf(fn)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn)
    if not ok then
        geterrorhandler()(a)
        return nil
    end
    return a, b
end

-- compagnon voulu pour un mode de Blizzard (nil : rien a cote)
local function wanted(mode)
    local def = comps[WANT[mode or ""] or ""]
    if not def then return nil end
    if def.active then
        local ok, v = pcall(def.active)
        if not ok then
            geterrorhandler()(v)
            return nil
        end
        if not v then return nil end
    end
    return def
end

local function pageOf(def)
    local p = frames[def.key]
    if p then return p end
    p = CreateFrame("Frame", nil, side)
    p:SetPoint("TOPLEFT", side, "TOPLEFT", 0, -(BAND_H + 1))
    p:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", 0, 0)
    p:Hide()
    frames[def.key] = p
    if def.build and not AH.Try(def.build, p) then broken[def.key] = true end
    return p
end

-- titre « CorpUI · <titre> » et lien facultatif
local function paintTitle(def)
    local t = textOf(def.title)
    t = (type(t) == "string" or type(t) == "number") and ("· " .. t) or ""
    if side.title:GetText() ~= t then side.title:SetText(t) end
    local text, fn = textOf(def.link)
    if type(text) == "string" and text ~= "" then
        side.linkFn = fn
        if side.link.text:GetText() ~= text then
            side.link.text:SetText(text)
            -- texte entier : GetStringWidth seul serait borne par la boite
            -- du lien precedent (texte ancre sur deux cotes)
            side.link:SetWidth(math.max(20, (textWidth(side.link.text) or 60) + 6))
        end
        side.link:Show()
    else
        side.linkFn = nil
        side.link:Hide()
    end
    local on = side.link:IsShown() and true or false
    if side.linkOn ~= on then
        side.linkOn = on
        side.title:SetPoint("RIGHT", on and side.link or side.closeBtn, "LEFT", -6, 0)
    end
end

-- bouton x : plaque sombre, lisere, croix d or
local function buildClose()
    local b = CreateFrame("Button", nil, side)
    b:SetSize(18, 18)
    b:SetPoint("TOPRIGHT", side, "TOPRIGHT", -3, -3)
    local edge = b:CreateTexture(nil, "BACKGROUND", nil, -8)
    edge:SetAllPoints()
    edge:SetColorTexture(0, 0, 0, 1)
    local fill = b:CreateTexture(nil, "BACKGROUND", nil, -7)
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    fill:SetColorTexture(0.14, 0.145, 0.176, 1)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 1)
    hl:SetColorTexture(1, 1, 1, 0.08)
    local x = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    x:SetPoint("TOPLEFT", 0, 0)
    x:SetPoint("BOTTOMRIGHT", 0, 1)
    x:SetText("×")
    x:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    b:SetScript("OnClick", function()
        -- son rappel close d abord (fil : AH.StopFeed), puis cache
        local def = shownKey and comps[shownKey]
        local p = shownKey and frames[shownKey]
        if def and p and def.close and not broken[def.key] then AH.Try(def.close, p) end
        closed = true
        AH.CompanionUpdate()
    end)
    b:SetScript("OnEnter", function(self)
        local t = ns.Tooltip(self, "ANCHOR_TOP")
        t:AddLine(L.AHF_COMP_CLOSE, 1, 1, 1, true)
        t:Show()
    end)
    b:SetScript("OnLeave", function() ns.HideTooltip() end)
    return b
end

-- lien or a droite du titre (« Reglages de l objet › »)
local function buildLink(closeBtn)
    local b = CreateFrame("Button", nil, side)
    b:SetHeight(BAND_H - 6)
    b:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.text:SetPoint("TOPLEFT", 0, 0)
    b.text:SetPoint("BOTTOMRIGHT", 0, 0)
    b.text:SetJustifyH("RIGHT")
    b.text:SetWordWrap(false)
    b.text:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    b:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 0.89, 0.54) end)
    b:SetScript("OnLeave", function(self) self.text:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) end)
    b:SetScript("OnClick", function()
        if side.linkFn then AH.Try(side.linkFn) end
    end)
    b:Hide()
    return b
end

local function build()
    side = CreateFrame("Frame", "CorpUIAuctionSide", UIParent)
    side:SetSize(W, 420)
    side:EnableMouse(true)
    ns.UI.Skin(side, 0.96, true)
    side:Hide()
    local band = side:CreateTexture(nil, "BACKGROUND", nil, -5)
    band:SetPoint("TOPLEFT", 0, 0)
    band:SetPoint("TOPRIGHT", 0, 0)
    band:SetHeight(BAND_H)
    band:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 1)
    local rule = side:CreateTexture(nil, "BORDER")
    rule:SetPoint("TOPLEFT", 0, -BAND_H)
    rule:SetPoint("TOPRIGHT", 0, -BAND_H)
    rule:SetHeight(1)
    rule:SetColorTexture(0, 0, 0, 1)
    ns.NoSnap(rule)
    local closeBtn = buildClose()
    side.closeBtn = closeBtn
    side.link = buildLink(closeBtn)
    -- « CorpUI » en police des titres, puis « · titre »
    local brand = side:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    pcall(ns.UI.HeadFont, brand, 11)
    brand:SetPoint("TOPLEFT", side, "TOPLEFT", 10, 0)
    brand:SetPoint("BOTTOMLEFT", side, "TOPLEFT", 10, -BAND_H)
    brand:SetJustifyH("LEFT")
    brand:SetText(ns.TITLE or "CorpUI")
    local title = side:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOPLEFT", brand, "TOPRIGHT", 4, 0)
    title:SetPoint("BOTTOMLEFT", brand, "BOTTOMRIGHT", 4, 0)
    title:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText("")
    side.title = title
end

local function place(ahf)
    if side.anchoredTo ~= ahf then
        side:ClearAllPoints()
        side:SetPoint("TOPLEFT", ahf, "TOPRIGHT", 4, 0)
        side.anchoredTo = ahf
    end
    local ok, h = pcall(ahf.GetHeight, ahf)
    h = ok and AH.num(h)
    if h and h > 200 and math.abs((side:GetHeight() or 0) - h) > 0.5 then side:SetHeight(h) end
    if ns.AHFollow then ns.AHFollow(side, ahf) end
end

local function hideCompanion()
    local def = shownKey and comps[shownKey]
    local p = shownKey and frames[shownKey]
    shownKey = nil
    if p then
        if def and def.hide and not broken[def.key] then AH.Try(def.hide, p) end
        p:Hide()
    end
    if side and side:IsShown() then side:Hide() end
end

-- refresh d un compagnon, sans reentree : un refresh qui rappelle
-- AH.Refresh(sa cle), AH.Refresh() ou AH.CompanionUpdate ne boucle pas
-- (AH.Try est un pcall : le drapeau retombe toujours)
local cbusy = {}
local function refreshComp(def, p)
    if not p or broken[def.key] or cbusy[def.key] then return end
    cbusy[def.key] = true
    AH.Try(def.refresh, p)
    cbusy[def.key] = false
end

local function showCompanion(def, ahf)
    if not side then build() end
    place(ahf)
    if shownKey ~= def.key then hideCompanion() end
    local fresh = shownKey ~= def.key or not side:IsShown()
    shownKey = def.key
    local p = pageOf(def)
    paintTitle(def)
    if fresh then
        p:Show()
        side:Show()
        if not broken[def.key] then AH.Try(def.show, p) end
    end
    refreshComp(def, p)
end

-- releve (0,25 s) : HV ferme -> tout cache ; mode de Blizzard change -> la
-- croix est oubliee (et aussi tant que la vue plein format est ouverte :
-- le compagnon revient a sa fermeture) ; compagnon du mode, s il y en a un
-- et que rien ne l empeche (reglage, croix, vue plein format ouverte, clic
-- en cours sur un onglet de Blizzard qui vient de fermer la vue)
local function tick()
    local ahf = ns.AHFrame and ns.AHFrame()
    local o = opts()
    if not (ahf and o) then
        hideCompanion()
        lastMode, closed = nil, false
        return
    end
    local mode = AH.BlizzMode(ahf)
    if mode ~= lastMode then
        lastMode = mode
        closed = false
    end
    local full = AH.FullShown and AH.FullShown()
    if full then closed = false end
    local held = AH.CompanionHeld and AH.CompanionHeld()
    local def = (o.companion and not closed and not full and not held) and wanted(mode) or nil
    if def then
        showCompanion(def, ahf)
    else
        hideCompanion()
    end
end
AH.CompanionUpdate = tick

-- oublie la croix et reevalue (AH.StartFeed : un nouveau fil se montre)
function AH.CompanionReset()
    closed = false
    tick()
end

function AH.RefreshCompanion(key)
    if not (side and side:IsShown() and shownKey) then return end
    if key ~= nil and key ~= shownKey then return end
    local def = comps[shownKey]
    if def then refreshComp(def, frames[shownKey]) end
end

-- place du compagnon a droite de l HV, pour les fenetres qui se collent a
-- l HV (CorpUI_Metiers : fenetre des courses) : reserved vrai si le
-- reglage du compagnon est coche (affiche ou pas encore) ; span : ecart
-- entre le bord droit de AuctionHouseFrame et le bord droit du compagnon,
-- en unites de AuctionHouseFrame (a multiplier par son echelle effective
-- divisee par celle de la fenetre qu on y colle)
function AH.CompanionReserved()
    local o = opts()
    return (o and o.companion) and true or false, 4 + W
end

function AH.Companion() return side end

function AH.CompanionKey()
    if side and side:IsShown() then return shownKey end
end

-- (les anciens onglets du volet sont devenus des pages AH.AddPage et des
-- compagnons AH.AddCompanion : AH.AddTab, AH.SelectTab, AH.Current et
-- AH.Side n existent plus ; AH.ShowFull, AH.CurrentPage, AH.CompanionKey
-- et AH.Companion les remplacent)

ns.Every(0.25, function() tick() end, "HV : compagnon", "hv")

-- reglages (section HV des options) : compagnon, ouverture sur notre onglet
ns.AHPanelHooks = ns.AHPanelHooks or {}
table.insert(ns.AHPanelHooks, function(panel, form)
    form:Header(L.AHF_SEC)
    form:Check(L.AHF_OPT_COMPANION, function()
        local o = opts()
        return o and o.companion
    end, function(v)
        local o = opts()
        if o then o.companion = v and true or false end
        tick()
    end)
    form:Check(L.AHF_OPT_OPEN, function()
        local f = AH.FullDB and AH.FullDB()
        return f and f.open
    end, function(v)
        local f = AH.FullDB and AH.FullDB()
        if f then f.open = v and true or false end
    end)
end)

-- bancs hors jeu
AH._tick = tick
