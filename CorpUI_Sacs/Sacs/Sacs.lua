--[[--------------------------------------------------------------------------
    CorpUI - module Sacs
    Un seul sac pour tous les sacs (0 a 4).
      clic droit       : utiliser l objet (vendre chez un marchand) ; bouton
                         securise type "item", marche aussi en combat
      clic gauche      : prendre / poser (aussi en combat : jeter un objet)
      Maj + clic       : lien dans le chat
      Ctrl + clic gauche : verrouiller / deverrouiller l objet (cadenas) :
                         chez le marchand ou a l HV, il n est ni vendu au
                         clic droit ni pris au curseur (ns.ItemLocked)
      Ctrl + clic droit : cabine d essayage
      glisser-deposer  : ranger (aussi en combat)
    Recherche (les objets qui ne correspondent pas s estompent), tri, or,
    places libres. Options : taille et espacement des cases, lisere de
    qualite, objets de quete, nouveaux objets surlignes, niveau d objet,
    icone de l ensemble d equipement (gestionnaire du jeu, coin haut gauche),
    objets des ensembles a part (un bloc par ensemble, un clic sur son titre
    le cache ou le montre), regroupement par type (affichage seulement : chaque bouton reste lie a
    son sac et a sa place reels ; la disposition ne change que hors combat).

    Ouverture : les touches des sacs (B, Maj+B...) cliquent un bouton
    securise qui ouvre/ferme notre sac, meme en combat. Ouvert
    automatiquement chez un marchand, a la banque, au courrier. Vue plein
    format de CorpUI_HV a l ecran : le sac passe au-dessus d elle (niveau
    releve hors combat, applyLevel) ; le reste du temps, niveau de base
    (le compagnon de l HV reste au-dessus des sacs, comme l ancien volet).
    Les sacs de Blizzard sont ranges dans un parent cache (option).
    Les boutons d objets, les titres de blocs et l habillage de la fenetre
    sont partages avec la fenetre de banque (ns.BagsShared, Banque.lua).
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L

local issecret = issecretvalue or function() return false end

-- taille et espacement des cases : reglages (db.size, db.spacing)
local PAD, HEAD, FOOT = 10, 52, 30
local MIN_WIDTH = 250     -- place pour la recherche, Trier et la croix
local QUEST_COLOR = { 1, 0.85, 0.1 }
local NEW_COLOR = { 1, 0.82, 0.25 }
local BAG_BINDINGS = { "OPENALLBAGS", "TOGGLEBACKPACK", "TOGGLEBAG1", "TOGGLEBAG2", "TOGGLEBAG3", "TOGGLEBAG4" }
local BLIZZ = { "ContainerFrameCombinedBags" }
for i = 1, 13 do table.insert(BLIZZ, "ContainerFrame" .. i) end

local db
local frame, toggleBtn, search, freeText, moneyText
local buttons = {}     -- "bag:slot" -> bouton
local layoutPending = false
-- PNJ ou fenetre ouverts (marchand, banque, poste, hotel des ventes,
-- echange) : le clic droit doit vendre / deposer / joindre, pas utiliser
local contexts = {}
local contextPending = false
local function atNPC() return next(contexts) ~= nil end
local owner = CreateFrame("Frame")

-- Un contexte reste ouvert si sa fermeture n a pas ete vue (05/12 : potions
-- impossibles a boire en combat ; hors combat le clic passait encore par un
-- autre chemin). Le jeu ferme ses fenetres de PNJ sur
-- PLAYER_INTERACTION_MANAGER_FRAME_HIDE (type d interaction) : on l ecoute
-- aussi, et un contexte est reverifie aupres du jeu (interaction en cours,
-- ou sa fenetre affichee) avant chaque clic droit et a l entree en combat.
local CONTEXT_CHECK = {
    merchant = { frames = { "MerchantFrame" }, types = { "Merchant" } },
    bank = { frames = { "BankFrame" }, types = { "Banker", "CharacterBanker", "AccountBanker" } },
    mail = { frames = { "MailFrame" }, types = { "MailInfo" } },
    auction = { frames = { "AuctionHouseFrame", "AuctionFrame" }, types = { "Auctioneer" } },
    trade = { frames = { "TradeFrame" }, types = { "TradePartner" } },
}
-- type d interaction du jeu -> contexte
local INTERACTION_CONTEXT = {}
do
    local T = Enum and Enum.PlayerInteractionType
    if type(T) == "table" then
        for c, spec in pairs(CONTEXT_CHECK) do
            for _, name in ipairs(spec.types) do
                if T[name] ~= nil then INTERACTION_CONTEXT[T[name]] = c end
            end
        end
    end
end

local function isTrue(ok, v) return ok and not issecret(v) and v == true end

-- vrai si le jeu dit l interaction encore en cours, ou sa fenetre affichee
-- (les deux doivent dire non pour fermer le contexte)
local function contextOpen(c)
    local spec = CONTEXT_CHECK[c]
    if not spec then return true end
    local PIM, T = C_PlayerInteractionManager, Enum and Enum.PlayerInteractionType
    if type(PIM) == "table" and type(PIM.IsInteractingWithNpcOfType) == "function" and type(T) == "table" then
        for _, name in ipairs(spec.types) do
            if T[name] ~= nil and isTrue(pcall(PIM.IsInteractingWithNpcOfType, T[name])) then return true end
        end
    end
    for _, name in ipairs(spec.frames) do
        local f = rawget(_G, name)
        if type(f) == "table" and type(f.IsShown) == "function" and isTrue(pcall(f.IsShown, f)) then return true end
    end
    return false
end

-- ferme les contextes que le jeu ne connait plus ; vrai si un l etait
local function pruneContexts()
    local changed = false
    for c in pairs(contexts) do
        if not contextOpen(c) then
            contexts[c] = nil
            changed = true
        end
    end
    return changed
end

-- dernier clic droit en combat (PostClick, lu par /corp sacs diag)
local lastCombatClick

---------------------------------------------------------------------------
-- Objets
---------------------------------------------------------------------------

-- trousseau de cles (KEYRING_CONTAINER, -2) : seulement si le jeu le montre
-- (C_ActionBar.ShouldShowKeyring, comme ses propres sacs)
local KEY_BAG = KEYRING_CONTAINER or (Enum and Enum.BagIndex and Enum.BagIndex.Keyring)
if type(KEY_BAG) ~= "number" then KEY_BAG = nil end
local function keyringShown()
    if not KEY_BAG then return false end
    if C_ActionBar and C_ActionBar.ShouldShowKeyring then
        local ok, v = pcall(C_ActionBar.ShouldShowKeyring)
        if ok and not issecret(v) and v == false then return false end
    end
    return true
end
local function keyringSize()
    if GetKeyRingSize then
        local ok, n = pcall(GetKeyRingSize)
        if ok and type(n) == "number" and not issecret(n) and n > 0 then return n end
    end
    local fn = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local ok, n = pcall(fn, KEY_BAG)
    return (ok and type(n) == "number" and not issecret(n)) and n or 0
end

local function containerInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        return ok and info or nil
    end
end

-- nombre lisible (ni secret ni autre chose qu un nombre), sinon nil
local function num(v)
    if v == nil or issecret(v) or type(v) ~= "number" then return nil end
    return v
end

-- couleur de qualite ; minQ : qualite minimale (2 = vert, 0 = tout)
local function qualityColor(q, minQ)
    q = num(q)
    if not q or q < (minQ or 2) then return nil end
    local fn = C_Item and C_Item.GetItemQualityColor
    if fn then
        local ok, r, g, b = pcall(fn, q)
        if ok and num(r) and num(g) and num(b) then return r, g, b end
    end
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b end
end

-- classe d objet (classID) et emplacement d equipement, sans attendre le cache
local function itemClass(itemID)
    itemID = num(itemID)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not itemID or not fn then return nil end
    local ok, _, _, _, equipLoc, _, classID = pcall(fn, itemID)
    if not ok then return nil end
    if issecret(equipLoc) or type(equipLoc) ~= "string" then equipLoc = nil end
    return num(classID), equipLoc
end

-- objet de quete ? (et "commence une quete" pas encore prise)
local function questState(bag, slot)
    local fn = C_Container and C_Container.GetContainerItemQuestInfo
    if not fn then return false, false end
    local ok, q = pcall(fn, bag, slot)
    if not ok or type(q) ~= "table" then return false, false end
    local isQuest, questID, active = q.isQuestItem, q.questID, q.isActive
    if issecret(isQuest) or issecret(questID) or issecret(active) then return false, false end
    return isQuest and true or false, (questID and not active) and true or false
end

local function isNewItem(bag, slot)
    if not (C_NewItems and C_NewItems.IsNewItem) then return false end
    local ok, v = pcall(C_NewItems.IsNewItem, bag, slot)
    return ok and not issecret(v) and v and true or false
end

-- Ensembles d equipement (gestionnaire d equipement du jeu, fiche perso) :
-- nom et icone de chacun, relus a EQUIPMENT_SETS_CHANGED. Liste vide (pas
-- encore recue du serveur) : relue toutes les 5 s au plus.
local equipSets, equipSetsAt = nil, 0
local SET_FALLBACK = ns.MEDIA .. "menu_character"
local function readEquipSets()
    local E = C_EquipmentSet
    local list = {}
    if E and E.GetEquipmentSetIDs and E.GetEquipmentSetInfo then
        local ok, ids = pcall(E.GetEquipmentSetIDs)
        if ok and type(ids) == "table" then
            for _, id in ipairs(ids) do
                local ok2, name, icon = pcall(E.GetEquipmentSetInfo, id)
                if ok2 and type(name) == "string" and not issecret(name) and name ~= ""
                    and icon ~= nil and not issecret(icon) then
                    -- order : rang dans la liste du jeu (ordre des blocs)
                    list[#list + 1] = { name = name, icon = icon, order = #list + 1 }
                end
            end
        end
    end
    equipSets, equipSetsAt = list, GetTime()
    return list
end

-- dans un ensemble, mais aucun nom reconnu : icone generique, bloc a part
-- (sous le titre "Ensembles d equipement"), apres ceux du jeu
local SET_OTHER = { icon = SET_FALLBACK, order = math.huge }

-- ensemble de la case (le premier que le jeu cite) : { name, icon, order },
-- SET_OTHER, ou nil hors ensemble. Le jeu donne les noms des ensembles
-- separes par des virgules : un nom est reconnu entier (debut ou virgule
-- avant, fin ou virgule apres).
local function equipSetOf(bag, slot)
    local fn = C_Container and C_Container.GetContainerItemEquipmentSetInfo
    if not fn then return nil end
    local ok, inSet, names = pcall(fn, bag, slot)
    if not ok or issecret(inSet) or not inSet then return nil end
    local sets = equipSets
    if not sets or (#sets == 0 and GetTime() - equipSetsAt > 5) then sets = readEquipSets() end
    if issecret(names) or type(names) ~= "string" then names = "" end
    local best, at, loose, looseAt
    for _, s in ipairs(sets) do
        local from = 1
        while true do
            local a, z = names:find(s.name, from, true)
            if not a then break end
            if not looseAt or a < looseAt then loose, looseAt = s, a end
            local head = a == 1 or names:sub(1, a - 1):match(",%s*$") ~= nil
            local tail = z == #names or names:sub(z + 1, z + 1) == ","
            if head and tail then
                if not at or a < at then best, at = s, a end
                break
            end
            from = a + 1
        end
    end
    return best or loose or SET_OTHER
end

-- icone de l ensemble de la case, sinon nil
local function equipSetIcon(bag, slot)
    local s = equipSetOf(bag, slot)
    return s and s.icon
end

local function clearNew(b)
    if b.isNew and C_NewItems and C_NewItems.RemoveNewItem then
        pcall(C_NewItems.RemoveNewItem, b.bag, b.slot)
    end
    b.isNew = false
    b.glow:Hide()
end

-- niveau d objet de l equipement (armes, armures), sinon nil
local NO_ILVL = { [""] = true, INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_BODY = true,
                  INVTYPE_TABARD = true, INVTYPE_AMMO = true, INVTYPE_NON_EQUIP_IGNORE = true }
-- (memorise par lien : le niveau d un objet ne change pas)
local ilvlCache = {}
local function itemLevel(link, classID, equipLoc)
    if not link or issecret(link) or (classID ~= 2 and classID ~= 4) then return nil end
    if not equipLoc or NO_ILVL[equipLoc] then return nil end
    local c = ilvlCache[link]
    if c ~= nil then return c or nil end
    local fn = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
    if not fn then return nil end
    local ok, lvl = pcall(fn, link)
    lvl = ok and num(lvl)
    -- objet pas encore charge (nil) : pas memorise, relu la prochaine fois
    if ok and lvl == nil then return nil end
    local v = (lvl and lvl > 1) and math.floor(lvl + 0.5) or false
    ilvlCache[link] = v
    return v or nil
end

-- categorie d affichage (regroupement par type)
local GROUP_ORDER = { "equip", "consum", "trade", "quest", "misc", "empty" }
local GROUP_LABEL = { equip = "BAGS_GROUP_EQUIP", consum = "BAGS_GROUP_CONSUM", trade = "BAGS_GROUP_TRADE",
                      quest = "BAGS_GROUP_QUEST", misc = "BAGS_GROUP_MISC", empty = "BAGS_GROUP_EMPTY" }
-- classID : 0 consommable, 2 arme, 3 gemme, 4 armure, 5 composant,
-- 7 artisanat, 8 amelioration, 9 recette, 12 quete
local CLASS_GROUP = { [0] = "consum", [8] = "consum", [2] = "equip", [4] = "equip",
                      [3] = "trade", [5] = "trade", [7] = "trade", [9] = "trade", [12] = "quest" }
local function category(bag, slot)
    local info = containerInfo(bag, slot)
    if not info then return "empty" end
    if questState(bag, slot) then return "quest" end
    local classID, equipLoc = itemClass(info.itemID)
    local g = classID and CLASS_GROUP[classID]
    -- armure "divers" non equipable (ex. objet a tenir) : divers
    if g == "equip" and (not equipLoc or NO_ILVL[equipLoc]) then g = "misc" end
    return g or "misc"
end

local newCount = 0

-- texte de la recherche (partage par les sacs et la banque), en minuscules
local function currentQuery()
    return search and strlower(strtrim(search:GetText() or "")) or ""
end

-- met a jour un bouton (sacs ou banque). query : recherche en minuscules ;
-- noNew : pas de lueur "nouvel objet" (banque). Renvoie vrai si l objet
-- est nouveau.
local function updateButton(b, query, noNew)
    local info = containerInfo(b.bag, b.slot)
    if not info then
        b.icon:SetTexture(nil)
        b.count:SetText("")
        b.border:Hide()
        b.cd:Clear()
        b.ilvl:SetText("")
        b.questMark:Hide()
        b.isNew = false
        b.glow:Hide()
        b.lock:Hide()
        b.setIcon:Hide()
        b.setEdge:Hide()
        b.link = nil
        return false
    end
    -- icone de l ensemble d equipement (option), a la taille de la case
    local setTex = db.setIcon and equipSetIcon(b.bag, b.slot)
    if setTex then
        local s = math.max(10, math.floor(b:GetWidth() * 0.36 + 0.5))
        b.setIcon:SetSize(s, s)
        b.setIcon:SetTexture(setTex)
        b.setIcon:Show()
        b.setEdge:Show()
    else
        b.setIcon:Hide()
        b.setEdge:Hide()
    end
    -- cadenas : objet verrouille (Ctrl + clic gauche), a la taille de la case
    if ns.ItemLocked(num(info.itemID)) then
        local s = math.max(11, math.floor(b:GetWidth() * 0.42 + 0.5))
        b.lock:SetSize(s, s)
        b.lock:Show()
    else
        b.lock:Hide()
    end
    b.icon:SetTexture(info.iconFileID)
    b.icon:SetDesaturated(info.isLocked and true or false)
    local stack = num(info.stackCount) or 1
    b.count:SetText(stack > 1 and stack or "")
    b.link = info.hyperlink
    -- lisere : quete (option), sinon qualite (option)
    local isQuest, starts = false, false
    if db.questBorder then isQuest, starts = questState(b.bag, b.slot) end
    local r, g, bl
    if isQuest then
        r, g, bl = QUEST_COLOR[1], QUEST_COLOR[2], QUEST_COLOR[3]
    elseif db.qualityBorder then
        r, g, bl = qualityColor(info.quality, db.qualityLow and 0 or 2)
    end
    if r then
        b.border:SetColorTexture(r, g, bl, 1)
        b.border:Show()
    else
        b.border:Hide()
    end
    b.questMark:SetShown(starts)
    -- niveau d objet
    local lvl
    if db.itemLevel then
        local classID, equipLoc = itemClass(info.itemID)
        lvl = itemLevel(info.hyperlink, classID, equipLoc)
    end
    if lvl then
        local qr, qg, qb = qualityColor(info.quality, 0)
        b.ilvl:SetTextColor(qr or 1, qg or 1, qb or 1)
        b.ilvl:SetText(lvl)
    else
        b.ilvl:SetText("")
    end
    -- nouvel objet : lueur jusqu au survol ou a la fermeture des sacs
    b.isNew = (not noNew) and db.newGlow and isNewItem(b.bag, b.slot) or false
    b.glow:SetShown(b.isNew)
    if C_Container.GetContainerItemCooldown then
        local ok, start, duration = pcall(C_Container.GetContainerItemCooldown, b.bag, b.slot)
        if ok and start then pcall(b.cd.SetCooldown, b.cd, start, duration) end
    end
    -- recherche : estomper ce qui ne correspond pas
    query = query or ""
    local name = (not issecret(info.hyperlink) and type(info.hyperlink) == "string") and ns.LinkName(info.hyperlink) or ""
    if issecret(name) or type(name) ~= "string" then name = "" end
    b.icon:SetAlpha((query == "" or strlower(name):find(query, 1, true)) and 1 or 0.2)
    return b.isNew
end

local newList = {}       -- boutons des nouveaux objets (pulsation)

local function updateAll()
    if not frame or not frame:IsShown() then return end
    local free, total = 0, 0
    newCount = 0
    for i = #newList, 1, -1 do newList[i] = nil end
    local query = currentQuery()
    -- (une case d un bloc cache reste affichee, dans un bloc cache : comptee)
    for _, b in pairs(buttons) do
        if b:IsShown() then
            if updateButton(b, query) then
                newCount = newCount + 1
                newList[newCount] = b
            end
            -- places libres : celles des sacs (pas du trousseau)
            if b.bag ~= KEY_BAG then
                total = total + 1
                if not b.link then free = free + 1 end
            end
        end
    end
    freeText:SetText(string.format(L.BAGS_FREE, free, total))
    moneyText:SetText(ns.FormatMoney(GetMoney()))
end

-- recharges seulement (BAG_UPDATE_COOLDOWN)
local function updateCooldowns()
    if not frame or not frame:IsShown() or not C_Container.GetContainerItemCooldown then return end
    for _, b in pairs(buttons) do
        if b.link and b:IsShown() then
            local ok, start, duration = pcall(C_Container.GetContainerItemCooldown, b.bag, b.slot)
            if ok and start then pcall(b.cd.SetCooldown, b.cd, start, duration) end
        end
    end
end

---------------------------------------------------------------------------
-- Boutons
---------------------------------------------------------------------------

-- banque ouverte : type de banque a donner au jeu pour deposer (comme les
-- sacs de Blizzard : UseContainerItem(sac, place, nil, typeDeBanque))
local function bankDepositType()
    if not contexts.bank then return nil end
    return Enum and Enum.BankType and Enum.BankType.Character
end

-- clic droit "a la main" : vendre, deposer, joindre, ou (banque) ranger
-- dans les sacs. Hors combat seulement.
local function useItem(self)
    if InCombatLockdown() or not (C_Container and C_Container.UseContainerItem) then return end
    local bt = (not self.isBank) and bankDepositType() or nil
    if bt ~= nil then
        pcall(C_Container.UseContainerItem, self.bag, self.slot, nil, bt, false)
    else
        pcall(C_Container.UseContainerItem, self.bag, self.slot)
    end
end

-- Hotel des ventes : le clic droit du jeu (mettre l objet en vente) appelle
-- AuctionHouseFrame:SetPostItem. Appele par l addon, il marquerait la vente
-- (bouton "Creer une vente" bloque ensuite), et UseContainerItem y est
-- refuse aux addons. Le bouton du sac de Blizzard (cache, mais ses sacs
-- sont ouverts par le jeu a l HV) est donc clique par l action securisee
-- "click" : son propre code met l objet en vente, sans trace de l addon.
-- courrier : onglet d envoi affiche (le clic droit y joint l objet)
local function mailSending()
    local f = rawget(_G, "SendMailFrame")
    if type(f) ~= "table" or not f.IsVisible then return false end
    local ok, v = pcall(f.IsVisible, f)
    return ok and v == true
end

local function blizzardItemButton(bag, slot)
    local find = ContainerFrameUtil_GetItemButtonAndContainer
    if type(find) ~= "function" then return nil end
    local ok, b = pcall(find, bag, slot)
    if ok and type(b) == "table" and b.Click then return b end
end

---------------------------------------------------------------------------
-- Objets verrouilles (Ctrl + clic gauche, ns.ItemLocked du noyau, par
-- objet pour tout le compte). Chez le marchand ou a l HV, un objet
-- verrouille n est pas vendu au clic droit, ni pris au curseur (pose sur
-- le marchand ou dans la case de vente, il partirait) : ni clic, ni
-- glisser, ni echange avec l objet tenu, ni partage de pile.
---------------------------------------------------------------------------

local function slotItemID(btn)
    local info = containerInfo(btn.bag, btn.slot)
    return info and num(info.itemID)
end

local function slotLocked(btn)
    return ns.ItemLocked(slotItemID(btn))
end

local function selling() return (contexts.merchant or contexts.auction) and true or false end

-- message dans le chat, une fois par seconde au plus (clics repetes)
local lastWarn = 0
local function warnLocked(btn)
    local now = GetTime()
    if now - lastWarn < 1 then return end
    lastWarn = now
    local info = containerInfo(btn.bag, btn.slot)
    local link = info and info.hyperlink
    if issecret(link) or type(link) ~= "string" then link = "?" end
    ns.Say(string.format(L.BAGS_LOCKED_SALE, link))
end

-- vrai (et un message) si l objet de la case ne doit pas passer au curseur
local function saleGuard(btn)
    if not selling() or not slotLocked(btn) then return false end
    warnLocked(btn)
    return true
end

-- les deux fenetres (sacs et banque) montrent les cadenas
local function toggleLock(btn)
    local info = containerInfo(btn.bag, btn.slot)
    local id = info and num(info.itemID)
    if not id then return end
    local on = not ns.ItemLocked(id)
    ns.SetItemLocked(id, on)
    local link = info.hyperlink
    if issecret(link) or type(link) ~= "string" then link = "item:" .. id end
    ns.Say(string.format(on and L.BAGS_LOCK_ON or L.BAGS_LOCK_OFF, link))
    updateAll()
    if ns.BankRefresh then ns.BankRefresh() end
end

---------------------------------------------------------------------------
-- Maj + clic (gauche ou droit), comme les sacs du jeu (OnModifiedClick de
-- ContainerFrame.lua) : le lien de l objet si une saisie l accepte
-- (discussion, macro, Communautes), sinon partager la pile. Fenetre de
-- partage a nous (la StackSplitFrame de Blizzard garderait notre bouton
-- dans ses donnees) : nombre a saisir, - / + (Maj : 5 par 5), +5, moitie,
-- molette, Entree pour valider, Echap pour annuler ; la partie choisie passe au
-- curseur (C_Container.SplitContainerItem), a poser ou l on veut.
-- Discussion ouverte, ou en combat : le bouton du jeu s en charge (plus bas,
-- routeShift) ; insertLink ne sert plus qu aux autres saisies.
---------------------------------------------------------------------------

local function insertLink(link)
    if type(link) ~= "string" or issecret(link) then return false end
    local U = ChatFrameUtil
    local fn = (U and U.InsertLink) or ChatEdit_InsertLink
    if type(fn) ~= "function" then return false end
    local ok, r = pcall(fn, link)
    return ok and not issecret(r) and r == true
end

local splitWin
local function splitDialog()
    if splitWin then return splitWin end
    local f = CreateFrame("Frame", "CorpUIBagsSplit", UIParent, "BackdropTemplate")
    f:SetSize(170, 104)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    ns.UI.SetBackdrop(f, 0.96)
    ns.UI.Shadow(f, 3)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("TOP", 0, -7)
    f.title:SetText(L.BAGS_SPLIT)
    local edit = CreateFrame("EditBox", nil, f, "BackdropTemplate")
    edit:SetSize(56, 20)
    edit:SetPoint("TOP", 0, -24)
    edit:SetFontObject(ChatFontNormal)
    edit:SetJustifyH("CENTER")
    edit:SetNumeric(true)
    edit:SetMaxLetters(4)
    edit:SetAutoFocus(false)
    ns.UI.SetBackdrop(edit, 0.9)
    f.edit = edit
    f.max = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.max:SetPoint("LEFT", edit, "RIGHT", 4, 0)
    local function value() return tonumber(edit:GetText()) or 0 end
    local function set(v)
        v = math.max(1, math.min(f.count or 1, v))
        edit:SetText(tostring(v))
        edit:HighlightText()
    end
    function f:Add(d) set(value() + d * (IsShiftKeyDown() and 5 or 1)) end
    local minus = ns.UI.Button(f, "-", 20, function() f:Add(-1) end)
    minus:SetSize(20, 20)
    minus:SetPoint("RIGHT", edit, "LEFT", -4, 0)
    local plus = ns.UI.Button(f, "+", 20, function() f:Add(1) end)
    plus:SetSize(20, 20)
    plus:SetPoint("LEFT", f.max, "RIGHT", 4, 0)
    function f:Confirm()
        -- sac et case lus AVANT de fermer : la fermeture (OnHide) les efface
        local n, bag, slot = value(), self.bag, self.slot
        self:Hide()
        if not (bag and slot) or n < 1 then return end
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        local have = ok and type(info) == "table" and not issecret(info.stackCount) and info.stackCount or 0
        if n > have or (CursorHasItem and CursorHasItem()) then return end
        pcall(C_Container.SplitContainerItem, bag, slot, n)
    end
    -- raccourcis (demande du 15/10) : +5, moitie de la pile (arrondie en dessous)
    local five = ns.UI.Button(f, "+5", 72, function() set(value() + 5) end)
    five:SetPoint("TOPLEFT", 8, -50)
    local half = ns.UI.Button(f, L.BAGS_SPLIT_HALF, 72, function() set(math.floor((f.count or 2) / 2)) end)
    half:SetPoint("TOPRIGHT", -8, -50)
    f.five, f.half = five, half
    local okBtn = ns.UI.Button(f, rawget(_G, "OKAY") or "OK", 72, function() f:Confirm() end)
    okBtn:SetPoint("BOTTOMLEFT", 8, 8)
    local cancel = ns.UI.Button(f, rawget(_G, "CANCEL") or "Cancel", 72, function() f:Hide() end)
    cancel:SetPoint("BOTTOMRIGHT", -8, 8)
    edit:SetScript("OnEnterPressed", function() f:Confirm() end)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    edit:SetScript("OnTextChanged", function(self, user)
        if not user then return end
        local v = tonumber(self:GetText())
        if v and f.count and v > f.count then self:SetText(tostring(f.count)) end
    end)
    f:SetScript("OnMouseWheel", function(_, d) f:Add(d > 0 and 1 or -1) end)
    f:SetScript("OnHide", function(self)
        self.edit:ClearFocus()
        self.bag, self.slot, self.count = nil, nil, nil
    end)
    -- ouvre au-dessus de la case, comme la fenetre du jeu
    function f:Open(btn, count)
        self.bag, self.slot, self.count = btn.bag, btn.slot, count
        self.max:SetText("/ " .. count)
        self:ClearAllPoints()
        self:SetPoint("BOTTOMRIGHT", btn, "TOPRIGHT", 0, 2)
        self:Show()
        set(1)
        self.edit:SetFocus()
        self.edit:HighlightText()
    end
    f:Hide()
    splitWin = f
    return f
end

-- double clic sur une case : boite a copier de son objet
local function copyItem(btn)
    local link = btn.link
    if not link then
        local ok, l = pcall(C_Container.GetContainerItemLink, btn.bag, btn.slot)
        if ok and type(l) == "string" and not issecret(l) then link = l end
    end
    local id = type(link) == "string" and link:match("item:(%d+)")
    if not id then return false end
    local name = link:match("%[(.-)%]")
    local r, g, b
    local color = link:match("|c(%x%x%x%x%x%x%x%x)")
    if color then
        r, g, b = tonumber(color:sub(3, 4), 16) / 255, tonumber(color:sub(5, 6), 16) / 255, tonumber(color:sub(7, 8), 16) / 255
    end
    if splitWin then splitWin:Hide() end
    ns.HideTooltip()
    ns.UI.CopyItem(btn, tonumber(id), name, btn.icon and btn.icon:GetTexture(), r, g, b)
    return true
end
ns.BagsCopyItem = copyItem

local function modifiedClick(self)
    if splitWin then splitWin:Hide() end
    -- contenu lu au moment du clic (la case peut ne pas etre encore a jour)
    local ok, info = pcall(C_Container.GetContainerItemInfo, self.bag, self.slot)
    if not ok or type(info) ~= "table" then return end
    if insertLink(info.hyperlink or self.link) then return end
    if CursorHasItem and CursorHasItem() then return end
    local count, locked = info.stackCount, info.isLocked
    if issecret(count) or issecret(locked) or type(count) ~= "number" then return end
    -- objet verrouille chez le marchand ou a l HV : pas de partage (la part
    -- irait au curseur)
    if count > 1 and saleGuard(self) then return end
    if count > 1 and not locked then splitDialog():Open(self, count) end
end
ns.BagsModifiedClick = modifiedClick

---------------------------------------------------------------------------
-- Maj + clic par un bouton de sac du jeu. Le jeu marque le texte qu un
-- addon met dans la zone de saisie : en combat (instance), le message qui
-- le contient est refuse (07/12 : "CorpUI_Sacs a tente d appeler
-- SendChatMessage", lien insere par insertLink). Le lien doit y arriver par
-- le code du jeu. Sous chaque case des sacs, un bouton du modele du jeu
-- (ContainerFrameItemButtonTemplate), invisible et sans souris : l action
-- securisee "click" le clique au Maj + clic, et son code met le lien (ou
-- ouvre son partage de pile). Son sac est l ID de son parent et sa case son
-- ID (GetBagID du jeu : self.bagID or parent:GetID(), comme Bagnon) : aucun
-- champ ecrit par l addon n est lu sur ce chemin.
-- Hors combat, PreClick choisit : discussion ouverte -> bouton du jeu ;
-- sinon notre partage de pile (ou le lien dans une macro, a l HV...). En
-- combat (attributs figes) : toujours le bouton du jeu.
---------------------------------------------------------------------------

-- une saisie de discussion est ouverte (discussion, Communautes)
local function chatOpen()
    local U = ChatFrameUtil
    local get = (U and U.GetActiveWindow) or ChatEdit_GetActiveWindow
    if type(get) == "function" then
        local ok, w = pcall(get)
        if ok and w then return true end
    end
    local cf = rawget(_G, "CommunitiesFrame")
    local eb = type(cf) == "table" and cf.ChatEditBox
    if type(eb) == "table" and type(eb.HasFocus) == "function" then
        local ok, v = pcall(eb.HasFocus, eb)
        if ok and v == true then return true end
    end
    return false
end

local proxyBags = {}   -- sac -> parent des boutons du jeu (ID = sac)
local function proxyFor(b)
    if b.proxy ~= nil then return b.proxy or nil end
    b.proxy = false
    local holder = proxyBags[b.bag]
    if not holder then
        holder = CreateFrame("Frame", nil, UIParent)
        holder:SetID(b.bag)
        holder:SetSize(1, 1)
        holder:SetPoint("TOPLEFT")
        -- invisible par le PARENT : le SetAlpha du bouton du jeu
        -- (ItemButtonMixin) ne touche que l icone, le liseré, le compteur ;
        -- le fond de case et la lueur bleue de la boutique
        -- (BattlepayItemTexture, montree par defaut) restaient affiches
        -- sur l ecran, sacs fermes (07/12)
        holder:SetAlpha(0)
        proxyBags[b.bag] = holder
    end
    local ok, p = pcall(CreateFrame, "ItemButton", nil, holder, "ContainerFrameItemButtonTemplate")
    if not ok or type(p) ~= "table" then
        ok, p = pcall(CreateFrame, "Button", nil, holder, "ContainerFrameItemButtonTemplate")
    end
    if not ok or type(p) ~= "table" or type(p.Click) ~= "function" then return nil end
    p:SetID(b.slot)
    p:EnableMouse(false)
    p:SetAlpha(0)
    -- sur la case : le partage de pile du jeu s ouvre a cote d elle
    p:ClearAllPoints()
    p:SetAllPoints(b)
    p:Show()
    b.proxy = p
    return p
end

-- route du Maj + clic (hors combat : attributs securises). viaGame : par le
-- bouton du jeu ; le clic droit jamais chez un PNJ (Maj + clic droit sur un
-- objet a butin l utilise : vendu chez le marchand, meme verrouille)
local function routeShift(b, viaGame)
    local p = viaGame and proxyFor(b) or nil
    local right = (p and not atNPC()) and p or nil
    b:SetAttribute("shift-type1", p and "click" or "")
    b:SetAttribute("shift-clickbutton1", p)
    b:SetAttribute("shift-type2", right and "click" or "")
    b:SetAttribute("shift-clickbutton2", right)
end

-- Ctrl + clic droit (Ctrl + clic gauche verrouille) : l objet dans la
-- cabine d essayage : equipement, monture ou mascotte (DressUpLink du jeu
-- les essaie tour a tour) ; rien d autre n est fait
local function dressUp(btn)
    local ok, info = pcall(C_Container.GetContainerItemInfo, btn.bag, btn.slot)
    local link = (ok and type(info) == "table" and info.hyperlink) or btn.link
    if type(link) ~= "string" or issecret(link) then return end
    local fn = DressUpLink or DressUpItemLink
    if type(fn) == "function" then pcall(fn, link) end
end

-- Bouton d objet commun aux sacs et a la banque.
--   secure : bouton d action securise (sacs : clic droit "utiliser" en
--            combat, sort qui attend une cible). Sinon bouton simple
--            (banque : aucune contrainte de combat sur la fenetre).
--   name   : nom global du bouton
local function createItemButton(parent, bag, slot, secure, name, size)
    local b = CreateFrame("Button", name, parent, secure and "SecureActionButtonTemplate" or nil)
    b:SetSize(size, size)
    b.bag, b.slot, b.secure = bag, slot, secure and true or false
    b:RegisterForDrag("LeftButton")
    if secure then
        b:RegisterForClicks("AnyUp", "AnyDown")
        -- clic droit securise "utiliser" (marche en combat), sauf chez un PNJ
        b:SetAttribute("type2", atNPC() and "" or "item")
        b:SetAttribute("item", bag .. " " .. slot)
        -- Maj + clic : le bouton du jeu (lien, partage), jamais "utiliser"
        -- (Maj + clic droit mangeait la nourriture)
        routeShift(b, true)
        -- Ctrl + clic droit : cabine d essayage seulement, jamais utiliser
        -- ni vendre (l attribut avec le modificateur passe avant type2)
        b:SetAttribute("ctrl-type2", "")
    else
        b:RegisterForClicks("AnyUp")
    end

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.12, 0.12, 0.14, 0.9)
    b.border = b:CreateTexture(nil, "BORDER")
    b.border:SetPoint("TOPLEFT", -1, 1)
    ns.NoSnap(b.border)
    b.border:SetPoint("BOTTOMRIGHT", 1, -1)
    b.border:Hide()
    local inner = b:CreateTexture(nil, "BORDER", nil, 1)
    inner:SetAllPoints()
    inner:SetColorTexture(0.12, 0.12, 0.14, 1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints(b.icon)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    -- niveau d objet (equipement : jamais empile, le coin du nombre est libre)
    b.ilvl = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.ilvl:SetPoint("BOTTOMRIGHT", -2, 2)
    -- "!" : objet qui commence une quete
    b.questMark = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.questMark:SetPoint("TOPLEFT", 3, -2)
    b.questMark:SetText("!")
    b.questMark:SetTextColor(QUEST_COLOR[1], QUEST_COLOR[2], QUEST_COLOR[3])
    b.questMark:Hide()
    -- lueur douce des nouveaux objets (montee depuis le bas de la case)
    b.glow = b:CreateTexture(nil, "OVERLAY", nil, 1)
    b.glow:SetPoint("TOPLEFT", 1, -1)
    b.glow:SetPoint("BOTTOMRIGHT", -1, 1)
    ns.UI.Gradient(b.glow, "VERTICAL", NEW_COLOR[1], NEW_COLOR[2], NEW_COLOR[3], 0.55, NEW_COLOR[1], NEW_COLOR[2], NEW_COLOR[3], 0.05)
    pcall(b.glow.SetBlendMode, b.glow, "ADD")
    b.glow:Hide()
    b.isNew = false
    -- cadenas en haut a droite : objet verrouille (taille : updateButton)
    b.lock = b:CreateTexture(nil, "OVERLAY", nil, 2)
    b.lock:SetPoint("TOPRIGHT", 1, 1)
    b.lock:SetSize(14, 14)
    b.lock:SetTexture(ns.MEDIA .. "lock")
    b.lock:SetVertexColor(ns.COLORS.gold[1], ns.COLORS.gold[2], ns.COLORS.gold[3])
    b.lock:Hide()
    -- icone de l ensemble d equipement en haut a gauche, sur un fond noir
    -- d 1 px (taille : updateButton). Le bas est au niveau d objet ; le "!"
    -- du meme coin ne va qu aux objets qui lancent une quete, jamais a
    -- une piece d equipement.
    b.setIcon = b:CreateTexture(nil, "OVERLAY", nil, 3)
    b.setIcon:SetPoint("TOPLEFT", 3, -3)
    b.setIcon:SetSize(14, 14)
    b.setIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.setIcon:Hide()
    b.setEdge = b:CreateTexture(nil, "OVERLAY", nil, 2)
    b.setEdge:SetPoint("TOPLEFT", b.setIcon, "TOPLEFT", -1, 1)
    b.setEdge:SetPoint("BOTTOMRIGHT", b.setIcon, "BOTTOMRIGHT", 1, -1)
    b.setEdge:SetColorTexture(0, 0, 0, 1)
    b.setEdge:Hide()
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.2)

    -- sort qui attend une cible (desenchanter, enchantement, pierre a
    -- aiguiser...) : le clic gauche devient l action securisee "utiliser
    -- l objet", qui applique le sort a l objet comme dans les sacs du jeu.
    -- Sinon pas d action securisee au clic gauche (prendre/poser ci-dessous).
    -- (un clic = appui puis relachement : l etat est lu a l appui et garde
    -- jusqu au relachement, ou le sort est deja parti)
    -- Pas le type "item" : pour un objet equipable, l action securisee du jeu
    -- l equipe sans regarder le sort en attente. La macro "/use sac place"
    -- utilise l emplacement, comme les sacs du jeu (le sort s applique).
    -- (bouton simple de la banque : le clic gauche prend l objet, ce qui
    -- applique aussi un sort en attente, comme la banque de Blizzard)
    if secure then
        b:SetScript("PreClick", function(self, button, down)
            if InCombatLockdown() then return end
            -- Maj + clic : bouton du jeu si une discussion attend le lien,
            -- sinon a nous (partage de pile) ; remis au jeu par PostClick
            if IsShiftKeyDown() and (button == "LeftButton" or button == "RightButton") then
                routeShift(self, chatOpen())
                return
            end
            -- clic droit chez un PNJ (marchand, banque, courrier, HV,
            -- echange) : par le bouton du sac du jeu (le jeu ouvre ses sacs
            -- a ces endroits) ; son code vend, depose, joint ou utilise
            -- l objet, sans trace de l addon (10/10 : un patron utilise
            -- depuis la boite aux lettres par UseContainerItem de l addon
            -- etait bloque, "desactiver ou ignorer"). Hors PNJ : utiliser.
            if button == "RightButton" then
                -- case vide : aucune action. L action "item" du jeu appelait
                -- C_Item.IsEquippableItem(nil) (erreur dans SecureTemplates,
                -- 3 fois dans le journal). Remise a "item" avant le combat.
                if not ns.BagItem(self.bag, self.slot) then
                    self:SetAttribute("type2", "")
                    self:SetAttribute("clickbutton2", nil)
                    self.viaBlizzard, self.secureUse = false, false
                    self.emptyOff = true
                    return
                end
                self.emptyOff = nil
                -- PNJ quitte sans fermeture vue : plus de contexte
                pruneContexts()
                local npc = atNPC()
                -- objet verrouille chez le marchand ou a l HV : aucune action
                if npc and selling() and slotLocked(self) then
                    self:SetAttribute("type2", "")
                    self:SetAttribute("clickbutton2", nil)
                    self.viaBlizzard, self.secureUse = false, false
                    return
                end
                local target = npc and blizzardItemButton(self.bag, self.slot) or nil
                self.viaBlizzard = target ~= nil
                if target then
                    self:SetAttribute("type2", "click")
                    self:SetAttribute("clickbutton2", target)
                    self.secureUse = false
                else
                    -- bouton du jeu introuvable : boite de reception (rien a
                    -- joindre) = utiliser, par l action securisee ; sinon
                    -- l addon s en charge a la fin du clic (vendre, deposer)
                    local use = not npc or (contexts.mail and not mailSending())
                    self:SetAttribute("type2", use and "item" or "")
                    self:SetAttribute("clickbutton2", nil)
                    self.secureUse = use and true or false
                end
                return
            end
            if button ~= "LeftButton" then return end
            if down or self.targeting == nil then
                local t = (SpellCanTargetItem and SpellCanTargetItem())
                    or (SpellCanTargetItemID and SpellCanTargetItemID())
                    or (SpellIsTargeting and SpellIsTargeting())
                self.targeting = t and true or false
            end
            if self.targeting then
                self:SetAttribute("type1", "macro")
                self:SetAttribute("macrotext1", "/use " .. self.bag .. " " .. self.slot)
            else
                self:SetAttribute("type1", nil)
            end
        end)
        -- apres une vente (marchand, HV) par le bouton du jeu : le clic droit
        -- redevient neutre. En combat, ou PreClick ne peut rien changer,
        -- l action laissee la ne vendra pas un objet verrouille arrive
        -- depuis dans cette case.
        b:SetScript("PostClick", function(self, button, down)
            -- Maj + clic : de nouveau au bouton du jeu, pret pour le combat
            if not InCombatLockdown() and (button == "LeftButton" or button == "RightButton")
                and self:GetAttribute("shift-type1") ~= "click" then
                routeShift(self, true)
            end
            -- en combat : l action laissee la, notee pour /corp sacs diag
            if button == "RightButton" and not down and InCombatLockdown() then
                local npc = {}
                for c in pairs(contexts) do npc[#npc + 1] = c end
                lastCombatClick = { at = GetTime(), action = self:GetAttribute("type2"), npc = table.concat(npc, ", ") }
            end
            if button ~= "RightButton" or not self.viaBlizzard or InCombatLockdown() or not selling() then return end
            self:SetAttribute("type2", "")
            self:SetAttribute("clickbutton2", nil)
        end)
    end

    -- clic gauche (insecure, combat compris) : prendre/poser ; Maj : lien ou
    -- partage ; Ctrl : verrouiller (gauche), cabine d essayage (droit)
    b:HookScript("OnClick", function(self, button, down)
        if IsShiftKeyDown() and (button == "LeftButton" or button == "RightButton") then
            -- une seule fois par clic (au relachement) ; rien si le bouton
            -- du jeu s en est charge (action securisee "click")
            if not down then
                self.targeting = nil
                local k = (button == "RightButton") and "shift-type2" or "shift-type1"
                if self:GetAttribute(k) ~= "click" then modifiedClick(self) end
            end
            return
        end
        -- le sort a deja ete applique a l objet par l action securisee
        if button == "LeftButton" and self.targeting then
            if not down then self.targeting = nil end
            return
        end
        -- Ctrl + clic droit : essayer l objet, sans l utiliser ni le vendre ;
        -- Ctrl + clic gauche : le verrouiller / deverrouiller (un objet tenu
        -- au curseur se pose comme d habitude)
        if IsControlKeyDown() then
            if button == "RightButton" then
                if not down then dressUp(self) end
                return
            end
            if button == "LeftButton" and not (CursorHasItem and CursorHasItem()) then
                if not down then toggleLock(self) end
                return
            end
        end
        if button == "LeftButton" and not down then self.targeting = nil end
        -- clic droit : sacs chez un PNJ (sinon l action securisee s en
        -- charge) ; banque : toujours (ranger dans les sacs)
        if button == "RightButton" then
            -- objet verrouille chez le marchand ou a l HV : ni vendu ni mis
            -- en vente (en combat aussi)
            if selling() and slotLocked(self) then
                if not down then warnLocked(self) end
                return
            end
            if down or self.viaBlizzard then return end
            if contexts.auction and self.secure then
                -- bouton du jeu introuvable : l objet passe au curseur, a
                -- poser dans la case de vente (UseContainerItem est refuse)
                if not InCombatLockdown() then pcall(C_Container.PickupContainerItem, self.bag, self.slot) end
                return
            end
            if not self.secure or (atNPC() and not self.secureUse) then useItem(self) end
            return
        end
        if button ~= "LeftButton" or down then return end
        -- double clic : le 1er clic a pris l objet, le 2e le repose ; puis la
        -- boite a copier (ID, nom). Prendre, poser, glisser : aussi en combat,
        -- comme les sacs du jeu (PickupContainerItem n est pas protegee) ; on
        -- peut donc jeter un objet en combat (le poser hors des fenetres)
        -- objet verrouille chez le marchand ou a l HV : il reste dans sa case
        -- (pris ou echange avec l objet tenu, il finirait au curseur)
        if saleGuard(self) then return end
        local now = GetTime()
        local double = self.lastLeft and now - self.lastLeft < 0.4
        self.lastLeft = (not double) and now or nil
        pcall(C_Container.PickupContainerItem, self.bag, self.slot)
        if double and not (CursorHasItem and CursorHasItem()) then copyItem(self) end
    end)
    b:SetScript("OnDragStart", function(self)
        if saleGuard(self) then return end
        pcall(C_Container.PickupContainerItem, self.bag, self.slot)
    end)
    b:SetScript("OnReceiveDrag", function(self)
        if saleGuard(self) then return end
        pcall(C_Container.PickupContainerItem, self.bag, self.slot)
    end)
    b:SetScript("OnEnter", function(self)
        if self.isNew then clearNew(self) end
        local t = ns.Tooltip(self, self.tipAnchor or "ANCHOR_LEFT")
        if not pcall(t.SetBagItem, t, self.bag, self.slot) or not self.link then t:Hide() return end
        if slotLocked(self) then
            local C = ns.COLORS.gold
            t:AddLine(L.BAGS_LOCKED_TIP, C[1], C[2], C[3], true)
        end
        t:Show()
    end)
    b:SetScript("OnLeave", ns.HideTooltip)
    return b
end

local function makeButton(bag, slot)
    local name = (bag == KEY_BAG) and ("CorpUIBagKeySlot" .. slot) or ("CorpUIBag" .. bag .. "Slot" .. slot)
    local b = createItemButton(frame, bag, slot, true, name, db.size)
    buttons[bag .. ":" .. slot] = b
    return b
end

---------------------------------------------------------------------------
-- Disposition (hors combat : boutons securises)
---------------------------------------------------------------------------

local SECTION = 22        -- hauteur d un titre de bloc

-- titre de bloc n i d une fenetre (cree a la demande dans list) : simple
-- texte ancre a parent, jamais a un bouton securise
local function sectionOf(parent, list, i)
    local s = list[i]
    if s then return s end
    local C = ns.COLORS
    s = {}
    s.title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    s.title:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    s.line = parent:CreateTexture(nil, "ARTWORK")
    s.line:SetHeight(1)
    ns.NoSnap(s.line)
    s.line:SetPoint("LEFT", s.title, "RIGHT", 6, 0)
    s.line:SetPoint("RIGHT", parent, "RIGHT", -PAD, 0)
    ns.UI.Gradient(s.line, "HORIZONTAL", C.gold[1], C.gold[2], C.gold[3], 0.7, C.gold[1], C.gold[2], C.gold[3], 0)
    list[i] = s
    return s
end

-- Sacs : blocs empiles, cachables en combat (06/12). Chaque bloc est un
-- cadre protege (SecureFrameTemplate) enfant du sac, ancre a gauche et a
-- droite a sa hauteur ; ses cases et ses titres sont ancres a lui. La pile
-- (layout, hors combat) est confiee au code securise du sac : ordre des
-- blocs, hauteur de chacun ouvert ou ferme, cle d etat des blocs a cacher
-- (rangee des sacs, ensembles, trousseau). Un bouton securise bascule la
-- cle et RELAYOUT, qui ne bouge que les blocs et la hauteur du sac, refait
-- la pile, en combat compris. Meme calcul que placeChain (hors combat).
local boxes = {}          -- nom -> cadre du bloc ("slots", "main", "set1"...)
local function boxOf(name)
    local b = boxes[name]
    if b then return b end
    b = CreateFrame("Frame", nil, frame, "SecureFrameTemplate")
    b.sections = {}
    b:SetHeight(1)
    boxes[name] = b
    return b
end

local RELAYOUT = [[
    local y = self:GetAttribute("cui-y0") or 0
    for i = 1, self:GetAttribute("cui-n") or 0 do
        local f = self:GetFrameRef("cui-e" .. i)
        if f then
            local k = self:GetAttribute("cui-k" .. i)
            local on = (not k) or self:GetAttribute(k)
            local x = self:GetAttribute("cui-x" .. i) or 0
            local top = y + (self:GetAttribute("cui-d" .. i) or 0)
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", self, "TOPLEFT", x, -top)
            f:SetPoint("TOPRIGHT", self, "TOPRIGHT", -x, -top)
            if on then
                f:Show()
                y = y + (self:GetAttribute("cui-h" .. i) or 0)
            else
                f:Hide()
                y = y + (self:GetAttribute("cui-o" .. i) or 0)
            end
        end
    end
    self:SetHeight(y + (self:GetAttribute("cui-foot") or 0))
]]

-- clic sur un bouton de bascule (titre d ensemble, rangee des sacs,
-- trousseau) : sa cle d etat inversee sur le sac, puis la pile refaite
local TOGGLE = [[
    local bags = self:GetFrameRef("bags")
    local k = self:GetAttribute("cui-key")
    if not (bags and k) then return end
    bags:SetAttribute(k, not bags:GetAttribute(k))
    bags:RunAttribute("_cuirelayout")
]]

-- bouton de bascule securise : TOGGLE sur la cle key, puis (PostClick,
-- insecure) onDone(self) garde l etat et le reste de l affichage
local function secureToggle(b, key, onDone)
    b:SetAttribute("cui-key", key)
    SecureHandlerSetFrameRef(b, "bags", frame)
    b:SetAttribute("_onclick", TOGGLE)
    b:SetScript("PostClick", function(self) onDone(self) end)
end

-- pile placee hors combat (meme calcul que RELAYOUT) et confiee au code
-- securise du sac. chain[i] = { f, h (ouvert), o (ferme), k (cle), x, d } ;
-- states : cle -> ouvert. Renvoie la hauteur du sac.
local function placeChain(chain, states, y0, foot)
    local y = y0
    for _, e in ipairs(chain) do
        local on = (not e.k) or states[e.k]
        local top = y + e.d
        e.f:ClearAllPoints()
        e.f:SetPoint("TOPLEFT", frame, "TOPLEFT", e.x, -top)
        e.f:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -e.x, -top)
        e.f:SetShown(on and true or false)
        y = y + (on and e.h or e.o)
    end
    frame:SetAttribute("cui-y0", y0)
    frame:SetAttribute("cui-n", #chain)
    frame:SetAttribute("cui-foot", foot)
    for i, e in ipairs(chain) do
        SecureHandlerSetFrameRef(frame, "cui-e" .. i, e.f)
        frame:SetAttribute("cui-k" .. i, e.k)
        frame:SetAttribute("cui-h" .. i, e.h)
        frame:SetAttribute("cui-o" .. i, e.o)
        frame:SetAttribute("cui-x" .. i, e.x)
        frame:SetAttribute("cui-d" .. i, e.d)
    end
    for k, v in pairs(states) do frame:SetAttribute(k, v and true or false) end
    return y + foot
end

-- Ensembles d equipement a part (option db.separateSets, sacs et banque) :
-- objets d un ensemble sortis du bloc principal, un bloc par ensemble,
-- dans l ordre du gestionnaire du jeu (objet de plusieurs ensembles :
-- celui que le jeu cite en premier). bags[i], slots[i] : les cases ;
-- renvoie les indices du bloc principal et les blocs { key, set, list }.
local function splitSets(bags, slots, on)
    local main, blocks = {}, {}
    if not on then
        for i = 1, #bags do main[i] = i end
        return main, blocks
    end
    local byKey = {}
    for i = 1, #bags do
        local s = equipSetOf(bags[i], slots[i])
        if s then
            local key = s.name or "?"
            local blk = byKey[key]
            if not blk then
                blk = { key = key, set = s, list = {} }
                byKey[key] = blk
                blocks[#blocks + 1] = blk
            end
            blk.list[#blk.list + 1] = i
        else
            main[#main + 1] = i
        end
    end
    table.sort(blocks, function(a, b)
        if a.set.order ~= b.set.order then return a.set.order < b.set.order end
        return a.key < b.key
    end)
    return main, blocks
end

-- Titres des blocs d ensembles : comme un titre de bloc, avec un chevron
-- (vers le bas : ouvert, vers la droite : cache) et l icone de l ensemble,
-- et cliquables : onToggle(cle, titre) cache ou montre ses objets (garde
-- d une session a l autre). Ancres a la fenetre ; list : la reserve de
-- titres de cette fenetre. secure (sacs) : bouton de bascule securise
-- (marche en combat), onToggle apres coup ; sinon bouton simple (banque).
local function setHeadOf(parent, list, i, onToggle, secure)
    local h = list[i]
    if h then return h end
    local C = ns.COLORS
    h = CreateFrame("Button", nil, parent, secure and "SecureHandlerClickTemplate" or nil)
    h:SetHeight(SECTION - 4)
    h:RegisterForClicks("LeftButtonUp")
    h.chev = ns.UI.Chevron(h, 10, "DOWN")
    h.chev:SetPoint("LEFT", h, "LEFT", 0, 0)
    h.icon = h:CreateTexture(nil, "ARTWORK")
    h.icon:SetSize(14, 14)
    h.icon:SetPoint("LEFT", h.chev, "RIGHT", 3, 0)
    h.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    h.title = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    h.title:SetPoint("LEFT", h.icon, "RIGHT", 4, 0)
    h.title:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    h.line = h:CreateTexture(nil, "ARTWORK")
    h.line:SetHeight(1)
    ns.NoSnap(h.line)
    h.line:SetPoint("LEFT", h.title, "RIGHT", 6, 0)
    h.line:SetPoint("RIGHT", h, "RIGHT", 0, 0)
    ns.UI.Gradient(h.line, "HORIZONTAL", C.gold[1], C.gold[2], C.gold[3], 0.7, C.gold[1], C.gold[2], C.gold[3], 0)
    if secure then
        secureToggle(h, nil, function(self)
            if self.key then onToggle(self.key, self) end
        end)
    else
        h:SetScript("OnClick", function(self)
            if self.key then onToggle(self.key, self) end
        end)
    end
    h:SetScript("OnEnter", function(self)
        self.title:SetTextColor(1, 1, 1)
        local t = ns.Tooltip(self, "ANCHOR_TOP")
        t:AddLine(self.hidden and L.BAGS_SET_SHOW or L.BAGS_SET_HIDE)
        t:Show()
    end)
    h:SetScript("OnLeave", function(self)
        self.title:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
        ns.HideTooltip()
    end)
    list[i] = h
    return h
end

-- titre d un bloc d ensemble : chevron, icone, « Nom (N) » (rien d autre
-- quand il est cache : le chevron le dit), pose en haut de la ligne y
-- (sans y : place par la pile des sacs)
local function showSetState(h, hidden)
    h.hidden = hidden
    h.chev:SetDir(hidden and "RIGHT" or "DOWN")
end
local function fillSetHead(h, parent, blk, hidden, y)
    h.key = blk.key
    showSetState(h, hidden)
    h.icon:SetTexture(blk.set.icon)
    h.title:SetText(string.format(L.BAGS_SET_HEAD, blk.set.name or L.BAGS_SETS_OTHER, #blk.list))
    if y then
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, -(y + 1))
        h:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -PAD, -(y + 1))
        h:Show()
    end
end

-- sacs : titres et clic, en combat aussi (le code securise du sac a deja
-- cache ou montre le bloc) : etat garde, chevron, et hors combat la
-- disposition refaite
local layout
local setHeads = {}
local function bagSetToggled(key, h)
    local on = frame:GetAttribute(h:GetAttribute("cui-key") or "") and true or false
    db.setsHidden[key] = (not on) or nil
    showSetState(h, not on)
    if not InCombatLockdown() then layout() end
end
local function setHeadAt(i) return setHeadOf(frame, setHeads, i, bagSetToggled, true) end

-- Charte des fenetres CorpUI : ombre, bandeau degrade de l accent avec un
-- filet d or, logo et titre en or (police des titres). Textures seulement :
-- rien de securise ne s y ancre.
local function dressWindow(f, titleText, headH)
    local C = ns.COLORS
    ns.UI.SetBackdrop(f, 0.95)
    ns.UI.Shadow(f, 4)
    local head = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    head:SetPoint("TOPLEFT", 1, -1)
    head:SetPoint("TOPRIGHT", -1, -1)
    head:SetHeight(headH)
    ns.UI.Gradient(head, "HORIZONTAL", C.violet[1], C.violet[2], C.violet[3], 0.35, C.violet[1], C.violet[2], C.violet[3], 0.05)
    local line = f:CreateTexture(nil, "BORDER")
    line:SetPoint("TOPLEFT", head, "BOTTOMLEFT")
    line:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT")
    line:SetHeight(1)
    ns.NoSnap(line)
    ns.UI.Gradient(line, "HORIZONTAL", C.gold[1], C.gold[2], C.gold[3], 0.7, C.gold[1], C.gold[2], C.gold[3], 0)
    local logo = f:CreateTexture(nil, "ARTWORK")
    logo:SetSize(18, 18)
    logo:SetPoint("TOPLEFT", 6, -(headH - 18) / 2 - 1)
    logo:SetTexture(ns.LOGO)
    local title = f:CreateFontString(nil, "OVERLAY")
    ns.UI.HeadFont(title, 12)
    title:SetPoint("LEFT", logo, "RIGHT", 5, 0)
    title:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    title:SetText(titleText)
    return title
end

---------------------------------------------------------------------------
-- Emplacements des sacs (rangee facultative en haut) : voir et changer
-- ses sacs. Boutons simples (pas securises) : prendre / poser un sac,
-- clic avec un sac en main pour le poser.
---------------------------------------------------------------------------
local BAGSLOT = 30
local bagSlotBtns = {}

local function invSlotOf(bag)
    if C_Container and C_Container.ContainerIDToInventoryID then
        local ok, id = pcall(C_Container.ContainerIDToInventoryID, bag)
        if ok and type(id) == "number" then return id end
    end
end

local function bagSlotAt(i)
    local s = bagSlotBtns[i]
    if s then return s end
    s = CreateFrame("Button", nil, boxOf("slots"))
    s:SetSize(BAGSLOT, BAGSLOT)
    ns.UI.Skin(s, 0.9)
    s.icon = s:CreateTexture(nil, "ARTWORK")
    s.icon:SetPoint("TOPLEFT", 1, -1)
    s.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    local hl = s:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(s.icon)
    hl:SetColorTexture(1, 1, 1, 0.15)
    s.count = s:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    s.count:SetPoint("BOTTOMRIGHT", -1, 1)
    s:RegisterForDrag("LeftButton")
    s:RegisterForClicks("LeftButtonUp")
    s:SetScript("OnDragStart", function(self)
        if InCombatLockdown() or not self.inv then return end
        pcall(PickupBagFromSlot, self.inv)
    end)
    local function put(self)
        if InCombatLockdown() or not self.inv then return end
        pcall(PutItemInBag, self.inv)
    end
    s:SetScript("OnReceiveDrag", put)
    s:SetScript("OnClick", function(self)
        if InCombatLockdown() or not self.inv then return end
        if CursorHasItem and CursorHasItem() then put(self) else pcall(PickupBagFromSlot, self.inv) end
    end)
    s:SetScript("OnEnter", function(self)
        if self.cuiBorder then self.cuiBorder:SetColorTexture(ns.COLORS.gold[1], ns.COLORS.gold[2], ns.COLORS.gold[3], 1) end
        local t = ns.Tooltip(self, "ANCHOR_TOP")
        if self.inv and pcall(t.SetInventoryItem, t, "player", self.inv) and t:NumLines() > 0 then
            t:Show()
            return
        end
        t:AddLine(BAGSLOT_TOOLTIP or BAGSLOTTEXT or L.BAGS_SLOTS_TITLE)
        t:Show()
    end)
    s:SetScript("OnLeave", function(self)
        ns.UI.ResetBorder(self)
        ns.HideTooltip()
    end)
    bagSlotBtns[i] = s
    return s
end

local function refreshBagSlots()
    for _, s in ipairs(bagSlotBtns) do
        if s:IsShown() and s.inv then
            local okT, tex = pcall(GetInventoryItemTexture, "player", s.inv)
            if okT and tex then
                s.icon:SetTexture(tex)
                s.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                s.icon:SetAlpha(1)
            else
                s.icon:SetTexture(ns.MEDIA .. "menu_bagempty")
                s.icon:SetTexCoord(0, 1, 0, 1)
                s.icon:SetAlpha(0.5)
            end
            local n = ns.BagSlots(s.bag)
            s.count:SetText(n > 0 and n or "")
        end
    end
end
ns.RefreshBagSlots = refreshBagSlots

function layout()   -- local declaree plus haut (titres des ensembles)
    -- en combat : on ne bouge rien (boutons securises), mais icones,
    -- nombres et liseres se mettent a jour ; les blocs se cachent et se
    -- montrent quand meme (RELAYOUT)
    if InCombatLockdown() then layoutPending = true updateAll() return end
    layoutPending = false
    local cols, size, gap = db.columns, db.size, db.spacing
    local step = size + gap
    local used = {}
    local reagentBag = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or ((NUM_BAG_SLOTS or 4) + 1)
    local chain, states, inChain = {}, {}, {}
    local box                 -- bloc en cours
    local y = 0               -- haut de la ligne en cours, dans le bloc
    local n = 0               -- emplacements places dans la grille en cours
    local nsec = 0            -- titres du bloc utilises
    local function begin(name)
        box, y, n, nsec = boxOf(name), 0, 0, 0
    end
    -- bloc fini : dans la pile (hauteur ouvert, ferme ; cle d etat)
    local function push(f, h, o, k, x, d)
        chain[#chain + 1] = { f = f, h = h, o = o or 0, k = k, x = x or 0, d = d or 0 }
        inChain[f] = true
    end
    local function finish(o, k)
        for i = nsec + 1, #box.sections do
            box.sections[i].title:Hide()
            box.sections[i].line:Hide()
        end
        box:SetHeight(math.max(1, y))
        push(box, y, o, k)
    end
    local function place(bag, slot)
        local key = bag .. ":" .. slot
        local btn = buttons[key] or makeButton(bag, slot)
        used[key] = true
        if btn:GetParent() ~= box then btn:SetParent(box) end
        local col, row = n % cols, math.floor(n / cols)
        btn:SetSize(size, size)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", box, "TOPLEFT", PAD + col * step, -(y + row * step))
        btn:Show()
        n = n + 1
    end
    local function rowsOf(count) return math.max(0, math.ceil(count / cols)) end
    local function header(text)
        nsec = nsec + 1
        local s = sectionOf(box, box.sections, nsec)
        s.title:SetText(text)
        s.title:ClearAllPoints()
        s.title:SetPoint("TOPLEFT", box, "TOPLEFT", PAD, -(y + 4))
        s.title:Show()
        s.line:Show()
        y = y + SECTION
    end

    -- emplacements des sacs : sacs 1 a 4 et sac de composants. Toujours
    -- prets, montres selon db.showBagSlots (bouton, en combat aussi) ;
    -- fermes, sans titre de bloc dessous : un peu d air sous la recherche
    begin("slots")
    header(BAGSLOTTEXT or L.BAGS_SLOTS_TITLE)
    local nSlot = 0
    for _, bag in ipairs(ns.PlayerBags()) do
        local inv = bag ~= 0 and invSlotOf(bag)
        if inv then
            nSlot = nSlot + 1
            local s = bagSlotAt(nSlot)
            s.bag, s.inv = bag, inv
            s:ClearAllPoints()
            s:SetPoint("TOPLEFT", box, "TOPLEFT", PAD + (nSlot - 1) * (BAGSLOT + 4), -(y + 1))
            s:Show()
        end
    end
    y = y + BAGSLOT + 8
    for i = nSlot + 1, #bagSlotBtns do bagSlotBtns[i]:Hide() end
    finish(db.groupByType and 0 or 6, "cui-on-slots")
    states["cui-on-slots"] = db.showBagSlots and true or false
    refreshBagSlots()

    -- sacs normaux (0 a 4)
    local bags, slots = {}, {}
    for _, bag in ipairs(ns.PlayerBags()) do
        if bag ~= reagentBag then
            for slot = 1, ns.BagSlots(bag) do
                bags[#bags + 1], slots[#slots + 1] = bag, slot
            end
        end
    end
    -- objets des ensembles d equipement (option) : un bloc par ensemble,
    -- apres le bloc principal
    local main, setBlocks = splitSets(bags, slots, db.separateSets)
    begin("main")
    if db.groupByType then
        -- un bloc par type, dans l ordre des sacs a l interieur de chaque bloc
        local groups = {}
        for _, g in ipairs(GROUP_ORDER) do groups[g] = {} end
        for _, i in ipairs(main) do
            local list = groups[category(bags[i], slots[i])]
            list[#list + 1] = i
        end
        local any = false
        for _, g in ipairs(GROUP_ORDER) do
            local list = groups[g]
            if #list > 0 then
                any = true
                header(L[GROUP_LABEL[g]])
                n = 0
                for _, i in ipairs(list) do place(bags[i], slots[i]) end
                y = y + rowsOf(n) * step
            end
        end
        if not any then y = y + step end
    else
        for _, i in ipairs(main) do place(bags[i], slots[i]) end
        y = y + math.max(1, rowsOf(n)) * step
    end
    finish()

    -- blocs des ensembles : titre cliquable (chevron, icone, nom, nombre
    -- d objets), puis ses cases dans un bloc a part ; ensemble cache : le
    -- titre seul (ses cases restent comptees pleines)
    local nHead = 0
    for _, blk in ipairs(setBlocks) do
        nHead = nHead + 1
        local h = setHeadAt(nHead)
        local k = "cui-on-set" .. nHead
        local hidden = db.setsHidden[blk.key] and true or false
        h:SetAttribute("cui-key", k)
        fillSetHead(h, frame, blk, hidden)
        push(h, SECTION, nil, nil, PAD, 1)
        begin("set" .. nHead)
        for _, i in ipairs(blk.list) do place(bags[i], slots[i]) end
        y = y + rowsOf(n) * step
        finish(0, k)
        states[k] = not hidden
    end
    for i = nHead + 1, #setHeads do setHeads[i]:Hide() end

    -- sac de composants : son propre bloc, sous un titre
    local reagentSlots = ns.BagSlots(reagentBag)
    if reagentSlots > 0 then
        begin("reagent")
        header(L.BAGS_REAGENTS)
        for slot = 1, reagentSlots do place(reagentBag, slot) end
        y = y + rowsOf(n) * step
        finish()
    end

    -- trousseau de cles : son propre bloc (toutes les cases, ou seulement
    -- celles qui ont une cle), montre selon db.showKeyring (bouton, en
    -- combat aussi)
    if keyringShown() then
        local keyMode = db.keyring or "all"
        local list = {}
        for slot = 1, keyringSize() do
            if keyMode == "all" or containerInfo(KEY_BAG, slot) then list[#list + 1] = slot end
        end
        if #list > 0 then
            begin("keys")
            header((type(KEYRING) == "string" and not issecret(KEYRING) and KEYRING ~= "") and KEYRING or L.BAGS_KEYS)
            for _, slot in ipairs(list) do place(KEY_BAG, slot) end
            y = y + rowsOf(n) * step
            finish(0, "cui-on-keys")
        end
        -- etat pose meme sans bloc : le bouton bascule toujours db.showKeyring
        states["cui-on-keys"] = db.showKeyring and true or false
    end

    for _, b in pairs(boxes) do
        if not inChain[b] then b:Hide() end
    end
    for key, btn in pairs(buttons) do
        if not used[key] then btn:Hide() end
    end
    local height = placeChain(chain, states, HEAD, FOOT - gap)
    frame:SetSize(math.max(MIN_WIDTH, PAD * 2 + cols * size + (cols - 1) * gap), height)
    updateAll()
end

---------------------------------------------------------------------------
-- Construction
---------------------------------------------------------------------------

-- Fenetre deplacable (sacs, banque). Une fenetre protegee (les sacs :
-- boutons securises) ne se deplace pas en combat par l addon : le jeu
-- refuse StartMoving, StopMovingOrSizing et SetPoint (journal : glisser
-- lache apres l entree en combat). Son glisser normal ne commence donc que
-- hors combat, et s il dure encore quand le combat arrive il est fini sur
-- PLAYER_REGEN_DISABLED, juste avant le verrouillage ; en combat,
-- onCombatDrag(f, debut) prend le relais (sacs : DRAG_DOWN / DRAG_UP).
-- Une fenetre sans rien de protege (banque) se deplace aussi en combat.
local dragging = {}       -- cadre en cours de glisser -> fonction qui rend sa position
local function lockedNow(f)
    return InCombatLockdown() and f:IsProtected() and true or false
end
local function stopDrag(f)
    local store = dragging[f]
    if not store then return end
    dragging[f] = nil
    f:StopMovingOrSizing()
    ns.PinTop(f, store(), true)
end
local function makeDraggable(f, store, onCombatDrag)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if lockedNow(self) then
            if onCombatDrag then onCombatDrag(self, true) end
            return
        end
        dragging[self] = store
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        if onCombatDrag then onCombatDrag(self, false) end
        -- protegee en combat : deja fini a l entree en combat
        if lockedNow(self) then return end
        stopDrag(self)
    end)
end

-- Sacs en combat : le code securise du sac retient ou on l a pris (appui)
-- et le pose sous le curseur au relachement ("$cursor", permis aux cadres
-- proteges en combat). Pendant le glisser, un cadre fantome (non protege)
-- suit la souris pour montrer ou il arrivera. cui-combat : pose a
-- l entree en combat, retire a la sortie.
local DRAG_DOWN = [[
    self:SetAttribute("cui-mx", nil)
    if button ~= "LeftButton" or not self:GetAttribute("cui-combat") then return end
    local mx, my = self:GetMousePosition()
    if not mx then return end
    self:SetAttribute("cui-mx", mx * self:GetWidth())
    self:SetAttribute("cui-my", (1 - my) * self:GetHeight())
]]
local DRAG_UP = [[
    local mx, my = self:GetAttribute("cui-mx"), self:GetAttribute("cui-my")
    self:SetAttribute("cui-mx", nil)
    if button ~= "LeftButton" or not mx or not my then return end
    self:ClearAllPoints()
    self:SetPoint("TOPLEFT", "$cursor", -mx, my)
]]
local ghost
local movedInCombat = false
local ghostUsed = false   -- glisser par le fantome depuis le dernier relachement
local function ghostDrag(f, start)
    if not start then
        if ghost and ghost:IsShown() then
            ghost:StopMovingOrSizing()
            ghost:Hide()
        end
        return
    end
    local l, t = f:GetLeft(), f:GetTop()
    if not l or not t then return end
    if not ghost then
        local C = ns.COLORS
        ghost = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        ghost:SetFrameStrata("DIALOG")
        ghost:SetMovable(true)
        ghost:SetClampedToScreen(true)
        ghost:EnableMouse(false)
        ns.UI.SetBackdrop(ghost, 0.3)
        if ghost.SetBackdropBorderColor then ghost:SetBackdropBorderColor(C.gold[1], C.gold[2], C.gold[3], 0.9) end
    end
    ghost:SetScale(f:GetScale())
    ghost:SetSize(f:GetWidth(), f:GetHeight())
    ghost:ClearAllPoints()
    ghost:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
    ghost:Show()
    ghost:StartMoving()
    ghostUsed = true
end

-- Vue plein format de CorpUI_HV a l ecran (onglet « CorpUI » de l HV) :
-- elle (strate HIGH, niveau de l HV + 10, ns.AHFollow) couvrirait les sacs
-- (strate HIGH, niveau de base). Hors combat, le cadre des sacs passe
-- au-dessus : niveau de AuctionHouseFrame (lu par pcall, jamais change)
-- + 30, au plus 9500 ; ses enfants (blocs, cases, titres, recharges,
-- boutons) suivent leur parent, et la fenetre de partage et le fantome du
-- glisser sont en DIALOG. Seulement pendant la vue : HV ouvert sans elle
-- (Acheter, Vendre, Ventes de Blizzard), niveau de base comme avant la
-- refonte : le compagnon (CorpUIAuctionSide), notre onglet et la barre de
-- scan (HIGH, HV + 10) restent au-dessus des sacs ; le compagnon est
-- cache tant que la vue est ouverte. HV ferme, ou CorpUI_HV absent :
-- niveau de base. Jamais en combat (boutons securises dedans : le cadre
-- est protege) : le niveau suit a la sortie du combat. Niveau de l HV
-- illisible : rien ne bouge.
local OVER_AH, LEVEL_MAX = 30, 9500
local baseLevel
local function ahLevel()
    local ahf = rawget(_G, "AuctionHouseFrame")
    if type(ahf) ~= "table" or not isTrue(pcall(ahf.IsShown, ahf)) then return nil, false end
    local ok, lvl = pcall(ahf.GetFrameLevel, ahf)
    return ok and num(lvl) or nil, true
end
-- vue plein format a l ecran : AH.FullShown de CorpUI_HV, par pcall (faux
-- si le module est absent ou en erreur)
local function fullShown()
    local AH = type(ns.AH) == "table" and ns.AH or nil
    if not (AH and type(AH.FullShown) == "function") then return false end
    return isTrue(pcall(AH.FullShown))
end
local function applyLevel()
    if not (frame and baseLevel) or InCombatLockdown() then return end
    local lvl, open = ahLevel()
    local want = baseLevel
    if open and fullShown() then
        if not lvl then return end
        want = math.max(baseLevel, math.min(LEVEL_MAX, lvl + OVER_AH))
    end
    if frame:GetFrameLevel() ~= want then frame:SetFrameLevel(want) end
end

local function build()
    db.pos = db.pos or { point = "BOTTOMRIGHT", x = -80, y = 120 }
    -- cadre securise : il porte la pile des blocs (RELAYOUT) et son
    -- deplacement en combat (appui / relachement)
    frame = CreateFrame("Frame", "CorpUIBags", UIParent, "SecureHandlerMouseUpDownTemplate,BackdropTemplate")
    frame:SetFrameStrata("HIGH")
    -- niveau de base (HV ferme) : celui du cadre neuf
    baseLevel = num(frame:GetFrameLevel())
    frame:SetSize(300, 300)
    ns.ApplyPos(frame, db.pos)
    frame:SetClampedToScreen(true)
    -- les clics sur le fond restent au sac (pas transmis a UIParent)
    if frame.SetPropagateMouseClicks then pcall(frame.SetPropagateMouseClicks, frame, false) end
    frame:SetAttribute("_cuirelayout", RELAYOUT)
    frame:SetAttribute("_onmousedown", DRAG_DOWN)
    frame:SetAttribute("_onmouseup", DRAG_UP)
    makeDraggable(frame, function() return db.pos end, ghostDrag)
    -- apres le code securise du relachement : fantome range, et position
    -- deplacee en combat notee (accrochee a UIParent a la sortie du combat ;
    -- combat fini pendant le glisser : tout de suite)
    frame:HookScript("OnMouseUp", function(self)
        ghostDrag(self, false)
        local used = ghostUsed
        ghostUsed = false
        if not InCombatLockdown() then
            if used then ns.PinTop(self, db.pos, true) end
            return
        end
        local l, t = self:GetLeft(), self:GetTop()
        if l and t then
            db.pos.point, db.pos.rel, db.pos.x, db.pos.y = "TOPLEFT", "BOTTOMLEFT", l, t
            movedInCombat = true
        end
    end)
    frame:Hide()

    dressWindow(frame, L.MOD_BAGS, 24)

    -- la banque suit la meme recherche (Banque.lua)
    search = ns.UI.SearchBox(frame, 140, function(text)
        updateAll()
        if ns.BankSearchChanged then ns.BankSearchChanged(text) end
    end)
    search:SetPoint("TOPLEFT", 14, -30)

    local sort = ns.UI.Button(frame, L.BAGS_SORT, 60, function()
        if C_Container and C_Container.SortBags then pcall(C_Container.SortBags) end
    end)
    sort:SetHeight(20)
    sort:SetPoint("LEFT", search, "RIGHT", 8, 0)

    -- afficher / cacher la rangee des emplacements de sacs (bouton
    -- securise : en combat aussi)
    local slotsBtn = ns.UI.Button(frame, "", 22, nil, "SecureHandlerClickTemplate")
    secureToggle(slotsBtn, "cui-on-slots", function()
        db.showBagSlots = frame:GetAttribute("cui-on-slots") and true or false
        if not InCombatLockdown() then layout() end
    end)
    slotsBtn:SetSize(22, 20)
    slotsBtn:SetPoint("LEFT", sort, "RIGHT", 4, 0)
    local sIcon = slotsBtn:CreateTexture(nil, "ARTWORK")
    sIcon:SetPoint("TOPLEFT", 2, -1)
    sIcon:SetPoint("BOTTOMRIGHT", -2, 1)
    sIcon:SetTexture(ns.MEDIA .. "menu_bag")
    slotsBtn:HookScript("OnEnter", function(self)
        local t = ns.Tooltip(self, "ANCHOR_RIGHT")
        t:SetText(L.BAGS_SLOTS_TOGGLE)
        t:Show()
    end)
    slotsBtn:HookScript("OnLeave", ns.HideTooltip)

    -- afficher / cacher le trousseau de cles (si le jeu en a un ; bouton
    -- securise : en combat aussi)
    if keyringShown() then
        local keysBtn = ns.UI.Button(frame, "", 22, nil, "SecureHandlerClickTemplate")
        secureToggle(keysBtn, "cui-on-keys", function()
            db.showKeyring = frame:GetAttribute("cui-on-keys") and true or false
            if not InCombatLockdown() then layout() end
        end)
        keysBtn:SetSize(22, 20)
        keysBtn:SetPoint("LEFT", slotsBtn, "RIGHT", 4, 0)
        local kIcon = keysBtn:CreateTexture(nil, "ARTWORK")
        kIcon:SetPoint("TOPLEFT", 2, -1)
        kIcon:SetPoint("BOTTOMRIGHT", -2, 1)
        kIcon:SetTexture("Interface\\Icons\\INV_Misc_Key_03")
        kIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        keysBtn:HookScript("OnEnter", function(self)
            local t = ns.Tooltip(self, "ANCHOR_RIGHT")
            t:SetText(L.BAGS_KEYS_TOGGLE)
            t:Show()
        end)
        keysBtn:HookScript("OnLeave", ns.HideTooltip)
    end

    -- croix securisee : fermer marche aussi en combat
    -- (bouton plat de la charte, ancre au sac lui-meme)
    local close = ns.UI.Button(frame, "x", 18, nil, "SecureHandlerClickTemplate")
    close:SetSize(18, 18)
    close:SetPoint("TOPRIGHT", -3, -3)
    SecureHandlerSetFrameRef(close, "bags", frame)
    close:SetAttribute("_onclick", [[ self:GetFrameRef("bags"):Hide() ]])

    freeText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    freeText:SetPoint("BOTTOMLEFT", 12, 10)
    moneyText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    moneyText:SetPoint("BOTTOMRIGHT", -12, 10)

    -- ouverture : au-dessus de la vue plein format si elle est a l ecran
    -- (hors combat ; sinon au releve, a la sortie du combat)
    frame:SetScript("OnShow", function()
        applyLevel()
        layout()
    end)

    -- bouton d ouverture/fermeture, clique par les touches des sacs
    -- Il doit rester AFFICHE : un raccourci ne clique pas un bouton cache.
    -- On le met hors de l ecran, en 1x1.
    toggleBtn = CreateFrame("Button", "CorpUIBagsToggle", UIParent, "SecureHandlerClickTemplate")
    toggleBtn:SetSize(1, 1)
    toggleBtn:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -50, 50)
    toggleBtn:RegisterForClicks("AnyUp", "AnyDown")
    SecureHandlerSetFrameRef(toggleBtn, "bags", frame)
    -- Une touche envoie l appui puis le relachement, ou seulement l un des
    -- deux selon le reglage "action a l appui" : on agit une fois par frappe.
    toggleBtn:SetAttribute("_onclick", [[
        if down then
            self:SetAttribute("sawdown", 1)
        elseif self:GetAttribute("sawdown") then
            self:SetAttribute("sawdown", nil)
            return
        end
        local f = self:GetFrameRef("bags")
        if f:IsShown() then f:Hide() else f:Show() end
    ]])

    -- fermeture : les nouveaux objets ne le sont plus (comme les sacs du jeu)
    frame:SetScript("OnHide", function()
        if splitWin then splitWin:Hide() end
        for _, b in pairs(buttons) do
            if b.isNew then clearNew(b) end
        end
        newCount = 0
    end)

    -- pulsation douce des lueurs (cadre non securise, toujours affiche :
    -- il ne tourne que quand le sac est ouvert)
    local pulse = CreateFrame("Frame", nil, frame)
    local t = 0
    pulse:SetScript("OnUpdate", function(_, dt)
        if newCount == 0 then return end
        t = (t + dt) % 6.2832
        local a = 0.6 + 0.4 * math.sin(t * 2)
        for _, b in ipairs(newList) do
            if b.isNew then b.glow:SetAlpha(a) end
        end
    end)
end

---------------------------------------------------------------------------
-- Activation : touches, sacs de Blizzard (hors combat)
---------------------------------------------------------------------------

local function applyBindings()
    ClearOverrideBindings(owner)
    if not db.enabled then return end
    for _, action in ipairs(BAG_BINDINGS) do
        for _, key in ipairs({ GetBindingKey(action) }) do
            SetOverrideBindingClick(owner, false, key, "CorpUIBagsToggle", "LeftButton")
        end
    end
end

local function apply()
    if InCombatLockdown() then layoutPending = true return end
    applyBindings()
    if db.hideBlizzard or db.blizzardHidden then
        ns.HideBlizzard(BLIZZ, db.enabled and db.hideBlizzard)
        db.blizzardHidden = db.enabled and db.hideBlizzard
    end
    if not db.enabled then frame:Hide() end
end

-- bascule le clic droit de tous les boutons (hors combat : attributs
-- securises) : utiliser, ou rien chez un PNJ. Tout ce qu un clic a pu
-- laisser (bouton du jeu a cliquer, case vide coupee, sort en attente au
-- clic gauche) est remis a plat : en combat, PreClick ne peut plus le faire.
local function applyContext()
    if InCombatLockdown() then contextPending = true return end
    contextPending = false
    local use = atNPC() and "" or "item"
    for _, b in pairs(buttons) do
        b:SetAttribute("type2", use)
        b:SetAttribute("clickbutton2", nil)
        b:SetAttribute("type1", nil)
        -- Maj + clic au bouton du jeu (clic droit : pas chez un PNJ)
        routeShift(b, true)
        b.viaBlizzard, b.secureUse, b.emptyOff, b.targeting = false, use == "item", nil, nil
    end
end

local CONTEXT_EVENTS = {
    MERCHANT_SHOW = { "merchant", true }, MERCHANT_CLOSED = { "merchant", false },
    BANKFRAME_OPENED = { "bank", true }, BANKFRAME_CLOSED = { "bank", false },
    MAIL_SHOW = { "mail", true }, MAIL_CLOSED = { "mail", false },
    AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
    TRADE_SHOW = { "trade", true }, TRADE_CLOSED = { "trade", false },
}

local function open(show)
    if not db.enabled or InCombatLockdown() then return end
    frame:SetShown(show)
end

---------------------------------------------------------------------------
-- Fenetre d options
---------------------------------------------------------------------------

local win

local function buildWindow()
    win = ns.UI.Window("CorpUIBagsOptions", ns.TITLE .. " - " .. L.MOD_BAGS, nil, 440, 170)
    -- chaque reglage applique lui-meme son effet : pas d onChange commun
    local form = ns.UI.Form(win, -34)
    form:Check(L.BAGS_OPT_ENABLE, function() return db.enabled end, function(v) db.enabled = v apply() end)
    form:Check(L.BAGS_OPT_BLIZZ, function() return db.hideBlizzard end, function(v) db.hideBlizzard = v apply() end)
    form:Gap(4)
    form:Header(L.BAGS_H_LAYOUT)
    form:Columns(2)
    -- disposition (boutons securises) : refusee en combat, le curseur
    -- revient a la valeur enregistree
    local function number(key, lo, hi)
        return function(v)
            if InCombatLockdown() then ns.Say(L.COMBAT_BLOCKED) return end
            db[key] = math.max(lo, math.min(hi, math.floor(v + 0.5)))
            if frame:IsShown() then layout() end
        end
    end
    form:Number(L.BAGS_COLUMNS, function() return db.columns end, number("columns", 6, 20), 6, 20, 1)
    form:Number(L.BAGS_SIZE, function() return db.size end, number("size", 24, 52), 24, 52, 1)
    form:Number(L.BAGS_SPACING, function() return db.spacing end, number("spacing", 0, 12), 0, 12, 1)
    form:EndColumns()
    form:Gap(4)
    -- affichage seul : rafraichi tout de suite, meme en combat
    local function display(key)
        return function(v)
            db[key] = v
            updateAll()
        end
    end
    form:Header(L.BAGS_H_DISPLAY)
    form:Columns(2)
    form:Check(L.BAGS_OPT_QUALITY, function() return db.qualityBorder end, display("qualityBorder"))
    form:Check(L.BAGS_OPT_QUALITY_LOW, function() return db.qualityLow end, display("qualityLow"))
    form:Check(L.BAGS_OPT_QUEST, function() return db.questBorder end, display("questBorder"))
    form:Check(L.BAGS_OPT_NEW, function() return db.newGlow end, display("newGlow"))
    form:Check(L.BAGS_OPT_ILVL, function() return db.itemLevel end, display("itemLevel"))
    form:Check(L.BAGS_OPT_SETICON, function() return db.setIcon end, function(v)
        db.setIcon = v
        updateAll()
        if ns.BankRefresh then ns.BankRefresh() end
    end)
    -- regroupement : change la disposition, donc hors combat (sinon applique
    -- a la sortie du combat)
    form:Check(L.BAGS_OPT_GROUP, function() return db.groupByType end, function(v)
        db.groupByType = v
        if frame:IsShown() then layout() end
    end)
    -- ensembles d equipement a part (disposition aussi : hors combat)
    form:Check(L.BAGS_OPT_SETS, function() return db.separateSets end, function(v)
        db.separateSets = v
        if frame:IsShown() then layout() end
        if ns.BankLayout then ns.BankLayout() end
    end)
    form:EndColumns()
    form:Note(L.BAGS_SETS_NOTE)
    -- trousseau de cles (si le jeu en a un)
    if keyringShown() then
        form:Cycle(L.BAGS_OPT_KEYS, { "all", "used" },
            { all = L.BAGS_KEYS_ALL, used = L.BAGS_KEYS_USED },
            function() return db.keyring end, function(v)
                db.keyring = v
                if frame:IsShown() then layout() end
            end)
    end
    -- reglage du jeu (partage avec ses sacs) : trier du dernier sac au premier
    if C_Container and C_Container.GetSortBagsRightToLeft and C_Container.SetSortBagsRightToLeft then
        form:Check(L.BAGS_OPT_SORT_RTL, function()
            local ok, v = pcall(C_Container.GetSortBagsRightToLeft)
            return ok and not issecret(v) and v
        end, function(v)
            pcall(C_Container.SetSortBagsRightToLeft, v and true or false)
        end)
    end
    -- reglages de la fenetre de banque (Banque.lua)
    if ns.BankOptions then ns.BankOptions(form) end
    local openBtn = ns.UI.Button(win, L.BAGS_OPEN, 120, function() open(true) end)
    openBtn:SetPoint("TOPLEFT", win, "TOPLEFT", 8, form.y - 6)
    win:SetHeight(math.floor(40 - form.y))
    win:HookScript("OnShow", function() form:Refresh() end)
end

local function toggle()
    if not win then buildWindow() end
    ns.ShowPanel(win)
end

---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
local closedQueued = false
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if ns.ModuleOff("sacs", ev) then return end
    if event == "PLAYER_LOGIN" then
        local root = ns.InitRoot()
        root.bags = root.bags or {}
        db = root.bags
        if db.enabled == nil then db.enabled = true end
        if db.hideBlizzard == nil then db.hideBlizzard = true end
        if db.showBagSlots == nil then db.showBagSlots = true end
        if db.keyring ~= "used" then db.keyring = "all" end
        -- trousseau affiche ou cache : bouton de la fenetre (comme les
        -- emplacements de sacs)
        if db.showKeyring == nil then db.showKeyring = true end
        db.columns = db.columns or 10
        -- nouvelles cles : valeurs par defaut seulement
        db.size = db.size or 36
        db.spacing = db.spacing or 4
        for key, v in pairs({ qualityBorder = true, qualityLow = false, questBorder = true, newGlow = true,
                              itemLevel = true, groupByType = false, setIcon = true, separateSets = true }) do
            if db[key] == nil then db[key] = v end
        end
        -- ensembles caches (clic sur leur titre) : nom de l ensemble -> true
        if type(db.setsHidden) ~= "table" then db.setsHidden = {} end
        build()
        apply()
    elseif not db then
        return
    elseif event == "BAG_UPDATE_DELAYED" then
        if frame and frame:IsShown() then
            layout()
        elseif not closedQueued then
            -- sac ferme : une disposition par rafale (butin, achats), toutes
            -- les 2 s au plus, hors combat. Elle cree les boutons securises
            -- des nouvelles cases : un sac ouvert en combat doit les avoir.
            closedQueued = true
            C_Timer.After(2, function()
                closedQueued = false
                if frame and not frame:IsShown() and not InCombatLockdown() then layout() end
            end)
        end
    elseif event == "ITEM_LOCK_CHANGED" then
        -- une case : seulement elle (sans case : tout le sac)
        if not (frame and frame:IsShown()) then return end
        local b = (type(a1) == "number" and type(a2) == "number") and buttons[a1 .. ":" .. a2]
        if b then
            if b:IsShown() then updateButton(b, currentQuery()) end
        elseif a2 == nil then
            updateAll()
        end
    elseif event == "EQUIPMENT_SETS_CHANGED" then
        -- ensemble cree, renomme, change d icone ou d objets : icones a jour,
        -- et blocs des ensembles refaits (option a part)
        equipSets = nil
        if db.separateSets and frame and frame:IsShown() then layout() else updateAll() end
        if db.separateSets and ns.BankLayout then
            ns.BankLayout()
        elseif ns.BankRefresh then
            ns.BankRefresh()
        end
    elseif event == "BAG_UPDATE_COOLDOWN" then
        updateCooldowns()
    elseif event == "PLAYER_MONEY" then
        if frame and frame:IsShown() then moneyText:SetText(ns.FormatMoney(GetMoney())) end
    elseif event == "UPDATE_BINDINGS" then
        if not InCombatLockdown() then applyBindings() end
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- encore permis ici : le verrouillage commence juste apres
        -- (fenetre protegee seulement : la banque se deplace en combat)
        for f in pairs(dragging) do
            if f:IsProtected() then stopDrag(f) end
        end
        -- sacs : deplacement par le code securise (DRAG_DOWN / DRAG_UP)
        if frame then frame:SetAttribute("cui-combat", true) end
        -- derniere occasion de poser les attributs securises : contextes
        -- reverifies aupres du jeu, puis chaque case remise a l action du
        -- combat (utiliser, ou rien chez un PNJ) ; aussi les cases vides
        -- coupees au clic droit, au cas ou un objet y arrive en combat
        pruneContexts()
        applyContext()
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        -- fermeture d une fenetre de PNJ par le jeu (son evenement propre,
        -- MERCHANT_CLOSED..., peut manquer) ; verifiee a l image suivante,
        -- une fois la fenetre du jeu fermee
        local c = INTERACTION_CONTEXT[a1]
        if c and contexts[c] then
            C_Timer.After(0, function()
                if contexts[c] and not contextOpen(c) then
                    contexts[c] = nil
                    applyContext()
                    open(atNPC())
                end
            end)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        for f in pairs(dragging) do
            if f:IsProtected() then stopDrag(f) end
        end
        if frame then
            frame:SetAttribute("cui-combat", nil)
            -- sacs deplaces en combat : accroches a UIParent, position gardee
            if movedInCombat then
                movedInCombat = false
                ns.PinTop(frame, db.pos, true)
            end
        end
        if layoutPending then apply() layout() end
        if contextPending then applyContext() end
    elseif CONTEXT_EVENTS[event] then
        local c = CONTEXT_EVENTS[event]
        contexts[c[1]] = c[2] or nil
        applyContext()
        open(atNPC())
    end
end)
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN",
                     "PLAYER_MONEY", "UPDATE_BINDINGS", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "MERCHANT_SHOW",
                     "MERCHANT_CLOSED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
                     "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "TRADE_SHOW", "TRADE_CLOSED",
                     "EQUIPMENT_SETS_CHANGED", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
    pcall(ev.RegisterEvent, ev, e)
end

-- Filet : quand le jeu ouvre ou ferme ses sacs (bouton du sac a dos,
-- marchand...), meme ranges dans le parent cache, on suit. Hors combat
-- seulement (notre sac contient des boutons securises).
local lastBlizz = false
local function blizzOpen()
    for _, name in ipairs(BLIZZ) do
        local f = _G[name]
        if f and f:IsShown() then return true end
    end
    return false
end
local since = 0
ev:SetScript("OnUpdate", function(_, dt)
    since = since + dt
    if since < 0.15 or not db or not db.enabled or not frame then return end
    since = 0
    -- niveau du cadre : au-dessus de la vue plein format de l HV si elle
    -- est a l ecran, sinon de base (hors combat ; change seulement s il le
    -- faut ; suit l ouverture et la fermeture de la vue)
    applyLevel()
    local open = blizzOpen()
    if open ~= lastBlizz and not InCombatLockdown() then
        lastBlizz = open
        frame:SetShown(open)
    end
end)

-- Partage avec la fenetre de banque (Sacs/Banque.lua)
ns.BagsShared = {
    PAD = PAD, SECTION = SECTION, MIN_WIDTH = MIN_WIDTH,
    DB = function() return db end,
    CreateItemButton = createItemButton,
    UpdateButton = updateButton,
    Section = sectionOf,
    -- ensembles d equipement a part (banque)
    SplitSets = splitSets,
    SetHead = setHeadOf,
    FillSetHead = fillSetHead,
    DressWindow = dressWindow,
    -- glisser de la fenetre, fini avant le combat (boutons securises)
    Draggable = makeDraggable,
    ContainerInfo = containerInfo,
    Num = num,
    Query = currentQuery,
    BagsQueryText = function() return search and search:GetText() or nil end,
    -- recherche tapee dans la banque : meme champ que les sacs
    SetQuery = function(text)
        if search and search:GetText() ~= text then search:SetText(text or "") end
    end,
    -- sacs ouverts a cote de la banque
    OpenBags = function() open(true) end,
    BagsFrame = function() return frame end,
}

ns.RegisterModule({
    command = "sacs",
    panelName = "CorpUIBagsOptions",
    icon = "Interface\\Icons\\INV_Misc_Bag_08",
    title = function() return L.MOD_BAGS end,
    desc = function() return L.BAGS_DESC end,
    Slash = function(input)
        if strlower(strtrim(input or "")) == "diag" then
            -- clic droit des cases : PNJ retenus, action posee, dernier clic
            -- droit en combat
            local npc = {}
            for c in pairs(contexts) do npc[#npc + 1] = c .. (contextOpen(c) and "" or " (ferme pour le jeu)") end
            ns.Say(string.format("sacs diag : combat %s, PNJ retenus : %s", tostring(InCombatLockdown()),
                #npc > 0 and table.concat(npc, ", ") or "aucun"))
            local count, parts = {}, {}
            for _, b in pairs(buttons) do
                local t = b:GetAttribute("type2")
                t = (t == nil and "nil") or (t == "" and "rien") or tostring(t)
                count[t] = (count[t] or 0) + 1
            end
            for t, n in pairs(count) do parts[#parts + 1] = t .. " " .. n end
            table.sort(parts)
            ns.Say("  clic droit des cases : " .. (#parts > 0 and table.concat(parts, ", ") or "aucune case"))
            -- Maj + clic : cases servies par un bouton du jeu (lien en combat)
            local viaGame, total = 0, 0
            for _, b in pairs(buttons) do
                total = total + 1
                if b:GetAttribute("shift-type1") == "click" then viaGame = viaGame + 1 end
            end
            ns.Say(string.format("  Maj + clic par le bouton du jeu : %d / %d cases", viaGame, total))
            local last = lastCombatClick
            if last then
                local a = last.action
                ns.Say(string.format("  dernier clic droit en combat : il y a %d s, action %s, PNJ %s",
                    math.floor(GetTime() - last.at), (a == nil and "nil") or (a == "" and "rien") or tostring(a),
                    last.npc ~= "" and last.npc or "aucun"))
            end
            return
        end
        if strlower(strtrim(input or "")) == "ouvrir" or strlower(strtrim(input or "")) == "open" then
            open(not frame:IsShown())
        else
            toggle()
        end
    end,
    Open = toggle,
})
