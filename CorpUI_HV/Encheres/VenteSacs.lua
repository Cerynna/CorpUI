--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : « Tes sacs », la liste des objets a vendre du
    compagnon « Vente » (Vente.lua), facon Auctionator (choisir l objet
    dans la liste) et listes de TSM (enchainer les ventes d un groupe)

    Quand Blizzard est sur Vendre, sous le conseil de prix (ou seule si rien
    n est pose) : les objets des sacs que l HV accepte (lecture
    C_AuctionHouse.IsSellItemValid sans message d erreur ; repli : pas lie),
    regroupes par objet (piles additionnees), sans les objets verrouilles
    (ns.ItemLocked) ni ceux ecartes par le joueur. Colonnes triables :
    objet (couleur de qualite), quantite, prix conseille a l unite
    (AH.SellPlan sans la concurrence en direct : base de prix du dernier
    scan) et valeur ; tri de depart par valeur, garde dans
    CorpUIDB.auction.sell.bags (sortCol / sortDesc). Filtre : liste
    deroulante « Tous » ou un groupe de reglages de vente
    (Vente.lua : groupe choisi ou groupe de la categorie) : vendre un
    groupe, comme une liste de TSM.

    Gestes sur une ligne :
      clic (gauche ou droit) : l objet dans la case de vente de Blizzard
                    (premiere pile libre) ; leur fenetre remplit d elle-meme
                    leur prix le plus bas, le conseil CorpUI s affiche au-
                    dessus ;
      Alt-clic    : ne plus le proposer (CorpUIDB.auction.sell.bags.ignore,
                    pour tout le compte) ; lien « Ignores (n) » : la liste des
                    objets ignores, un clic les remet ;
      Ctrl-clic   : ses reglages de vente (page « Reglages de vente »).
    Bouton « Suivant › » : l objet suivant de la liste (ordre affiche,
    filtre applique) dans la case de vente, sans vendre celui-ci. Case de
    vente videe apres une vente et objet encore dans les sacs : Suivant
    remet le meme (exemplaires suivants) ; objet encore pose : le suivant
    de la liste.
    Bouton « Vendre » (a gauche de Suivant) : un seul clic cree la vente de
    l objet pose PAR LE BOUTON « Mettre en vente » DE BLIZZARD (leur prix,
    leur quantite, leur duree), puis pose aussitot le suivant. Le suivant :
    le meme objet s il en reste une autre pile (onglet des objets ; une
    marchandise part en une seule vente), sinon la ligne d apres (jamais la
    meme marchandise) ; objet pose hors de la liste : la premiere ligne d un
    autre objet ; au bout de la liste, la vente part et rien n est pose.
    Refus avant tout clic, avec un message : rien de pose ; leur bouton
    grise (prix, quantite, depot) ; leur bouton marque contre les clics
    scriptes (HasAccessConstraints, HasAnyForbiddenAspects : /click et
    l action "click" le sauteraient sans rien dire) ; prix tape sous le
    plancher CorpUI (AH.SellPlan, AH.SellTyped) : leur bouton reste la pour
    vendre quand meme. Cas limite : quand Blizzard demande de confirmer
    (prix loin du marche), la vente attend leur fenetre et le suivant est
    deja pose ; en acceptant, leur code vend l ancien objet puis peut vider
    la case : « Suivant › » le remet.
    La liste se relit apres un changement des sacs (BAG_UPDATE_DELAYED) ou
    une vente creee, au plus deux fois par seconde.

    Pose et vente : jamais par l addon (ce client reserve la mise en vente
    au code de Blizzard ; un objet pose par l addon marquerait la vente, et
    la fonction des sacs du jeu lui est refusee a l HV). Comme les sacs
    CorpUI (CorpUI_Sacs, clic droit a l HV, vu en jeu le 09/10) : un bouton
    securise (SecureActionButtonTemplate) a l action "click" clique, bouton
    droit, le bouton du sac de Blizzard
    (ContainerFrameUtil_GetItemButtonAndContainer : leurs sacs sont ouverts
    par le jeu a l HV) ; leur propre code pose l objet. Clic gauche aussi :
    attributs unit = "player" et helpbutton1 = "RightButton" (SecureTemplates :
    un clic sur une unite amie prend le bouton d aide) -> type2 et
    clickbutton2, clic droit transmis. Attributs poses au PreClick (hors
    combat seulement, cle sans modificateur : Alt / Ctrl / Maj ne declenchent
    rien de securise), effaces au PostClick.
    « Vendre » : bouton securise a l action "macro", texte constant (K.MACRO)
        /click CorpUIVenteRelaisVente
        /click CorpUIVenteRelaisSuivant RightButton
    vers deux relais securises nommes (1x1, transparents) : le premier a
    l action "click" sur le bouton « Mettre en vente » de leur onglet, le
    second celle de Suivant (bouton du sac, clic droit). Le meme clic
    materiel passe donc par leur bouton, puis par leur sac. type1 de
    « Vendre » et attributs des relais : poses au PreClick (hors combat,
    toutes les gardes passees), effaces au PostClick et a l entree en combat.

    Cadres securises HORS du compagnon : un parent devient protege par ses
    enfants proteges, or le compagnon se cache et se replace seul (Panneau.lua,
    meme en combat). Porteur enfant de UIParent, cache en combat par un
    pilote d etat securise ([combat] hide; show) ; dedans :
      - l attrapeur, pose sur la ligne survolee (coordonnees ecran, hors
        combat), invisible sauf sa surbrillance ; infobulle de la ligne ;
        molette transmise au tableau ;
      - « Vendre » et « Suivant › », poses sur leur place dans le compagnon
        (deux boutons a nous dessous, meme aspect : en combat ils disent
        pourquoi rien ne part) ;
      - les deux relais de « Vendre » (toujours montres avec le porteur).
    Strate, niveau et echelle : ceux du compagnon (lus, hors combat). Les
    boutons sont caches avec le compagnon (rappel hide de Vente.lua), a la
    sortie d un combat si le compagnon n est plus la, et quand la liste
    passe aux objets ignores.

    API (ns.AH) : AH.SellBagsBuild(page) -> cadre de la liste (Vente.lua le
    place) ; AH.SellBagsRefresh(idPose) (rafraichissement du compagnon,
    0,25 s) ; AH.SellBagsShow() ; AH.SellBagsHide() ; AH.SellBagsDirty()
    (reglages de vente changes : prix a refaire).
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local AH = ns.AH

