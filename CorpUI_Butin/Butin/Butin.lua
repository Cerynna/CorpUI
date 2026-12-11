--[[--------------------------------------------------------------------------
    CorpUI - module Butin
    1. Fenetre de butin a nous (remplace LootFrame) : liste des objets,
       clic = ramasser (LootSlot), Maj+clic = lien, infobulle, "tout
       ramasser", au curseur ou a une position fixe (poignee commune).
    2. Jets de groupe a nous (remplacent GroupLootFrame1..4 et leur
       conteneur GroupLootContainer) : icone, nom, temps restant, boutons
       Besoin / Cupidite (ou Transmo) / Desenchanter (si permis) / Passer
       -> RollOnLoot(rollID, 1 / 2 / 4 / 3 / 0).
    3. Choix du groupe sous chaque jet : qui a fait Besoin / Cupidite /
       Desenchanter / Passer, son jet, qui n a pas encore choisi. Apres
       son propre choix, le jet reste affiche jusqu au gagnant (option).
    4. Maitre du butin : clic sur un objet qui lui est reserve -> notre
       liste des joueurs (couleur de classe), clic = GiveMasterLoot,
       « Demander un jet » = DoMasterLootRoll, confirmation des epiques.

    Ce que fait Blizzard sur ce client (branche forever, lu le 05/10) :
      - LootFrame (Blizzard_UIPanels_Game/Mainline/LootFrame.lua) ecoute
        LOOT_OPENED / LOOT_CLOSED, puis LOOT_SLOT_CLEARED / CHANGED une fois
        affiche ; son OnHide appelle CloseLoot(). Echap le ferme
        (RegisterGameMenuEscHandler). On le laisse vivre dans le parent
        cache : il garde la gestion d Echap et des confirmations, et ferme
        la session de butin, ce qui nous renvoie LOOT_CLOSED.
      - START_LOOT_ROLL est route par Blizzard_Game vers
        GroupLootContainer_AddRoll (4 cadres GroupLootFrameN, ancres au
        conteneur mais enfants d UIParent : il faut les ranger un par un).
        Le cadre de Blizzard ne disparait qu a CANCEL_LOOT_ROLL (le clic
        appelle seulement RollOnLoot) : on fait pareil.
      - GetLootRollItemInfo(rollID) -> texture, name, count, quality,
        bindOnPickUp, canNeed, canGreed, canDisenchant, reasonNeed,
        reasonGreed, reasonDisenchant, deSkillRequired, canTransmog.
        Pas de bouton Desenchanter chez Blizzard ici : le notre n apparait
        que si canDisenchant est vrai.
      - Les confirmations (objet lie quand ramasse, CONFIRM_LOOT_ROLL)
        restent les fenetres de Blizzard.
      - Choix des autres (lu le 05/12) : historique de butin C_LootHistory
        (Blizzard_FrameXML/Mainline/LootHistory.lua). GetSortedInfoForDrop
        (rencontre, cle) -> rollInfos { playerName, playerClass, state
        (Enum.EncounterLootDropRollState : 0 Besoin, 1 Besoin 2de spe,
        2 Transmo, 3 Cupidite, 4 pas encore choisi, 5 Passer), roll,
        isWinner, isSelf }, winner, allPassed ; LOOT_HISTORY_UPDATE_DROP a
        chaque changement. Sur ce client la fenetre de l historique ne
        s ouvre pas seule (Camelot/LootHistory.lua), les donnees sont la.
        Un tirage n y porte pas de rollID : on le relie au jet par le
        numero de l objet. Secours : messages de butin du chat
        (LOOT_ROLL_NEED, _ROLLED_, _WON..., textes du jeu en motifs).
        CANCEL_LOOT_ROLL arrive des qu on a choisi : le jet passe alors en
        mode « spectateur » au lieu de disparaitre.
    Aucun crochet, aucune globale de Blizzard ecrite.
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS

local issecret = issecretvalue or function() return false end

local DEFAULTS = {
    enabled = true,          -- fenetre de butin CorpUI
    rolls = true,            -- jets de groupe CorpUI
    others = true,           -- choix du groupe sous chaque jet
    hideBlizzard = true,
    iconSize = 30,
    rollIconSize = 36,
    rollWidth = 300,
    scale = 100,             -- en %
    position = "cursor",     -- "cursor" ou "fixed"
}

local LOOT_W = 240
local HEADER_H = 22
local FOOTER_H = 28

local LOOT_BLIZZ = { "LootFrame" }
local ROLL_BLIZZ = { "GroupLootContainer", "GroupLootFrame1", "GroupLootFrame2", "GroupLootFrame3", "GroupLootFrame4" }

local db
local pendingHide = false

---------------------------------------------------------------------------
-- Lectures prudentes
---------------------------------------------------------------------------

-- (issecret d abord : comparer une valeur secrete, meme a nil, est interdit)
local function readable(v)
    if issecret(v) then return false end
    return v ~= nil
end

local function num(v)
    if readable(v) and type(v) == "number" then return v end
end

-- vrai / faux lisible ; secret ou absent -> def
local function flag(v, def)
    if issecret(v) then return def end
    if v == nil then return def end
    return v and true or false
end

local function present(v)
    return issecret(v) or v ~= nil
end

local function call(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

-- couleur de qualite (ColorManager du client moderne, sinon les anciennes)
local function qualityColor(q)
    q = num(q)
    if not q then return 1, 1, 1 end
    if ColorManager and ColorManager.GetColorDataForItemQuality then
        local ok, cd = pcall(ColorManager.GetColorDataForItemQuality, q)
        if ok and type(cd) == "table" then
            local col = cd.color
            if type(col) == "table" and col.GetRGB then
                local ok2, r, g, b = pcall(col.GetRGB, col)
                if ok2 and num(r) then return r, g, b end
            end
            if num(cd.r) then return cd.r, cd.g, cd.b end
        end
    end
    local fn = (C_Item and C_Item.GetItemQualityColor) or GetItemQualityColor
    if fn then
        local ok, r, g, b = pcall(fn, q)
        if ok and num(r) and num(g) and num(b) then return r, g, b end
    end
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local function setFont(fs, size)
    local font = (ns.FontFile and ns.FontFile("regular")) or STANDARD_TEXT_FONT
    pcall(fs.SetFont, fs, font, size, "OUTLINE")
end

-- texte du jeu s il existe, sinon le notre
local function gameText(global, fallback)
    local v = _G[global]
    if type(v) == "string" and v ~= "" then return v end
    return fallback
end

local function showTooltip(owner, method, ...)
    local t = GameTooltip
    t:SetOwner(owner, "ANCHOR_RIGHT")
    if t[method] and pcall(t[method], t, ...) then t:Show() else t:Hide() end
end

-- lien d objet : Maj = chat, Ctrl = cabine d essayage (fonction du jeu)
local function modifiedLink(link)
    if not present(link) then return end
    if HandleModifiedItemClick and pcall(HandleModifiedItemClick, link) then return end
    if IsShiftKeyDown() and ChatEdit_InsertLink then pcall(ChatEdit_InsertLink, link) end
end

---------------------------------------------------------------------------
-- Fenetre de butin
---------------------------------------------------------------------------

local lootFrame, lootHolder
local lootRows = {}
local cleared = {}
local lootPreview         -- liste factice (apercu), sinon nil
local ML = {}             -- maitre du butin (section plus bas)

local function previewItems()
    return {
        { tex = "Interface\\Icons\\INV_Misc_Coin_01", name = "12 " .. (ns.L.MONEY_S or "s"), qty = 1, quality = 1, coin = true },
        { tex = "Interface\\Icons\\INV_Sword_04", name = L.LT_PREVIEW_ITEM, qty = 1, quality = 3 },
        { tex = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01", name = L.LT_PREVIEW_ITEM, qty = 4, quality = 1 },
        { tex = "Interface\\Icons\\INV_Misc_Gem_Pearl_04", name = L.LT_PREVIEW_ITEM, qty = 1, quality = 4, quest = true },
    }
end

-- infos d un emplacement (ou nil s il est vide)
local function slotData(i)
    if lootPreview then return lootPreview[i] end
    if cleared[i] then return nil end
    local ok, tex, name, qty, currencyID, quality, locked, isQuestItem, questID, isActive, isCoin = pcall(GetLootSlotInfo, i)
    if not ok or not present(tex) then return nil end
    if readable(currencyID) and currencyID and CurrencyContainerUtil and CurrencyContainerUtil.GetCurrencyContainerInfo then
        local ok2, n2, t2, q2, qual2 = pcall(CurrencyContainerUtil.GetCurrencyContainerInfo, currencyID, qty, name, tex, quality)
        if ok2 then name, tex, qty, quality = n2, t2, q2, qual2 end
    end
    -- l argent arrive sur plusieurs lignes
    if readable(name) and type(name) == "string" then name = name:gsub("\n", " ") end
    local d = { tex = tex, name = name, qty = qty, quality = quality }
    d.locked = flag(locked, false)
    d.quest = flag(isQuestItem, false) or readable(questID) and questID ~= 0
    d.questStart = readable(questID) and questID ~= 0 and not flag(isActive, true)
    d.coin = flag(isCoin, false)
    return d
end

local function lootCount()
    if lootPreview then return #lootPreview end
    local ok, n = pcall(GetNumLootItems)
    return ok and num(n) or 0
end

local function slotType(i)
    local ok, t = call(GetLootSlotType, i)
    if ok then return num(t) end
end

local function onSlotEnter(self)
    if lootPreview or not self.slot then return end
    local t = slotType(self.slot)
    local LT = Enum and Enum.LootSlotType or {}
    if t ~= nil and t == LT.Currency then
        showTooltip(self, "SetLootCurrency", self.slot)
    elseif t == nil or t == LT.Item then
        showTooltip(self, "SetLootItem", self.slot)
    end
end

local function onSlotClick(self)
    if not self.slot then return end
    if lootPreview then
        -- apercu : la liste du maitre du butin, avec des joueurs factices
        if not (IsModifiedClick and IsModifiedClick()) then ML.Preview(self) end
        return
    end
    if IsModifiedClick and IsModifiedClick() then
        local ok, link = call(GetLootSlotLink, self.slot)
        if ok then modifiedLink(link) end
        return
    end
    ML.Hide()
    ML.Select(self.slot, self)
    pcall(LootSlot, self.slot)
end

local function makeSlot(parent)
    local b = CreateFrame("Button", nil, parent)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.border = b:CreateTexture(nil, "BORDER")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.border:SetPoint("TOPLEFT", b.icon, "TOPLEFT", -1, 1)
    b.border:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", 1, -1)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", -1, 1)
    b.quest = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.quest:SetPoint("TOPLEFT", b.icon, "TOPLEFT", 2, -1)
    b.quest:SetText("!")
    b.quest:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    ns.UI.Gradient(hl, "HORIZONTAL", C.violet[1], C.violet[2], C.violet[3], 0.3, C.violet[1], C.violet[2], C.violet[3], 0.02)
    b:SetScript("OnEnter", onSlotEnter)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", onSlotClick)
    return b
end

local function styleSlot(b)
    local s = db.iconSize
    b:SetHeight(s + 4)
    b.icon:ClearAllPoints()
    b.icon:SetPoint("LEFT", 2, 0)
    b.icon:SetSize(s, s)
    b.name:ClearAllPoints()
    b.name:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
    b.name:SetPoint("RIGHT", -4, 0)
    setFont(b.name, math.max(10, math.min(14, math.floor(s / 2.4))))
end

local function fillSlot(b, d)
    if not pcall(b.icon.SetTexture, b.icon, d.tex) then b.icon:SetTexture(nil) end
    if d.locked then b.icon:SetVertexColor(0.9, 0.2, 0.2) else b.icon:SetVertexColor(1, 1, 1) end
    local r, g, bl = qualityColor(d.quality)
    if d.coin then r, g, bl = C.gold[1], C.gold[2], C.gold[3] end
    if not pcall(b.name.SetText, b.name, d.name) then b.name:SetText("?") end
    b.name:SetTextColor(r, g, bl)
    if d.quest then
        b.border:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
    else
        b.border:SetColorTexture(r * 0.8, g * 0.8, bl * 0.8, 1)
    end
    b.quest:SetShown(d.questStart and true or false)
    local q = num(d.qty)
    if q and q > 1 then
        b.count:SetText(q)
    elseif issecret(d.qty) then
        -- quantite illisible : on la donne telle quelle
        if not pcall(b.count.SetFormattedText, b.count, "%s", d.qty) then b.count:SetText("") end
    else
        b.count:SetText("")
    end
end

local function refreshLoot()
    if not lootFrame then return end
    local n = lootCount()
    local shown = 0
    local h = db.iconSize + 4
    for i = 1, n do
        local d = slotData(i)
        if d then
            shown = shown + 1
            local b = lootRows[shown]
            if not b then
                b = makeSlot(lootFrame)
                lootRows[shown] = b
            end
            styleSlot(b)
            b.slot = i
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", lootFrame, "TOPLEFT", 4, -HEADER_H - 2 - (shown - 1) * (h + 2))
            b:SetPoint("RIGHT", lootFrame, "RIGHT", -4, 0)
            fillSlot(b, d)
            b:Show()
            -- infobulle a jour si la souris est dessus
            if GameTooltip:IsOwned(b) then onSlotEnter(b) end
        end
    end
    for i = shown + 1, #lootRows do
        lootRows[i].slot = nil
        lootRows[i]:Hide()
    end
    lootFrame:SetHeight(HEADER_H + 4 + shown * (h + 2) + FOOTER_H)
    lootFrame.lootAll:SetEnabled(shown > 0)
    ML.Reanchor()
end

local function placeLoot()
    local f = lootFrame
    f:SetScale(db.scale / 100)
    f:ClearAllPoints()
    if db.position == "fixed" then
        f:SetPoint("TOPLEFT", lootHolder, "TOPLEFT")
    else
        -- premiere ligne sous le curseur (le cadre reste dans l ecran)
        local x, y = GetCursorPosition()
        local s = f:GetEffectiveScale()
        x = (num(x) or 0) / s - 20
        y = (num(y) or 0) / s + HEADER_H + (db.iconSize + 4) / 2 + 2
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
    end
end

local function lootAll()
    if lootPreview then return end
    -- a l envers : ramasser ne decale pas les emplacements restants
    -- (objet du maitre du butin : sa liste s ouvre, comme au clic)
    for i = lootCount(), 1, -1 do
        if slotData(i) then
            ML.Select(i, nil)
            pcall(LootSlot, i)
        end
    end
end

local function closeLoot()
    if lootPreview then
        lootPreview = nil
        lootFrame:Hide()
        return
    end
    pcall(CloseLoot)
    lootFrame:Hide()
end

local function buildLoot()
    lootHolder = CreateFrame("Frame", "CorpUILootAnchor", UIParent)
    lootHolder:SetSize(LOOT_W, HEADER_H + FOOTER_H + 3 * 34)
    ns.ApplyPos(lootHolder, db.pos)
    lootHolder.mover = ns.UI.Mover(lootHolder, db.pos, L.LT_H_WINDOW, nil, "butin")

    local f = CreateFrame("Frame", "CorpUILootFrame", UIParent, "BackdropTemplate")
    lootFrame = f
    f:SetSize(LOOT_W, 120)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    ns.UI.SetBackdrop(f, 0.95)
    ns.UI.Shadow(f, 4)

    local head = f:CreateTexture(nil, "ARTWORK")
    head:SetPoint("TOPLEFT", 1, -1)
    head:SetPoint("TOPRIGHT", -1, -1)
    head:SetHeight(HEADER_H)
    ns.UI.Gradient(head, "HORIZONTAL", C.violet[1], C.violet[2], C.violet[3], 0.35, C.violet[1], C.violet[2], C.violet[3], 0.05)
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", 1, -HEADER_H - 1)
    line:SetPoint("TOPRIGHT", -1, -HEADER_H - 1)
    line:SetHeight(1)
    ns.NoSnap(line)
    ns.UI.Gradient(line, "HORIZONTAL", C.gold[1], C.gold[2], C.gold[3], 0.7, C.gold[1], C.gold[2], C.gold[3], 0)

    f.title = f:CreateFontString(nil, "OVERLAY")
    ns.UI.HeadFont(f.title, 12)
    f.title:SetPoint("TOPLEFT", 8, -5)
    f.title:SetPoint("RIGHT", -26, 0)
    f.title:SetHeight(14)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
    f.title:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    f.title:SetText(gameText("LOOT", L.MOD_LOOT))

    local close = ns.UI.Button(f, "x", 18, closeLoot)
    close:SetSize(18, 18)
    close:SetPoint("TOPRIGHT", -3, -2)

    f.lootAll = ns.UI.Button(f, L.LT_LOOT_ALL, 120, lootAll)
    f.lootAll:SetPoint("BOTTOMLEFT", 4, 4)
    f.lootAll:SetPoint("BOTTOMRIGHT", -4, 4)

    f:SetScript("OnHide", function()
        GameTooltip:Hide()
        lootPreview = nil
        ML.Hide()
    end)
    f:Hide()
end

local function openLoot(preview)
    if not db or not lootFrame then return end
    if not preview and not db.enabled then return end
    ML.Hide()
    wipe(cleared)
    lootPreview = preview
    placeLoot()
    refreshLoot()
    lootFrame:Show()
    lootFrame:Raise()
end

---------------------------------------------------------------------------
-- Maitre du butin
--   LootSlot sur un objet reserve au maitre du butin ne le ramasse pas : le
--   client envoie OPEN_MASTER_LOOT_LIST (evenement synchrone, pendant
--   l appel). Blizzard y repond par un menu ancre a
--   LootFrame.selectedLootFrame puis par MasterLooterFrame, enfant de
--   LootFrame (Blizzard_UIPanels_Game/Mainline/GroupLootFrame.lua, lu le
--   11/12). Avec notre fenetre, LootFrame est range dans le parent cache et
--   ses champs selected* restent vides : impossible d attribuer. D ou notre
--   liste : GetMasterLootCandidate(slot, i) -> nom, classe, jeton de classe
--   pour i = 1..40, GiveMasterLoot(slot, i), DoMasterLootRoll(slot) ;
--   confirmation a partir de Constants.LootConsts.MasterLootQualityThreshold
--   (4, epique) comme le jeu. Le menu de Blizzard, ouvert en meme temps et
--   vide, est referme par Menu.GetManager():CloseMenus() (API publique).
---------------------------------------------------------------------------

local ML_COL_W, ML_ROW_H, ML_PER_COL, ML_ITEM_H = 110, 20, 10, 30
local ML_FAKE = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN",
                  "MAGE", "WARLOCK", "DRUID", "WARRIOR", "PRIEST", "MAGE" }

local function mlText(v)
    if readable(v) and type(v) == "string" and v ~= "" then return v end
end

local function mlThreshold()
    local c = Constants and Constants.LootConsts
    return num(c and c.MasterLootQualityThreshold) or 4
end

local function mlSort(a, b)
    if a.class == b.class then return a.name < b.name end
    return a.class < b.class
end

function ML.Hide()
    if ML.frame then ML.frame:Hide() end
end

-- objet clique : garde jusqu a OPEN_MASTER_LOOT_LIST
function ML.Select(slot, row)
    if not row then
        for _, b in ipairs(lootRows) do
            if b.slot == slot and b:IsShown() then row = b break end
        end
    end
    ML.sel = { slot = slot, row = row, d = slotData(slot), t = GetTime() }
end

-- joueurs qui peuvent recevoir l objet, tries par classe puis par nom
function ML.Candidates(cur)
    local list = {}
    if cur.preview then
        for i, token in ipairs(ML_FAKE) do
            local cls = (ns.ClassName and ns.ClassName(token)) or token
            list[#list + 1] = { index = i, name = string.format(L.LT_PREVIEW_PLAYER, i), class = cls, token = token }
        end
    else
        for i = 1, num(MAX_RAID_MEMBERS) or 40 do
            local ok, name, class, token = call(GetMasterLootCandidate, cur.slot, i)
            name = ok and mlText(name)
            if name then
                list[#list + 1] = { index = i, name = name, class = mlText(class) or "", token = mlText(token) }
            end
        end
    end
    table.sort(list, mlSort)
    return list
end

local function mlButtonEnter(self)
    if self.name:IsTruncated() and self.who then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.who)
        GameTooltip:Show()
    end
end

local function mlButtonLeave(self)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end

local function mlMakeButton(f)
    local b = CreateFrame("Button", nil, f)
    b:SetSize(ML_COL_W, ML_ROW_H)
    b:RegisterForClicks("LeftButtonUp")
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(1, 1, 1, 0.04)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    ns.UI.Gradient(hl, "HORIZONTAL", C.violet[1], C.violet[2], C.violet[3], 0.35, C.violet[1], C.violet[2], C.violet[3], 0.05)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.name:SetPoint("LEFT", 6, 0)
    b.name:SetPoint("RIGHT", -2, 0)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    setFont(b.name, 11)
    b:SetScript("OnClick", ML.OnPlayer)
    b:SetScript("OnEnter", mlButtonEnter)
    b:SetScript("OnLeave", mlButtonLeave)
    return b
end

local function mlBuildItem(f)
    f.border = f:CreateTexture(nil, "BORDER")
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(ML_ITEM_H - 6, ML_ITEM_H - 6)
    f.icon:SetPoint("TOPLEFT", 8, -HEADER_H - 4)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.border:SetPoint("TOPLEFT", f.icon, "TOPLEFT", -1, 1)
    f.border:SetPoint("BOTTOMRIGHT", f.icon, "BOTTOMRIGHT", 1, -1)
    f.item = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.item:SetPoint("LEFT", f.icon, "RIGHT", 8, 0)
    f.item:SetPoint("RIGHT", f, "RIGHT", -8, 0)
    f.item:SetJustifyH("LEFT")
    f.item:SetWordWrap(false)
    setFont(f.item, 12)
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", 1, -HEADER_H - ML_ITEM_H - 1)
    line:SetPoint("TOPRIGHT", -1, -HEADER_H - ML_ITEM_H - 1)
    line:SetHeight(1)
    ns.NoSnap(line)
    ns.UI.Gradient(line, "HORIZONTAL", C.gold[1], C.gold[2], C.gold[3], 0.7, C.gold[1], C.gold[2], C.gold[3], 0)
end

local function mlBuildFooter(f)
    f.roll = ns.UI.Button(f, gameText("REQUEST_ROLL", L.LT_ML_ROLL), 120, ML.RequestRoll)
    f.roll:SetPoint("BOTTOMLEFT", 4, 4)
    f.roll:SetPoint("BOTTOMRIGHT", -4, 4)
    f.yes = ns.UI.Button(f, gameText("YES", L.LT_ML_YES), 60, ML.ConfirmYes)
    f.yes:SetPoint("BOTTOMLEFT", 4, 4)
    f.yes:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -2, 4)
    f.no = ns.UI.Button(f, gameText("NO", L.LT_ML_NO), 60, ML.ConfirmNo)
    f.no:SetPoint("BOTTOMLEFT", f, "BOTTOM", 2, 4)
    f.no:SetPoint("BOTTOMRIGHT", -4, 4)
end

function ML.Build()
    local f = CreateFrame("Frame", "CorpUIMasterLootFrame", UIParent, "BackdropTemplate")
    ML.frame = f
    f:SetSize(240, 120)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    ns.UI.SetBackdrop(f, 0.95)
    ns.UI.Shadow(f, 4)

    local head = f:CreateTexture(nil, "ARTWORK")
    head:SetPoint("TOPLEFT", 1, -1)
    head:SetPoint("TOPRIGHT", -1, -1)
    head:SetHeight(HEADER_H)
    ns.UI.Gradient(head, "HORIZONTAL", C.violet[1], C.violet[2], C.violet[3], 0.35, C.violet[1], C.violet[2], C.violet[3], 0.05)
    f.title = f:CreateFontString(nil, "OVERLAY")
    ns.UI.HeadFont(f.title, 12)
    f.title:SetPoint("TOPLEFT", 8, -5)
    f.title:SetPoint("RIGHT", -26, 0)
    f.title:SetHeight(14)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
    f.title:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    f.title:SetText(gameText("ASSIGN_LOOT", L.LT_ML_ASSIGN))
    local close = ns.UI.Button(f, "x", 18, ML.Hide)
    close:SetSize(18, 18)
    close:SetPoint("TOPRIGHT", -3, -2)

    mlBuildItem(f)
    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("TOPLEFT", 10, -HEADER_H - ML_ITEM_H - 8)
    f.empty:SetText(L.LT_ML_NONE)
    f.question = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.question:SetPoint("TOPLEFT", 10, -HEADER_H - ML_ITEM_H - 8)
    f.question:SetJustifyH("LEFT")
    mlBuildFooter(f)

    f.buttons = {}
    f:SetScript("OnHide", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        ML.cur, ML.pending = nil, nil
    end)
    f:Hide()
end

-- « Donner [objet] a Nom ? » (texte du jeu, sinon le notre)
function ML.Question(p)
    local d = (ML.cur and ML.cur.d) or {}
    local r, g, b = qualityColor(d.quality)
    local item = string.format("|cff%02x%02x%02x%s|r", math.floor(r * 255), math.floor(g * 255), math.floor(b * 255),
        mlText(d.name) or "?")
    local who = p.name
    if p.token and ns.ClassHex then who = ns.ClassHex(p.token) .. p.name .. "|r" end
    local ok, txt = pcall(string.format, gameText("CONFIRM_LOOT_DISTRIBUTION", L.LT_ML_CONFIRM), item, who)
    if ok and type(txt) == "string" then return txt end
    return item .. " > " .. who
end

function ML.FillItem()
    local f, d = ML.frame, (ML.cur and ML.cur.d) or {}
    if not pcall(f.icon.SetTexture, f.icon, d.tex) then f.icon:SetTexture(nil) end
    local r, g, b = qualityColor(d.quality)
    if d.coin then r, g, b = C.gold[1], C.gold[2], C.gold[3] end
    if not pcall(f.item.SetText, f.item, d.name) then f.item:SetText("?") end
    f.item:SetTextColor(r, g, b)
    f.border:SetColorTexture(r * 0.8, g * 0.8, b * 0.8, 1)
end

function ML.Layout()
    local f, cur = ML.frame, ML.cur
    if not f or not cur then return end
    local list, pending = ML.list or {}, ML.pending
    local n = #list
    local cols = math.max(math.ceil(n / ML_PER_COL), n > 5 and 2 or 1)
    local rows = math.max(1, math.ceil(n / cols))
    local top = HEADER_H + ML_ITEM_H + 4
    local width = math.max(220, 12 + cols * (ML_COL_W + 2))
    for i, p in ipairs(list) do
        local b = f.buttons[i]
        if not b then
            b = mlMakeButton(f)
            f.buttons[i] = b
        end
        local c, r = math.floor((i - 1) / rows), (i - 1) % rows
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 6 + c * (ML_COL_W + 2), -top - r * ML_ROW_H)
        b.index, b.who, b.token = p.index, p.name, p.token
        b.name:SetText(p.name)
        if p.token then b.name:SetTextColor(ns.ClassColor(p.token)) else b.name:SetTextColor(1, 1, 1) end
        b.bg:SetShown(r % 2 == 0)
        b:SetShown(not pending)
    end
    for i = n + 1, #f.buttons do f.buttons[i]:Hide() end
    local body
    if pending then
        f.question:SetWidth(width - 20)
        f.question:SetText(ML.Question(pending))
        body = (num(f.question:GetStringHeight()) or 14) + 16
    elseif n == 0 then
        body = 28
    else
        body = rows * ML_ROW_H + 8
    end
    f.question:SetShown(pending and true or false)
    f.empty:SetShown(not pending and n == 0)
    f.roll:SetShown(not pending)
    f.yes:SetShown(pending and true or false)
    f.no:SetShown(pending and true or false)
    f:SetSize(width, top + body + FOOTER_H)
end

function ML.Place()
    local f, row = ML.frame, ML.cur and ML.cur.row
    f:SetScale(((db and db.scale) or 100) / 100)
    f:ClearAllPoints()
    if row and row:IsShown() then
        -- l objet de la liste en face de la ligne cliquee
        f:SetPoint("TOPLEFT", row, "TOPRIGHT", 8, HEADER_H + 4)
    elseif lootFrame and lootFrame:IsShown() then
        f:SetPoint("TOPLEFT", lootFrame, "TOPRIGHT", 4, 0)
    else
        f:SetPoint("CENTER", UIParent, "CENTER")
    end
end

-- les lignes se decalent quand un objet part : on suit celle de l objet
function ML.Reanchor()
    local f, cur = ML.frame, ML.cur
    if not f or not f:IsShown() or not cur or cur.preview then return end
    cur.row = nil
    for _, b in ipairs(lootRows) do
        if b.slot == cur.slot and b:IsShown() then cur.row = b break end
    end
    ML.Place()
end

function ML.Open(cur)
    if not ML.frame then ML.Build() end
    ML.cur, ML.pending = cur, nil
    ML.list = ML.Candidates(cur)
    ML.FillItem()
    ML.Layout()
    ML.Place()
    ML.frame:Show()
    ML.frame:Raise()
end

-- OPEN_MASTER_LOOT_LIST : vrai si l objet vient d etre clique chez nous
function ML.OnOpenList()
    local s = ML.sel
    ML.sel = nil
    if not s or not db.enabled or GetTime() - s.t > 3 then return false end
    ML.Open(s)
    return true
end

-- UPDATE_MASTER_LOOT_LIST : quelqu un arrive ou part
function ML.Refresh()
    local f, cur = ML.frame, ML.cur
    if not f or not f:IsShown() or not cur or cur.preview then return end
    ML.list = ML.Candidates(cur)
    ML.Layout()
end

function ML.OnCleared(slot)
    local cur = ML.cur
    if cur and not cur.preview and cur.slot == slot then ML.Hide() end
end

-- le menu de Blizzard (ancre sur rien, liste vide) ouvert au meme evenement
function ML.CloseBlizzardMenu()
    local ok, m = call(Menu and Menu.GetManager)
    if ok and type(m) == "table" and m.CloseMenus then pcall(m.CloseMenus, m) end
end

function ML.Preview(row)
    local d = lootPreview and lootPreview[row.slot]
    if d then ML.Open({ slot = row.slot, row = row, d = d, preview = true }) end
end

function ML.OnPlayer(b)
    local cur = ML.cur
    if not cur or not b.index then return end
    local q = num(cur.d and cur.d.quality)
    if q == nil or q >= mlThreshold() then
        ML.pending = { index = b.index, name = b.who, token = b.token }
        ML.Layout()
    else
        ML.Give(b.index)
    end
end

function ML.Give(index)
    local cur = ML.cur
    if cur and not cur.preview then pcall(GiveMasterLoot, cur.slot, index) end
    ML.Hide()
end

function ML.ConfirmYes()
    local p = ML.pending
    if p then ML.Give(p.index) end
end

function ML.ConfirmNo()
    ML.pending = nil
    ML.Layout()
end

function ML.RequestRoll()
    local cur = ML.cur
    if cur and not cur.preview then pcall(DoMasterLootRoll, cur.slot) end
    ML.Hide()
end

---------------------------------------------------------------------------
-- Jets de groupe
---------------------------------------------------------------------------

local rollHolder
local active = {}       -- cadres affiches, dans l ordre
local pool = {}
local mapped = {}       -- tirage de l historique "rencontre:cle" -> cadre de jet
local doneDrops = {}    -- tirages deja montres : jamais relies a un nouveau jet

-- types de jet : valeur pour RollOnLoot, atlas du client, image classique
local ROLLS = {
    { key = "need", type = 1, atlas = "lootroll-toast-icon-need-up", file = "Interface\\Buttons\\UI-GroupLoot-Dice-Up",
      label = function() return gameText("NEED", L.LT_NEED) end },
    { key = "greed", type = 2, atlas = "lootroll-toast-icon-greed-up", file = "Interface\\Buttons\\UI-GroupLoot-Coin-Up",
      label = function() return gameText("GREED", L.LT_GREED) end },
    { key = "transmog", type = 4, atlas = "lootroll-toast-icon-transmog-up", file = "Interface\\Buttons\\UI-GroupLoot-Coin-Up",
      label = function() return gameText("TRANSMOGRIFICATION", L.LT_TRANSMOG) end },
    { key = "de", type = 3, atlas = "lootroll-toast-icon-disenchant-up", file = "Interface\\Buttons\\UI-GroupLoot-DE-Up",
      label = function() return gameText("ROLL_DISENCHANT", L.LT_DE) end },
    { key = "pass", type = 0, atlas = "lootroll-toast-icon-pass-up", file = "Interface\\Buttons\\UI-GroupLoot-Pass-Up",
      label = function() return gameText("PASS", L.LT_PASS) end },
}

local function setIcon(tex, atlas, file)
    local ok, res = pcall(tex.SetAtlas, tex, atlas)
    if not ok or res == false then tex:SetTexture(file) end
end

local layoutRolls

local function releaseRoll(r)
    for i, o in ipairs(active) do
        if o == r then table.remove(active, i) break end
    end
    if r.enc then
        local k = r.enc .. ":" .. r.key
        doneDrops[k] = true
        mapped[k] = nil
    end
    r.rollID, r.preview, r.token = nil, nil, nil
    r.enc, r.key, r.hist, r.chat, r.chatResult, r.link = nil, nil, nil, nil, nil, nil
    r.watch, r.done, r.mine, r.myRoll, r.myWin, r.watchSince = nil, nil, nil, nil, nil, nil
    r:Hide()
    if GameTooltip:IsOwned(r.iconBtn) then GameTooltip:Hide() end
    table.insert(pool, r)
    layoutRolls()
end

local function findRoll(rollID)
    if not readable(rollID) then return nil end
    for _, r in ipairs(active) do
        if r.rollID == rollID then return r end
    end
end

local function onRollButton(self)
    local r = self.owner
    if r.preview then releaseRoll(r) return end
    if not r.rollID then return end
    r.mine = self.def.key
    -- le cadre disparait a CANCEL_LOOT_ROLL (comme chez Blizzard), ce qui
    -- laisse la confirmation des objets lies faire son travail
    pcall(RollOnLoot, r.rollID, self.def.type)
end

local function onRollButtonEnter(self)
    local t = GameTooltip
    t:SetOwner(self, "ANCHOR_RIGHT")
    t:AddLine(self.def.label(), 1, 1, 1)
    if not self:IsEnabled() and type(self.reason) == "string" then
        t:AddLine(self.reason, 1, 0.25, 0.25, true)
    end
    t:Show()
end

local function makeRoll()
    local r = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    r:SetFrameStrata("DIALOG")
    r:SetClampedToScreen(true)
    r:EnableMouse(true)
    ns.UI.SetBackdrop(r, 0.95)
    ns.UI.Shadow(r, 3)

    local ib = CreateFrame("Button", nil, r)
    r.iconBtn = ib
    ib.border = ib:CreateTexture(nil, "BORDER")
    ib.border:SetPoint("TOPLEFT", -1, 1)
    ns.NoSnap(ib.border)
    ib.border:SetPoint("BOTTOMRIGHT", 1, -1)
    ib.icon = ib:CreateTexture(nil, "ARTWORK")
    ib.icon:SetAllPoints()
    ib.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    ib.count = ib:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    ib.count:SetPoint("BOTTOMRIGHT", -1, 1)
    ib:SetScript("OnEnter", function(self)
        if r.preview or not r.rollID then return end
        showTooltip(self, "SetLootRollItem", r.rollID)
    end)
    ib:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ib:SetScript("OnClick", function()
        if r.preview or not r.rollID then return end
        if IsModifiedClick and IsModifiedClick() then
            local ok, link = call(GetLootRollItemLink, r.rollID)
            if ok then modifiedLink(link) end
        end
    end)

    r.buttons = {}
    for _, def in ipairs(ROLLS) do
        local b = CreateFrame("Button", nil, r)
        b.def, b.owner = def, r
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetAllPoints()
        setIcon(b.tex, def.atlas, def.file)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.15)
        b:SetMotionScriptsWhileDisabled(true)
        b:SetScript("OnClick", onRollButton)
        b:SetScript("OnEnter", onRollButtonEnter)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r.buttons[def.key] = b
    end

    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)

    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:SetStatusBarTexture(ns.BAR_TEXTURE)
    r.bar:SetStatusBarColor(C.violet[1], C.violet[2], C.violet[3], 1)
    r.bar:SetMinMaxValues(0, 1)
    local bbg = r.bar:CreateTexture(nil, "BACKGROUND")
    bbg:SetAllPoints()
    bbg:SetColorTexture(0, 0, 0, 0.5)
    r.time = r.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.time:SetPoint("RIGHT", -2, 0)

    r.result = r:CreateFontString(nil, "OVERLAY")
    ns.UI.HeadFont(r.result, 16)
    r.result:Hide()

    -- choix du groupe, sous la ligne du jet (filet d or au-dessus)
    r.sep = r:CreateTexture(nil, "ARTWORK")
    r.sep:SetHeight(1)
    ns.NoSnap(r.sep)
    ns.UI.Gradient(r.sep, "HORIZONTAL", C.gold[1], C.gold[2], C.gold[3], 0.5, C.gold[1], C.gold[2], C.gold[3], 0)
    r.sep:Hide()
    r.who = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    setFont(r.who, 11)
    r.who:SetJustifyH("LEFT")
    r.who:SetJustifyV("TOP")
    r.who:SetWordWrap(true)
    pcall(r.who.SetSpacing, r.who, 2)
    r.who:Hide()
    return r
