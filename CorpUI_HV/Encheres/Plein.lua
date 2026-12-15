--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : vue plein format de l hotel des ventes

    Notre onglet « CorpUI » (CorpUIAuctionTab, a nous, parent UIParent) est
    pose juste apres l onglet « Ventes » de Blizzard (AuctionsTab, ancre lue,
    chevauchement de 15 px comme leurs onglets entre eux), habille comme les
    onglets de CorpUI_Habillage. Le cliquer ouvre notre vue plein format
    (CorpUIAuctionFull) : un cadre a nous qui couvre exactement la fenetre
    de Blizzard (SetAllPoints, strate juste au-dessus par ns.AHFollow) et
    prend la souris, sauf le coin de leur croix de fermeture (Camelot :
    28 x 28 en TOPRIGHT +0,+3 ; libre sur 30 x 26 px), qui reste cliquable.
    Bande du titre (26 px), menu a gauche (156 px : pages, sous-entrees de
    la page choisie, case d argent en bas), page a droite.

    Un clic sur un onglet de Blizzard ferme notre vue (GLOBAL_MOUSE_DOWN sur
    notre cadre + IsMouseOver de leurs onglets : aucun crochet) ; leur mode
    ne change qu au relachement : d ici la (GLOBAL_MOUSE_UP, au plus 1 s),
    AH.CompanionHeld() est vrai et le compagnon de l ancien mode ne se
    montre pas. Le releve ferme aussi la vue quand Blizzard change de mode
    ou qu un nouvel objet est pose a vendre depuis les sacs (meme deja sur
    Vendre : itemLocation de leur cadre de vente, comparee par table, lue
    seulement), et quand une de leurs fenetres attend le joueur (achat de
    marchandise et son voile DialogOverlay, confirmations StaticPopup
    d achat, d enchere, d annulation, de mise en vente) : elle passerait
    sous notre vue ; notre onglet est alors estompe et AH.ShowFull(true)
    refuse (message). Tant que notre vue est ouverte, leur onglet encore
    dessine comme actif est assombri par un calque a nous, sans souris. HV
    ferme : tout se cache ; a la reouverture notre vue reste fermee, sauf
    reglage « Ouvrir l hotel des ventes sur l onglet CorpUI »
    (CorpUIDB.auction.full.open, decoche par defaut).

    Ordre d affichage : notre vue (strate au-dessus de l HV, niveau HV + 10)
    couvrirait les sacs de CorpUI_Sacs (strate HIGH, niveau bas) qui
    chevauchent la fenetre : c est regle dans CorpUI_Sacs (applyLevel :
    hors combat, tant que notre vue est ouverte, les sacs passent au
    niveau de l HV + 30, lu par AH.FullShown). Rien a faire ici. Ne pas
    baisser notre vue : les etoiles de favoris de l HV (strate HIGH, HV + 3
    a 7) passeraient au travers.

    API (ns.AH) :
      AH.AddPage({
          key = "writs", order = 30,
          label = function() return L.X end,
          badge = function() return "146" end,     -- facultatif : texte a droite dans le menu (gris
                                                   -- par defaut, codes couleur permis ; nil = rien)
          subs = function() return { { key = "all", label = L.WRIT_ALL, badge = "146" }, ... } end,
                                                   -- facultatif : sous-entrees, montrees sous la page choisie
          build = function(page) end,              -- une fois, a la premiere ouverture de la page
          show = function(page, sub) end,          -- a chaque affichage et changement de sous-entree
          refresh = function(page) end,            -- a l affichage, sur AH.Refresh(key), chaque seconde
          hide = function(page) end,               -- facultatif
      })
        page : cadre du contenu, 614 x 492 dans une fenetre de 800 x 538
        (ancre sur la vue : suit sa taille). Sous-entrees : seules les
        tables avec une cle comptent ; une liste qui change est suivie au
        releve (sous-entree disparue : la premiere, nil si plus aucune, et
        show rappele). Un filet separe, dans le menu, la premiere page
        d ordre >= 70 (Reglages de vente). Toute erreur d un rappel est
        signalee (geterrorhandler) ; build en erreur : la page affiche un
        message et ses autres rappels ne sont plus appeles.
      AH.ShowFull(on, pageKey, subKey)  ouvre / ferme notre vue ; pageKey nil
                        ou inconnue : derniere page (Accueil la toute premiere
                        fois) ; subKey nil : derniere sous-entree de la page,
                        sinon la premiere. Vrai si fait (faux : HV ferme, ou
                        une fenetre de Blizzard attend le joueur).
      AH.CompanionHeld() vrai pendant un clic sur un onglet de Blizzard qui
                        vient de fermer la vue (Panneau.lua : pas de compagnon)
      AH.FullShown()    vrai si notre vue est a l ecran
      AH.CurrentPage()  pageKey, subKey choisies (vue fermee : celles qui
                        reviendront a l ouverture)
      AH.Refresh(key)   redessine la page de cle key si elle est affichee, et
                        le compagnon de cle key (Panneau.lua) ; nil : tout ;
                        badges du menu repris au releve suivant (0,25 s)
      AH.Shown(key)     vrai si la page OU le compagnon de cle key est a l ecran
      AH.NavRefresh()   recompte libelles, badges et sous-entrees du menu
      AH.AddSummary({ key = "book", order = 10, page = "book",
          tile = function() return { label = .., value = "+412 po", sub = "..", color = {r,g,b} } end,
          todo = function() return { { text = .., sub = .., button = L.SEE, onClick = fn, prio = 50,
                                       item = itemID }, ... } end })
      AH.Summaries()    copie de la liste, triee par order (Accueil)
      AH.PageLabel(key) libelle de la page key, comme dans le menu (nil si
                        inconnue) : lien de retour du fil d achat (Fil.lua)
      AH.FullDB()       CorpUIDB.auction.full = { page, subs = { [page] = sub }, open }
    Cles et ordres des pages : home 0, deals 10, bulkde 15, gap 16, shop 20, writs 30, ess 40,
    mine 50, book 60, sellcfg 70.

    Taint : rien n est ecrit dans les cadres ou tables de Blizzard, aucun
    crochet ; leurs onglets et leur croix sont seulement lus (champs par
    AH.field, methodes sous pcall).
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS

