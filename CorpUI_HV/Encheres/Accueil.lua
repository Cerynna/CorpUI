--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : page Accueil de la vue plein format
    (Plein.lua), cle "home", ordre 0 : la page ouverte la toute premiere
    fois. Elle n a rien a elle : elle montre ce que les autres pages lui
    donnent (AH.AddSummary, Plein.lua) et deux vues de la comptabilite
    (AH.GoldSeries et AH.Ledger, Compta.lua).

    De haut en bas (page de 614 x 492 ; maquette Main.dc.html / 1,25) :
      - titre « Accueil » et, a droite, l etat du scan : dernier scan (ou
        son etat en cours, memes textes que la barre de scan : attente du
        serveur, reception, lecture N %, pause en combat), objets connus,
        royaume et faction de la base de prix ; infobulle : detail du scan
        (encheres lues ; en cours, en combat, prochain scan ou pret) ;
      - tuiles : celle de chaque resume, dans l ordre des resumes (book 10,
        mine 20, deals 30, writs 40 ; 5 au plus), largeurs egales ; clic ->
        la page du resume. Aucune tuile : un bloc gris qui le dit ;
      - « A faire maintenant » (a gauche) : les taches de tous les resumes,
        triees par priorite decroissante (a egalite : ordre des resumes,
        puis ordre de leur liste), 6 au plus (« 6 sur 9 » a droite du titre
        s il y en a plus). Une ligne : icone (objet : son infobulle, clic ->
        son fil d achat, sinon sa recherche dans l HV), texte, sous-texte,
        vrai bouton (onClick) ; clic ailleurs sur la ligne -> la page du
        resume ; infobulle : texte entier, sous-texte, tip. L Accueil y
        ajoute sa tache a lui : « Scan complet disponible » (scan possible
        et dernier scan vieux de 30 min ou plus, ou aucun scan), bouton
        « Scanner » = celui de la barre de scan (ns.AHStartScan s il existe,
        sinon le bouton de notre barre, pris par ns.AHBarHooks). Liste figee
        tant que la souris est sur le bloc (sauf apres un clic sur un de ses
        boutons) : une ligne ne change pas de tache sous le curseur. Rien a
        faire : un texte gris (scan en cours ; pas encore de scan : comment
        en lancer un) ;
      - « Or du compte, 30 jours » (a droite) : AH.GoldSeries(30), une barre
        par jour (aujourd hui en or) ; l echelle part un peu sous le plus
        bas pour que les ecarts se voient. Infobulle : jour, or, ecart avec
        la veille ; jour sans releve : pas de barre (infobulle qui le dit).
        Ecart sur la periode a droite du titre (le titre s arrete avant) ;
      - « Dernieres operations » : AH.Ledger().tx, les plus recentes
        d abord, sans les depots de mise en vente ni les frais d annulation
        (ils restent dans la Comptabilite), autant que la place le permet ;
        memes noms de genres que la Comptabilite (BOOK_K_*) ; infobulle
        detaillee (date, perso, acheteur ou vendeur, prix, part de l HV,
        depot rendu, montant) ; clic -> fil d achat de l objet (prix de
        revente et part de l HV d une vente), sinon sa recherche ; lien
        « Tout voir » -> Comptabilite (sous-entree des operations ;
        AH.BookShowAll si la Comptabilite le fournit : filtres remis a
        zero). Registre vide : comment le remplir ;
      - ligne d aide en bas.
    Rafraichie chaque seconde (Plein.lua) et sur AH.Refresh("home") :
    tuiles et taches 2 fois par seconde au plus, or et operations toutes les
    5 s (AH.GoldSeries parcourt tout l historique), tout a l affichage et
    apres un clic sur un bouton de tache.

    Clic sur un objet (icone de tache, ligne d operation) : AH.StartFeed
    (Fil.lua) avec source = page = "home" (lien « ‹ Accueil » du fil) quand
    l itemID est connu, sinon AH.Search (qui arrete un fil en cours d un
    autre objet : AH.StopFeed, Panneau.lua). ItemID d une operation : tx.id
    (achats, expirees, annulees : la piece jointe du courrier), sinon par
    le nom (GetItemInfoInstant, puis les noms vus par le module Persos,
    ns.root.itemNames), comme la Comptabilite.

    Tache d un resume (todo() rend une liste de tables) :
      text        texte (codes couleur permis) ; sans text, ecartee
      sub         sous-texte gris (facultatif)
      button      libelle du bouton (defaut : « Ouvrir ») ; le bouton n est
                  montre qu avec onClick
      onClick     fonction(tache, souris), appelee dans le clic (evenement
                  materiel : AH.StartFeed, AH.Search, AH.ShowFull... permis)
      disabled    vrai : bouton grise
      prio        nombre (0 par defaut) : les plus grands d abord
      item        itemID : icone, infobulle et fil d achat (ou recherche)
                  de l objet
      icon        texture quand il n y a pas d objet (sinon un carre teinte)
      tip         texte (ou fonction(tache)) : infobulle du bouton, ajoute a
                  celle de la ligne
      page, pageSub   page (et sous-entree) ouverte au clic sur la ligne ;
                  defaut : la page du resume
    Tuile d un resume (tile() rend une table, ou nil : pas de tuile) :
      label, value, sub, color ({r,g,b}), tip (defaut : « Clic : ouvrir la
      page » si le resume a une page).

    Taint : rien de Blizzard n est ecrit ni accroche. Lecture seule de
    C_Item.GetItemInfoInstant et C_Item.GetItemInfo (itemID et couleur de
    qualite d une operation par son nom : les ventes n ont pas d itemID),
    AH.QualityHex (par l itemID), ITEM_QUALITY_COLORS, UnitFactionGroup,
    BreakUpLargeNumbers, InCombatLockdown, time. Seuls nos cadres sont
    touches (Click() du bouton « Scanner » de NOTRE barre, Encheres.lua).
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS

local AH = ns.AH or {}
ns.AH = AH

local floor, max, min = math.floor, math.max, math.min

-- mesures (maquette a l echelle 1,25)
local DEF_W, DEF_H = 614, 492   -- page (taille illisible ou nulle : celle-ci)
local GAP = 8                   -- entre les blocs
local HEAD_H = 22               -- titre de la page
local TILE_H = 66               -- tuiles (AH.Tile)
local FOOT_H = 12               -- ligne d aide
local BPAD = 10                 -- marge interieure des blocs
local SEC_H = 18                -- intertitre (AH.Section)
local LEFT_SHARE = 1.35 / 2.35  -- part du bloc des taches dans la largeur
local MAX_TILES = 5
local MAX_TODO = 6
local ROW_H, ROW_GAP = 38, 6    -- ligne de tache
local ROWS_TOP = BPAD + SEC_H + 6
local ICON = 26
local BTN_MIN = 44              -- bouton « Voir » de la maquette : ~41
local CHART_TOP = BPAD + SEC_H + 8
local CHART_H = 84
local DATE_H = 12
local OPS_SEC = CHART_TOP + CHART_H + 3 + DATE_H + 10   -- intertitre des operations
local OPS_TOP = OPS_SEC + SEC_H + 6                     -- liste des operations
local OPS_H = 17
local MAX_OPS = 12
local DAYS = 30
local SUM_EVERY = 0.5           -- tuiles et taches : 2 fois par seconde au plus
local BOOK_EVERY = 5            -- or et operations : toutes les 5 s
local READ_MAX = 500            -- operations lues au plus (depuis la fin)
local REV_EVERY = 60            -- index des noms (Persos) refait au plus chaque minute
local SCAN_OLD = 30 * 60        -- tache « scan » : dernier scan vieux de 30 min