end

-- hauteur de la ligne du jet (le cadre grandit en dessous pour le groupe)
local function rowHeight()
    return db.rollIconSize + 8
end

local function styleRoll(r)
    local s = db.rollIconSize
    local bs = math.max(16, math.floor(s * 0.62))
    local mid = -rowHeight() / 2
    r:SetSize(db.rollWidth, rowHeight())
    r:SetScale(db.scale / 100)
    r.iconBtn:ClearAllPoints()
    r.iconBtn:SetPoint("TOPLEFT", 4, -4)
    r.iconBtn:SetSize(s, s)
    for _, b in pairs(r.buttons) do b:SetSize(bs, bs) end
    setFont(r.name, math.max(10, math.min(14, math.floor(s / 2.8))))
    r.result:ClearAllPoints()
    r.result:SetPoint("RIGHT", r, "TOPRIGHT", -10, mid)
    r.sep:ClearAllPoints()
    r.sep:SetPoint("TOPLEFT", r, "TOPLEFT", 4, -rowHeight())
    r.sep:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -rowHeight())
    r.who:ClearAllPoints()
    r.who:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -rowHeight() - 4)
    r.who:SetWidth(db.rollWidth - 12)
end

-- boutons visibles, de droite a gauche : Passer, Desenchanter, Cupidite
-- (ou Transmo), Besoin ; sans bouton (jet choisi), le resultat a droite
local function layoutButtons(r)
    local mid = -rowHeight() / 2
    local last
    for i = #ROLLS, 1, -1 do
        local b = r.buttons[ROLLS[i].key]
        b:ClearAllPoints()
        if b:IsShown() then
            if last then b:SetPoint("RIGHT", last, "LEFT", -3, 0) else b:SetPoint("RIGHT", r, "TOPRIGHT", -6, mid) end
            last = b
        end
    end
    if not last and r.result:IsShown() then last = r.result end
    r.name:ClearAllPoints()
    r.name:SetPoint("TOPLEFT", r.iconBtn, "TOPRIGHT", 6, -1)
    if last then r.name:SetPoint("RIGHT", last, "LEFT", -6, 0) else r.name:SetPoint("RIGHT", r, "TOPRIGHT", -6, mid) end
    r.name:SetHeight(14)
    r.bar:ClearAllPoints()
    r.bar:SetPoint("BOTTOMLEFT", r.iconBtn, "BOTTOMRIGHT", 6, 1)
    if last then r.bar:SetPoint("RIGHT", last, "LEFT", -6, 0) else r.bar:SetPoint("RIGHT", r, "TOPRIGHT", -6, mid) end
    r.bar:SetHeight(math.max(6, math.floor(db.rollIconSize / 4)))