local issecret = issecretvalue or function() return false end

local AH = ns.AH or {}
ns.AH = AH

-- mesures de la maquette (planches a l echelle 1,25)
local TITLE_H = 26       -- bande du titre de notre vue
local CLOSE_W = 30       -- coin laisse libre a droite de la bande (croix de Blizzard)
local PAD = 10           -- marge interieure (12 / 1,25)
local NAV_W = 156        -- menu de gauche
local GAP = 10           -- entre le menu et la page
local ENTRY_H = 24       -- entree de page du menu
local ENTRY_GAP = 2      -- entre deux entrees (et sous-entrees)
local SUB_H = 20         -- sous-entree (toute la largeur du menu)
local SUB_TEXT_X = 18    -- retrait du libelle d une sous-entree
local SEP_ORDER = 70     -- filet au-dessus de la premiere page de cet ordre
local TAB_H = 32         -- onglets de Blizzard (PanelTabButtonTemplate)
local TAB_MIN = 70       -- largeur mini d un onglet (Blizzard_AuctionHouseTab.lua)
local REFRESH = 1        -- page affichee redessinee chaque seconde
local HOLD_MAX = 1       -- clic sur leur onglet : compagnon retenu au plus 1 s
local BLIZZ_TABS = { "BuyTab", "SellTab", "AuctionsTab" }
local SELL_FRAMES = { "ItemSellFrame", "CommoditiesSellFrame" }
-- fenetres de confirmation de Blizzard a l HV (StaticPopup1..4) : notre
-- vue ne s ouvre pas par-dessus (achat, enchere, annulation, mise en vente)
local BUSY_POPUPS = {
    BUYOUT_AUCTION = true, BID_AUCTION = true, CANCEL_AUCTION = true,
    PURCHASE_AUCTION_UNIQUE = true, AUCTION_HOUSE_POST_WARNING = true,
    AUCTION_HOUSE_POST_ERROR = true,
}
local GREY = { 0.62, 0.60, 0.66 }
local NAV_BG = { 0.09, 0.094, 0.114 }    -- entree du menu (#17181d)
local SUB_BG = { 0.063, 0.067, 0.082 }   -- sous-entree (#101115)
local WHITE = { 1, 1, 1 }
local T_ON = 0.25        -- teinte de l entree choisie (#3a2148 avec l accent violet)
local T_PARENT = 0.17    -- page choisie qui a des sous-entrees (#2a1934)

local pages = {}         -- definitions, triees par order
local summaries = {}     -- tuiles et taches de l Accueil
-- etat : cadres, page choisie, vue ouverte...
local S = { frames = {}, broken = {}, entries = {}, subBtns = {}, subs = {}, busy = {} }

local function byOrder(a, b)
    local oa, ob = a.order or 99, b.order or 99
    if oa ~= ob then return oa < ob end
    return tostring(a.key) < tostring(b.key)
end

-- appel protege : erreur signalee, vrai si reussi
local function try(fn, ...)
    if type(fn) ~= "function" then return true end
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
    return ok
end

-- texte d un rappel (ou d une chaine) ; nil si rien ou erreur
local function textOf(v)
    if type(v) == "function" then
        local ok, r = pcall(v)
        if not ok then
            geterrorhandler()(r)
            return nil
        end
        v = r
    end
    if type(v) == "number" then return tostring(v) end
    if type(v) == "string" then return v end
end

local function over(f, t, b, l, r)
    if type(f) ~= "table" or type(f.IsMouseOver) ~= "function" then return false end
    local ok, v = pcall(f.IsMouseOver, f, t, b, l, r)
    return ok and not issecret(v) and v == true
end

local function shown(f)
    if type(f) ~= "table" or type(f.IsShown) ~= "function" then return false end
    local ok, v = pcall(f.IsShown, f)
    return ok and not issecret(v) and v == true
end

local function ahFrame() return ns.AHFrame and ns.AHFrame() end

-- une fenetre de Blizzard attend le joueur (lecture seule) : achat de
-- marchandise (BuyDialog et leur voile DialogOverlay, aussi montre par
-- l avertissement de mise en vente) ou confirmation StaticPopup de l HV
local function blizzBusy(ahf)
    if AH.visible(AH.field(ahf, "DialogOverlay")) or AH.visible(AH.field(ahf, "BuyDialog")) then return true end
    for i = 1, 4 do
        local dlg = _G["StaticPopup" .. i]
        if AH.visible(dlg) then
            local which = AH.field(dlg, "which")
            if not issecret(which) and type(which) == "string" and BUSY_POPUPS[which] then return true end
        end
    end
    return false
end

-- objet pose dans leur cadre de vente (lecture seule) : SetPostItem cree
-- une nouvelle ItemLocation a chaque pose et ClearPostItem vide les deux
-- cadres avant ; comparer la table suffit (nil : rien de pose)
local function sellLoc(ahf)
    for i = 1, #SELL_FRAMES do
        local v = AH.field(AH.field(ahf, SELL_FRAMES[i]), "itemLocation")
        if not issecret(v) and type(v) == "table" then return v end
    end
end

-- teinte de l accent sur le fond (C.violet suit le theme choisi)
local function tint(t)
    local a, b = C.violet, C.bg
    return a[1] * t + b[1] * (1 - t), a[2] * t + b[2] * (1 - t), a[3] * t + b[3] * (1 - t)
end

local function fillWith(tx, r, g, b) tx:SetColorTexture(r, g, b, 1) end

function AH.FullDB()
    local db = AH.DB()
    if not db then return nil end
    if type(db.full) ~= "table" then db.full = {} end
    local f = db.full
    if type(f.subs) ~= "table" then f.subs = {} end
    if f.open == nil then f.open = false end
    return f
end

local function defOf(key)
    if key == nil then return nil end
    for _, d in ipairs(pages) do if d.key == key then return d end end
end

-- sous-entrees d une page : seulement les tables qui ont une cle (une
-- entree false, un nombre... venus d une liste mal construite sont ecartes)
local function subsOf(def)
    if type(def.subs) ~= "function" then return {} end
    local ok, list = pcall(def.subs)
    if not ok then
        geterrorhandler()(list)
        return {}
    end
    local out = {}
    if type(list) == "table" then
        for _, s in ipairs(list) do
            if type(s) == "table" and s.key ~= nil then out[#out + 1] = s end
        end
    end
    return out
end

-- sous-entree retenue si elle existe encore, sinon la premiere (nil : aucune)
local function validSub(def, sub)
    local list = subsOf(def)
    if #list == 0 then return nil end
    for _, s in ipairs(list) do if s.key == sub then return sub end end
    return list[1].key
end

---------------------------------------------------------------------------
-- Pages et resumes
---------------------------------------------------------------------------

function AH.AddPage(def)
    if type(def) ~= "table" or def.key == nil then return end
    for i, d in ipairs(pages) do
        if d.key == def.key then table.remove(pages, i) break end
    end
    pages[#pages + 1] = def
    table.sort(pages, byOrder)
    if S.open then AH.NavRefresh() end
end

function AH.AddSummary(def)
    if type(def) ~= "table" or def.key == nil then return end
    for i, d in ipairs(summaries) do
        if d.key == def.key then table.remove(summaries, i) break end
    end
    summaries[#summaries + 1] = def
    table.sort(summaries, byOrder)
end

function AH.Summaries()
    local out = {}
    for i, d in ipairs(summaries) do out[i] = d end
    return out
end

-- libelle d une page enregistree, comme dans le menu (fonction ou chaine) ;
-- nil si la page n existe pas ou n a pas de libelle (Fil.lua : lien
-- « ‹ Retour a ... » du fil d achat)
function AH.PageLabel(key)
    local def = defOf(key)
    if not def then return nil end
    local t = textOf(def.label)
    if t and t ~= "" then return t end
end

---------------------------------------------------------------------------
-- Cadres : textures simples
---------------------------------------------------------------------------

local function tex(host, layer, sub)
    local t = host:CreateTexture(nil, layer, nil, sub)
    ns.NoSnap(t)
    return t
end

-- quatre filets de 1 px sur le bord de "anchor"
local function ring(host, anchor, layer, sub)
    local list = {}
    for i = 1, 4 do list[i] = tex(host, layer, sub) end
    list[1]:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, 0)
    list[1]:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", 0, 0)
    list[1]:SetHeight(1)
    list[2]:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", 0, 0)
    list[2]:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", 0, 0)
    list[2]:SetHeight(1)
    list[3]:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, 0)
    list[3]:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", 0, 0)
    list[3]:SetWidth(1)
    list[4]:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", 0, 0)
    list[4]:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", 0, 0)
    list[4]:SetWidth(1)
    return list
end

local function paint(list, c, a)
    for _, x in ipairs(list) do x:SetColorTexture(c[1], c[2], c[3], a or 1) end
end

-- texte ancre sur deux cotes (cadre cree cache)
local function label(host, font, justify)
    local fs = host:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

---------------------------------------------------------------------------
-- Notre onglet (plaque comme CorpUI_Habillage/HotelVentes.lua ; lisere et
-- voile de l accent quand il est actif, comme dans la maquette ; survol)
---------------------------------------------------------------------------

-- actif : plaque sur toute la bande sous la fenetre, texte plus bas (comme
-- PanelTemplates_SelectTab : -3) ; inactif : plaque plus courte (texte +2)
local function placeTabSkin(s, active)
    local t = S.tab
    local y = active and -3 or 2
    s.text:ClearAllPoints()
    s.text:SetPoint("LEFT", t, "LEFT", 8, y)
    s.text:SetPoint("RIGHT", t, "RIGHT", -9, y)
    s.text:SetHeight(12)
    s.fill:ClearAllPoints()
    s.fill:SetPoint("LEFT", t, "LEFT", 8, 0)
    s.fill:SetPoint("RIGHT", t, "RIGHT", -9, 0)
    s.fill:SetPoint("TOP", t, "TOP", 0, -5)
    if active then
        s.fill:SetPoint("BOTTOM", t, "BOTTOM", 0, 1)
    else
        s.fill:SetPoint("BOTTOM", s.text, "BOTTOM", 0, -4)
    end
end

-- actif : lisere d accent, sans filet en haut (il prolonge la fenetre,
-- comme dans la maquette) ; survol : lisere d accent ; une fenetre de
-- Blizzard attend le joueur : texte estompe (le clic est refuse)
local function paintTab()
    local s = S.tabSkin
    if not s then return end
    local active = S.open and true or false
    if s.act ~= active then
        s.act = active
        placeTabSkin(s, active)
    end
    s.accent:SetShown(active)
    s.edges[1]:SetShown(not active)
    local c = (active or S.hover) and C.violet or C.border
    if s.ec ~= c then
        s.ec = c
        paint(s.edges, c)
    end
    local a = (active or S.hover) and 1 or 0.8
    if S.blocked and not active then a = 0.45 end
    s.text:SetAlpha(a)
end

local function tabTip(self)
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(ns.TITLE or "CorpUI")
    t:AddLine(L.AHF_TAB_TIP, 1, 1, 1, true)
    t:AddLine(L.AHF_TAB_TIP2, 0.7, 0.7, 0.7, true)
    t:Show()
end

local function buildTab()
    local t = CreateFrame("Button", "CorpUIAuctionTab", UIParent)
    t:SetSize(80, TAB_H)
    -- seule la plaque prend le clic (les 15 px qui chevauchent leur onglet restent a eux)
    t:SetHitRectInsets(8, 9, 5, 0)
    t:RegisterForClicks("LeftButtonUp")
    t:Hide()
    local s = {}
    s.fill = tex(t, "BACKGROUND", -8)
    s.fill:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0.95)
    s.accent = tex(t, "BACKGROUND", -7)
    s.accent:SetAllPoints(s.fill)
    ns.UI.Gradient(s.accent, "VERTICAL", C.violet[1], C.violet[2], C.violet[3], 0.05, C.violet[1], C.violet[2], C.violet[3], 0.38)
    s.accent:Hide()
    s.edges = ring(t, s.fill, "BACKGROUND", -6)
    s.hl = tex(t, "HIGHLIGHT")
    s.hl:SetAllPoints(s.fill)
    ns.UI.Gradient(s.hl, "VERTICAL", C.violet[1], C.violet[2], C.violet[3], 0.04, C.violet[1], C.violet[2], C.violet[3], 0.25)
    s.text = label(t, "GameFontNormalSmall", "CENTER")
    s.text:SetText(ns.TITLE or "CorpUI")
    t:SetScript("OnClick", function() AH.ShowFull(true) end)
    t:SetScript("OnEnter", function(self)
        S.hover = true
        paintTab()
        tabTip(self)
    end)
    t:SetScript("OnLeave", function()
        S.hover = false
        paintTab()
        ns.HideTooltip()
    end)
    S.tab, S.tabSkin = t, s
    placeTabSkin(s, false)
    s.act = false
    paintTab()
end

-- apres leur onglet « Ventes », meme hauteur ; largeur de leurs onglets
-- (texte + 40, 70 au moins : PanelTemplates_TabResize)
local function placeTab(ahf)
    local anchor = AH.field(ahf, "AuctionsTab")
    if type(anchor) ~= "table" then
        if S.tab then S.tab:Hide() end
        return
    end
    if not S.tab then buildTab() end
    local t = S.tab
    if t.anchoredTo ~= anchor then
        t:ClearAllPoints()
        t:SetPoint("LEFT", anchor, "RIGHT", -15, 0)
        t.anchoredTo = anchor
    end
    local okH, h = pcall(anchor.GetHeight, anchor)
    h = okH and AH.num(h)
    h = (h and h > 10) and h or TAB_H
    local fs = S.tabSkin.text
    local tw = (AH.TextWidth and AH.TextWidth(fs)) or AH.num(AH.call(fs.GetStringWidth, fs))
    local w = math.max(TAB_MIN, math.floor((tw or 36) + 40))
    if math.abs((t:GetWidth() or 0) - w) > 0.5 then t:SetWidth(w) end
    if math.abs((t:GetHeight() or 0) - h) > 0.5 then t:SetHeight(h) end
    if ns.AHFollow then ns.AHFollow(t, ahf) end
    if not t:IsShown() then t:Show() end
end

---------------------------------------------------------------------------
-- Calque sur leur onglet actif (vue ouverte)
---------------------------------------------------------------------------

local function activeBlizzTab(ahf)
    for _, k in ipairs(BLIZZ_TABS) do
        local t = AH.field(ahf, k)
        if type(t) == "table" and shown(AH.field(t, "LeftActive")) then return t end
    end
end

local function placeShade(ahf)
    local t = S.open and ahf and activeBlizzTab(ahf)
    if not t then
        if S.shade then S.shade:Hide() end
        return
    end
    if not S.shade then
        local f = CreateFrame("Frame", nil, UIParent)
        f:EnableMouse(false)
        local x = f:CreateTexture(nil, "OVERLAY")
        x:SetAllPoints()
        x:SetColorTexture(0, 0, 0, 0.55)
        S.shade = f
    end
    local f = S.shade
    if f.anchoredTo ~= t then
        f:ClearAllPoints()
        -- la plaque de l onglet actif (CorpUI_Habillage) : 8 / 9 px des bords, 5 du haut
        f:SetPoint("TOPLEFT", t, "TOPLEFT", 8, -5)
        f:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -9, 1)
        f.anchoredTo = t
    end
    if ns.AHFollow then ns.AHFollow(f, ahf) end
    if not f:IsShown() then f:Show() end
end

---------------------------------------------------------------------------
-- Menu de gauche
---------------------------------------------------------------------------

-- bouton du menu (entree ou sous-entree) : lisere noir, fond, survol,
-- libelle a gauche (retrait textX), badge a droite
local function navButton(h, textX)
    local b = CreateFrame("Button", nil, S.nav)
    b:SetHeight(h)
    local edge = tex(b, "BACKGROUND", -8)
    edge:SetAllPoints()
    edge:SetColorTexture(0, 0, 0, 1)
    b.fill = tex(b, "BACKGROUND", -7)
    b.fill:SetPoint("TOPLEFT", 1, -1)
    b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    local hl = tex(b, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 1)
    hl:SetColorTexture(1, 1, 1, 0.06)
    b.badge = label(b, "GameFontHighlightSmall", "RIGHT")
    b.badge:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, 0)
    b.badge:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -8, 0)
    b.label = label(b, "GameFontHighlightSmall", "LEFT")
    b.label:SetPoint("TOPLEFT", b, "TOPLEFT", textX, 0)
    b.label:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", textX, 0)
    b.label:SetPoint("RIGHT", b.badge, "LEFT", -4, 0)
    return b
end

local function entryClick(self) AH.ShowFull(true, self.key) end
local function subClick(self) AH.ShowFull(true, S.page, self.key) end

local function entry(i)
    local b = S.entries[i]
    if b then return b end
    b = navButton(ENTRY_H, 8)
    b:SetScript("OnClick", entryClick)
    S.entries[i] = b
    return b
end

local function subButton(i)
    local b = S.subBtns[i]
    if b then return b end
    b = navButton(SUB_H, SUB_TEXT_X)
    b:SetScript("OnClick", subClick)
    S.subBtns[i] = b
    return b
end

local function setTextColor(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

-- maquette : entree choisie en accent sombre, texte or ; page choisie qui
-- a des sous-entrees : accent plus sombre, texte blanc (la sous-entree
-- choisie prend l accent et l or) ; les autres : fond du menu
local function paintEntry(b, def, on, hasSubs)
    b.key = def.key
    b.label:SetText(textOf(def.label) or tostring(def.key))
    b.badge:SetText(textOf(def.badge) or "")
    setTextColor(b.badge, GREY)
    if on and hasSubs then
        fillWith(b.fill, tint(T_PARENT))
        setTextColor(b.label, WHITE)
    elseif on then
        fillWith(b.fill, tint(T_ON))
        setTextColor(b.label, C.gold)
    else
        fillWith(b.fill, NAV_BG[1], NAV_BG[2], NAV_BG[3])
        setTextColor(b.label, C.text)
    end
end

-- sous-entrees (deja filtrees par subsOf) de la page choisie, toute la
-- largeur du menu ; renvoie le nouveau y
local function layoutSubs(list, y, n)
    for _, s in ipairs(list) do
        n = n + 1
        local b = subButton(n)
        local on = s.key == S.sub
        b.key = s.key
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", S.nav, "TOPLEFT", 0, y)
        b:SetPoint("TOPRIGHT", S.nav, "TOPRIGHT", 0, y)
        b.label:SetText(textOf(s.label) or tostring(s.key))
        b.badge:SetText(textOf(s.badge) or "")
        setTextColor(b.label, on and C.gold or C.text)
        setTextColor(b.badge, on and C.gold or GREY)
        if on then
            fillWith(b.fill, tint(T_ON))
        else
            fillWith(b.fill, SUB_BG[1], SUB_BG[2], SUB_BG[3])
        end
        b:Show()
        y = y - SUB_H - ENTRY_GAP
    end
    return y, n
end

local function layoutNav()
    local y, ne, nsub, sep = 0, 0, 0, false
    S.sep:Hide()
    for _, def in ipairs(pages) do
        if not sep and ne > 0 and (def.order or 0) >= SEP_ORDER then
            -- filet : ~7 px de part et d autre (6 + 3 de la maquette, / 1,25)
            sep = true
            y = y - 5
            S.sep:ClearAllPoints()
            S.sep:SetPoint("TOPLEFT", S.nav, "TOPLEFT", 3, y)
            S.sep:SetPoint("TOPRIGHT", S.nav, "TOPRIGHT", -3, y)
            S.sep:Show()
            y = y - 1 - 7
        end
        ne = ne + 1
        local b = entry(ne)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", S.nav, "TOPLEFT", 0, y)
        b:SetPoint("TOPRIGHT", S.nav, "TOPRIGHT", 0, y)
        local on = def.key == S.page
        local list = on and subsOf(def) or nil
        paintEntry(b, def, on, list ~= nil and #list > 0)
        b:Show()
        y = y - ENTRY_H - ENTRY_GAP
        if list then y, nsub = layoutSubs(list, y, nsub) end
    end
    for i = ne + 1, #S.entries do S.entries[i]:Hide() end
    for i = nsub + 1, #S.subBtns do S.subBtns[i]:Hide() end
    S.empty:SetShown(ne == 0)
end

-- or du perso (GetMoney) et de tous les persos (CorpUIDB.alts du module
-- Persos, s il en connait d autres)
local function accountMoney(mine)
    local alts = ns.root and ns.root.alts
    if type(alts) ~= "table" then return nil end
    local me = ns.CharKey and ns.CharKey()
    local sum, n = mine or 0, 1
    for key, t in pairs(alts) do
        local m = type(t) == "table" and AH.num(t.money)
        if key ~= me and m then
            sum, n = sum + m, n + 1
        end
    end
    if n > 1 then return sum end
end

local function updateMoney()
    local box = S.money
    if not box then return end
    local mine = GetMoney and AH.num(AH.call(GetMoney))
    box.mine:SetText(mine and AH.Money(mine) or "?")
    local all = accountMoney(mine)
    box.allLabel:SetShown(all ~= nil)
    box.all:SetShown(all ~= nil)
    if all then box.all:SetText(AH.Money(all)) end
    local h = all and 70 or 38
    if math.abs((box:GetHeight() or 0) - h) > 0.5 then box:SetHeight(h) end
end

local function moneyLine(box, font, y, gold)
    local fs = label(box, font, "LEFT")
    fs:SetPoint("TOPLEFT", box, "TOPLEFT", 8, y)
    fs:SetPoint("TOPRIGHT", box, "TOPRIGHT", -8, y)
    fs:SetHeight(13)
    if gold then fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) end
    return fs
end

local function buildMoney()
    local box = CreateFrame("Frame", nil, S.nav)
    box:SetPoint("BOTTOMLEFT", S.nav, "BOTTOMLEFT", 0, 0)
    box:SetPoint("BOTTOMRIGHT", S.nav, "BOTTOMRIGHT", 0, 0)
    box:SetHeight(38)
    local edge = tex(box, "BACKGROUND", -8)
    edge:SetAllPoints()
    edge:SetColorTexture(0, 0, 0, 1)
    local fill = tex(box, "BACKGROUND", -7)
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    fill:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 1)
    local l1 = moneyLine(box, "GameFontDisableSmall", -6)
    l1:SetText(L.AHF_MONEY_CHAR)
    box.mine = moneyLine(box, "GameFontHighlightSmall", -20, true)
    box.allLabel = moneyLine(box, "GameFontDisableSmall", -38)
    box.allLabel:SetText(L.AHF_MONEY_ALL)
    box.all = moneyLine(box, "GameFontHighlightSmall", -52, true)
    S.money = box
end

-- sous-entree absente ou disparue (liste dynamique) : la retenue si elle
-- existe encore, sinon la premiere (nil si plus aucune) ; show rappele
local function fixSub()
    local def = defOf(S.page)
    if not def then return end
    local sub = validSub(def, S.sub)
    if sub == S.sub then return end
    S.sub = sub
    S.subs[def.key] = sub
    local f = AH.FullDB()
    if f then f.subs[def.key] = sub end
    local p = S.frames[def.key]
    if p and not S.broken[def.key] then try(def.show, p, sub) end
end

local function navBody()
    fixSub()
    layoutNav()
end

-- tout le corps sous pcall : une erreur ne laisse jamais navBusy a vrai
-- (un show qui rappelle NavRefresh ressort tout de suite)
function AH.NavRefresh()
    if not (S.nav and S.open) or S.navBusy then return end
    S.navBusy = true
    local ok, err = pcall(navBody)
    S.navBusy = false
    if not ok then geterrorhandler()(err) end
end

---------------------------------------------------------------------------
-- Notre vue
---------------------------------------------------------------------------

-- quatre bords de 1 px, le coin de la croix laisse libre
local function buildEdges(band, body)
    local top = tex(band, "OVERLAY", 7)
    top:SetPoint("TOPLEFT", band, "TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", band, "TOPRIGHT", 0, 0)
    top:SetHeight(1)
    local left = tex(band, "OVERLAY", 7)
    left:SetPoint("TOPLEFT", band, "TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", band, "BOTTOMLEFT", 0, 0)
    left:SetWidth(1)
    local list = ring(body, body, "OVERLAY", 7)
    list[#list + 1] = top
    list[#list + 1] = left
    paint(list, C.border)
end

local function buildTitle(band)
    local brand = band:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    pcall(ns.UI.HeadFont, brand, 12)
    brand:SetPoint("TOPLEFT", band, "TOPLEFT", 12, 0)
    brand:SetPoint("BOTTOMLEFT", band, "BOTTOMLEFT", 12, 0)
    brand:SetJustifyH("LEFT")
    brand:SetText(ns.TITLE or "CorpUI")
    local title = label(band, "GameFontHighlight", "LEFT")
    title:SetPoint("TOPLEFT", brand, "TOPRIGHT", 8, 0)
    title:SetPoint("BOTTOMLEFT", brand, "BOTTOMRIGHT", 8, 0)
    title:SetPoint("RIGHT", band, "RIGHT", -8, 0)
    title:SetText(L.AHF_TITLE)
end

local function buildFull()
    local full = CreateFrame("Frame", "CorpUIAuctionFull", UIParent)
    full:Hide()
    S.full = full
    -- bande du titre : souris prise, sauf le coin de la croix de Blizzard
    local band = CreateFrame("Frame", nil, full)
    band:SetPoint("TOPLEFT", full, "TOPLEFT", 0, 0)
    band:SetPoint("BOTTOMRIGHT", full, "TOPRIGHT", -CLOSE_W, -TITLE_H)
    band:EnableMouse(true)
    local bandBg = tex(band, "BACKGROUND", -8)
    bandBg:SetAllPoints()
    bandBg:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 1)
    -- corps : tout le reste, souris et molette prises (rien ne passe dessous)
    local body = CreateFrame("Frame", nil, full)
    body:SetPoint("TOPLEFT", full, "TOPLEFT", 0, -TITLE_H)
    body:SetPoint("BOTTOMRIGHT", full, "BOTTOMRIGHT", 0, 0)
    body:EnableMouse(true)
    body:EnableMouseWheel(true)
    body:SetScript("OnMouseWheel", function() end)
    local bodyBg = tex(body, "BACKGROUND", -8)
    bodyBg:SetAllPoints()
    bodyBg:SetColorTexture(C.bg[1], C.bg[2], C.bg[3], 1)
    local rule = tex(body, "BORDER")
    rule:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    rule:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
    rule:SetHeight(1)
    rule:SetColorTexture(0, 0, 0, 1)
    buildEdges(band, body)
    buildTitle(band)
    S.band, S.body = band, body
    -- menu
    local nav = CreateFrame("Frame", nil, body)
    nav:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -PAD)
    nav:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", PAD, PAD)
    nav:SetWidth(NAV_W)
    S.nav = nav
    S.sep = tex(nav, "ARTWORK")
    S.sep:SetHeight(1)
    S.sep:SetColorTexture(0.165, 0.165, 0.2, 1)
    S.sep:Hide()
    buildMoney()
    -- contenu des pages
    local host = CreateFrame("Frame", nil, body)
    host:SetPoint("TOPLEFT", body, "TOPLEFT", PAD + NAV_W + GAP, -PAD)
    host:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -PAD, PAD)
    S.host = host
    local empty = label(host, "GameFontDisable", "LEFT")
    empty:SetPoint("TOPLEFT", host, "TOPLEFT", 8, -8)
    empty:SetPoint("TOPRIGHT", host, "TOPRIGHT", -8, -8)
    empty:SetText(L.AHF_NO_PAGES)
    empty:Hide()
    S.empty = empty