local GRAY = (AH.TINT and AH.TINT.gray) or { 0.62, 0.60, 0.66 }
local GOOD = (AH.TINT and AH.TINT.good) or { 0.44, 0.88, 0.54 }
local BAD = (AH.TINT and AH.TINT.bad) or { 1.00, 0.54, 0.49 }
local ORANGE = { 1, 0.5, 0.3 }  -- comme la barre de scan (pause, combat, delai)
local READY = { 0.3, 1, 0.3 }
local WHITE = { 1, 1, 1 }
local GRAY_HEX = "|cff9d98a8"
local GOLD_HEX = "|cffffd100"
local WHITE_HEX = "|cffffffff"

-- noms des genres : ceux de la Comptabilite (StringsCompta.lua), lus seulement
local KIND = { sale = "BOOK_K_SALE", buy = "BOOK_K_BUY", expired = "BOOK_K_EXPIRED", cancel = "BOOK_K_CANCEL",
               deposit = "BOOK_K_DEPOSIT", cancelfee = "BOOK_K_CANCELFEE" }
-- genre sans objet : ce que la Comptabilite met dans sa colonne Objet
local NOITEM = { deposit = "BOOK_ITEM_DEPOSIT", cancelfee = "BOOK_ITEM_CANCELFEE" }
-- pas dans « Dernieres operations » (un par mise en vente : ils noieraient
-- les ventes) ; ils restent dans la Comptabilite (« Tout voir »)
local SKIP = { deposit = true, cancelfee = true }

local ui        -- cadres et etat de la page (build)

---------------------------------------------------------------------------
-- Outils
---------------------------------------------------------------------------

-- erreur d une fonction d une autre page : au gestionnaire, une fois par
-- message (une tuile qui plante chaque seconde ne noie pas le journal)
local seenErr, nErr = {}, 0
local function report(err)
    local k = tostring(err)
    if seenErr[k] then return end
    if nErr >= 100 then seenErr, nErr = {}, 0 end
    seenErr[k] = true
    nErr = nErr + 1
    local h = geterrorhandler and geterrorhandler()
    if type(h) == "function" then h(err) end
end

-- appel protege : jusqu a 4 valeurs, nil si fn manque ou plante
local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
    report(a)
    return nil
end

local function tostr(v)
    if v == nil then return "" end
    if type(v) == "string" then return v end
    return tostring(v)
end

-- taille de notre cadre (ancre sur la fenetre de Blizzard : lue sous
-- pcall ; illisible, secrete ou nulle : celle de la maquette)
local function sizeOf(f)
    local okW, w = pcall(f.GetWidth, f)
    local okH, h = pcall(f.GetHeight, f)
    w, h = okW and AH.num(w), okH and AH.num(h)
    if not w or w <= 0 then w = DEF_W end
    if not h or h <= 0 then h = DEF_H end
    return w, h
end

local function newText(parent, font, justify, c)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    if c then fs:SetTextColor(c[1], c[2], c[3]) end
    return fs
end