end

local function setButton(b, show, can, reason)
    b:SetShown(show)
    if not show then return end
    b:SetEnabled(can)
    pcall(b.tex.SetDesaturated, b.tex, not can)
    b.tex:SetAlpha(can and 1 or 0.5)
    b.reason = nil
    if not can and num(reason) then
        local text = _G["LOOT_ROLL_INELIGIBLE_REASON" .. reason]
        if type(text) == "string" then b.reason = text end
    end
end

-- infos du jet (vrai si l objet est connu)
local function fillRoll(r)
    local tex, name, count, quality, canNeed, canGreed, canDE, rNeed, rGreed, rDE, canTransmog
    if r.preview then
        tex, name, count, quality = "Interface\\Icons\\INV_Sword_04", L.LT_PREVIEW_ITEM, 1, 3
        canNeed, canGreed, canDE, canTransmog = true, true, false, false
    else
        local ok, a1, a2, a3, a4, _, a6, a7, a8, a9, a10, a11, _, a13 = pcall(GetLootRollItemInfo, r.rollID)
        if not ok or not present(a2) then return false end
        tex, name, count, quality = a1, a2, a3, a4
        canNeed, canGreed, canDE = flag(a6, true), flag(a7, true), flag(a8, false)
        rNeed, rGreed, rDE = a9, a10, a11
        canTransmog = flag(a13, false)
    end
    local ib = r.iconBtn
    if not pcall(ib.icon.SetTexture, ib.icon, tex) then ib.icon:SetTexture(nil) end
    local cr, cg, cb = qualityColor(quality)
    ib.border:SetColorTexture(cr, cg, cb, 1)
    if not pcall(r.name.SetText, r.name, name) then r.name:SetText("?") end
    r.name:SetTextColor(cr, cg, cb)
    local c = num(count)
    ib.count:SetText(c and c > 1 and c or "")
    setButton(r.buttons.need, true, canNeed, rNeed)
    setButton(r.buttons.greed, not canTransmog, canGreed, rGreed)
    setButton(r.buttons.transmog, canTransmog, true)
    setButton(r.buttons.de, canDE, true, rDE)
    setButton(r.buttons.pass, true, true)
    if r.watch or r.done then
        -- jet deja choisi : plus de boutons, le resultat reste
        for _, b in pairs(r.buttons) do b:Hide() end
    else
        r.result:Hide()
    end
    layoutButtons(r)
    return true