end

local function placeFull(ahf)
    local full = S.full
    if full.anchoredTo ~= ahf then
        full:ClearAllPoints()
        full:SetAllPoints(ahf)
        full.anchoredTo = ahf
    end
    if ns.AHFollow then ns.AHFollow(full, ahf) end
end

-- cadre d une page, construit a la premiere ouverture
local function pageFrame(def)
    local p = S.frames[def.key]
    if p then return p end
    p = CreateFrame("Frame", nil, S.host)
    p:SetAllPoints(S.host)
    p:Hide()
    S.frames[def.key] = p
    if def.build and not try(def.build, p) then
        S.broken[def.key] = true
        local fs = label(p, "GameFontDisable", "LEFT")
        fs:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -8)
        fs:SetPoint("TOPRIGHT", p, "TOPRIGHT", -8, -8)
        fs:SetText(L.AHF_PAGE_FAIL)
    end
    return p
end

local function refreshPage()
    local def = S.open and defOf(S.page)
    local p = def and S.frames[def.key]
    if not p or S.broken[def.key] or S.busy[def.key] then return end
    S.busy[def.key] = true
    try(def.refresh, p)
    S.busy[def.key] = false
end

local function hidePage(key)
    local def = defOf(key)
    local p = def and S.frames[def.key]
    if not p then return end
    if def.hide and not S.broken[def.key] then try(def.hide, p) end
    p:Hide()