local function setColor(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

local function hideTip() if ns.HideTooltip then ns.HideTooltip() end end

local function plainMoney(c)
    return (tostr(AH.Money(c)):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- montant signe, sans couleurs d argent (la couleur est celle du signe) :
-- texte, couleur
local function signed(c)
    if c > 0 then return "+" .. plainMoney(c), GOOD end
    if c < 0 then return "-" .. plainMoney(-c), BAD end
    return plainMoney(0), GRAY
end

-- horodatage -> date courte de la langue (L.AHH_DATE : format de date())
local function dateText(stamp)
    if type(date) == "function" then
        local ok, s = pcall(date, L.AHH_DATE, stamp)
        if ok and type(s) == "string" then return s end
    end
    return tostring(stamp)
end

-- jour de AH.GoldSeries (time() / 86400) : son midi UTC
local function dayText(day) return dateText(day * 86400 + 43200) end

-- souris sur un de nos cadres (sous pcall : faux si illisible)
local function overTest(f) return f:IsMouseOver() and true or false end
local function isOver(f)
    if type(f) ~= "table" or type(f.IsMouseOver) ~= "function" then return false end
    local ok, v = pcall(overTest, f)
    return ok and v
end

-- titre d un intertitre (AH.Section) arrete w px avant le bord droit (plus
-- un ecart) : un titre trop long est coupe (« ... ») au lieu de passer sous
-- ce qui est a sa droite (langues longues)
local function fitSecText(sec, w)
    local off = (w and w > 0) and -floor(w + 6.5) or 0
    if sec.cuiOff == off then return end
    sec.cuiOff = off
    sec.text:ClearAllPoints()
    sec.text:SetPoint("TOPLEFT", sec, "TOPLEFT", 0, 0)
    sec.text:SetPoint("TOPRIGHT", sec, "TOPRIGHT", off, 0)
end

-- texte de droite d un intertitre, le titre s arretant avant lui
local function setSecRight(sec, text, color)
    sec:SetRight(text, color)
    fitSecText(sec, (type(text) == "string" and text ~= "") and AH.TextWidth(sec.right) or 0)
end

-- itemID d apres un nom : GetItemInfoInstant (objet dans le cache du jeu),
-- sinon les noms vus par le module Persos (ns.root.itemNames, sauves ;
-- index inverse refait si la table change, au plus chaque minute sinon)
local nameIds, nNameIds = {}, 0
local revNames, revSrc, revAt
local function idOfName(name)
    if type(name) ~= "string" or name == "" then return nil end
    local id = nameIds[name]
    if id then return id end
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    id = AH.num(AH.call(fn, name))
    if not id then
        local names = ns.root and ns.root.itemNames
        if type(names) == "table" then
            local now = GetTime()
            if names ~= revSrc or not revAt or now - revAt >= REV_EVERY then
                revNames, revSrc, revAt = {}, names, now
                for k, n in pairs(names) do
                    if type(n) == "string" then revNames[n] = tonumber(k) end
                end
            end
            id = revNames[name]
        end
    end
    if id then
        if nNameIds >= 500 then nameIds, nNameIds = {}, 0 end
        nameIds[name] = id
        nNameIds = nNameIds + 1
    end
    return id
end

-- itemID d une operation du registre : celui du courrier (achats,
-- expirees, annulees), sinon par son nom (ventes)
local function txItemID(tx)
    return AH.num(tx.id) or idOfName(AH.str(tx.item))
end

-- clic sur un objet (dans un clic : evenement materiel) : son fil d achat
-- (Fil.lua) si l itemID est connu, avec le prix de revente et la part de
-- l HV d une vente ; sinon la recherche simple (AH.Search arrete un fil en
-- cours d un autre objet : il ne reste pas a cote de ces resultats)
local function feedOrSearch(id, name, label, tx)
    local nid = AH.num(id)
    if nid and AH.StartFeed then
        local f = { id = nid, text = name, source = "home", page = "home", label = label }
        local p = tx and AH.num(tx.p)
        if tx and tx.k == "sale" and p and p > 0 then
            f.resale = p / max(1, AH.num(tx.q) or 1)
            f.cut = (AH.num(tx.fee) or 0) / p
        end
        if call(AH.StartFeed, f) then return end
    end
    if AH.Search then AH.Search(id, name) end
end

-- ce que fera le clic sur un objet (ligne d aide de son infobulle)
local function itemTip(id)
    if AH.num(id) and AH.StartFeed then return L.AHH_ITEM_TIP_FEED end
    return L.AHH_ITEM_TIP
end

---------------------------------------------------------------------------
-- En-tete : titre, etat du scan
---------------------------------------------------------------------------

local function thousands(n)
    return AH.str(AH.call(BreakUpLargeNumbers, n)) or tostring(n)
end

-- royaume (le dernier connu, Core.lua) et faction : la base de prix est
-- par royaume et faction
local function placeText()
    local realm = ns.RealmName and AH.str(AH.call(ns.RealmName))
    if realm == "" or realm == "?" then realm = nil end
    local _, fac = AH.call(UnitFactionGroup, "player")
    fac = AH.str(fac)
    if fac == "" then fac = nil end
    if realm and fac then return realm .. " (" .. fac .. ")" end
    return realm or fac
end

local function scanInfo()
    local info = ns.AHScanInfo and call(ns.AHScanInfo)
    if type(info) == "table" then return info end
end

local function scanning(info)
    return info ~= nil and info.state ~= nil and info.state ~= "idle"
end

-- etat du scan, dans l ordre de la barre (Encheres.lua, activeText puis
-- idleText) : texte, couleur. Attente : secondes depuis la demande
-- (lastRequest, posee au meme instant que l etat "wait")
local function stateLine(info)
    local st = info and info.state
    if st == "wait" then
        local since, now = AH.num(info.lastRequest), AH.num(AH.call(time))
        if since and now then return string.format(L.AH_WAITING, max(0, floor(now - since))), C.gold end
        return L.AH_RECEIVING, C.gold
    end
    if st == "settle" then return L.AH_RECEIVING, C.gold end
    if scanning(info) then
        if info.paused == true and (st == "read" or st == "save" or st == "purge") then return L.AH_PAUSED, ORANGE end
        return string.format(L.AH_SCANNING, floor((AH.num(info.progress) or 0) * 100)), C.gold
    end
    if AH.call(InCombatLockdown) then return L.AH_COMBAT, ORANGE end
    local wait = info and AH.num(info.wait) or 0
    if wait > 0 then return string.format(L.AH_NEXT, math.ceil(wait / 60)), ORANGE end
    return L.AH_READY, READY
end

local function statusText(info)
    local parts = {}
    local last = info and AH.num(info.lastScan)
    if scanning(info) then
        parts[1] = stateLine(info)
    elseif last then
        parts[1] = string.format(L.AH_LAST, ns.FormatAgo(last))
    else
        parts[1] = L.AHH_NOSCAN
    end
    local items = info and AH.num(info.items) or 0
    if items > 0 then parts[#parts + 1] = string.format(L.AHH_KNOWN, thousands(floor(items))) end
    local place = placeText()
    if place then parts[#parts + 1] = place end
    return table.concat(parts, "  ·  ")
end

local function statusTip(self)
    if not ns.Tooltip then return end
    local info = scanInfo()
    local t = ns.Tooltip(self, "ANCHOR_BOTTOM")
    t:AddLine(L.MOD_AH)
    local last = info and AH.num(info.lastScan)
    if last then
        t:AddLine(string.format(L.AH_LAST, ns.FormatAgo(last)), 1, 1, 1)
        t:AddLine(string.format(L.AH_KNOWN, floor(AH.num(info.items) or 0)), 1, 1, 1)
        t:AddLine(string.format(L.AH_STATS2, floor(AH.num(info.auctions) or 0)), 1, 1, 1)
    else
        t:AddLine(L.AHH_NOSCAN_TIP, 1, 1, 1, true)
    end
    local txt, c = stateLine(info)
    t:AddLine(txt, c[1], c[2], c[3])
    t:Show()
end

local function paintStatus(info)
    local fs = ui.status
    fs:SetText(statusText(info))
    local W = sizeOf(ui.root)
    local tw = AH.TextWidth(ui.title) or 80
    local sw = AH.TextWidth(fs) or 0
    ui.statusHit:SetWidth(max(1, min(sw, W - tw - 12)))
end

local function buildHead(root)
    local title = newText(root, "GameFontNormalLarge", "LEFT", C.gold)
    if ns.UI and ns.UI.HeadFont then pcall(ns.UI.HeadFont, title, AH.TITLE_SIZE or 16) end
    title:SetPoint("LEFT", root, "TOPLEFT", 0, -HEAD_H / 2)
    title:SetPoint("RIGHT", root, "TOPRIGHT", 0, -HEAD_H / 2)
    title:SetText(L.AHH_HOME)
    ui.title = title
    -- ancres posees par layout (apres le titre)
    ui.status = newText(root, "GameFontHighlightSmall", "RIGHT", GRAY)
    local hit = CreateFrame("Frame", nil, root)
    hit:SetPoint("RIGHT", root, "TOPRIGHT", 0, -HEAD_H / 2)
    hit:SetSize(1, HEAD_H)
    hit:EnableMouse(true)
    hit:SetScript("OnEnter", statusTip)
    hit:SetScript("OnLeave", hideTip)
    ui.statusHit = hit
    local foot = newText(root, "GameFontHighlightSmall", "LEFT", GRAY)
    foot:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", 0, 0)
    foot:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", 0, 0)
    foot:SetText(L.AHH_FOOT)
    ui.foot = foot
end

---------------------------------------------------------------------------
-- Tuiles
---------------------------------------------------------------------------

local function tileClick(tile)
    local s = tile.cuiSum
    if s and s.page ~= nil then AH.ShowFull(true, s.page) end
end

-- largeurs egales ; refait seulement si le nombre ou la largeur change
local function placeTiles(n)
    local W = sizeOf(ui.root)
    if ui.tilesN == n and ui.tilesW == W then return end
    ui.tilesN, ui.tilesW = n, W
    local tw = n > 0 and (W - GAP * (n - 1)) / n or W
    for i = 1, n do
        local t = ui.tiles[i]
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", ui.tileRow, "TOPLEFT", (i - 1) * (tw + GAP), 0)
        t:SetSize(tw, TILE_H)
    end
end

local function paintTiles(list)
    local n = 0
    for _, s in ipairs(list) do
        if n >= MAX_TILES then break end
        local d = type(s) == "table" and call(s.tile) or nil
        if type(d) == "table" then
            n = n + 1
            local t = ui.tiles[n]
            if not t then
                t = AH.Tile(ui.tileRow)
                ui.tiles[n] = t
            end
            t.cuiSum = s
            t:Set(d.label, d.value, d.sub, d.color)
            t:SetOnClick(s.page ~= nil and tileClick or nil)
            local tip = d.tip
            if tip == nil and s.page ~= nil then tip = L.AHH_TILE_TIP end
            t:SetTip(tip)
            t:Show()
        end
    end
    for i = n + 1, #ui.tiles do
        ui.tiles[i]:Hide()
        ui.tiles[i].cuiSum = nil
    end
    placeTiles(n)
    ui.noTiles:SetShown(n == 0)
    ui.nTiles = n
end

local function buildTiles(root)
    local row = CreateFrame("Frame", nil, root)
    row:SetPoint("TOPLEFT", root, "TOPLEFT", 0, -(HEAD_H + GAP))
    row:SetPoint("TOPRIGHT", root, "TOPRIGHT", 0, -(HEAD_H + GAP))
    row:SetHeight(TILE_H)
    ui.tileRow, ui.tiles = row, {}
    local none = CreateFrame("Frame", nil, row)
    none:SetAllPoints(row)
    AH.Box(none)
    local fs = newText(none, "GameFontHighlightSmall", "CENTER", GRAY)
    fs:SetPoint("TOPLEFT", none, "TOPLEFT", BPAD, -BPAD)
    fs:SetPoint("BOTTOMRIGHT", none, "BOTTOMRIGHT", -BPAD, BPAD)
    fs:SetWordWrap(true)
    fs:SetText(L.AHH_NO_TILES)
    none:Hide()
    ui.noTiles = none
end

---------------------------------------------------------------------------
-- A faire maintenant
---------------------------------------------------------------------------

local function todoPage(it)
    local e = it.e
    if e.page ~= nil then return e.page, e.pageSub end
    return it.s.page
end

-- identite d une tache (resume + texte) : une ligne qui change de tache
-- sous la souris refait son infobulle
local function todoId(it)
    return tostring(it.s and it.s.key or it.si) .. "\1" .. tostr(it.e.text)
end

local function tipOf(e)
    local tip = e.tip
    if type(tip) == "function" then tip = call(tip, e) end
    if tip ~= nil and tip ~= "" then return tostr(tip) end
end

local function todoBtnClick(self, mouse)
    local row = self.cuiRow
    local it = row and row.it
    if not it then return end
    call(it.e.onClick, it.e, mouse)
    -- les taches ont pu changer : relues tout de suite, meme sous la souris
    if ui then ui.lastSum, ui.todoDirty = nil, true end
    AH.Refresh("home")
end

local function todoRowClick(self)
    local it = self.it
    if not it then return end
    local page, sub = todoPage(it)
    if page ~= nil then AH.ShowFull(true, page, sub) end
end

-- la souris quitte une ligne (ou son bouton, son icone) : liste relue au
-- prochain rafraichissement si elle n est plus sur le bloc
local function todoLeave()
    hideTip()
    if ui then ui.lastSum = nil end
end

local function todoRowEnter(self)
    local it = self.it
    if not (it and ns.Tooltip) then return end
    local e = it.e
    local t = ns.Tooltip(self, "ANCHOR_RIGHT")
    t:AddLine(tostr(e.text), 1, 1, 1, true)
    if e.sub ~= nil and e.sub ~= "" then t:AddLine(tostr(e.sub), GRAY[1], GRAY[2], GRAY[3], true) end
    local tip = tipOf(e)
    if tip then t:AddLine(tip, C.gold[1], C.gold[2], C.gold[3], true) end
    if todoPage(it) ~= nil then t:AddLine(L.AHH_ROW_TIP, GRAY[1], GRAY[2], GRAY[3], true) end
    t:Show()
end

local function todoBtnEnter(self)
    local row = self.cuiRow
    local e = row and row.it and row.it.e
    local tip = e and tipOf(e)
    if not (tip and ns.Tooltip) then return end
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(tip, 1, 1, 1, true)
    t:Show()
end

-- icone d objet seulement (sans objet, elle ne prend pas la souris)
local function todoIconEnter(self)
    local row = self.cuiRow
    local e = row and row.it and row.it.e
    if e and e.item ~= nil then
        AH.ItemTip(self, e.item, { { itemTip(e.item), GRAY[1], GRAY[2], GRAY[3] } })
    end
end

-- clic sur l icone d objet : son fil d achat (sinon sa recherche)
local function todoIconClick(self)
    local row = self.cuiRow
    local e = row and row.it and row.it.e
    if e and e.item ~= nil then feedOrSearch(e.item, nil, string.format(L.AHH_FEED, L.AHH_TODO)) end
end

-- infobulle d une ligne qui a change de tache sous la souris
local function retip(row)
    if not isOver(row) then return end
    hideTip()
    if row.btn:IsShown() and isOver(row.btn) then
        todoBtnEnter(row.btn)
    elseif isOver(row.iconBtn) then
        todoIconEnter(row.iconBtn)
    else
        todoRowEnter(row)
    end
end

local function buildTodoIcon(row)
    local f = CreateFrame("Button", nil, row)
    f:SetSize(ICON, ICON)
    f:SetPoint("LEFT", row, "LEFT", 0, 0)
    f:RegisterForClicks("LeftButtonUp")
    f.cuiRow = row
    local edge = f:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(0, 0, 0, 1)
    -- sans icone : un carre teinte de l accent, comme la maquette
    local ph = f:CreateTexture(nil, "ARTWORK")
    ph:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    ph:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    local v = C.violet
    ph:SetColorTexture(v[1] * 0.35, v[2] * 0.35, v[3] * 0.35, 1)
    local icon = f:CreateTexture(nil, "ARTWORK", nil, 1)
    icon:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f:SetScript("OnEnter", todoIconEnter)
    f:SetScript("OnLeave", todoLeave)
    f:SetScript("OnClick", todoIconClick)
    row.iconBtn, row.icon, row.ph = f, icon, ph
end

local function newTodoRow(i)
    local box = ui.todoBox
    local row = CreateFrame("Button", nil, box)
    row:SetHeight(ROW_H)
    local y = -(ROWS_TOP + (i - 1) * (ROW_H + ROW_GAP))
    row:SetPoint("TOPLEFT", box, "TOPLEFT", BPAD, y)
    row:SetPoint("TOPRIGHT", box, "TOPRIGHT", -BPAD, y)
    row:RegisterForClicks("LeftButtonUp")
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.04)
    if i > 1 then
        local sep = row:CreateTexture(nil, "BACKGROUND")
        sep:SetPoint("BOTTOMLEFT", row, "TOPLEFT", 0, ROW_GAP / 2)
        sep:SetPoint("BOTTOMRIGHT", row, "TOPRIGHT", 0, ROW_GAP / 2)
        sep:SetHeight(1)
        sep:SetColorTexture(1, 1, 1, 0.05)
    end
    row:SetScript("OnClick", todoRowClick)
    row:SetScript("OnEnter", todoRowEnter)
    row:SetScript("OnLeave", todoLeave)
    buildTodoIcon(row)
    local b = ns.UI.Button(row, "", BTN_MIN, todoBtnClick)
    b:SetHeight(22)
    b:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    b.cuiRow = row
    pcall(b.SetMotionScriptsWhileDisabled, b, true)
    b:HookScript("OnEnter", todoBtnEnter)
    b:HookScript("OnLeave", todoLeave)
    row.btn = b
    -- 11 px (maquette 13 / 1,25), avec ombre ; le sous-texte reste en 10
    row.text = newText(row, "GameFontNormalSmall2", "LEFT", WHITE)
    row.sub = newText(row, "GameFontHighlightSmall", "LEFT", GRAY)
    ui.rows[i] = row
    return row
end

-- textes entre l icone et le bouton ; sans sous-texte, centres en hauteur
local function anchorTodoText(row, right, hasSub)
    local key = right .. (hasSub and "s" or "")
    if row.cuiKey == key then return end
    row.cuiKey = key
    local x = ICON + 8
    local tx, sb = row.text, row.sub
    tx:ClearAllPoints()
    if hasSub then
        tx:SetPoint("TOPLEFT", row, "TOPLEFT", x, -6)
        tx:SetPoint("TOPRIGHT", row, "TOPRIGHT", right, -6)
    else
        tx:SetPoint("LEFT", row, "LEFT", x, 0)
        tx:SetPoint("RIGHT", row, "RIGHT", right, 0)
    end
    sb:ClearAllPoints()
    sb:SetPoint("TOPLEFT", tx, "BOTTOMLEFT", 0, -3)
    sb:SetPoint("TOPRIGHT", tx, "BOTTOMRIGHT", 0, -3)
end

local function fillTodo(row, it)
    local e = it.e
    local id = todoId(it)
    local changed = row.cuiId ~= nil and row.cuiId ~= id
    row.it, row.cuiId = it, id
    local tex = e.icon
    if e.item ~= nil and ns.ItemIcon then tex = ns.ItemIcon(e.item) or tex end
    row.icon:SetShown(tex ~= nil)
    if tex ~= nil then row.icon:SetTexture(tex) end
    row.ph:SetShown(tex == nil)
    row.iconBtn:EnableMouse(e.item ~= nil)
    local right, b = 0, row.btn
    if type(e.onClick) == "function" then
        b:SetText(tostr(e.button ~= nil and e.button or L.AHH_OPEN))
        local w = max(BTN_MIN, floor((AH.TextWidth(b.cuiText) or 0) + 20))
        b:SetWidth(w)
        b:SetEnabled(not e.disabled)
        b:Show()
        right = -(w + 8)
    else
        b:Hide()
    end
    local sub = e.sub ~= nil and tostr(e.sub) or ""
    anchorTodoText(row, right, sub ~= "")
    row.text:SetText(tostr(e.text))
    row.sub:SetText(sub)
    row.sub:SetShown(sub ~= "")
    row:Show()
    if changed then retip(row) end
end

-- priorite decroissante ; egalite : ordre des resumes, puis de leur liste
local function todoLess(a, b)
    if a.prio ~= b.prio then return a.prio > b.prio end
    if a.si ~= b.si then return a.si < b.si end
    return a.k < b.k
end

-- tache de l Accueil : « Scan complet disponible », bouton « Scanner » de
-- la barre de scan (Encheres.lua). ns.AHStartScan s il existe, sinon le
-- bouton de NOTRE barre (son OnClick lance le scan, avec ses garde-fous :
-- combat, delai, serveur occupe), pris quand la barre est construite
local SCAN_SUM = { key = "scan" }   -- pseudo-resume (pas de page, pas de tuile)
local scanBtn
ns.AHBarHooks = ns.AHBarHooks or {}
table.insert(ns.AHBarHooks, function(bar)
    if type(bar) == "table" and type(bar.button) == "table" then scanBtn = bar.button end
end)

local function scanStart()
    if type(ns.AHStartScan) == "function" then
        ns.AHStartScan()
    elseif scanBtn and AH.call(scanBtn.IsEnabled, scanBtn) then
        scanBtn:Click()
    end
end

local function scanTodo(info)
    if type(info) ~= "table" or info.state ~= "idle" then return nil end
    if (AH.num(info.wait) or 0) > 0 then return nil end
    local last, now = AH.num(info.lastScan), AH.num(AH.call(time))
    if last and (not now or now - last < SCAN_OLD) then return nil end
    local combat = AH.call(InCombatLockdown) and true or false
    -- le bouton de la barre suit canScan() (Encheres.lua) : grise, le notre aussi
    local can = type(ns.AHStartScan) == "function"
        or (scanBtn ~= nil and AH.call(scanBtn.IsEnabled, scanBtn) and true or false)
    local e = { button = L.AH_SCAN, onClick = scanStart, disabled = combat or not can,
                tip = combat and L.AH_COMBAT or L.AH_BTN_TIP }
    if last then
        e.text, e.sub, e.prio = L.AHH_SCAN_TODO, string.format(L.AHH_SCAN_SUB, ns.FormatAgo(last)), 5
    else
        e.text, e.sub, e.prio = L.AHH_SCAN_FIRST, L.AHH_SCAN_FIRST_SUB, 100
    end
    return e
end

local function collectTodos(list, info)
    local out = {}
    local scan = scanTodo(info)
    if scan then out[1] = { e = scan, s = SCAN_SUM, si = 0, k = 1, prio = scan.prio } end
    for si, s in ipairs(list) do
        local items = type(s) == "table" and call(s.todo) or nil
        if type(items) == "table" then
            for k, e in ipairs(items) do
                if type(e) == "table" and e.text ~= nil then
                    out[#out + 1] = { e = e, s = s, si = si, k = k, prio = AH.num(e.prio) or 0 }
                end
            end
        end
    end
    table.sort(out, todoLess)
    return out
end

local function paintTodo(list, info)
    local todos = collectTodos(list, info)
    local total = #todos
    local n = min(total, ui.fitTodo or MAX_TODO)
    for i = 1, n do fillTodo(ui.rows[i] or newTodoRow(i), todos[i]) end
    for i = n + 1, #ui.rows do
        local row = ui.rows[i]
        if row:IsShown() and isOver(row) then hideTip() end
        row:Hide()
        row.it, row.cuiId = nil, nil
    end
    setSecRight(ui.todoSec, total > n and string.format(L.AHH_TODO_MORE, n, total) or "")
    if total == 0 then
        local txt = L.AHH_TODO_NOSCAN
        if scanning(info) then
            txt = L.AHH_TODO_SCANNING
        elseif info and AH.num(info.lastScan) then
            txt = L.AHH_TODO_NONE
        end
        ui.todoEmpty:SetText(txt)
    end
    ui.todoEmpty:SetShown(total == 0)
    ui.todos = todos
end

local function buildTodo(box)
    local sec = AH.Section(box, L.AHH_TODO)
    sec:SetPoint("TOPLEFT", box, "TOPLEFT", BPAD, -BPAD)
    sec:SetPoint("TOPRIGHT", box, "TOPRIGHT", -BPAD, -BPAD)
    ui.todoSec, ui.rows = sec, {}
    local empty = newText(box, "GameFontHighlightSmall", "LEFT", GRAY)
    empty:SetPoint("TOPLEFT", box, "TOPLEFT", BPAD, -(ROWS_TOP + 2))
    empty:SetPoint("TOPRIGHT", box, "TOPRIGHT", -BPAD, -(ROWS_TOP + 2))
    empty:SetWordWrap(true)
    empty:SetJustifyV("TOP")
    empty:Hide()
    ui.todoEmpty = empty
end

---------------------------------------------------------------------------
-- Or du compte, 30 jours
---------------------------------------------------------------------------

-- infobulle d une barre (AH.Bars l appelle avec la barre)
local function goldTip(e)
    local head = GOLD_HEX .. (e.today and L.AHH_TODAY or (e.day and dayText(e.day) or "?")) .. "|r"
    if not e.v then return head .. "\n" .. GRAY_HEX .. L.AHH_GOLD_NONE .. "|r" end
    local s = head .. "\n" .. tostr(AH.Money(e.v))
    if e.prev then
        local txt, c = signed(e.v - e.prev)
        local hex = string.format("|cff%02x%02x%02x", floor(c[1] * 255 + 0.5), floor(c[2] * 255 + 0.5), floor(c[3] * 255 + 0.5))
        s = s .. "\n" .. hex .. string.format(L.AHH_GOLD_VS, txt) .. "|r"
    end
    return s
end

local function paintGold()
    local series = AH.GoldSeries and call(AH.GoldSeries, DAYS)
    if type(series) ~= "table" then series = {} end
    local vals, n = ui.goldVals, #series
    local lo, hi, first, last, prev
    local known = 0
    for i = 1, n do
        local d = series[i]
        local g = type(d) == "table" and AH.num(d.gold) or nil
        local e = vals[i]
        if not e then
            e = { tip = goldTip }
            vals[i] = e
        end
        e.v, e.prev, e.today = g, prev, i == n
        e.day = type(d) == "table" and AH.num(d.day) or nil
        e.color = i == n and C.gold or nil
        if g then
            known = known + 1
            if not lo or g < lo then lo = g end
            if not hi or g > hi then hi = g end
            first = first or g
            last = g
        end
        prev = g
    end
    for i = n + 1, #vals do vals[i] = nil end
    -- bas de l echelle un peu sous le plus bas : les ecarts se voient
    local base = 0
    if lo then
        local span = hi - lo
        if span <= 0 then span = max(hi * 0.1, 10000) end
        base = max(0, lo - span * 0.15)
    end
    ui.goldOpts.min = base
    ui.chart:SetValues(vals, ui.goldOpts)
    ui.goldEmpty:SetShown(known == 0)
    if known >= 2 then
        setSecRight(ui.goldSec, signed(last - first))
    else
        setSecRight(ui.goldSec, "")
    end
    ui.dateL:SetText((n > 0 and vals[1].day) and dayText(vals[1].day) or "")
    ui.dateR:SetText(n > 0 and L.AHH_TODAY or "")
    ui.goldKnown = known
end

local function buildGold(box)
    local sec = AH.Section(box, L.AHH_GOLD)
    sec:SetPoint("TOPLEFT", box, "TOPLEFT", BPAD, -BPAD)
    sec:SetPoint("TOPRIGHT", box, "TOPRIGHT", -BPAD, -BPAD)
    ui.goldSec = sec
    local chart = AH.Bars(box)
    chart:SetPoint("TOPLEFT", box, "TOPLEFT", BPAD, -CHART_TOP)
    chart:SetPoint("TOPRIGHT", box, "TOPRIGHT", -BPAD, -CHART_TOP)
    chart:SetHeight(CHART_H)
    ui.chart, ui.goldVals, ui.goldOpts = chart, {}, { min = 0, gap = 2 }
    local baseLine = box:CreateTexture(nil, "BORDER")
    baseLine:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, 0)
    baseLine:SetPoint("TOPRIGHT", chart, "BOTTOMRIGHT", 0, 0)
    baseLine:SetHeight(1)
    baseLine:SetColorTexture(1, 1, 1, 0.08)
    local empty = newText(box, "GameFontHighlightSmall", "CENTER", GRAY)
    empty:SetPoint("TOPLEFT", chart, "TOPLEFT", 8, 0)
    empty:SetPoint("BOTTOMRIGHT", chart, "BOTTOMRIGHT", -8, 0)
    empty:SetWordWrap(true)
    empty:SetText(L.AHH_GOLD_EMPTY)
    empty:Hide()
    ui.goldEmpty = empty
    local dl = newText(box, "GameFontHighlightSmall", "LEFT", GRAY)
    dl:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -3)
    dl:SetPoint("TOPRIGHT", chart, "BOTTOMRIGHT", 0, -3)
    local dr = newText(box, "GameFontHighlightSmall", "RIGHT", GRAY)
    dr:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -3)
    dr:SetPoint("TOPRIGHT", chart, "BOTTOMRIGHT", 0, -3)
    ui.dateL, ui.dateR = dl, dr
end

---------------------------------------------------------------------------
-- Dernieres operations (registre de Compta.lua : tx = { k, item, id, q,
-- p, fee, dep, who, t, char } ; k : sale, buy, expired, cancel, deposit,
-- cancelfee ; id : itemID de la piece jointe, sauf pour les ventes)
---------------------------------------------------------------------------

-- montant signe d une operation en cuivre (nil : pas d argent), comme les
-- bilans de Compta.lua (vente nette de la part de l HV)
local function txAmount(tx)
    local p = AH.num(tx.p) or 0
    if tx.k == "sale" then return p - (AH.num(tx.fee) or 0) end
    if tx.k == "buy" or tx.k == "deposit" or tx.k == "cancelfee" then return -p end
end

-- couleur de qualite d un objet par son nom : seulement les objets que le
-- jeu connait deja (repli quand l itemID est inconnu ou sans qualite lue)
local qualityOf, nQuality = {}, 0
local function nameHex(name)
    local hex = qualityOf[name]
    if hex then return hex end
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local _, _, q = AH.call(fn, name)
    q = AH.num(q)
    local colors = ITEM_QUALITY_COLORS
    local c = q and type(colors) == "table" and AH.field(colors, q)
    hex = c and AH.str(AH.field(c, "hex"))
    if hex then
        if nQuality >= 500 then qualityOf, nQuality = {}, 0 end
        qualityOf[name] = hex
        nQuality = nQuality + 1
    end
    return hex
end

-- couleur de qualite d une operation : par son itemID (comme la
-- Comptabilite ; AH.QualityHex demande l objet au jeu, la couleur arrive
-- a un rafraichissement suivant), sinon par son nom. AH.QualityHex rend du
-- blanc quand la qualite est inconnue : on essaie alors le nom
local function itemHex(tx, item)
    local id = txItemID(tx)
    local hex = id and AH.QualityHex and AH.QualityHex(id)
    if not hex or hex == WHITE_HEX then hex = nameHex(item) or hex end
    return hex or WHITE_HEX
end

-- nom du genre (celui de la Comptabilite)
local function kindText(tx)
    local key = KIND[tx.k]
    return key and L[key] or tostr(tx.k)
end

-- « Vente Lentille verte ×3 » : genre gris, objet couleur de qualite ;
-- sans objet (depot, frais) : ce que la Comptabilite met en colonne Objet
local function txLabel(tx)
    local s = GRAY_HEX .. kindText(tx) .. "|r"
    local item = AH.str(tx.item)
    if item and item ~= "" then
        s = s .. " " .. itemHex(tx, item) .. item .. "|r"
        local q = AH.num(tx.q)
        if q and q > 1 then s = s .. string.format(L.AHH_QTY, floor(q)) end
    elseif NOITEM[tx.k] then
        s = s .. " " .. GRAY_HEX .. L[NOITEM[tx.k]] .. "|r"
    end
    return s
end

-- texte de droite : montant signe, ou « depot perdu » d une expiree
local function txRight(tx)
    local a = txAmount(tx)
    if a then return signed(a) end
    if tx.k == "expired" then return L.AHH_LOST, GRAY end
    return "", GRAY
end

local function opDetails(t, tx)
    local who = AH.str(tx.who)
    if who and who ~= "" then
        if tx.k == "sale" then t:AddLine(string.format(L.AHH_TIP_BUYER, who), 1, 1, 1) end
        if tx.k == "buy" then t:AddLine(string.format(L.AHH_TIP_SELLER, who), 1, 1, 1) end
    end
    local p = AH.num(tx.p)
    if p and (tx.k == "sale" or tx.k == "buy") then
        t:AddLine(string.format(L.AHH_TIP_PRICE, tostr(AH.Money(p))), 1, 1, 1)
        local q = AH.num(tx.q) or 1
        if q > 1 then t:AddLine(string.format(L.AHH_TIP_UNIT, tostr(AH.Money(p / q))), 1, 1, 1) end
    end
    if tx.k == "sale" then
        local fee, dep = AH.num(tx.fee) or 0, AH.num(tx.dep) or 0
        if fee > 0 then t:AddLine(string.format(L.AHH_TIP_CUT, "-" .. tostr(AH.Money(fee))), 1, 1, 1) end
        if dep > 0 then t:AddLine(string.format(L.AHH_TIP_DEP, tostr(AH.Money(dep))), 1, 1, 1) end
    end
    local a = txAmount(tx)
    if a then
        local txt, c = signed(a)
        t:AddLine(string.format(L.AHH_TIP_NET, txt), c[1], c[2], c[3])
    end
    local item = AH.str(tx.item)
    if item and item ~= "" then t:AddLine(itemTip(txItemID(tx)), GRAY[1], GRAY[2], GRAY[3], true) end
end

local function opEnter(self)
    local tx = self.tx
    if not (tx and ns.Tooltip) then return end
    local t = ns.Tooltip(self, "ANCHOR_LEFT")
    t:AddLine(txLabel(tx), 1, 1, 1, true)
    local when = AH.num(tx.t)
    if when then
        local hour = type(date) == "function" and AH.str(AH.call(date, "%H:%M", when)) or ""
        local ago = ns.FormatAgo and ("  " .. GRAY_HEX .. "(" .. ns.FormatAgo(when) .. ")|r") or ""
        t:AddLine(string.format(L.AHH_TIP_WHEN, dateText(when), hour) .. ago, 1, 1, 1)
    end
    local char = AH.str(tx.char)
    if char and char ~= "" then
        -- "Nom-Royaume" ; royaume vide (Forever) : "Nom-"
        t:AddLine(string.format(L.AHH_TIP_CHAR, (char:gsub("%-$", ""))), GRAY[1], GRAY[2], GRAY[3])
    end
    opDetails(t, tx)
    t:Show()
end

-- clic : fil d achat de l objet (« Accueil · Vente »), sinon sa recherche
local function opClick(self)
    local tx = self.tx
    local item = tx and AH.str(tx.item)
    if not (item and item ~= "") then return end
    feedOrSearch(txItemID(tx), item, string.format(L.AHH_FEED, kindText(tx)), tx)
end

-- « Tout voir » : la Comptabilite sur ses operations ; AH.BookShowAll
-- (s il existe, Compta.lua) remet aussi ses filtres a zero
local function opsAll()
    if type(AH.BookShowAll) == "function" then
        call(AH.BookShowAll)
    else
        AH.ShowFull(true, "book", "ops")
    end
end

-- infobulle du lien : sans AH.BookShowAll, les filtres de la Comptabilite
-- restent appliques (le dire)
local function opsAllTip()
    if type(AH.BookShowAll) == "function" then return L.AHH_OPS_ALL_TIP end
    return L.AHH_OPS_ALL_TIP .. "\n" .. GRAY_HEX .. L.AHH_OPS_ALL_TIP2 .. "|r"
end

local function newOpRow(i)
    local list = ui.opsList
    local row = CreateFrame("Button", nil, list)
    row:SetHeight(OPS_H)
    row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * OPS_H)
    row:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, -(i - 1) * OPS_H)
    row:RegisterForClicks("LeftButtonUp")
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.04)
    row.right = newText(row, "GameFontHighlightSmall", "RIGHT")
    row.right:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.right:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.left = newText(row, "GameFontHighlightSmall", "LEFT")
    row.left:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.left:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row:SetScript("OnClick", opClick)
    row:SetScript("OnEnter", opEnter)
    row:SetScript("OnLeave", hideTip)
    ui.ops[i] = row
    return row