end

layoutRolls = function()
    if not rollHolder then return end
    local y = 0
    for _, r in ipairs(active) do
        r:ClearAllPoints()
        -- (decalage divise par l echelle du jet : il compte dans son repere)
        r:SetPoint("TOP", rollHolder, "TOP", 0, -y / (db.scale / 100))
        y = y + ((num(r:GetHeight()) or rowHeight()) + 4) * db.scale / 100
    end
end

---------------------------------------------------------------------------
-- Choix du groupe (voir l en-tete : historique du jeu, sinon le chat)
---------------------------------------------------------------------------

-- etat de l historique -> cle de ROLLS ; "wait" = pas encore choisi
local HIST_STATE = { [0] = "need", [1] = "need", [2] = "transmog", [3] = "greed", [4] = "wait", [5] = "pass" }
local SHOW_ORDER = { "need", "transmog", "greed", "de", "pass" }
local ICON_ATLAS = { need = "lootroll-icon-need", greed = "lootroll-icon-greed", transmog = "lootroll-icon-transmog",
                     pass = "lootroll-icon-pass", de = "lootroll-icon-disenchant" }
local MAX_NAMES = 10        -- noms par ligne, puis "+N" (raid)
local DONE_DELAY = 6        -- gagnant affiche, en secondes
local WATCH_EMPTY = 3       -- jet choisi sans rien a montrer : retire apres