end

-- page a afficher : demandee, sinon la courante, la retenue, l Accueil, la premiere
local function pickPage(key)
    local f = AH.FullDB()
    return defOf(key) or defOf(S.page) or defOf(f and f.page) or defOf("home") or pages[1]
end

local function selectPage(key, sub, force)
    local def = pickPage(key)
    if not def then
        if S.page then hidePage(S.page) end
        S.page, S.sub = nil, nil
        AH.NavRefresh()
        return
    end
    if key ~= nil and key ~= def.key then sub = nil end
    local f = AH.FullDB()
    local stored = S.subs[def.key]
    if stored == nil and f then stored = f.subs[def.key] end
    sub = validSub(def, sub ~= nil and sub or stored)
    local samePage = def.key == S.page
    if not samePage and S.page then hidePage(S.page) end
    local changed = force or not samePage or sub ~= S.sub
    S.page, S.sub = def.key, sub
    S.subs[def.key] = sub
    if f then
        f.page = def.key
        f.subs[def.key] = sub
    end
    local p = pageFrame(def)
    p:Show()
    if changed and not S.broken[def.key] then try(def.show, p, sub) end
    S.last = GetTime()
    refreshPage()
    AH.NavRefresh()
end

local function watchClicks(on)
    if not S.watch then return end
    if on then
        pcall(S.watch.RegisterEvent, S.watch, "GLOBAL_MOUSE_DOWN")
    else
        pcall(S.watch.UnregisterEvent, S.watch, "GLOBAL_MOUSE_DOWN")
    end