end

local function fillOp(row, tx)
    row.tx = tx
    row.left:SetText(txLabel(tx))
    local txt, c = txRight(tx)
    row.right:SetText(txt)
    setColor(row.right, c)
    -- le texte de gauche s arrete avant le montant (mesure du texte entier)
    local w = txt ~= "" and floor((AH.TextWidth(row.right) or 0) + 8.5) or 0
    if row.cuiW ~= w then
        row.cuiW = w
        row.left:ClearAllPoints()
        row.left:SetPoint("LEFT", row, "LEFT", 0, 0)
        row.left:SetPoint("RIGHT", row, "RIGHT", -w, 0)
    end
    row:Show()
end

-- les plus recentes d abord, sans depots ni frais (SKIP), READ_MAX lues
-- au plus ; texte vide seulement s il n y a rien a montrer (meme sans place)
local function paintOps()
    local r = AH.Ledger and call(AH.Ledger)
    local list = type(r) == "table" and type(r.tx) == "table" and r.tx or nil
    local n, fit, any = 0, ui.fitOps or MAX_OPS, false
    if list then
        local last = #list
        for i = last, max(1, last - READ_MAX + 1), -1 do
            local tx = list[i]
            if type(tx) == "table" and tx.k ~= nil and not SKIP[tx.k] then
                any = true
                if n >= fit then break end
                n = n + 1
                fillOp(ui.ops[n] or newOpRow(n), tx)
            end
        end
    end
    for i = n + 1, #ui.ops do
        ui.ops[i]:Hide()
        ui.ops[i].tx = nil
    end
    ui.opsEmpty:SetShown(not any)
    ui.nOps = n