local num, str = AH.num, AH.str
local issecret = issecretvalue or function() return false end

local K = {
    TITLE_H = 22,         -- en-tete : titre et liste des groupes
    NEXT_H = 22,          -- pied : prochain objet, ecartes, Suivant
    NEXT_W = 92,
    POST_W = 80,          -- « Vendre », a gauche de Suivant
    GAP = 4,
    ROW_H = 20,           -- lignes serrees : le compagnon fait 340 px
    SELECT_W = 136,
    RESCAN = 0.5,         -- releve des sacs : deux fois par seconde au plus
    SAY_GAP = 2,          -- meme message dans le chat : pas avant 2 s
    LEVEL_UP = 40,        -- porteur : niveau du compagnon + 40
}
K.GRAY = (AH.TINT and AH.TINT.gray) or { 0.62, 0.60, 0.66 }
-- « Vendre » : leur bouton par le premier relais, puis le suivant par le second
K.RELAY_POST, K.RELAY_NEXT = "CorpUIVenteRelaisVente", "CorpUIVenteRelaisSuivant"
K.MACRO = "/click " .. K.RELAY_POST .. "\n/click " .. K.RELAY_NEXT .. " RightButton"

-- etat : all (entrees des sacs), by[id], rows (liste affichee), view
-- ("bags" | "ignored"), lastId / lastIdx (dernier objet pose par la liste)
local S = { all = {}, by = {}, rows = {}, dirty = true, at = -1e9, view = "bags", said = {} }
local B = {}      -- nos cadres (dans le compagnon)
local Z = {}      -- cadres securises (porteur, attrapeur, Suivant, Vendre et ses relais)

local function hideTip() if ns.HideTooltip then ns.HideTooltip() end end