local Names = ns.Names
local atlasOK = {}

local function str(v)
    if issecret(v) or type(v) ~= "string" then return nil end
    return v
end

-- icone d un choix dans le texte (atlas du client, sinon image classique)
local function iconMarkup(state, size)
    local atlas = ICON_ATLAS[state]
    if atlas and atlasOK[atlas] == nil then
        local ok, info = call(C_Texture and C_Texture.GetAtlasInfo, atlas)
        atlasOK[atlas] = (ok and info) and true or false
    end
    if atlas and atlasOK[atlas] then return string.format("|A:%s:%d:%d|a", atlas, size, size) end
    for _, def in ipairs(ROLLS) do
        if def.key == state then return string.format("|T%s:%d:%d|t", def.file, size, size) end
    end
    return ""
end

local function itemIDOf(link)
    link = str(link)
    return link and tonumber(link:match("item:(%d+)"))
end

local function rollLink(r)
    if not r.link and r.rollID then
        local ok, l = call(GetLootRollItemLink, r.rollID)
        if ok then r.link = str(l) end
    end
    return r.link
end

local function sameItem(r, link)
    local a, b = itemIDOf(rollLink(r)), itemIDOf(link)
    return a ~= nil and a == b
end

local function me()
    return (Names and Names.Me and Names.Me()) or "?"
end

-- affichage : prenom seul (noms regionaux "Prenom Nom")
local function shortName(n)
    if Names and Names.Short then return Names.Short(n) end
    return n