end

local function buildOps(box)
    local sec = AH.Section(box, L.BOOK_SEC_LAST)
    sec:SetPoint("TOPLEFT", box, "TOPLEFT", BPAD, -OPS_SEC)
    sec:SetPoint("TOPRIGHT", box, "TOPRIGHT", -BPAD, -OPS_SEC)
    ui.opsSec = sec
    local link = AH.LinkButton(box, L.AHH_OPS_ALL, opsAll)
    link:SetPoint("TOPRIGHT", sec, "TOPRIGHT", 0, 1)
    if link.SetTip then link:SetTip(opsAllTip) end
    ui.opsLink = link
    local list = CreateFrame("Frame", nil, box)
    list:SetPoint("TOPLEFT", box, "TOPLEFT", BPAD, -OPS_TOP)
    list:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -BPAD, BPAD)
    ui.opsList, ui.ops = list, {}
    local empty = newText(list, "GameFontHighlightSmall", "LEFT", GRAY)
    empty:SetPoint("TOPLEFT", list, "TOPLEFT", 0, 0)
    empty:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, 0)
    empty:SetWordWrap(true)
    empty:SetJustifyV("TOP")
    empty:SetText(L.BOOK_EMPTY)
    empty:Hide()
    ui.opsEmpty = empty
end

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------