end

local function companionUpdate()
    if AH.CompanionUpdate then AH.CompanionUpdate() end
end

local function closeFull()
    if not S.open then return false end
    S.open = false
    if S.page then hidePage(S.page) end
    if S.full then S.full:Hide() end
    if S.shade then S.shade:Hide() end
    watchClicks(false)
    paintTab()
    companionUpdate()
    return true
end

function AH.ShowFull(on, key, sub)
    if not on then return closeFull() end
    local ahf = ahFrame()
    if not (ahf and AH.DB()) then return false end
    -- une fenetre de Blizzard attend le joueur : elle passerait sous notre vue
    if blizzBusy(ahf) then
        closeFull()
        if ns.Say then ns.Say(L.AHF_BUSY) end
        return false
    end
    if not S.full then buildFull() end
    local reopen = not S.open
    S.open = true
    -- etat de Blizzard retenu a l ouverture seulement : un appel sur la vue
    -- deja ouverte (menu, page) n efface pas un changement que le releve
    -- n a pas encore vu
    if reopen then
        S.mode = AH.BlizzMode and AH.BlizzMode(ahf)
        S.sellLoc = sellLoc(ahf)
    end
    placeFull(ahf)
    S.full:Show()
    watchClicks(true)
    selectPage(key, sub, reopen)
    if reopen then updateMoney() end
    placeTab(ahf)
    placeShade(ahf)
    paintTab()
    companionUpdate()
    return true