end

-- nom lu dans un message du chat : sans couleur ni lien, "Vous" = soi
local function cleanName(raw)
    local n = str(raw)
    if not n then return nil end
    n = n:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
    local inner = n:match("|H.-|h%[?(.-)%]?|h")
    if inner then n = inner end
    n = n:match("^%s*(.-)%s*$")
    if n == "" then return nil end
    if type(YOU) == "string" and n == YOU then return me() end
    return (Names and Names.Sender and Names.Sender(n)) or n
end

-- classe d un membre du groupe d apres son nom (messages du chat)
local function groupClass(name)
    local short = shortName(name)
    local raid = IsInRaid and IsInRaid()
    for i = 0, raid and 40 or 4 do
        local u = i == 0 and "player" or (raid and "raid" or "party") .. i
        local n = Names and Names.Unit and Names.Unit(u)
        if n and (n == name or shortName(n) == short) then
            local ok, _, cls = pcall(UnitClass, u)
            return ok and str(cls) or nil
        end
    end
end

local function previewGroup()
    local _, cls = UnitClass("player")
    local function p(i, class, state, roll)
        local n = string.format(L.LT_PREVIEW_PLAYER, i)
        return { name = n, display = n, class = class, state = state, roll = roll }
    end
    return { { name = me(), class = str(cls), state = "need", roll = 87, self = true },
             p(2, "WARRIOR", "need", 42), p(3, "MAGE", "greed"), p(4, "PRIEST", "pass"), p(5, "ROGUE", "wait") }
end

-- membres du jet { name, class, state, roll, winner, offspec, self } et
-- resultat ({ allPassed } ou { name, class, roll }, nil tant qu il dure)
local function collect(r)
    if r.preview then return previewGroup(), nil end
    local info, list, res = r.hist, nil, nil
    local infos = info and not issecret(info.rollInfos) and type(info.rollInfos) == "table" and info.rollInfos
    if infos and #infos > 0 then
        list = {}
        for _, ri in ipairs(infos) do
            local name, st = type(ri) == "table" and str(ri.playerName), type(ri) == "table" and num(ri.state)
            if name and st then
                list[#list + 1] = { name = name, class = str(ri.playerClass), state = HIST_STATE[st] or "wait",
                    offspec = st == 1, roll = num(ri.roll), winner = flag(ri.isWinner, false), self = flag(ri.isSelf, false) }
            end
        end
    end
    if info then
        local w = info.winner
        if flag(info.allPassed, false) then
            res = { allPassed = true }
        elseif not issecret(w) and type(w) == "table" then
            res = { name = str(w.playerName), class = str(w.playerClass), roll = num(w.roll) }
        end
    end
    return list or (r.chat and r.chat.list) or {}, res or r.chatResult
end

local function nameMarkup(e)
    local s = ((e.class and ns.ClassHex) and ns.ClassHex(e.class) or "|cffffffff") .. (e.display or shortName(e.name)) .. "|r"
    if e.offspec then s = s .. " |cff808080(" .. L.LT_OFFSPEC .. ")|r" end
    if e.roll then s = s .. (e.winner and " |cffffd100(" or " |cffb0b0b0(") .. e.roll .. ")|r" end
    return s
end