-- largeurs et nombres de lignes d apres la taille de la page
local function layout()
    local W, H = sizeOf(ui.root)
    local lowerH = max(0, H - (HEAD_H + GAP + TILE_H + GAP) - FOOT_H - GAP)
    ui.todoBox:SetWidth(max(1, floor((W - GAP) * LEFT_SHARE + 0.5)))
    ui.fitTodo = max(0, min(MAX_TODO, floor((lowerH - ROWS_TOP - BPAD + ROW_GAP) / (ROW_H + ROW_GAP))))
    ui.fitOps = max(0, min(MAX_OPS, floor((lowerH - OPS_TOP - BPAD) / OPS_H)))
    local tw = AH.TextWidth(ui.title) or 80
    ui.status:ClearAllPoints()
    ui.status:SetPoint("LEFT", ui.root, "TOPLEFT", tw + 12, -HEAD_H / 2)
    ui.status:SetPoint("RIGHT", ui.root, "TOPRIGHT", 0, -HEAD_H / 2)
    -- titre des operations : s arrete avant le lien « Tout voir › »
    local okL, lw = pcall(ui.opsLink.GetWidth, ui.opsLink)
    fitSecText(ui.opsSec, okL and AH.num(lw) or 0)
    ui.tilesW = nil
end

-- force : tout, tout de suite (affichage, taille changee). Les taches
-- restent figees tant que la souris est sur leur bloc (une ligne ne change
-- pas de tache sous le curseur), sauf apres un clic sur un de leurs boutons
-- (todoDirty) ; elles sont relues quand la souris le quitte
local function paint(force)
    if not ui then return end
    local now = GetTime()
    local info = scanInfo()
    paintStatus(info)
    if force or not ui.lastSum or now - ui.lastSum >= SUM_EVERY then
        ui.lastSum = now
        local list = AH.Summaries and call(AH.Summaries)
        if type(list) ~= "table" then list = {} end
        paintTiles(list)
        if force or ui.todoDirty or not isOver(ui.todoBox) then
            ui.todoDirty = nil
            paintTodo(list, info)
        end
    end
    if force or not ui.lastBook or now - ui.lastBook >= BOOK_EVERY then
        ui.lastBook = now
        paintGold()
        paintOps()
    end