end

function AH.FullShown()
    return (S.open and S.full ~= nil and S.full:IsShown()) and true or false
end

function AH.CurrentPage()
    if S.page then return S.page, S.sub end
    local f = AH.FullDB()
    if f and f.page then return f.page, f.subs[f.page] end
end

-- le menu suit au prochain releve (0,25 s) : une page peut appeler
-- AH.Refresh souvent (scan en cours), ses badges n ont pas besoin de plus
function AH.Refresh(key)
    if S.open and S.page and (key == nil or key == S.page) then refreshPage() end
    if S.open then S.navDirty = true end
    if AH.RefreshCompanion then AH.RefreshCompanion(key) end
end

function AH.Shown(key)
    if key == nil then
        return AH.FullShown() or (AH.CompanionKey and AH.CompanionKey() ~= nil) or false
    end
    if AH.FullShown() and S.page == key then return true end
    return AH.CompanionKey ~= nil and AH.CompanionKey() == key
end

---------------------------------------------------------------------------
-- Releve et evenements
---------------------------------------------------------------------------

-- clic sur leur onglet : le compagnon attend le relachement (leur OnClick,
-- donc leur changement de mode, vient au relachement)
local function watchRelease(on)
    if not S.watch then return end
    if on then
        pcall(S.watch.RegisterEvent, S.watch, "GLOBAL_MOUSE_UP")
    else
        pcall(S.watch.UnregisterEvent, S.watch, "GLOBAL_MOUSE_UP")
    end