local function whoText(r)
    local list = collect(r)
    if #list == 0 then return "" end
    local lines = {}
    local function line(prefix, items)
        if #items == 0 then return end
        local shown = {}
        for i = 1, math.min(#items, MAX_NAMES) do shown[i] = items[i] end
        local s = prefix .. " " .. table.concat(shown, ", ")
        if #items > MAX_NAMES then s = s .. " |cff9a9a9a+" .. (#items - MAX_NAMES) .. "|r" end
        lines[#lines + 1] = s
    end
    for _, st in ipairs(SHOW_ORDER) do
        local items = {}
        for _, e in ipairs(list) do if e.state == st then items[#items + 1] = nameMarkup(e) end end
        line(iconMarkup(st, 14), items)
    end
    local waiting = {}
    for _, e in ipairs(list) do if e.state == "wait" then waiting[#waiting + 1] = nameMarkup(e) end end
    line("|cff9a9a9a" .. gameText("LOOT_HISTORY_WAITING_ON", L.LT_WAITING) .. "|r", waiting)
    return table.concat(lines, "\n")
end

-- son propre choix (icone + jet), a droite une fois les boutons partis
local function mineText(r)
    local state, roll = r.mine, r.myRoll
    for _, e in ipairs((collect(r))) do
        if e.self or e.name == me() then
            if e.state and e.state ~= "wait" then state = e.state end
            roll = e.roll or roll
            break
        end
    end
    if not state then return "" end
    return iconMarkup(state, 18) .. (roll and (" " .. roll) or "")
end

local function resultText(res)
    if res.allPassed then
        return "|cff9a9a9a" .. gameText("LOOT_HISTORY_ALL_PASSED", L.LT_ALL_PASSED) .. "|r"
    end
    if not res.name then return "" end
    local s = ((res.class and ns.ClassHex) and ns.ClassHex(res.class) or "|cffffffff") .. shortName(res.name) .. "|r"
    if res.roll then s = s .. " |cffffd100" .. res.roll .. "|r" end
    return s
end

-- liste du groupe, choix ou gagnant a droite, hauteur du cadre
local function refreshWho(r)
    local h = rowHeight()
    local text = db.others and whoText(r) or ""
    if text ~= "" then
        r.who:SetWidth(db.rollWidth - 12)
        r.who:SetText(text)
        r.who:Show()
        r.sep:Show()
        h = h + 4 + math.ceil(num(r.who:GetStringHeight()) or 12) + 6
    else
        r.who:SetText("")
        r.who:Hide()
        r.sep:Hide()
    end
    if r.done then
        local _, res = collect(r)
        ns.UI.HeadFont(r.result, 13)
        r.result:SetTextColor(1, 1, 1)
        r.result:SetText(res and resultText(res) or "")
        r.result:Show()
    elseif r.watch then
        ns.UI.HeadFont(r.result, 15)
        if r.myWin == nil then
            r.result:SetTextColor(1, 1, 1)
        elseif r.myWin then
            r.result:SetTextColor(0.25, 1, 0.25)
        else
            r.result:SetTextColor(1, 0.25, 0.25)
        end
        r.result:SetText(mineText(r))
        r.result:Show()
    end
    if math.abs((num(r:GetHeight()) or 0) - h) > 0.5 then
        r:SetHeight(h)
        layoutRolls()
    end
end

local function isDone(r)
    local _, res = collect(r)
    return res ~= nil
end

-- gagnant connu : affiche quelques secondes puis retire
local function finish(r)
    if r.done or r.preview then return end
    r.done = true
    for _, b in pairs(r.buttons) do b:Hide() end
    r.bar:SetValue(0)
    r.time:SetText("")
    refreshWho(r)
    layoutButtons(r)
    local token = {}
    r.token = token
    C_Timer.After(DONE_DELAY, function() if r.token == token then releaseRoll(r) end end)
end

-- jet choisi (CANCEL_LOOT_ROLL, resultat Besoin) : on regarde les autres
local function startWatch(r)
    if r.watch or r.done then return end
    r.watch = true
    r.watchSince = GetTime()
    for _, b in pairs(r.buttons) do b:Hide() end
    refreshWho(r)
    layoutButtons(r)
    if isDone(r) then finish(r) end
end

local function changed(r)
    refreshWho(r)
    if r.watch and not r.done and isDone(r) then finish(r) end
end

-- historique du jeu ------------------------------------------------------

local function dropOpen(info)
    local w = info.winner
    if issecret(w) then return true end
    return w == nil and not flag(info.allPassed, false)
end

local function onDrop(enc, key, info)
    enc, key = num(enc), num(key)
    if not enc or not key then return end
    local k = enc .. ":" .. key
    if doneDrops[k] then return end
    if type(info) ~= "table" then
        local ok, v = call(C_LootHistory and C_LootHistory.GetSortedInfoForDrop, enc, key)
        if not ok or type(v) ~= "table" then return end
        info = v
    end
    local r = mapped[k]
    if not r then
        -- nouveau tirage : le premier jet en cours sur le meme objet
        if not dropOpen(info) then return end
        for _, o in ipairs(active) do
            if not o.preview and not o.enc and not o.done and sameItem(o, info.itemHyperlink) then r = o break end
        end
        if not r then return end
        r.enc, r.key = enc, key
        mapped[k] = r
    end
    r.hist = info
    changed(r)
end

local function scanEncounter(enc)
    local ok, drops = call(C_LootHistory and C_LootHistory.GetSortedDropsForEncounter, enc)
    if not ok or type(drops) ~= "table" then return end
    for _, d in ipairs(drops) do
        if type(d) == "table" then onDrop(enc, d.lootListKey, d) end
    end
end

-- jets pas encore relies (arrivee, rechargement) : tout l historique
local function scanHistory()
    local need = false
    for _, r in ipairs(active) do
        if not r.preview and not r.enc then need = true break end
    end
    if not need then return end
    local ok, list = call(C_LootHistory and C_LootHistory.GetAllEncounterInfos)
    if not ok or type(list) ~= "table" then return end
    for _, e in ipairs(list) do
        if type(e) == "table" and num(e.encounterID) then scanEncounter(e.encounterID) end
    end
end

-- messages du chat (secours) ---------------------------------------------

-- les siens d abord ; gains detailles avant le gain simple ; jet avec
-- bonus de role avant le jet simple (le simple avalerait la fin)
local CHAT_FORMATS = {
    { "LOOT_ROLL_NEED_SELF", "need", self = true }, { "LOOT_ROLL_GREED_SELF", "greed", self = true },
    { "LOOT_ROLL_DISENCHANT_SELF", "de", self = true }, { "LOOT_ROLL_TRANSMOG_SELF", "transmog", self = true },
    { "LOOT_ROLL_PASSED_SELF_AUTO", "pass", self = true }, { "LOOT_ROLL_PASSED_SELF", "pass", self = true },
    { "LOOT_ROLL_LOST_ROLL", nil, self = true, rolled = true },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_NEED", "need", self = true, won = true },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_NEED_OFF_SPEC", "need", self = true, won = true, offspec = true },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_GREED", "greed", self = true, won = true },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_DE", "de", self = true, won = true },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_TRANSMOG", "transmog", self = true, won = true },
    { "LOOT_ROLL_YOU_WON", nil, self = true, won = true },
    { "LOOT_ROLL_WON_NO_SPAM_NEED", "need", won = true },
    { "LOOT_ROLL_WON_NO_SPAM_NEED_OFF_SPEC", "need", won = true, offspec = true },
    { "LOOT_ROLL_WON_NO_SPAM_GREED", "greed", won = true },
    { "LOOT_ROLL_WON_NO_SPAM_DE", "de", won = true },
    { "LOOT_ROLL_WON_NO_SPAM_TRANSMOGRIFICATION", "transmog", won = true },
    { "LOOT_ROLL_WON", nil, won = true },
    { "LOOT_ROLL_ALL_PASSED", nil, allPassed = true },
    { "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", "need", rolled = true },
    { "LOOT_ROLL_ROLLED_NEED", "need", rolled = true }, { "LOOT_ROLL_ROLLED_GREED", "greed", rolled = true },
    { "LOOT_ROLL_ROLLED_DE", "de", rolled = true }, { "LOOT_ROLL_ROLLED_TRANSMOG", "transmog", rolled = true },
    { "LOOT_ROLL_NEED", "need" }, { "LOOT_ROLL_GREED", "greed" }, { "LOOT_ROLL_DISENCHANT", "de" },
    { "LOOT_ROLL_TRANSMOG", "transmog" }, { "LOOT_ROLL_PASSED_AUTO", "pass" },
    { "LOOT_ROLL_PASSED_AUTO_FEMALE", "pass" }, { "LOOT_ROLL_PASSED", "pass" },
}

-- lien "[Butin]" du debut de ces messages (numero de rencontre)
local HISTORY_PREFIX = "^|HlootHistory:[^|]*|h.-|h[%s:]*"
local chatPatterns

-- texte du jeu -> motif Lua + nature des captures ("s" / "d") ; les
-- captures sont reconnues a leur contenu (lien d objet, nombre, nom),
-- l ordre des arguments peut donc changer d une langue a l autre
local function chatPattern(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    fmt = fmt:gsub(HISTORY_PREFIX, ""):gsub("%%%d%$", "%%")
    local types = {}
    for t in fmt:gmatch("%%([sd])") do types[#types + 1] = t end
    if #types == 0 then return nil end
    local p = fmt:gsub("([%(%)%.%[%]%^%$%*%+%-%?])", "%%%1")
    p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    p = "^" .. p .. "$"
    if p == "^(.+)$" then return nil end
    return p, types
end

local function buildChatPatterns()
    chatPatterns = {}
    for _, f in ipairs(CHAT_FORMATS) do
        local p, types = chatPattern(_G[f[1]])
        if p then chatPatterns[#chatPatterns + 1] = { p = p, types = types, f = f } end
    end
end

local function parseChat(msg)
    msg = str(msg)
    if not msg or not chatPatterns then return end
    local body = msg:gsub(HISTORY_PREFIX, "")
    for _, cp in ipairs(chatPatterns) do
        local caps = { body:match(cp.p) }
        if caps[1] then
            local link, name, roll
            for i, c in ipairs(caps) do
                if cp.types[i] == "d" then
                    roll = tonumber(c)
                elseif not link and c:find("|Hitem:", 1, true) then
                    link = c
                else
                    name = c
                end
            end
            return cp.f, link, name, roll
        end
    end
end

local function chatEntry(r, who)
    local c = r.chat
    local e = c.by[who]
    if not e then
        e = { name = who, class = groupClass(who), self = who == me() }
        c.by[who] = e
        c.list[#c.list + 1] = e
    end
    return e
end

local function onLootChat(msg)
    local f, link, name, roll = parseChat(msg)
    if not f or not link then return end
    local id = itemIDOf(link)
    if not id then return end
    local who = f.self and me() or cleanName(name)
    -- quel jet : meme objet ; le premier ou ce joueur n a pas encore ce
    -- qu annonce le message (deux objets identiques en meme temps)
    local target, first
    for _, r in ipairs(active) do
        if not r.preview and not r.done and r.chat and itemIDOf(rollLink(r)) == id then
            first = first or r
            local e = who and r.chat.by[who]
            if f.won or f.allPassed then target = r break end
            if f.rolled then
                if e and not e.roll then target = r break end
            elseif not e then
                target = r break
            end
        end
    end
    target = target or first
    if not target then return end
    if f.allPassed then
        target.chatResult = { allPassed = true }
    elseif who then
        local e = chatEntry(target, who)
        if f[2] then e.state = f[2] end
        if f.offspec then e.offspec = true end
        if roll then e.roll = roll end
        if f.won then
            e.winner = true
            target.chatResult = { name = who, class = e.class, roll = e.roll }
        end
    else
        return
    end
    changed(target)
end

local function addRoll(rollID, rollTime, preview)
    if not db or not rollHolder then return end
    if not preview then
        if not db.rolls or not readable(rollID) or findRoll(rollID) then return end
    end
    local r = table.remove(pool) or makeRoll()
    r.rollID, r.preview = rollID, preview
    r.chat = { list = {}, by = {} }
    styleRoll(r)
    if not fillRoll(r) then
        r.rollID, r.preview = nil, nil
        table.insert(pool, r)
        return
    end
    local total = num(rollTime)
    if (not total or total <= 0) and not preview and C_Loot and C_Loot.GetLootRollDuration then
        local ok, d = pcall(C_Loot.GetLootRollDuration, rollID)
        if ok then total = num(d) end
    end
    if not total or total <= 0 then total = 60000 end
    r.total = total
    r.started = GetTime()
    r.bar:SetMinMaxValues(0, total)
    r.bar:SetValue(total)
    r:Show()
    table.insert(active, r)
    rollLink(r)
    if db.others and not preview then scanHistory() end
    refreshWho(r)
    layoutRolls()
end

local function clearRolls()
    for i = #active, 1, -1 do releaseRoll(active[i]) end
end

-- jets deja en cours (connexion, rechargement, activation)
local function rehydrate()
    if not db or not db.rolls then return end
    local ok, list = call(GetActiveLootRollIDs)
    if not ok or type(list) ~= "table" then return end
    for _, id in ipairs(list) do addRoll(id) end
end

-- resultat d un jet Besoin (le jeu le montre 5 s avant de retirer le cadre)
local function showNeedResult(rollID, roll, isWinning)
    local r = findRoll(rollID)
    if not r then return end
    if db.others and num(roll) then
        -- son jet a droite, le cadre reste jusqu au gagnant
        r.mine = "need"
        r.myRoll = roll
        r.myWin = flag(isWinning, false)
        if r.watch then refreshWho(r) else startWatch(r) end
        return
    end
    for _, b in pairs(r.buttons) do b:Hide() end
    local win = flag(isWinning, false)
    if not pcall(r.result.SetFormattedText, r.result, "%s", roll) then r.result:SetText("") end
    if win then r.result:SetTextColor(0.25, 1, 0.25) else r.result:SetTextColor(1, 0.25, 0.25) end
    r.result:Show()
    local token = {}
    r.token = token
    C_Timer.After(5, function() if r.token == token then releaseRoll(r) end end)
end

local function updateRolls()
    for i = #active, 1, -1 do
        local r = active[i]
        local left
        if r.preview or r.watch then
            -- (jet choisi : le jeu ne donne plus le temps qui reste)
            left = r.total - (GetTime() - r.started) * 1000
            if r.preview and left <= 0 then releaseRoll(r) end
        elseif not r.done then
            local ok, v = call(GetLootRollTimeLeft, r.rollID)
            if ok then left = v end
        end
        if r.watch and not r.done and r:IsShown() and GetTime() - r.watchSince > WATCH_EMPTY
            and #(collect(r)) == 0 then
            releaseRoll(r)    -- rien a montrer sur ce jet
        end
        if r:IsShown() and not r.done then
            local l = num(left)
            if l then
                l = math.max(0, math.min(l, r.total))
                r.bar:SetValue(l)
                r.time:SetText(string.format("%d", math.ceil(l / 1000)))
                local p = l / r.total
                r.bar:SetStatusBarColor(C.violet[1] * p + 1 * (1 - p), C.violet[2] * p + 0.3 * (1 - p), C.violet[3] * p + 0.2 * (1 - p), 1)
            elseif left ~= nil and not pcall(r.bar.SetValue, r.bar, left) then
                r.bar:SetValue(0)
            end
            -- filet de securite si CANCEL_LOOT_ROLL n arrive pas
            if not r.preview and GetTime() - r.started > r.total / 1000 + 10 then releaseRoll(r) end
        end
    end
end

local function buildRolls()
    rollHolder = CreateFrame("Frame", "CorpUILootRollAnchor", UIParent)
    rollHolder:SetSize(db.rollWidth, db.rollIconSize + 8)
    ns.ApplyPos(rollHolder, db.rollPos)
    rollHolder.mover = ns.UI.Mover(rollHolder, db.rollPos, L.LT_H_ROLLS, nil, "butin")
    local since = 0
    rollHolder:SetScript("OnUpdate", function(_, dt)
        since = since + dt
        if since < 0.1 then return end
        since = 0
        if #active > 0 then updateRolls() end
    end)
end

---------------------------------------------------------------------------
-- Application des reglages
---------------------------------------------------------------------------

local function hideBlizzard()
    if not db then return end
    local a = ns.HideBlizzard(LOOT_BLIZZ, db.enabled and db.hideBlizzard)
    local b = ns.HideBlizzard(ROLL_BLIZZ, db.rolls and db.hideBlizzard)
    pendingHide = not (a and b)
end

local function updateMovers()
    if not db or not lootHolder then return end
    local s = db.scale / 100
    lootHolder:SetSize(LOOT_W * s, (HEADER_H + FOOTER_H + 3 * (db.iconSize + 6)) * s)
    rollHolder:SetSize(db.rollWidth * s, (db.rollIconSize + 8) * s)
    lootHolder.mover:SetShown(ns.moversShown and db.enabled and db.position == "fixed")
    rollHolder.mover:SetShown(ns.moversShown and db.rolls)
end

local function apply()
    if not db then return end
    hideBlizzard()
    updateMovers()
    if not db.enabled and lootFrame:IsShown() and not lootPreview then lootFrame:Hide() end
    if lootFrame:IsShown() then
        placeLoot()
        refreshLoot()
    end
    if db.rolls then
        for i = #active, 1, -1 do
            local r = active[i]
            if not db.others and (r.watch or r.done) then
                releaseRoll(r)
            else
                styleRoll(r)
                fillRoll(r)
                refreshWho(r)
            end
        end
        layoutRolls()
        rehydrate()
    else
        clearRolls()
    end
end

local function preview()
    if not db then return end
    openLoot(previewItems())
    addRoll(nil, 20000, true)
end

---------------------------------------------------------------------------
-- Options
---------------------------------------------------------------------------

local win

local function buildOptions()
    win = ns.UI.Window("CorpUILootOptions", ns.TITLE .. " - " .. L.MOD_LOOT, nil, 440, 300)
    local form = ns.UI.Form(win, -34, function() apply() end)
    local function check(key, text)
        form:Check(text, function() return db[key] end, function(v) db[key] = v end)
    end
    check("enabled", L.LT_OPT_ENABLE)
    check("rolls", L.LT_OPT_ROLLS)
    check("others", L.LT_OPT_OTHERS)
    check("hideBlizzard", L.LT_OPT_BLIZZ)
    form:Header(L.LT_H_WINDOW)
    form:Columns(2)
    form:Number(L.LT_ICON_SIZE, function() return db.iconSize end, function(v) db.iconSize = v end, 16, 48)
    form:Number(L.LT_SCALE, function() return db.scale end, function(v) db.scale = v end, 50, 200, 5)
    form:Cycle(L.LT_POSITION, { "cursor", "fixed" }, { cursor = L.LT_POS_CURSOR, fixed = L.LT_POS_FIXED },
        function() return db.position end, function(v) db.position = v end)
    form:EndColumns()
    form:Header(L.LT_H_ROLLS)
    form:Columns(2)
    form:Number(L.LT_ROLL_ICON, function() return db.rollIconSize end, function(v) db.rollIconSize = v end, 20, 64)
    form:Number(L.LT_ROLL_WIDTH, function() return db.rollWidth end, function(v) db.rollWidth = v end, 200, 500, 10)
    form:EndColumns()
    form:Gap(4)
    local prev = ns.UI.Button(win, L.LT_PREVIEW, 150, preview)
    prev:SetPoint("TOPLEFT", win, "TOPLEFT", 8, form.y)
    form:Gap(30)
    local hint = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", win, "TOPLEFT", 8, form.y - 4)
    hint:SetWidth(420)
    hint:SetJustifyH("LEFT")
    hint:SetText(L.LT_HINT)
    win:SetHeight(math.floor(80 - form.y))
    win:HookScript("OnShow", function() form:Refresh() end)
end

local function toggle()
    if not win then buildOptions() end
    ns.ShowPanel(win)
end

---------------------------------------------------------------------------
-- Evenements
---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, ...)
    if ns.ModuleOff("butin", ev) then return end
    if event == "PLAYER_LOGIN" then
        local root = ns.InitRoot()
        root.loot = root.loot or {}
        db = root.loot
        for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
        if type(db.pos) ~= "table" then db.pos = { point = "LEFT", x = 260, y = 120 } end
        if type(db.rollPos) ~= "table" then db.rollPos = { point = "TOP", x = 0, y = -200 } end
        if db.position ~= "fixed" then db.position = "cursor" end
        buildChatPatterns()
        buildLoot()
        buildRolls()
        apply()
        return
    end
    if not db then return end
    if event == "LOOT_OPENED" then
        openLoot(nil)
    elseif event == "LOOT_SLOT_CLEARED" then
        local slot = ...
        if num(slot) and not lootPreview then
            cleared[slot] = true
            ML.OnCleared(slot)
            if lootFrame:IsShown() then refreshLoot() end
        end
    elseif event == "LOOT_SLOT_CHANGED" then
        if lootFrame:IsShown() and not lootPreview then refreshLoot() end
    elseif event == "LOOT_CLOSED" then
        if not lootPreview then
            lootFrame:Hide()
            ML.Hide()
        end
    elseif event == "OPEN_MASTER_LOOT_LIST" then
        if ML.OnOpenList() and C_Timer then C_Timer.After(0, ML.CloseBlizzardMenu) end
    elseif event == "UPDATE_MASTER_LOOT_LIST" then
        ML.Refresh()
    elseif event == "START_LOOT_ROLL" then
        local rollID, rollTime = ...
        addRoll(rollID, rollTime)
    elseif event == "CANCEL_LOOT_ROLL" then
        local r = findRoll((...))
        if r and db.others then
            -- jet choisi : on reste pour voir les autres et le gagnant
            startWatch(r)
        elseif r and not r.token then
            -- un jet Besoin garde son resultat affiche quelques secondes
            releaseRoll(r)
        end
    elseif event == "CANCEL_ALL_LOOT_ROLLS" then
        clearRolls()
    elseif event == "MAIN_SPEC_NEED_ROLL" then
        showNeedResult(...)
    elseif event == "CHAT_MSG_LOOT" then
        if db.others and #active > 0 then onLootChat((...)) end
    elseif event == "LOOT_HISTORY_UPDATE_DROP" then
        if db.others and #active > 0 then onDrop(...) end
    elseif event == "LOOT_HISTORY_UPDATE_ENCOUNTER" then
        local enc = num((...))
        if db.others and enc and #active > 0 then scanEncounter(enc) end
    elseif event == "LOOT_HISTORY_CLEAR_HISTORY" then
        for _, r in ipairs(active) do r.enc, r.key, r.hist = nil, nil, nil end
        wipe(mapped)
        wipe(doneDrops)
    elseif event == "PLAYER_ENTERING_WORLD" then
        rehydrate()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingHide then hideBlizzard() end
    end
end)
for _, e in ipairs({ "PLAYER_LOGIN", "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_SLOT_CHANGED", "LOOT_CLOSED",
                     "OPEN_MASTER_LOOT_LIST", "UPDATE_MASTER_LOOT_LIST", "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "CANCEL_ALL_LOOT_ROLLS", "MAIN_SPEC_NEED_ROLL",
                     "CHAT_MSG_LOOT", "LOOT_HISTORY_UPDATE_DROP", "LOOT_HISTORY_UPDATE_ENCOUNTER",
                     "LOOT_HISTORY_CLEAR_HISTORY", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }) do
    pcall(ev.RegisterEvent, ev, e)
end

ns.Listen(function() if db and lootHolder then updateMovers() end end)

ns.RegisterModule({
    command = "butin",
    panelName = "CorpUILootOptions",
    icon = "Interface\\Icons\\INV_Misc_Bag_10",
    title = function() return L.MOD_LOOT end,
    desc = function() return L.LT_DESC end,
    Slash = function(input)
        local cmd = strlower(strtrim(input or ""))
        if cmd == "test" or cmd == "apercu" then preview() return end
        toggle()
    end,
    Open = toggle,
})