end

local function onSize()
    layout()
    if ui.ready then paint(true) end
end

local function buildBoxes(root)
    local top = HEAD_H + GAP + TILE_H + GAP
    local left = CreateFrame("Frame", nil, root)
    left:SetPoint("TOPLEFT", root, "TOPLEFT", 0, -top)
    left:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", 0, FOOT_H + GAP)
    AH.Box(left)
    ui.todoBox = left
    local right = CreateFrame("Frame", nil, root)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", GAP, 0)
    right:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", 0, FOOT_H + GAP)
    AH.Box(right)
    ui.bookBox = right
    buildTodo(left)
    buildGold(right)
    buildOps(right)
end

local function build(page)
    ui = { page = page }
    local root = CreateFrame("Frame", nil, page)
    root:SetAllPoints(page)
    ui.root = root
    buildHead(root)
    buildTiles(root)
    buildBoxes(root)
    layout()
    root:SetScript("OnSizeChanged", onSize)
    ui.ready = true
end

local function show() paint(true) end
local function refresh() paint(false) end

if AH.AddPage then
    AH.AddPage({ key = "home", order = 0, label = function() return L.AHH_HOME end,
        build = build, show = show, refresh = refresh })
end

-- bancs hors jeu
AH._home = { ui = function() return ui end, paint = paint, layout = layout, goldTip = goldTip,
    stateLine = stateLine, idOfName = idOfName, txLabel = txLabel }