end

-- vrai tant qu un clic sur un de leurs onglets, qui vient de fermer notre
-- vue, n est pas relache (au plus HOLD_MAX s) : le compagnon (Panneau.lua)
-- ne montre pas encore celui de l ancien mode
function AH.CompanionHeld()
    if not S.hold then return false end
    if GetTime() - S.hold < HOLD_MAX then return true end
    S.hold = nil
    return false
end

local function release()
    watchRelease(false)
    local h = S.hold
    if not h then return end
    -- leur OnClick (SetDisplayMode) passe avant l image suivante
    local function done()
        if S.hold == h then
            S.hold = nil
            companionUpdate()
        end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, done) else done() end
end

local function hideAll()
    closeFull()
    if S.tab then S.tab:Hide() end
    if S.shade then S.shade:Hide() end
    S.hover = false
    S.hold = nil
    S.blocked = false
    watchRelease(false)
end

-- clic gauche (enfonce) sur un de leurs onglets pendant que notre vue est
-- ouverte (leurs onglets ne repondent qu au clic gauche)
local function onMouseDown(button)
    if not S.open or (button ~= nil and button ~= "LeftButton") then return end
    local ahf = ahFrame()
    if not ahf then return end
    -- notre onglet (sa plaque) passe devant les 15 px qu il recouvre
    if S.tab and over(S.tab, -5, 0, 8, -9) then return end
    for _, k in ipairs(BLIZZ_TABS) do
        local t = AH.field(ahf, k)
        if AH.visible(t) and over(t) then
            -- le mode de Blizzard ne change qu au relachement : le compagnon
            -- de l ancien mode ne doit pas se montrer d ici la
            S.hold = GetTime()
            watchRelease(true)
            AH.ShowFull(false)
            return
        end
    end