local function setColor(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

-- message dans le chat, pas deux fois le meme en 2 s
local function say(msg)
    if type(msg) ~= "string" then return end
    local now = GetTime()
    if S.said[msg] and now - S.said[msg] < K.SAY_GAP then return end
    S.said[msg] = now
    ns.Say(msg)
end

---------------------------------------------------------------------------
-- Donnees : CorpUIDB.auction.sell.bags { ignore = { [id] = true },
-- group = "all" | id de groupe, sortCol, sortDesc }
---------------------------------------------------------------------------

local function bagsDB()
    local s = AH.SellDB and AH.SellDB()
    if type(s) ~= "table" then return nil end
    if type(s.bags) ~= "table" then s.bags = {} end
    local b = s.bags
    if type(b.ignore) ~= "table" then b.ignore = {} end
    if b.group == nil then b.group = "all" end
    return b
end

-- groupe du filtre (un groupe supprime depuis : tous)
local function groupKey(db)
    local g = db and db.group or "all"
    if g ~= "all" and not (AH.SellGroup and AH.SellGroup(g)) then
        g = "all"
        if db then db.group = g end
    end
    return g
end

local function ignoredCount(db)
    local n = 0
    for _ in pairs(db and db.ignore or {}) do n = n + 1 end
    return n
end

---------------------------------------------------------------------------
-- Releve des sacs (lecture seulement)
---------------------------------------------------------------------------

local function slotInfo(bag, slot)
    local api = C_Container
    if not (api and api.GetContainerItemInfo) then return nil end
    local ok, info = pcall(api.GetContainerItemInfo, bag, slot)
    if ok and type(info) == "table" then return info end
end

local function locOf(bag, slot)
    local IL = ItemLocation
    if type(IL) ~= "table" or type(IL.CreateFromBagAndSlot) ~= "function" then return nil end
    local ok, loc = pcall(IL.CreateFromBagAndSlot, IL, bag, slot)
    if ok and type(loc) == "table" then return loc end
end

-- l HV accepte l objet de cette case (sans message d erreur du jeu)
local function sellable(bag, slot, info)
    local api = AH.api()
    local fn = api and api.IsSellItemValid
    local loc = type(fn) == "function" and locOf(bag, slot)
    if loc then
        local ok, v = pcall(fn, loc, false)
        if ok and not issecret(v) and type(v) == "boolean" then return v end
    end
    return info.isBound ~= true
end

local function scan()
    local all, by = {}, {}
    local bags = (ns.PlayerBags and ns.PlayerBags()) or { 0, 1, 2, 3, 4 }
    for _, bag in ipairs(bags) do
        local n = (ns.BagSlots and num(ns.BagSlots(bag))) or 0
        for slot = 1, n do
            local info = slotInfo(bag, slot)
            local id = info and num(info.itemID)
            if id and not ns.ItemLocked(id) and sellable(bag, slot, info) then
                local e = by[id]
                if not e then
                    e = { id = id, count = 0, stacks = {}, link = str(info.hyperlink) }
                    by[id] = e
                    all[#all + 1] = e
                end
                local c = num(info.stackCount) or 1
                e.count = e.count + c
                e.stacks[#e.stacks + 1] = { bag = bag, slot = slot, n = c }
            end
        end
    end
    return all, by
end

-- prix conseille a l unite (base du dernier scan), valeur, groupe, nom
local function price(e)
    local ok, p = pcall(AH.SellPlan, e.id, nil)
    p = ok and type(p) == "table" and p or nil
    e.unit = p and num(p.rec) or nil
    e.value = e.unit and e.unit * e.count or nil
    local g = AH.SellGroupOf and AH.SellGroupOf(e.id)
    e.gid = type(g) == "table" and g.id or nil
    e.gname = type(g) == "table" and g.name or nil
    e.name = AH.ItemLabel(e.id)
end

-- liste affichee : la vue des sacs (filtre de groupe, sans les ecartes) ou
-- celle des objets ecartes (aussi ceux qui ne sont plus dans les sacs)
local function viewRows()
    local db = bagsDB()
    local out = {}
    if not db then return out end
    if S.view == "ignored" then
        local ids = {}
        for id in pairs(db.ignore) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local e = S.by[id]
            if not e then
                e = { id = id, count = 0, stacks = {}, gone = true }
                price(e)
            end
            out[#out + 1] = e
        end
        return out
    end
    local g = groupKey(db)
    for _, e in ipairs(S.all) do
        if not db.ignore[e.id] and (g == "all" or e.gid == g) then out[#out + 1] = e end
    end
    return out
end

---------------------------------------------------------------------------
-- Pose dans la case de vente : bouton du sac de Blizzard, clique par
-- l action securisee "click"
---------------------------------------------------------------------------

local function blizzButton(bag, slot)
    local find = ContainerFrameUtil_GetItemButtonAndContainer
    if type(find) ~= "function" then return nil end
    local ok, b = pcall(find, bag, slot)
    if ok and type(b) == "table" and type(b.Click) == "function" then return b end
end

-- premiere pile de l objet qui n est pas deja posee (case verrouillee)
local function freeStack(e)
    for _, st in ipairs(e and e.stacks or {}) do
        local info = slotInfo(st.bag, st.slot)
        if info and num(info.itemID) == e.id and info.isLocked ~= true then return st end
    end
end

local function disarm(b)
    b:SetAttribute("type2", nil)
    b:SetAttribute("clickbutton2", nil)
end

-- attributs du clic (hors combat) ; b.cuiWhy : pourquoi rien ne part
local function arm(b, e)
    disarm(b)
    b.cuiPending, b.cuiWhy = nil, nil
    if not e then
        b.cuiWhy = "none"
        return
    end
    local st = freeStack(e)
    if not st then
        b.cuiWhy = "busy"
        return
    end
    local target = blizzButton(st.bag, st.slot)
    if not target then
        b.cuiWhy = "nobags"
        return
    end
    b:SetAttribute("type2", "click")
    b:SetAttribute("clickbutton2", target)
    b.cuiPending = e
end

local function indexOf(rows, id)
    for i, r in ipairs(rows) do
        if r.id == id then return i end
    end
end

-- objet suivant : apres celui qui est pose ; case videe apres une vente :
-- le meme s il en reste, sinon celui qui a pris sa place
local function nextEntry()
    local rows = B.table and B.table:GetRows() or {}
    if #rows == 0 then return nil end
    local i = S.cur and indexOf(rows, S.cur)
    if i then return rows[i + 1], i + 1 end
    if S.lastId and not S.cur then
        local j = indexOf(rows, S.lastId)
        if j then return rows[j], j end
        local k = S.lastIdx or 1
        return rows[k], k
    end
    return rows[1], 1
end

local function placed(e, idx)
    S.lastId = e.id
    S.lastIdx = idx or (B.table and indexOf(B.table:GetRows(), e.id)) or 1
    if B.table then B.table:Select(e.id) end
end

local function openCfg(id)
    if AH.SellOpenCfg then AH.SellOpenCfg(id) end
end

local show       -- (plus bas)

local function ignore(e)
    local db = bagsDB()
    if not (db and e) then return end
    db.ignore[e.id] = true
    say(string.format(L.SELLB_IGNORE_DONE, e.name or AH.ItemLabel(e.id)))
    show()
end

local function unignore(e)
    local db = bagsDB()
    if not (db and e) then return end
    db.ignore[e.id] = nil
    show()
end

---------------------------------------------------------------------------
-- Infobulle d une ligne : l objet, puis CorpUI et les gestes
---------------------------------------------------------------------------

local function rowTip(owner, e)
    if not (owner and e) then return end
    local t = ns.Tooltip(owner, "ANCHOR_RIGHT")
    local shown = e.link and pcall(t.SetHyperlink, t, e.link)
    if not shown and not pcall(t.SetItemByID, t, e.id) then t:AddLine(e.name or AH.ItemLabel(e.id)) end
    local g = K.GRAY
    t:AddLine(" ")
    if e.unit then
        t:AddLine(string.format(L.SELLB_TIP_UNIT, AH.Money(e.unit)), 1, 1, 1)
        if e.count > 0 then t:AddLine(string.format(L.SELLB_TIP_VALUE, AH.Money(e.value), e.count), 1, 1, 1) end
    else
        t:AddLine(L.SELLB_NOPRICE, g[1], g[2], g[3], true)
    end
    if e.gname then t:AddLine(string.format(L.SELLB_TIP_GROUP, e.gname), g[1], g[2], g[3]) end
    if #e.stacks > 1 then t:AddLine(string.format(L.SELLB_TIP_STACKS, #e.stacks), g[1], g[2], g[3]) end
    if S.view == "ignored" then
        t:AddLine(L.SELLB_IGN_HINT, g[1], g[2], g[3], true)
    else
        t:AddLine(L.SELLB_TIP_CLICK, g[1], g[2], g[3], true)
        t:AddLine(L.SELLB_TIP_ALT, g[1], g[2], g[3], true)
        t:AddLine(L.SELLB_TIP_CTRL, g[1], g[2], g[3], true)
    end
    t:Show()
end

---------------------------------------------------------------------------
-- Cadres securises : porteur, attrapeur, Suivant (hors combat seulement)
---------------------------------------------------------------------------

-- strate, niveau et echelle du compagnon (lus, jamais changes)
local function syncHolder()
    local h = Z.holder
    local side = AH.Companion and AH.Companion()
    if not (h and side) then return end
    local okS, strata = pcall(side.GetFrameStrata, side)
    strata = okS and str(strata)
    if strata and h:GetFrameStrata() ~= strata then
        h:SetFrameStrata(strata)
        Z.catcher:SetFrameStrata(strata)
        Z.next:SetFrameStrata(strata)
        Z.post:SetFrameStrata(strata)
    end
    local okL, lvl = pcall(side.GetFrameLevel, side)
    lvl = okL and num(lvl)
    if lvl then
        local want = math.min(9900, lvl + K.LEVEL_UP)
        if h:GetFrameLevel() ~= want then
            h:SetFrameLevel(want)
            Z.next:SetFrameLevel(want + 1)
            Z.post:SetFrameLevel(want + 1)
            Z.catcher:SetFrameLevel(want + 2)
        end
    end
    local okE, se = pcall(side.GetEffectiveScale, side)
    se = okE and num(se)
    local ue = num(UIParent:GetEffectiveScale())
    if se and ue and se > 0 and ue > 0 then
        local want = se / ue
        local cur = num(h:GetScale()) or 1
        if math.abs(cur - want) > 0.001 then h:SetScale(want) end
    end
end

-- pose un cadre securise sur un de nos cadres (coordonnees ecran)
local function placeOver(sb, target)
    if not (sb and target) then return false end
    local l, t = num(target:GetLeft()), num(target:GetTop())
    local w, h = num(target:GetWidth()), num(target:GetHeight())
    local te, se = num(target:GetEffectiveScale()), num(sb:GetEffectiveScale())
    if not (l and t and w and h and te and se) or se <= 0 or w <= 0 or h <= 0 then return false end
    local k = te / se
    local x, y, ww, hh = l * k, t * k, w * k, h * k
    local p = sb.cuiAt
    if not p then
        p = {}
        sb.cuiAt = p
    end
    if p[1] ~= x or p[2] ~= y or p[3] ~= ww or p[4] ~= hh then
        p[1], p[2], p[3], p[4] = x, y, ww, hh
        sb:ClearAllPoints()
        sb:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
        sb:SetSize(ww, hh)
    end
    return true
end

local function secureHide()
    if not Z.holder or InCombatLockdown() then return end
    if Z.catcher:IsShown() then Z.catcher:Hide() end
    if Z.next:IsShown() then Z.next:Hide() end
    if Z.post:IsShown() then Z.post:Hide() end
end

-- attrapeur sur une ligne du tableau
local function coverRow(rf)
    local c = Z.catcher
    if not c or InCombatLockdown() or S.view ~= "bags" then return false end
    syncHolder()
    if not placeOver(c, rf) then return false end
    c.cuiRow = rf
    if not c:IsShown() then c:Show() end
    return true
end

local function catcherPre(self)
    if InCombatLockdown() then return end
    if IsModifierKeyDown() or S.view ~= "bags" then
        disarm(self)
        self.cuiPending, self.cuiWhy = nil, "mod"
        return
    end
    local rf = self.cuiRow
    arm(self, rf and rf.data)
end

local function catcherPost(self)
    local rf = self.cuiRow
    local e = rf and rf.data
    if InCombatLockdown() then
        say(L.SELLB_COMBAT)
    elseif IsAltKeyDown() then
        ignore(e)
    elseif IsControlKeyDown() then
        if e then openCfg(e.id) end
    elseif self.cuiPending then
        placed(self.cuiPending)
    elseif self.cuiWhy == "nobags" then
        say(L.SELLB_NOBAGS)
    end
    self.cuiPending = nil
    if not InCombatLockdown() then disarm(self) end
end

local function catcherEnter(self)
    local rf = self.cuiRow
    rowTip(self, rf and rf.data)
end

local function catcherLeave(self)
    hideTip()
    if not InCombatLockdown() then self:Hide() end
end

-- molette : le tableau defile sous l attrapeur, l infobulle suit la ligne
local function catcherWheel(self, delta)
    local t = B.table
    local fn = t and t:GetScript("OnMouseWheel")
    if fn then fn(t, delta) end
    if self:IsMouseOver() then catcherEnter(self) end
end

local function nextPre(self)
    if InCombatLockdown() then return end
    if IsModifierKeyDown() or S.view ~= "bags" then
        disarm(self)
        self.cuiPending, self.cuiWhy = nil, "mod"
        return
    end
    local e, idx = nextEntry()
    arm(self, e)
    self.cuiIdx = idx
end

local function nextPost(self)
    if InCombatLockdown() then
        say(L.SELLB_COMBAT)
        return
    end
    local e = self.cuiPending
    if e then
        placed(e, self.cuiIdx)
    elseif self.cuiWhy == "none" then
        say(L.SELLB_NEXT_END)
    elseif self.cuiWhy == "nobags" then
        say(L.SELLB_NOBAGS)
    end
    self.cuiPending = nil
    disarm(self)
end

local function nextEnter(self)
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    local e = nextEntry()
    t:AddLine(L.SELLB_NEXT_TITLE)
    if e then
        t:AddLine(string.format(L.SELLB_NEXT_IS, (e.name or AH.ItemLabel(e.id)) .. " ×" .. e.count), 1, 1, 1)
    else
        t:AddLine(L.SELLB_NEXT_END, 1, 1, 1)
    end
    t:AddLine(L.SELLB_NEXT_TIP, K.GRAY[1], K.GRAY[2], K.GRAY[3], true)
    t:AddLine(L.SELL_HINT, K.GRAY[1], K.GRAY[2], K.GRAY[3], true)
    t:Show()
end

---------------------------------------------------------------------------
-- « Vendre » : leur bouton « Mettre en vente », puis l objet suivant, dans
-- le meme clic (action "macro" vers les deux relais)
---------------------------------------------------------------------------

-- objet pose dans leur onglet Vendre ({ frame, commodity, id, ... }) ou nil
local function sellNow()
    if not AH.SellItem then return nil end
    local ok, it = pcall(AH.SellItem)
    if ok and type(it) == "table" and it.id then return it end
end

-- objet a poser apres la vente de it : une autre pile du meme objet
-- (onglet des objets ; la pile posee est verrouillee), sinon la ligne
-- d apres ; objet pose hors de la liste : la premiere ligne d un autre objet
local function postNext(it)
    local rows = B.table and B.table:GetRows() or {}
    local i = indexOf(rows, it.id)
    if i then
        if not it.commodity and freeStack(rows[i]) then return rows[i], i end
        return rows[i + 1], i + 1
    end
    for j, r in ipairs(rows) do
        if r.id ~= it.id then return r, j end
    end
end

-- leur bouton refuse les clics scriptes : /click et l action "click" le
-- sauteraient sans rien dire (memes tests que SecureTemplates)
local function marked(b)
    if type(b.HasAccessConstraints) ~= "function" then return true end
    local ok, v = pcall(b.HasAccessConstraints, b)
    if not ok or issecret(v) or v then return true end
    local fa = Enum and Enum.ForbiddenAspect and Enum.ForbiddenAspect.ScriptedInput
    if fa ~= nil and type(b.HasAnyForbiddenAspects) == "function" then
        ok, v = pcall(b.HasAnyForbiddenAspects, b, fa)
        if not ok or issecret(v) or v then return true end
    end
    return false
end

-- leur bouton « Mettre en vente », s il peut creer la vente
local function postButton(it)
    local pb = AH.field(it.frame, "PostButton")
    if type(pb) ~= "table" or type(pb.IsEnabled) ~= "function" then return nil end
    local ok, en = pcall(pb.IsEnabled, pb)
    if ok and not issecret(en) and en == true then return pb end
end

-- prix tape sous le plancher CorpUI : le plancher, sinon nil
local function underFloor(it)
    local typed = AH.SellTyped and AH.SellTyped(it.frame)
    if not (typed and typed > 0) then return nil end
    local ok, p = pcall(AH.SellPlan, it.id, nil)
    local floor = ok and type(p) == "table" and num(p.floor) or nil
    if floor and typed < floor then return floor end
end

local function postDisarm()
    if not Z.post then return end
    Z.post:SetAttribute("type1", nil)
    Z.relayPost:SetAttribute("type1", nil)
    Z.relayPost:SetAttribute("clickbutton1", nil)
    disarm(Z.relayNext)
    Z.relayNext.cuiPending, Z.relayNext.cuiWhy = nil, nil
end

-- gardes, puis relais et macro armes (hors combat) ; self.cuiWhy : refus
local function postPre(self)
    if InCombatLockdown() then return end
    postDisarm()
    self.cuiWhy, self.cuiNext, self.cuiIdx, self.cuiFloor = nil, nil, nil, nil
    if IsModifierKeyDown() or S.view ~= "bags" then
        self.cuiWhy = "mod"
        return
    end
    local it = sellNow()
    if not it then
        self.cuiWhy = "none"
        return
    end
    local pb = postButton(it)
    if not pb then
        self.cuiWhy = "off"
        return
    end
    if marked(pb) then
        self.cuiWhy = "refused"
        return
    end
    local floor = underFloor(it)
    if floor then
        self.cuiWhy, self.cuiFloor = "floor", floor
        return
    end
    Z.relayPost:SetAttribute("type1", "click")
    Z.relayPost:SetAttribute("clickbutton1", pb)
    local e, idx = postNext(it)
    arm(Z.relayNext, e)
    self.cuiNext, self.cuiIdx = Z.relayNext.cuiPending, idx
    self:SetAttribute("type1", "macro")
end

local function postPost(self)
    if InCombatLockdown() then
        say(L.SELLB_COMBAT)
        return
    end
    local why = self.cuiWhy
    if why == "none" then
        say(L.SELLB_POST_NONE)
    elseif why == "off" then
        say(L.SELLB_POST_OFF)
    elseif why == "refused" then
        say(L.SELLB_POST_REFUSED)
    elseif why == "floor" then
        say(string.format(L.SELLB_POST_FLOOR, AH.Money(self.cuiFloor)))
    elseif why == nil then
        -- vente partie par leur bouton ; le suivant pose (ou pourquoi pas)
        local nw = Z.relayNext.cuiWhy
        if self.cuiNext then
            placed(self.cuiNext, self.cuiIdx)
        elseif nw == "nobags" then
            say(L.SELLB_NOBAGS)
        elseif nw == "none" then
            say(L.SELLB_NEXT_END)
        end
        S.dirty = true
    end
    self.cuiNext = nil
    postDisarm()
end

local function postEnter(self)
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    local g = K.GRAY
    t:AddLine(L.SELLB_POST_TITLE)
    local it = sellNow()
    if it then
        local typed = AH.SellTyped and AH.SellTyped(it.frame)
        t:AddLine(string.format(L.SELLB_POST_IS, AH.ItemLabel(it.id), (typed and typed > 0) and AH.Money(typed) or "—"), 1, 1, 1)
        local e = postNext(it)
        local nxt = e and ((e.name or AH.ItemLabel(e.id)) .. " ×" .. e.count) or L.SELLB_NEXT_END
        t:AddLine(string.format(L.SELLB_POST_THEN, nxt), 1, 1, 1)
    else
        t:AddLine(L.SELLB_POST_NONE, 1, 1, 1, true)
    end
    t:AddLine(L.SELLB_POST_TIP, g[1], g[2], g[3], true)
    t:AddLine(L.SELL_HINT, g[1], g[2], g[3], true)
    t:Show()
end

-- relais de « Vendre » : bouton securise nomme (cible de /click), 1x1,
-- transparent, montre avec le porteur (Click ne depend ni de la souris ni
-- de l opacite ; sans action armee, un clic dessus ne fait rien)
local function relay(h, name)
    local r = CreateFrame("Button", name, h, "SecureActionButtonTemplate")
    r:SetSize(1, 1)
    r:SetPoint("BOTTOMLEFT", h, "BOTTOMLEFT", 0, 0)
    r:SetAlpha(0)
    r:RegisterForClicks("AnyUp")
    r:SetAttribute("useOnKeyDown", false)
    return r
end

-- boutons securises : unit "player" + helpbutton1 "RightButton" (clic
-- gauche transmis en clic droit), action au relachement
local function secureBase(b)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetAttribute("useOnKeyDown", false)
    b:SetAttribute("unit", "player")
    b:SetAttribute("helpbutton1", "RightButton")
    disarm(b)
end

-- une fois, hors combat (pilote d etat et attributs : interdits en combat)
local function buildSecure()
    if Z.holder then return true end
    if InCombatLockdown() or not B.sec then return false end
    local h = CreateFrame("Frame", nil, UIParent)
    h:SetSize(1, 1)
    h:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
    local c = CreateFrame("Button", nil, h, "SecureActionButtonTemplate")
    secureBase(c)
    local hl = c:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.12)
    c:SetScript("PreClick", catcherPre)
    c:SetScript("PostClick", catcherPost)
    c:SetScript("OnEnter", catcherEnter)
    c:SetScript("OnLeave", catcherLeave)
    c:EnableMouseWheel(true)
    c:SetScript("OnMouseWheel", catcherWheel)
    c:Hide()
    local nb = ns.UI.Button(h, L.SELLB_NEXT, K.NEXT_W, nil, "SecureActionButtonTemplate")
    secureBase(nb)
    nb:RegisterForClicks("LeftButtonUp")
    nb:SetScript("PreClick", nextPre)
    nb:SetScript("PostClick", nextPost)
    nb:HookScript("OnEnter", nextEnter)
    nb:HookScript("OnLeave", hideTip)
    nb:Hide()
    -- « Vendre » : macro constante, type1 seulement pendant son clic
    local pb = ns.UI.Button(h, L.SELLB_POST, K.POST_W, nil, "SecureActionButtonTemplate")
    pb:RegisterForClicks("LeftButtonUp")
    pb:SetAttribute("useOnKeyDown", false)
    pb:SetAttribute("type1", nil)
    pb:SetAttribute("macrotext", K.MACRO)
    pb:SetScript("PreClick", postPre)
    pb:SetScript("PostClick", postPost)
    pb:HookScript("OnEnter", postEnter)
    pb:HookScript("OnLeave", hideTip)
    pb:Hide()
    Z.relayPost, Z.relayNext = relay(h, K.RELAY_POST), relay(h, K.RELAY_NEXT)
    Z.holder, Z.catcher, Z.next, Z.post = h, c, nb, pb
    RegisterStateDriver(h, "visibility", "[combat] hide; show")
    syncHolder()
    return true
end

-- un bouton securise sur le notre, ou cache
local function coverSlot(sb, slot)
    if placeOver(sb, slot) then
        if not sb:IsShown() then sb:Show() end
    elseif sb:IsShown() then
        sb:Hide()
    end
end

-- hors combat : Vendre et Suivant sur leur place, attrapeur sur sa ligne ;
-- caches si la liste n est plus a l ecran
local function syncSecure()
    if not Z.holder or InCombatLockdown() then return end
    if not (B.sec:IsVisible() and S.view == "bags" and B.nextSlot:IsVisible()) then
        secureHide()
        return
    end
    syncHolder()
    coverSlot(Z.next, B.nextSlot)
    coverSlot(Z.post, B.postSlot)
    local c = Z.catcher
    if c:IsShown() then
        local rf = c.cuiRow
        if not (rf and rf:IsVisible() and rf.data ~= nil and placeOver(c, rf)) then c:Hide() end
    end
end

---------------------------------------------------------------------------
-- Notre liste (dans le compagnon)
---------------------------------------------------------------------------

local function paintHead()
    local db = bagsDB()
    local n = ignoredCount(db)
    local ign = S.view == "ignored"
    if ign then
        B.title:SetText(string.format(L.SELLB_IGNORED_TITLE, n))
    else
        B.title:SetText(string.format(L.SELLB_TITLE_N, #S.rows))
    end
    B.group:SetShown(not ign)
    B.back:SetShown(ign)
    if not ign then B.group:Refresh() end
    B.nextSlot:SetShown(not ign)
    B.postSlot:SetShown(not ign)
    B.ign:SetLabel(string.format(L.SELLB_IGNORED, n))
    B.ign:SetShown(not ign and n > 0)
end

show = function()
    if not B.table then return end
    S.rows = viewRows()
    B.table:SetData(S.rows)
    paintHead()
    if S.view == "ignored" then secureHide() end
end

local function rebuild()
    S.dirty, S.at = false, GetTime()
    S.all, S.by = scan()
    for _, e in ipairs(S.all) do price(e) end
    S.scanned = true
    show()
end

-- texte du pied : l objet que posera Suivant (ou pourquoi rien)
local function paintNext()
    if S.view ~= "bags" then
        B.nextText:SetText(L.SELLB_IGN_HINT)
        return
    end
    if InCombatLockdown() then
        B.nextText:SetText(L.SELLB_COMBAT_SHORT)
        return
    end
    local e = nextEntry()
    if e then
        B.nextText:SetText(string.format(L.SELLB_NEXT_IS, AH.QualityHex(e.id) .. (e.name or AH.ItemLabel(e.id)) .. "|r ×" .. e.count))
    else
        B.nextText:SetText(#S.rows > 0 and L.SELLB_NEXT_END or "")
    end
end

local function emptyText()
    if S.view == "ignored" then return L.SELLB_IGN_EMPTY end
    if not S.scanned then return "" end
    if #S.all == 0 then return L.SELLB_EMPTY end
    return L.SELLB_EMPTY_GROUP
end

-- clic sur une ligne sans l attrapeur (combat, objets ecartes)
local function rowClick(e)
    if not e then return end
    if S.view == "ignored" then
        unignore(e)
    elseif IsAltKeyDown() then
        ignore(e)
    elseif IsControlKeyDown() then
        openCfg(e.id)
    elseif InCombatLockdown() then
        say(L.SELLB_COMBAT)
    end
end

local function rowEnter(rf, e)
    if S.view == "bags" and coverRow(rf) then return end
    rowTip(rf, e)
end

local function groupOptions()
    local out = { { value = "all", text = L.SELLB_ALL } }
    local s = AH.SellDB and AH.SellDB()
    for _, g in ipairs(s and s.groups or {}) do out[#out + 1] = { value = g.id, text = L.GRP_PREFIX .. (g.name or "?") } end
    return out
end

local function groupGet() return groupKey(bagsDB()) end

local function groupSet(v)
    local db = bagsDB()
    if not db then return end
    db.group = v
    S.lastId, S.lastIdx = nil, nil
    show()
end

local function ignClick()
    S.view = "ignored"
    secureHide()
    show()
end

local function backClick()
    S.view = "bags"
    show()
end

-- nos boutons sous Vendre et Suivant : en combat (ou cadres securises pas
-- encore crees), ils disent pourquoi rien ne part
local function slotClick()
    if InCombatLockdown() then
        say(L.SELLB_COMBAT)
    elseif not buildSecure() then
        say(L.SELLB_COMBAT)
    end
end

local function titleEnter(self)
    local t = ns.Tooltip(self, "ANCHOR_TOP")
    t:AddLine(L.SELLB_TITLE)
    t:AddLine(L.SELLB_TITLE_TIP, 1, 1, 1, true)
    t:AddLine(L.SELL_HINT, K.GRAY[1], K.GRAY[2], K.GRAY[3], true)
    t:Show()
end

local function colQty(e)
    if (e.count or 0) > 0 then return tostring(e.count) end
    return "—"
end
local function colUnit(e) return e.unit and AH.Money(e.unit) or "—" end
local function colValue(e)
    if e.value and e.count > 0 then return AH.Money(e.value) end
    return "—"
end

local function tableDef()
    return {
        rowH = K.ROW_H,
        cols = {
            { key = "name", title = L.SELLB_COL_ITEM, width = 0, item = function(e) return e.id end,
              sortKey = function(e) return e.name or "" end },
            { key = "count", title = L.SELLB_COL_QTY, width = 34, align = "RIGHT", text = colQty,
              sortKey = function(e) return e.count end },
            { key = "unit", title = L.SELLB_COL_UNIT, width = 70, align = "RIGHT", text = colUnit,
              sortKey = function(e) return e.unit end, headTip = L.SELLB_COL_UNIT_TIP },
            { key = "value", title = L.SELLB_COL_VALUE, width = 74, align = "RIGHT", text = colValue, color = C.gold,
              sortKey = function(e) return e.value end },
        },
        sort = { col = "value", desc = true },
        store = bagsDB(),
        key = function(e) return e.id end,
        autoSelect = false,
        empty = emptyText,
        dim = function(e) return e.gone == true end,
        onEnter = rowEnter,
        onClick = rowClick,
    }
end

function AH.SellBagsBuild(page)
    local sec = CreateFrame("Frame", nil, page)
    B.sec = sec
    -- en-tete : titre (infobulle), groupes ou retour
    local sel = ns.UI.Select(sec, K.SELECT_W, groupOptions, groupGet, groupSet)
    sel:SetPoint("TOPRIGHT", sec, "TOPRIGHT", 0, 0)
    B.group = sel
    local back = AH.LinkButton(sec, L.SELLB_BACK, backClick)
    back:SetLabel(L.SELLB_BACK)
    back:SetPoint("RIGHT", sec, "TOPRIGHT", 0, -K.TITLE_H / 2)
    back:Hide()
    B.back = back
    local head = CreateFrame("Button", nil, sec)
    head:SetPoint("TOPLEFT", sec, "TOPLEFT", 0, 0)
    head:SetPoint("RIGHT", sel, "LEFT", -6, 0)
    head:SetHeight(K.TITLE_H)
    head:SetScript("OnEnter", titleEnter)
    head:SetScript("OnLeave", hideTip)
    local title = AH.Text(head, "GameFontNormal", "LEFT")
    title:SetPoint("LEFT", head, "LEFT", 0, 0)
    title:SetPoint("RIGHT", head, "RIGHT", 0, 0)
    setColor(title, C.gold)
    B.title = title
    -- tableau
    local t = AH.Table(sec, tableDef())
    t:SetPoint("TOPLEFT", sec, "TOPLEFT", 0, -(K.TITLE_H + K.GAP))
    t:SetPoint("BOTTOMRIGHT", sec, "BOTTOMRIGHT", 0, K.NEXT_H + K.GAP)
    B.table = t
    -- pied : prochain objet, ecartes, Vendre, Suivant (nos boutons, les
    -- securises se posent dessus)
    local slot = ns.UI.Button(sec, L.SELLB_NEXT, K.NEXT_W, slotClick)
    slot:SetHeight(K.NEXT_H)
    slot:SetPoint("BOTTOMRIGHT", sec, "BOTTOMRIGHT", 0, 0)
    slot:HookScript("OnEnter", nextEnter)
    slot:HookScript("OnLeave", hideTip)
    B.nextSlot = slot
    local post = ns.UI.Button(sec, L.SELLB_POST, K.POST_W, slotClick)
    post:SetHeight(K.NEXT_H)
    post:SetPoint("RIGHT", slot, "LEFT", -K.GAP, 0)
    post:HookScript("OnEnter", postEnter)
    post:HookScript("OnLeave", hideTip)
    B.postSlot = post
    local ign = AH.LinkButton(sec, "", ignClick)
    ign:SetPoint("RIGHT", post, "LEFT", -8, 0)
    ign:SetTip(L.SELLB_IGNORED_TIP)
    B.ign = ign
    local txt = AH.Text(sec, "GameFontHighlightSmall", "LEFT")
    txt:SetPoint("LEFT", sec, "BOTTOMLEFT", 0, K.NEXT_H / 2)
    txt:SetPoint("RIGHT", ign, "LEFT", -6, 0)
    setColor(txt, K.GRAY)
    B.nextText = txt
    paintHead()
    buildSecure()
    return sec
end

-- rafraichissement du compagnon (0,25 s) : releve si les sacs ont change,
-- ligne de l objet pose, pied, cadres securises
function AH.SellBagsRefresh(cur)
    if not B.sec then return end
    S.cur = cur
    if not Z.holder then buildSecure() end
    if S.dirty and GetTime() - S.at >= K.RESCAN then rebuild() end
    if cur ~= S.selCur then
        S.selCur = cur
        if cur and S.view == "bags" then B.table:Select(cur) end
    end
    paintNext()
    syncSecure()
end

-- compagnon montre (ouverture de l HV, retour sur Vendre) : sacs relus
function AH.SellBagsShow()
    S.dirty, S.at = true, -1e9
    S.selCur = nil
end

function AH.SellBagsHide()
    if InCombatLockdown() then return end   -- porteur deja cache par son pilote
    secureHide()
end

function AH.SellBagsDirty()
    S.dirty = true
end

---------------------------------------------------------------------------
-- Evenements : sacs changes, vente creee, HV ouvert, combat
---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event)
    if event == "BAG_UPDATE_DELAYED" or event == "AUCTION_HOUSE_AUCTION_CREATED" then
        S.dirty = true
    elseif event == "AUCTION_HOUSE_SHOW" then
        S.dirty, S.lastId, S.lastIdx = true, nil, nil
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- juste avant le verrou du combat : rien d arme ne reste
        if Z.holder and not InCombatLockdown() then
            disarm(Z.catcher)
            disarm(Z.next)
            postDisarm()
            if Z.catcher:IsShown() then Z.catcher:Hide() end
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if B.sec and not Z.holder then buildSecure() end
        if Z.holder and not (B.sec and B.sec:IsVisible()) then secureHide() end
    end
end)
for _, e in ipairs({ "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_SHOW",
                     "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    pcall(ev.RegisterEvent, ev, e)
end

-- bancs hors jeu
AH._sellBags = { S = S, B = B, Z = Z, scan = scan, nextEntry = nextEntry, rebuild = rebuild, show = show }