end

-- la vue se ferme : Blizzard change de mode, un nouvel objet est pose a
-- vendre (meme mode : Vendre -> Vendre), ou une de leurs fenetres attend
-- le joueur. Case videe par Blizzard (objet parti) : retenue, sans fermer.
local function mustClose(ahf, busy)
    if busy then return true end
    if AH.BlizzMode and AH.BlizzMode(ahf) ~= S.mode then return true end
    local loc = sellLoc(ahf)
    if loc == nil then
        S.sellLoc = nil
        return false
    end
    return loc ~= S.sellLoc
end

-- releve (0,25 s) : onglet place, vue suivie, page redessinee chaque seconde
local function tick()
    local ahf = ahFrame()
    if not ahf then
        if S.wasAH then hideAll() end
        S.wasAH = false
        return
    end
    if not AH.DB() then return end
    local busy = blizzBusy(ahf)
    S.blocked = busy
    if not S.wasAH then
        S.wasAH = true
        local f = AH.FullDB()
        if f and f.open and not S.open and not busy then AH.ShowFull(true) end
    end
    placeTab(ahf)
    if S.open then
        if mustClose(ahf, busy) then
            AH.ShowFull(false)
        else
            placeFull(ahf)
            placeShade(ahf)
            local now = GetTime()
            if now - (S.last or 0) >= REFRESH then
                S.last = now
                refreshPage()
                S.navDirty = true
            end
            if S.navDirty then
                S.navDirty = false
                AH.NavRefresh()
            end
        end
    end
    paintTab()
end

S.watch = CreateFrame("Frame")
S.watch:SetScript("OnEvent", function(self, event, button)
    if ns.ModuleOff("hv", self) then return end
    if event == "GLOBAL_MOUSE_DOWN" then
        onMouseDown(button)
    elseif event == "GLOBAL_MOUSE_UP" then
        release()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        hideAll()
        S.wasAH = false
    elseif event == "AUCTION_HOUSE_SHOW" then
        -- leur fenetre s affiche dans la foulee : releve a l image suivante
        if C_Timer and C_Timer.After then C_Timer.After(0, tick) end
    elseif event == "PLAYER_MONEY" then
        if S.open then updateMoney() end
    end
end)
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "PLAYER_MONEY" }) do
    pcall(S.watch.RegisterEvent, S.watch, e)
end

ns.Every(0.25, function() tick() end, "HV : onglet CorpUI", "hv")

-- bancs hors jeu
AH._fullTick = tick
AH._fullState = S
AH._fullMouseDown = onMouseDown
