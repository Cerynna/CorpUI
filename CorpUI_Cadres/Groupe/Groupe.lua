--[[--------------------------------------------------------------------------
    CorpUI - module Groupe
    Cadres de groupe (party1-4, et le joueur en tete en option) et de raid
    (raid1-40), a nous.

    Chaque cadre est un bouton securise lie a une unite fixe :
      clic gauche = cibler, clic droit = menu de l unite
      RegisterUnitWatch l affiche/le masque selon que l unite existe,
      meme en combat ; un pilote d etat montre le groupe hors raid et le
      raid en raid.
    Le raid est range par groupe (une colonne par groupe) hors combat ; un
    changement de groupe en combat est applique a la sortie du combat.
    Hors de portee : le cadre s estompe (SetAlphaFromBoolean accepte le
    booleen secret de portee).
    Apercu : affiche les cadres avec le joueur, pour les placer seul.
    Pour les soigneurs (reglages communs groupe + raid, db.heal) :
      surbrillance des debuffs que l on peut dissiper (filtre "HARMFUL|RAID"),
      petites icones de debuffs, soins entrants (barre qui prend la valeur
      telle quelle, meme secrete), liseré d aggro, icones de role, de chef et
      marqueur de raid. Une valeur secrete qu on ne peut pas afficher sans la
      lire (menace, marqueur, role) n affiche simplement rien.
    Sorts suivis (10/11, demande : un druide suit ses HoT, un paladin le
    buff que posent ses soins, un pretre l Ame affaiblie) : jusqu a 8 sorts
    par classe (hs.track[classe]), chacun une icone placee au pixel sur le
    cadre (point, decalage, taille, temps). Affiches par le client
    (ns.NativeAuraSlots), meme en combat, filtres par numero de sort. Les
    numeros d un sort (rangs, autres lanceurs) s apprennent par son nom,
    hors combat, sur les auras du groupe ; ajout par nom, numero, sort glisse
    du grimoire, aura de la cible ou suggestion de la classe. Le client
    refuse le filtre par numero sur le debuff d un allie (sauf sorts
    "jamais secrets") : repli sur "mes debuffs sur ce membre".
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local UF = ns.UF
local issecret = issecretvalue or function() return false end

local PARTY_W, PARTY_H = 200, 40
local RAID_W, RAID_H, RAID_GAP = 82, 34, 3

local db
local party, raid
local buttons = {}      -- unite -> bouton
local layoutPending = false
local hs                -- reglages "pour les soigneurs" (db.heal)
local iconSpec, hotSpec, nativeStyle   -- conteneurs d auras du client (plus bas)
local ICON_MAX = 6      -- icones de debuffs creees par cadre (au plus)
local HOT_MAX = 6       -- icones de mes soins sur la duree (au plus)
local HOT_CORNERS = { "topright", "topleft", "bottomright", "bottomleft" }
local TRACK_MAX = 8     -- sorts suivis par classe (icones placees a la main)
local TRACK_POS = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }

-- reglage d un bouton : celui du groupe ou celui du raid
local function styleOf(b) return b.big and db.partyStyle or db.raidStyle end

-- mes soins sur la duree : taille et coin de la barre de vie (reglables)
local function hotGeom(b)
    local s = b and styleOf(b)
    local sz = 12
    if hs and s then sz = math.max(6, math.min(hs.hotSize or 12, s.hp - 2)) end
    local pos = (hs and hs.hotPos) or "topright"
    local top, right = pos:find("top", 1, true) ~= nil, pos:find("right", 1, true) ~= nil
    return sz, top, right, (top and "TOP" or "BOTTOM") .. (right and "RIGHT" or "LEFT")
end

---------------------------------------------------------------------------
-- Sorts suivis : un sort precis par icone, placee au pixel
---------------------------------------------------------------------------

-- liste de la classe du personnage : { { name, ids = { [numero] = true },
-- kind = "HELPFUL" | "HARMFUL", mine, pos, x, y, size, time, icon } }
local function trackList()
    if not hs then return {} end
    if type(hs.track) ~= "table" then hs.track = {} end
    local _, class = UnitClass("player")
    class = (type(class) == "string" and not issecret(class)) and class or "?"
    if type(hs.track[class]) ~= "table" then hs.track[class] = {} end
    return hs.track[class]
end

-- numeros d un sort suivi (cles numeriques seulement)
local function trackIDs(t)
    local ids = {}
    for id in pairs(type(t.ids) == "table" and t.ids or {}) do
        local n = tonumber(id)
        if n then ids[n] = true end
    end
    return ids
end

-- le client laisse-t-il filtrer ces sorts par numero sur un debuff d allie ?
-- (seulement les sorts "jamais secrets", AuraContainerUtil)
local function neverSecret(ids)
    if not (C_Secrets and C_Secrets.GetSpellAuraSecrecy and Enum and Enum.SecrecyLevel) then return false end
    local never, any = Enum.SecrecyLevel.NeverSecret, false
    for id in pairs(ids) do
        local ok, s = pcall(C_Secrets.GetSpellAuraSecrecy, id)
        if not ok or issecret(s) or s ~= never then return false end
        any = true
    end
    return any
end
-- partage : liste blanche des debuffs du joueur et du groupe (Auras.lua)
ns.SpellsNeverSecret = neverSecret

-- filtre du client pour un sort suivi : chaine, filtres par numero, et
-- vrai si repli (debuff refuse par numero : mes debuffs sur ce membre)
local function trackFilter(t)
    local ids = trackIDs(t)
    if t.kind == "HARMFUL" and not neverSecret(ids) then return "HARMFUL|PLAYER", {}, true end
    local kind = t.kind == "HARMFUL" and "HARMFUL" or "HELPFUL"
    return kind .. (t.mine and "|PLAYER" or ""), { includeSpellIDs = ids }, false
end

-- icones des sorts suivis sur un cadre (hors combat ; le client les montre)
local function applyTrack(b)
    if not b.nTrack then return end
    local list = (hs and hs.trackOn ~= false) and trackList() or {}
    for i = 1, TRACK_MAX do
        local t = list[i]
        if t then
            local filter, cand = trackFilter(t)
            b.nTrack:Set(i, { filter = filter, candidate = cand, point = t.pos or "CENTER", relativeTo = b,
                              x = t.x or 0, y = t.y or 0, size = t.size or 14, time = t.time ~= false })
        else
            b.nTrack:Set(i, nil)
        end
    end
end

-- icone d un sort suivi : retenue a l ajout, sinon celle d un de ses numeros
local function trackIcon(t)
    if t.icon then return t.icon end
    for id in pairs(trackIDs(t)) do
        local tex = ns.SpellIcon and ns.SpellIcon(id)
        if tex then return tex end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- numeros d un nom dans le grimoire (tous les rangs qu il liste)
local function spellbookIDs(name, ids)
    local cs, en = C_SpellBook, Enum
    local bank = en and en.SpellBookSpellBank and en.SpellBookSpellBank.Player
    if not (cs and cs.GetSpellBookItemInfo and bank ~= nil and type(name) == "string") then return end
    for i = 1, 500 do
        local ok, item = pcall(cs.GetSpellBookItemInfo, i, bank)
        if ok and type(item) == "table" then
            local okR, n, id = pcall(function() return item.name, item.spellID end)
            if okR and n == name and type(id) == "number" and not issecret(id) then ids[id] = true end
        end
    end
end

-- ajoute un sort suivi : numero (ou nil), nom (ou nil), type, a moi, icone.
-- Meme nom et meme type deja suivis : ses numeros s y ajoutent. Renvoie
-- l entree, ou nil et la raison ("unknown", "full").
local function trackAdd(id, name, kind, mine, icon)
    local list = trackList()
    kind = kind == "HARMFUL" and "HARMFUL" or "HELPFUL"
    if id and not name then name = ns.SpellName(id) end
    if type(name) ~= "string" or issecret(name) or name == "" then return nil, "unknown" end
    if not id and C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, name)
        if ok and type(info) == "table" and type(info.spellID) == "number" and not issecret(info.spellID) then
            id = info.spellID
            icon = icon or info.iconID
        end
    end
    for _, t in ipairs(list) do
        if t.name == name and (t.kind or "HELPFUL") == kind then
            if id then t.ids[id] = true end
            spellbookIDs(name, t.ids)
            return t
        end
    end
    if #list >= TRACK_MAX then return nil, "full" end
    -- place libre suivante (le coin haut droit est aux soins sur la duree)
    local used = {}
    for _, t in ipairs(list) do used[t.pos or ""] = true end
    local pos = "CENTER"
    for _, p in ipairs({ "TOPLEFT", "LEFT", "BOTTOMRIGHT", "TOP", "CENTER", "RIGHT", "BOTTOM", "BOTTOMLEFT" }) do
        if not used[p] then pos = p break end
    end
    local t = { name = name, ids = {}, kind = kind, mine = mine and true or false, pos = pos,
                x = 0, y = 0, size = 14, time = true, icon = icon }
    if id then t.ids[id] = true end
    spellbookIDs(name, t.ids)
    table.insert(list, t)
    return t
end

-- suggestions par classe : premier rang (les autres s apprennent par le nom)
local TRACK_SUGGEST = {
    DRUID = { { 774, "HELPFUL" }, { 8936, "HELPFUL" } },
    PRIEST = { { 139, "HELPFUL" }, { 17, "HELPFUL" }, { 6788, "HARMFUL" }, { 14893, "HELPFUL" } },
    PALADIN = { { 19977, "HELPFUL" }, { 25771, "HARMFUL" } },
    SHAMAN = { { 16177, "HELPFUL" } },
}

-- numeros appris par le nom, hors combat : rangs et autres lanceurs,
-- d apres les auras ajoutees sur le joueur et le groupe. Vrai si appris.
local function trackLearn(info)
    if InCombatLockdown() or not hs or type(info) ~= "table" or issecret(info) then return false end
    local added = info.addedAuras
    if type(added) ~= "table" or issecret(added) then return false end
    local list = trackList()
    if #list == 0 then return false end
    local learned = false
    for _, a in ipairs(added) do
        local ok, name, id, harmful = pcall(function() return a.name, a.spellId, a.isHarmful end)
        if ok and type(name) == "string" and not issecret(name) and type(id) == "number" and not issecret(id)
            and not issecret(harmful) then
            for _, t in ipairs(list) do
                if t.name == name and (t.kind == "HARMFUL") == (harmful == true) and not t.ids[id] then
                    t.ids[id] = true
                    learned = true
                end
            end
        end
    end
    return learned
end

---------------------------------------------------------------------------
-- Pour les soigneurs : debuffs, soins entrants, aggro, icones
---------------------------------------------------------------------------

-- couleurs des types de dissipation (et "sans type" : rouge sombre)
local DISPEL_COLORS = {
    Magic = { 0.2, 0.6, 1 }, Curse = { 0.6, 0, 1 }, Disease = { 0.6, 0.4, 0 }, Poison = { 0, 0.6, 0 },
}
local NO_TYPE = { 0.8, 0, 0 }
-- numero du type dans les donnees du jeu (abscisse de la courbe de couleur)
local DISPEL_IDS = { Magic = 1, Curse = 2, Disease = 3, Poison = 4 }

---------------------------------------------------------------------------
-- Aspect de la surbrillance de dissipation (20/11, reglages du module
-- Dissipation, partages dans db.heal) : epaisseur, opacite et place du
-- liseré, opacite et zone de la teinte, icone (icone du debuff ou symbole
-- du type) et sa place, couleur de chaque type. Tout dans DL (une seule
-- variable du fichier).
-- Les textures inscrites chez le client (AddDispelTypeTexture) ont leur
-- transparence, leur teinte et leur visibilite secretes : on regle leur
-- taille, leurs points et leur couleur de base (opacite) ; une texture
-- "cachee" passe a 0,001 px. Les couleurs voulues sont copiees par le
-- client a l inscription : on desinscrit et reinscrit si elles changent.
---------------------------------------------------------------------------

local DL = {}

-- couleurs proposees, dans l ordre des pastilles : { cle, r, g, b }
DL.PALETTE = {
    { "blue", 0.2, 0.6, 1 }, { "cyan", 0, 0.85, 1 }, { "green", 0.1, 0.8, 0.1 }, { "lime", 0.6, 1, 0.15 },
    { "yellow", 1, 0.9, 0.1 }, { "orange", 1, 0.55, 0 }, { "brown", 0.6, 0.4, 0 }, { "red", 1, 0.15, 0.15 },
    { "pink", 1, 0.4, 0.8 }, { "violet", 0.6, 0, 1 }, { "white", 1, 1, 1 },
}
DL.PAL = {}
for _, p in ipairs(DL.PALETTE) do DL.PAL[p[1]] = { p[2], p[3], p[4] } end
DL.TYPES = { "Magic", "Curse", "Disease", "Poison" }

-- couleur d un type : celle choisie (hs.dColors), sinon celle du jeu
function DL.Color(t)
    local key = hs and type(hs.dColors) == "table" and hs.dColors[t]
    return (key and DL.PAL[key]) or DISPEL_COLORS[t] or NO_TYPE
end

-- empreinte des couleurs (reinscription des textures quand elle change)
function DL.ColorsKey()
    local out = {}
    for _, t in ipairs(DL.TYPES) do
        local c = DL.Color(t)
        out[#out + 1] = string.format("%.2f,%.2f,%.2f", c[1], c[2], c[3])
    end
    return table.concat(out, ";")
end

-- options d inscription des textures teintes par le client
function DL.Opts()
    local style = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
    if not (style and CreateColor) then return nil end
    local map = { None = CreateColor(NO_TYPE[1], NO_TYPE[2], NO_TYPE[3]) }
    for _, t in ipairs(DL.TYPES) do
        local c = DL.Color(t)
        map[t] = CreateColor(c[1], c[2], c[3])
    end
    return { style = style.PreserveAsset, showWhenHarmful = true, customDispelColorMap = map }
end

function DL.EdgeSize() return math.max(1, math.min(8, math.floor((hs and hs.edgeSize) or 2))) end
function DL.EdgeAlpha() return math.max(0.1, math.min(1, ((hs and hs.edgeAlpha) or 100) / 100)) end
function DL.TintAlpha() return math.max(0.05, math.min(1, ((hs and hs.tintAlpha) or 35) / 100)) end
function DL.IconSize() return math.max(8, math.min(48, math.floor((hs and hs.dIconSize) or 18))) end

-- liseré (4 textures) autour d un cadre, a l interieur ou a l exterieur ;
-- les cotes s arretent aux bandes du haut et du bas (pas de coins plus
-- sombres quand le liseré est transparent)
function DL.LayoutEdges(e, anchor, size, out)
    local o = out and size or 0
    local function P(t, ...) pcall(t.SetPoint, t, ...) end
    for i = 1, 4 do pcall(e[i].ClearAllPoints, e[i]) end
    P(e[1], "TOPLEFT", anchor, "TOPLEFT", -o, o)
    P(e[1], "TOPRIGHT", anchor, "TOPRIGHT", o, o)
    pcall(e[1].SetHeight, e[1], size)
    P(e[2], "BOTTOMLEFT", anchor, "BOTTOMLEFT", -o, -o)
    P(e[2], "BOTTOMRIGHT", anchor, "BOTTOMRIGHT", o, -o)
    pcall(e[2].SetHeight, e[2], size)
    P(e[3], "TOPLEFT", anchor, "TOPLEFT", -o, o - size)
    P(e[3], "BOTTOMLEFT", anchor, "BOTTOMLEFT", -o, -o + size)
    pcall(e[3].SetWidth, e[3], size)
    P(e[4], "TOPRIGHT", anchor, "TOPRIGHT", o, o - size)
    P(e[4], "BOTTOMRIGHT", anchor, "BOTTOMRIGHT", o, -o + size)
    pcall(e[4].SetWidth, e[4], size)
end

-- icone a sa place (centre ou un bord du cadre) ; cachee = 0,001 px
DL.POS = { CENTER = { 0, 0 }, LEFT = { 2, 0 }, RIGHT = { -2, 0 }, TOP = { 0, -2 }, BOTTOM = { 0, 2 } }
function DL.PlaceIcon(t, b, on)
    if not t then return end
    local pos = (hs and DL.POS[hs.dIconPos]) and hs.dIconPos or "CENTER"
    local off, size = DL.POS[pos], on and DL.IconSize() or 0.001
    pcall(t.ClearAllPoints, t)
    pcall(t.SetPoint, t, pos, b, pos, off[1], off[2])
    pcall(t.SetSize, t, size, size)
end

-- symbole du type (atlas du jeu, celui de ses cadres de raid) ou nil
function DL.TypeAtlas(t)
    if not (t and AuraUtil and AuraUtil.GetAuraDispelTypeIcon) then return nil end
    local ok, a = pcall(AuraUtil.GetAuraDispelTypeIcon, t)
    if ok and type(a) == "string" and not issecret(a) and a ~= "" then return a end
end

-- chiffres du compte a rebours a la taille de l icone
function DL.CdFont(cd, size)
    local okT, fs = pcall(cd.GetCountdownFontString, cd)
    if okT and type(fs) == "table" then
        local font = (ns.FontFile and ns.FontFile("regular")) or STANDARD_TEXT_FONT
        pcall(fs.SetFont, fs, font, math.max(7, math.floor(size * 0.5)), "OUTLINE")
    end
end

-- icone de l apercu et de l ancien chemin (textures a nous) : type t,
-- icone tex ; fake = compte a rebours fictif. false si rien a montrer.
function DL.ShowIcon(b, t, tex, fake)
    local mode = hs and hs.dIcon
    if not b.dIcon or (mode ~= "aura" and mode ~= "type") then return false end
    if mode == "type" then
        local atlas = DL.TypeAtlas(t)
        if not atlas or not pcall(b.dIcon.SetAtlas, b.dIcon, atlas) then return false end
        b.dIcon:SetTexCoord(0, 1, 0, 1)
        b.dIconEdge:Hide()
        b.dIconCd:Hide()
    else
        if tex == nil or not pcall(b.dIcon.SetTexture, b.dIcon, tex) then return false end
        b.dIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.dIconEdge:Show()
        if fake and hs.dIconTime ~= false then
            b.dIconCd:Show()
            pcall(b.dIconCd.SetCooldown, b.dIconCd, GetTime() - 4, 12)
        else
            b.dIconCd:Hide()
        end
    end
    b.dIcon:Show()
    return true
end

function DL.HideIcon(b)
    if not b.dIcon then return end
    b.dIcon:Hide()
    b.dIconEdge:Hide()
    b.dIconCd:Hide()
end

-- couleurs et palette pour les reglages (module Dissipation)
ns.DispelLook = { PALETTE = DL.PALETTE, TYPES = DL.TYPES, Color = function(t) return DL.Color(t) end,
                  Default = function(t) return DISPEL_COLORS[t] end }

-- Courbe de couleur par type : C_UnitAuras.GetAuraDispelTypeColor l evalue
-- cote client, ce qui marche meme quand le type du debuff est secret (la
-- couleur rendue l est aussi, et SetVertexColor l accepte telle quelle).
local dispelCurve
local function getCurve()
    if dispelCurve ~= nil then return dispelCurve or nil end
    dispelCurve = false
    if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
        local ok, cv = pcall(C_CurveUtil.CreateColorCurve)
        if ok and cv then
            if Enum and Enum.LuaCurveType and Enum.LuaCurveType.Step then
                pcall(cv.SetType, cv, Enum.LuaCurveType.Step)
            end
            pcall(cv.AddPoint, cv, 0, CreateColor(NO_TYPE[1], NO_TYPE[2], NO_TYPE[3], 1))
            for name, id in pairs(DISPEL_IDS) do
                local k = DL.Color(name)
                pcall(cv.AddPoint, cv, id, CreateColor(k[1], k[2], k[3], 1))
            end
            pcall(cv.AddPoint, cv, 5, CreateColor(NO_TYPE[1], NO_TYPE[2], NO_TYPE[3], 1))
            dispelCurve = cv
        end
    end
    return dispelCurve or nil
end

-- premier debuff a dissiper : ceux de MA classe (filtre "RAID" du jeu), ou
-- tous les dissipables ("DISPELLABLE", repli sur "RAID" si refuse).
-- Par identifiants (ns.UnitAuraList) : lisible meme en combat, ou les
-- donnees des auras sont secretes. Renvoie une entree { id, aura } ou nil.
local badFilter = {}
local function dispelFilter()
    local filter = hs.dispelAll and "HARMFUL|DISPELLABLE" or "HARMFUL|RAID"
    if badFilter[filter] then filter = "HARMFUL|RAID" end
    return filter
end
local function findDispel(unit)
    local filter = dispelFilter()
    local list, accepted = ns.UnitAuraList(unit, filter, false, 1)
    if not accepted and filter ~= "HARMFUL|RAID" then
        badFilter[filter] = true
        list = ns.UnitAuraList(unit, "HARMFUL|RAID", false, 1)
    end
    return list[1]
end

-- couleur du type d un debuff : true, r, g, b, a (valeurs peut-etre secretes)
local function auraColor(unit, e)
    -- type lisible : notre couleur ; secret (ou aura illisible) : courbe du client
    local okD, d = pcall(function() return e.aura.dispelName end)
    if okD and not issecret(d) then
        local k = (type(d) == "string" and DISPEL_COLORS[d] and DL.Color(d)) or NO_TYPE
        return true, k[1], k[2], k[3], 1
    end
    local cv = getCurve()
    if not cv or not (C_UnitAuras and C_UnitAuras.GetAuraDispelTypeColor) then return false end
    if not e.id then return false end
    local ok, col = pcall(C_UnitAuras.GetAuraDispelTypeColor, unit, e.id, cv)
    if not ok or type(col) ~= "table" or not col.GetRGBA then return false end
    local ok2, r, g, b, al = pcall(col.GetRGBA, col)
    if not ok2 then return false end
    return true, r, g, b, al
end

-- liseré de 4 textures blanches, a teinter : interieur ou exterieur au cadre
local function makeEdge(parent, outside, size, sub)
    local e = {}
    local o = outside and size or 0
    for i = 1, 4 do
        e[i] = parent:CreateTexture(nil, "OVERLAY", nil, sub)
        e[i]:SetColorTexture(1, 1, 1, 1)
        e[i]:Hide()
    end
    e[1]:SetPoint("TOPLEFT", -o, o)
    e[1]:SetPoint("TOPRIGHT", o, o)
    e[1]:SetHeight(size)
    e[2]:SetPoint("BOTTOMLEFT", -o, -o)
    e[2]:SetPoint("BOTTOMRIGHT", o, -o)
    e[2]:SetHeight(size)
    e[3]:SetPoint("TOPLEFT", -o, o)
    e[3]:SetPoint("BOTTOMLEFT", -o, -o)
    e[3]:SetWidth(size)
    e[4]:SetPoint("TOPRIGHT", o, o)
    e[4]:SetPoint("BOTTOMRIGHT", o, -o)
    e[4]:SetWidth(size)
    function e.Show(v) for i = 1, 4 do e[i]:SetShown(v) end end
    -- couleur (secrete acceptee) ; false si refusee
    function e.Color(r, g, b, a)
        for i = 1, 4 do
            if not pcall(e[i].SetVertexColor, e[i], r, g, b, a) then return false end
        end
        return true
    end
    return e
end

-- Soins entrants. Le calculateur du client (CreateUnitHealPredictionCalculator)
-- borne le soin a la vie manquante ; sinon UnitGetIncomingHeals. La valeur
-- est souvent secrete : elle va telle quelle dans une barre (permis).
local function incomingHeals(unit) return UF.IncomingHeals(unit) end

local function updateHeal(b, unit)
    if not hs or not hs.heal or b.down or not b.healOk then b.heal:Hide() return end
    local v = incomingHeals(unit)
    local okM, max = pcall(UnitHealthMax, unit)
    -- nombre lisible ou secret ; nil (aucun soin) : rien
    if okM and (issecret(v) or type(v) == "number") and UF.SetBar(b.heal, v, max) then
        b.heal:Show()
    else
        b.heal:Hide()
    end
end

-- aggro : UnitThreatSituation(unit) seul ; 2 ou 3 = l unite a l aggro.
-- Secret : le jeu n offre rien pour l afficher sans le lire, on n affiche rien.
local function updateAggro(b, unit)
    local show = false
    if hs and hs.aggro and not b.down and UnitThreatSituation then
        local ok, st = pcall(UnitThreatSituation, unit)
        if ok and not issecret(st) and type(st) == "number" then show = st >= 2 end
    end
    b.aggro.Show(show)
end

-- debuffs : surbrillance du cadre et petites icones
local function setIcon(f, unit, e)
    if not pcall(function() f.tex:SetTexture(e.aura.icon) end) then f.tex:SetTexture(nil) end
    local ok, r, g, bl = auraColor(unit, e)
    if not ok or not pcall(f.border.SetVertexColor, f.border, r, g, bl, 1) then
        f.border:SetVertexColor(NO_TYPE[1], NO_TYPE[2], NO_TYPE[3], 1)
    end
    if not pcall(f.count.SetText, f.count, ns.AuraCountText(unit, e.id, e.aura)) then f.count:SetText("") end
end

-- conteneurs du client : reglages et unite (le contenu se met a jour seul)
local function updateNative(b, unit)
    if b.nUnit ~= unit then
        b.nUnit = unit
        if b.nIcons then b.nIcons:SetUnit(unit) end
        if b.nHots then b.nHots:SetUnit(unit) end
        if b.nTrack then b.nTrack:SetUnit(unit) end
        if b.nDispel then b.nDispel:SetUnit(unit) end
    end
    -- appele a chaque changement d aura (souvent en combat) : on ne touche
    -- aux conteneurs du client que si quelque chose change, et jamais en
    -- combat (ils peuvent y etre proteges)
    local on = not b.down
    local icons, disp = (hs and hs.icons and on) and true or false, (hs and hs.dispel and on) and true or false
    local hots = (hs and hs.hots and on) and true or false
    local track = (hs and hs.trackOn ~= false and on) and true or false
    local filter, style, alpha = dispelFilter(), hs and hs.dispelStyle, hs and hs.tintAlpha
    local st = b.nSt
    if st and st.icons == icons and st.disp == disp and st.filter == filter and st.style == style
        and st.alpha == alpha and st.mine == b.dispelMine and st.hots == hots and st.track == track then return end
    if InCombatLockdown() then return end
    if not st then st = {} b.nSt = st end
    st.icons, st.disp, st.filter, st.style, st.alpha, st.mine = icons, disp, filter, style, alpha, b.dispelMine
    st.hots, st.track = hots, track
    b.nState = true
    if b.nIcons then pcall(b.nIcons.frame.SetShown, b.nIcons.frame, (hs and hs.icons and on) and true or false) end
    if b.nHots then pcall(b.nHots.frame.SetShown, b.nHots.frame, hots) end
    if b.nTrack then pcall(b.nTrack.frame.SetShown, b.nTrack.frame, track) end
    if b.nDispel then
        pcall(b.nDispel.frame.SetShown, b.nDispel.frame, (hs and hs.dispel and on) and true or false)
        b.nDispel:SetFilter(dispelFilter())
    end
    nativeStyle(b)
end

local function updateAuras(b, unit)
    if b.nIcons or b.nDispel or b.nHots then
        -- elements de l ancien chemin et cases de l apercu : caches une fois
        -- (l apercu les remontre)
        if not b.legacyHidden then
            b.dispel.Show(false)
            b.tint:Hide()
            DL.HideIcon(b)
            for i = 1, ICON_MAX do b.icons[i]:Hide() end
            for i = 1, HOT_MAX do b.hotIcons[i]:Hide() end
            for i = 1, TRACK_MAX do b.trackIcons[i]:Hide() end
            b.legacyHidden = true
        end
        updateNative(b, unit)
        return
    end
    -- mes soins sur la duree, sorts suivis : seul le client les montre
    for i = 1, HOT_MAX do b.hotIcons[i]:Hide() end
    for i = 1, TRACK_MAX do b.trackIcons[i]:Hide() end
    -- surbrillance : couleur du type du premier debuff a dissiper
    local edgeOn, tintOn, iconOn = false, false, false
    b.legacyDispel = false
    if hs and hs.dispel and not b.down and b.dispelMine ~= false then
        local e = findDispel(unit)
        if e then
            b.legacyDispel = true
            local ok, r, g, bl = auraColor(unit, e)
            if ok then
                if hs.dispelStyle ~= "tint" then edgeOn = b.dispel.Color(r, g, bl, DL.EdgeAlpha()) end
                if hs.dispelStyle ~= "border" then
                    tintOn = pcall(b.tint.SetVertexColor, b.tint, r, g, bl, DL.TintAlpha())
                end
            end
            local okI, ic, dn = pcall(function() return e.aura.icon, e.aura.dispelName end)
            if okI then iconOn = DL.ShowIcon(b, (not issecret(dn)) and dn or nil, ic, false) end
        end
    end
    b.dispel.Show(edgeOn)
    b.tint:SetShown(tintOn)
    if not iconOn then DL.HideIcon(b) end
    -- icones : debuffs (tous, ou seulement ceux a dissiper)
    local n = 0
    if hs and hs.icons and not b.down then
        local filter = hs.iconsDispel and dispelFilter() or "HARMFUL"
        local max = math.min(ICON_MAX, hs.iconMax)
        for _, e in ipairs(ns.UnitAuraList(unit, filter, false, 40)) do
            if n >= max then break end
            if not ns.AuraAllowed or ns.AuraAllowed(e.aura, "group") then
                n = n + 1
                setIcon(b.icons[n], unit, e)
                b.icons[n]:Show()
            end
        end
    end
    for i = n + 1, ICON_MAX do b.icons[i]:Hide() end
end

-- icones de role (bouclier, croix, epee) : atlas si le client l a
local ROLE_ATLAS = { TANK = "roleicon-tiny-tank", HEALER = "roleicon-tiny-healer", DAMAGER = "roleicon-tiny-dps" }
local ROLE_COORDS = { TANK = { 0, 19 / 64, 22 / 64, 41 / 64 }, HEALER = { 20 / 64, 39 / 64, 1 / 64, 20 / 64 },
                      DAMAGER = { 20 / 64, 39 / 64, 22 / 64, 41 / 64 } }

local function setRole(t, role)
    local atlas = ROLE_ATLAS[role]
    local okA, info = false, nil
    if C_Texture and C_Texture.GetAtlasInfo then okA, info = pcall(C_Texture.GetAtlasInfo, atlas) end
    if okA and info and t.SetAtlas and pcall(t.SetAtlas, t, atlas) then return end
    t:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES")
    t:SetTexCoord(unpack(ROLE_COORDS[role]))
end

local function updateIcons(b, unit, fake)
    local sz = b.big and 14 or 11
    local x = 3
    -- role puis chef, en haut a gauche, a cheval sur le bord
    local function place(t, on)
        t:SetShown(on and true or false)
        if on then
            t:ClearAllPoints()
            t:SetSize(sz, sz)
            t:SetPoint("CENTER", b, "TOPLEFT", x + sz / 2, 0)
            x = x + sz + 1
        end
    end
    local role
    if fake then
        role = hs and hs.role and fake.role or nil
    elseif hs and hs.role and UnitGroupRolesAssigned then
        local ok, r = pcall(UnitGroupRolesAssigned, unit)
        if ok and not issecret(r) and type(r) == "string" and ROLE_COORDS[r] then role = r end
    end
    if role then setRole(b.roleIcon, role) end
    place(b.roleIcon, role)
    local lead, assist
    if fake then
        lead = hs and hs.leader and fake.lead
        assist = hs and hs.leader and not lead and not b.big and fake.assist
    else
        lead = hs and hs.leader and UF.Flag(UnitIsGroupLeader, unit)
        assist = hs and hs.leader and not lead and IsInRaid() and UF.Flag(UnitIsGroupAssistant, unit)
    end
    if lead then
        b.leadIcon:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
    elseif assist then
        b.leadIcon:SetTexture("Interface\\GroupFrame\\UI-Group-AssistantIcon")
    end
    place(b.leadIcon, lead or assist)
    -- marqueur de raid : numero secret sur ce client, pose par
    -- ns.RaidMark (SetSpriteSheetCell) ; position, taille, decalage et
    -- opacite reglables (16/10)
    local shown = false
    if hs and hs.marker then
        if fake then
            shown = fake.mark and ns.RaidMark(b.markIcon, nil, fake.mark) or false
        else
            shown = ns.RaidMark(b.markIcon, unit)
        end
    end
    if shown then
        ns.UI.PlaceRaidMark(b.markIcon, b, hs.markPos, hs.markSize, hs.markX, hs.markY, hs.markAlpha)
    end
    b.markIcon:SetShown(shown)
end

-- tout ce qui sert aux soigneurs, d un coup
local function updateHealer(b, unit)
    updateHeal(b, unit)
    updateAuras(b, unit)
    updateAggro(b, unit)
    updateIcons(b, unit)
end

-- icones de debuffs : en bas a gauche de la barre de vie (hors combat)
local function layoutIcons(b)
    if not hs then return end
    if b.nIcons then b.nIcons:Apply(iconSpec(b)) end
    if b.nHots then b.nHots:Apply(hotSpec(b)) end
    local s = styleOf(b)
    local sz = math.max(6, math.min(hs.iconSize, s.hp - 2))
    local reg = (ns.FontFile and ns.FontFile("regular")) or STANDARD_TEXT_FONT
    for i = 1, ICON_MAX do
        local f = b.icons[i]
        f:ClearAllPoints()
        f:SetSize(sz, sz)
        f:SetPoint("BOTTOMLEFT", b.hp, "BOTTOMLEFT", 1 + (i - 1) * (sz + 1), 1)
        pcall(f.count.SetFont, f.count, reg, math.max(7, math.floor(sz * 0.6)), "OUTLINE")
    end
    -- mes soins sur la duree (apercu) : memes place et taille que le client
    local hz, top, right, corner = hotGeom(b)
    for i = 1, HOT_MAX do
        local f = b.hotIcons[i]
        local dx = 1 + (i - 1) * (hz + 1)
        f:ClearAllPoints()
        f:SetSize(hz, hz)
        f:SetPoint(corner, b.hp, corner, right and -dx or dx, top and -1 or 1)
        pcall(f.time.SetFont, f.time, reg, math.max(7, math.floor(hz * 0.45)), "OUTLINE")
    end
    -- sorts suivis : le client (vrais cadres), nos cases (apercu), meme place
    applyTrack(b)
    local list = trackList()
    for i = 1, TRACK_MAX do
        local f, t = b.trackIcons[i], list[i]
        if t then
            local sz = t.size or 14
            f:ClearAllPoints()
            f:SetSize(sz, sz)
            f:SetPoint(t.pos or "CENTER", b, t.pos or "CENTER", t.x or 0, t.y or 0)
            pcall(f.time.SetFont, f.time, reg, math.max(7, math.floor(sz * 0.5)), "OUTLINE")
        end
    end
end

---------------------------------------------------------------------------
-- Boutons
---------------------------------------------------------------------------

-- deconnecte : lu seulement s il n est pas secret (secret : connecte)
local function offline(unit)
    local ok, v = pcall(UnitIsConnected, unit)
    if not ok or issecret(v) then return false end
    return not v
end

-- vie : etat (mort, fantome, deconnecte), couleur, barre, texte
local function updateHealth(b, unit)
    local s = styleOf(b)
    local ghost = UF.Flag(UnitIsGhost, unit)
    local dead = not ghost and UF.Flag(UnitIsDead, unit)
    local off = not ghost and not dead and offline(unit)
    -- mort, fantome ou deconnecte : barre grise, rien pour les soigneurs
    b.down = ghost or dead or off
    if b.down then
        b.hp:SetStatusBarColor(0.45, 0.45, 0.45)
    elseif s.color == "theme" then
        local a = ns.COLORS.violet
        b.hp:SetStatusBarColor(a[1], a[2], a[3])
    else
        b.hp:SetStatusBarColor(UF.HealthColor(unit))
    end
    if off then b.name:SetTextColor(0.6, 0.6, 0.6) else b.name:SetTextColor(1, 1, 1) end
    local okC, cur = pcall(UnitHealth, unit)
    local okM, max = pcall(UnitHealthMax, unit)
    if okC and okM then UF.SetBar(b.hp, cur, max) end
    if ghost then
        b.hpText:SetText(L.FRAMES_GHOST)
    elseif dead then
        b.hpText:SetText(L.FRAMES_DEAD)
    elseif off then
        b.hpText:SetText(L.FRAMES_OFFLINE)
    elseif okC and okM then
        UF.SetText(b.hpText, unit, "health", cur, max, s.hpText)
    end
end

-- puissance : barre, texte, couleur
local function updatePower(b, unit)
    local okP, p = pcall(UnitPower, unit)
    local okX, px = pcall(UnitPowerMax, unit)
    if okP and okX then
        UF.SetBar(b.pw, p, px)
        if b.pwText:IsShown() then UF.SetText(b.pwText, unit, "power", p, px, "value") end
    end
    b.pw:SetStatusBarColor(UF.PowerColor(unit))
end

-- vie, mana, textes : le coeur du cadre (nom et niveau compris)
local function updateCore(b, unit)
    local okN, name = pcall(UnitName, unit)
    if okN then
        if issecret(name) then pcall(b.name.SetText, b.name, name) else b.name:SetText(name or "") end
    end
    updateHealth(b, unit)
    updatePower(b, unit)
    local okL, lv = pcall(UnitLevel, unit)
    b.level:SetText(okL and not issecret(lv) and type(lv) == "number" and lv > 0 and lv or "")
end

---------------------------------------------------------------------------
-- Apercu (page des cadres ouverte, ou interface deverrouillee) : chaque
-- cadre montre un membre fictif (b.fakeIndex), rendu avec les vrais
-- reglages : classes, vies, mort / deconnecte, soins entrants, aggro,
-- icones, debuffs et surbrillance de dissipation de chaque type.
---------------------------------------------------------------------------

local PV_CLASSES = { "WARRIOR", "PRIEST", "MAGE", "ROGUE", "DRUID", "PALADIN", "HUNTER", "WARLOCK", "SHAMAN" }
local PV_NAMES = { "Brakka", "Lunelle", "Sylvae", "Ombrelame", "Feuillage", "Thorgrim", "Kaelis", "Morvane",
    "Tonnerre", "Gorlak", "Elyndra", "Pyros", "Silene", "Ronce", "Aldric", "Fennir", "Nyx", "Brume", "Hildra",
    "Oskar", "Velka", "Tamsin", "Draven", "Isolde", "Grimm" }
local PV_HP = { 1, 0.62, 0.85, 0.34, 1, 0.91, 0.15, 0.77, 1, 0.48 }
local PV_DISPEL = { [2] = "Magic", [3] = "Curse", [5] = "Poison", [7] = "Disease", [11] = "Magic", [14] = "Curse",
    [18] = "Poison", [22] = "Disease" }
local PV_ICON = { Magic = "Interface\\Icons\\Spell_Frost_FrostNova", Curse = "Interface\\Icons\\Spell_Shadow_CurseOfSargeras",
    Disease = "Interface\\Icons\\Spell_Shadow_CreepingPlague", Poison = "Interface\\Icons\\Spell_Nature_CorrosiveBreath",
    none = "Interface\\Icons\\Ability_Gouge" }
local PV_HEALERS = { PRIEST = true, DRUID = true, PALADIN = true, SHAMAN = true }
local PV_HOTS = {
    renew = { icon = "Interface\\Icons\\Spell_Holy_Renew", dur = 15, left = 11 },
    rejuv = { icon = "Interface\\Icons\\Spell_Nature_Rejuvenation", dur = 12, left = 7 },
    regrowth = { icon = "Interface\\Icons\\Spell_Nature_ResistNature", dur = 21, left = 16 },
    shield = { icon = "Interface\\Icons\\Spell_Holy_PowerWordShield", dur = 30, left = 24 },
}
local PV_POWER = { WARRIOR = { 0.78, 0.15, 0.15 }, ROGUE = { 1, 0.85, 0.1 } }

local function fakeOf(n)
    local class = PV_CLASSES[(n - 1) % #PV_CLASSES + 1]
    local d = { name = PV_NAMES[n] or ("#" .. n), class = class, max = 4000 + (n * 137) % 2000 }
    d.hp = PV_HP[(n - 1) % #PV_HP + 1]
    d.dead, d.offline = n == 9, n == 17
    d.role = n % 5 == 1 and "TANK" or (PV_HEALERS[class] and "HEALER") or "DAMAGER"
    d.lead, d.assist = n == 1, n == 2
    d.mark = (n == 1 and 8) or (n == 6 and 7) or nil
    d.aggro = n == 1
    d.heal = (n == 4 and 0.3) or (n == 7 and 0.2) or nil
    d.dispel = PV_DISPEL[n]
    d.debuffs = {}
    if d.dispel then d.debuffs[#d.debuffs + 1] = { type = d.dispel, icon = PV_ICON[d.dispel], count = n == 5 and 3 or nil } end
    if n % 4 == 0 then d.debuffs[#d.debuffs + 1] = { icon = PV_ICON.none } end
    if n == 3 then d.debuffs[#d.debuffs + 1] = { type = "Magic", icon = PV_ICON.Magic } end
    d.hots = {}
    if not (d.dead or d.offline) then
        if n % 3 == 1 then d.hots[#d.hots + 1] = PV_HOTS.renew end
        if n % 4 == 2 then
            d.hots[#d.hots + 1] = PV_HOTS.rejuv
            d.hots[#d.hots + 1] = PV_HOTS.regrowth
        end
        if n % 5 == 4 then d.hots[#d.hots + 1] = PV_HOTS.shield end
    end
    d.pw = class == "WARRIOR" and 35 or class == "ROGUE" and 80 or 70
    d.pwMax = 100
    return d
end

local function fakeHpText(mode, cur, max)
    local pct = max > 0 and math.floor(cur / max * 100 + 0.5) or 0
    local function ab(v)
        local ok, a = pcall(AbbreviateNumbers or tostring, v)
        return ok and a or tostring(v)
    end
    if mode == "none" then return "" end
    if mode == "cur" then return ab(cur) end
    if mode == "pct" then return pct .. "%" end
    if mode == "both" then return ab(cur) .. " / " .. ab(max) .. "  " .. pct .. "%" end
    return ab(cur) .. " / " .. ab(max)
end

local function fakeAuras(b, d)
    -- conteneurs du client caches pendant l apercu (hors combat) ; remis par
    -- updateNative (nState oublie) a la fin de l apercu
    if not InCombatLockdown() then
        if b.nIcons then pcall(b.nIcons.frame.SetShown, b.nIcons.frame, false) end
        if b.nHots then pcall(b.nHots.frame.SetShown, b.nHots.frame, false) end
        if b.nTrack then pcall(b.nTrack.frame.SetShown, b.nTrack.frame, false) end
        if b.nDispel then pcall(b.nDispel.frame.SetShown, b.nDispel.frame, false) end
        b.nState, b.nSt = nil, nil
    end
    -- surbrillance : comme en jeu (types de ma classe seulement, sauf
    -- "tous les debuffs dissipables"), avec les vrais reglages d aspect
    local edgeOn, tintOn, iconOn = false, false, false
    local can = not (hs and hs.dispelAll) and ns.Dispel and ns.Dispel.CanDispel
    if hs and hs.dispel and not b.down and d.dispel and (not can or can(d.dispel)) then
        local k = DL.Color(d.dispel)
        if hs.dispelStyle ~= "tint" then edgeOn = b.dispel.Color(k[1], k[2], k[3], DL.EdgeAlpha()) end
        if hs.dispelStyle ~= "border" then
            b.tint:SetVertexColor(k[1], k[2], k[3], DL.TintAlpha())
            tintOn = true
        end
        iconOn = DL.ShowIcon(b, d.dispel, PV_ICON[d.dispel], true)
    end
    b.dispel.Show(edgeOn)
    b.tint:SetShown(tintOn)
    if not iconOn then DL.HideIcon(b) end
    local n = 0
    if hs and hs.icons and not b.down then
        local max = math.min(ICON_MAX, hs.iconMax)
        for _, a in ipairs(d.debuffs) do
            if n >= max then break end
            if not hs.iconsDispel or a.type then
                n = n + 1
                local f = b.icons[n]
                f.tex:SetTexture(a.icon)
                local k = (a.type and DL.Color(a.type)) or NO_TYPE
                f.border:SetVertexColor(k[1], k[2], k[3], 1)
                f.count:SetText(a.count and tostring(a.count) or "")
                f:Show()
            end
        end
    end
    for i = n + 1, ICON_MAX do b.icons[i]:Hide() end
    -- mes soins sur la duree
    local h = 0
    if hs and hs.hots and not b.down then
        local max = math.min(HOT_MAX, hs.hotMax or 3)
        for _, a in ipairs(d.hots) do
            if h >= max then break end
            if a.dur <= (hs.hotDur or 60) then
                h = h + 1
                local f = b.hotIcons[h]
                f.tex:SetTexture(a.icon)
                f.time:SetText(hs.hotTime ~= false and tostring(a.left) or "")
                f:Show()
            end
        end
    end
    for i = h + 1, HOT_MAX do b.hotIcons[i]:Hide() end
    -- sorts suivis : chacun a sa place, sur tous les membres en vie (pour
    -- regler la position d un coup d oeil)
    local list = (hs and hs.trackOn ~= false and not b.down) and trackList() or {}
    for i = 1, TRACK_MAX do
        local f, t = b.trackIcons[i], list[i]
        if t then
            f.tex:SetTexture(trackIcon(t))
            f.time:SetText(t.time ~= false and tostring(4 + (b.fakeIndex or 1) % 9) or "")
            f:Show()
        else
            f:Hide()
        end
    end
end

local function fakeButton(b)
    b.legacyHidden = nil
    local d = fakeOf(b.fakeIndex)
    local s = styleOf(b)
    b.down = d.dead or d.offline
    b.name:SetText(d.name)
    if d.offline then b.name:SetTextColor(0.6, 0.6, 0.6) else b.name:SetTextColor(1, 1, 1) end
    local cur = d.dead and 0 or math.floor(d.max * d.hp)
    UF.SetBar(b.hp, cur, d.max)
    local cr, cg, cb = ns.ClassColor(d.class)
    if b.down then
        b.hp:SetStatusBarColor(0.45, 0.45, 0.45)
    elseif s.color == "theme" then
        local a = ns.COLORS.violet
        b.hp:SetStatusBarColor(a[1], a[2], a[3])
    else
        b.hp:SetStatusBarColor(cr, cg, cb)
    end
    if d.dead then
        b.hpText:SetText(L.FRAMES_DEAD)
    elseif d.offline then
        b.hpText:SetText(L.FRAMES_OFFLINE)
    else
        b.hpText:SetText(fakeHpText(s.hpText, cur, d.max))
    end
    UF.SetBar(b.pw, d.pw, d.pwMax)
    local pc = PV_POWER[d.class] or { 0, 0.44, 0.87 }
    b.pw:SetStatusBarColor(pc[1], pc[2], pc[3])
    if b.pwText:IsShown() then b.pwText:SetText(d.pw .. " / " .. d.pwMax) end
    b.level:SetText("60")
    if hs and hs.heal and not b.down and b.healOk and d.heal then
        b.heal:SetMinMaxValues(0, d.max)
        b.heal:SetValue(math.floor(d.max * d.heal))
        b.heal:Show()
    else
        b.heal:Hide()
    end
    b.aggro.Show((hs and hs.aggro and d.aggro and not b.down) and true or false)
    updateIcons(b, nil, d)
    fakeAuras(b, d)
end

local function update(b)
    if b.fakeIndex then fakeButton(b) return end
    local unit = b:GetAttribute("unit")
    if not unit or not UnitExists(unit) then return end
    updateCore(b, unit)
    updateHealer(b, unit)
end

-- icones de debuffs par le conteneur du client
iconSpec = function(b)
    local s = b and styleOf(b)
    local sz = 14
    if hs and s then sz = math.max(6, math.min(hs.iconSize, s.hp - 2)) end
    local filter = (hs and hs.iconsDispel) and dispelFilter() or "HARMFUL"
    local max = hs and math.min(ICON_MAX, hs.iconMax) or 3
    local cand = {}
    if ns.AurasSpellFilter then cand = ns.AurasSpellFilter("group") end
    return {
        width = sz, height = sz, spacing = 1, perRow = max, max = max, grow = "up", fromRight = false,
        time = "none", countSize = math.max(7, math.floor(sz * 0.6)), noMouse = true,
        anchor = { b and b.hp, "BOTTOMLEFT", 1, 1 },
        groups = { { key = "icons", filter = filter, candidate = cand } },
    }
end

-- mes soins sur la duree (19/10) : les auras utiles que j ai posees sur le
-- membre (HELPFUL|PLAYER) et qui durent au plus hotDur secondes (soins sur
-- la duree, boucliers, benedictions courtes ; le client ecarte aussi les
-- permanentes). Lues et rangees par le client, meme en combat.
hotSpec = function(b)
    local sz, top, right, corner = hotGeom(b)
    local max = hs and math.min(HOT_MAX, hs.hotMax or 3) or 3
    return {
        width = sz, height = sz, spacing = 1, perRow = max, max = max,
        grow = top and "down" or "up", fromRight = right,
        time = (hs and hs.hotTime == false) and "none" or "native",
        countSize = math.max(7, math.floor(sz * 0.6)), noMouse = true,
        anchor = { b and b.hp, corner, right and -1 or 1, top and -1 or 1 },
        groups = { { key = "hots", filter = "HELPFUL|PLAYER", candidate = { maxDuration = (hs and hs.hotDur) or 60 } } },
    }
end

-- surbrillance de dissipation : liseré (4 bords) et teinte, teints par le
-- client selon le type du premier debuff a dissiper
local function buildDispelSlot(b, btn)
    local opts = DL.Opts()
    local function reg(t) if opts then pcall(btn.AddDispelTypeTexture, btn, t, opts) end end
    local e = {}
    for i = 1, 4 do
        e[i] = btn:CreateTexture(nil, "OVERLAY", nil, 6)
        e[i]:SetColorTexture(1, 1, 1, 1)
    end
    DL.LayoutEdges(e, b, DL.EdgeSize(), hs and hs.edgeOut == true)
    local tint = btn:CreateTexture(nil, "ARTWORK")
    tint:SetAllPoints((hs and hs.tintArea == "frame") and b or b.hp)
    tint:SetColorTexture(1, 1, 1, 1)
    -- icone du debuff a dissiper : le client y met l icone et le temps
    local icon = btn:CreateTexture(nil, "OVERLAY", nil, 7)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local edge = btn:CreateTexture(nil, "OVERLAY", nil, 5)
    edge:SetPoint("TOPLEFT", icon, "TOPLEFT", -1, 1)
    edge:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -1)
    local bc = ns.COLORS.border
    edge:SetColorTexture(bc[1], bc[2], bc[3], 1)
    local cd = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
    cd:SetAllPoints(icon)
    cd:SetReverse(true)
    -- symbole du type (atlas du jeu, pose par le client)
    local sym = btn:CreateTexture(nil, "OVERLAY", nil, 7)
    b.nEdges, b.nTint, b.nIcon, b.nIconEdge, b.nIconCd, b.nSym = e, tint, icon, edge, cd, sym
    b.nReg = { e[1], e[2], e[3], e[4], tint }
    b.nColorKey = DL.ColorsKey()
    -- son a l apparition : Groupe regarde si cette case devient visible
    b.nDispelBtn = btn
    -- style pose avant l inscription (la teinte du client vient ensuite)
    nativeStyle(b)
    for i = 1, 4 do reg(e[i]) end
    reg(tint)
    pcall(btn.SetIcon, btn, icon)
    pcall(btn.SetDurationCooldown, btn, cd)
    local style = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
    if style and style.Icon then pcall(btn.AddDispelTypeTexture, btn, sym, { style = style.Icon, showWhenHarmful = true }) end
end

-- forme de la surbrillance d un cadre (hors combat) : liseré, zone de la
-- teinte, icone de l apercu ; textures du client si elles sont permises,
-- et leurs couleurs (reinscription) si le joueur les a changees
function DL.Look(b)
    if not hs or InCombatLockdown() then return end
    local size, out = DL.EdgeSize(), hs.edgeOut == true
    local area = hs.tintArea == "frame" and b or b.hp
    DL.LayoutEdges(b.dispel, b, size, out)
    b.tint:ClearAllPoints()
    b.tint:SetAllPoints(area)
    if b.dIcon then
        DL.PlaceIcon(b.dIcon, b, true)
        DL.CdFont(b.dIconCd, DL.IconSize())
    end
    if not b.nEdges then return end
    local okF, forbidden = pcall(b.nDispelBtn.IsForbidden, b.nDispelBtn)
    if not okF or forbidden then return end
    DL.LayoutEdges(b.nEdges, b, size, out)
    pcall(b.nTint.ClearAllPoints, b.nTint)
    pcall(b.nTint.SetAllPoints, b.nTint, area)
    local time = hs.dIconTime ~= false
    pcall(b.nIconCd.SetHideCountdownNumbers, b.nIconCd, not time)
    pcall(b.nIconCd.SetDrawSwipe, b.nIconCd, time)
    DL.CdFont(b.nIconCd, DL.IconSize())
    local key = DL.ColorsKey()
    if b.nColorKey ~= key then
        local opts = DL.Opts()
        if opts then
            for _, t in ipairs(b.nReg) do
                pcall(b.nDispelBtn.RemoveDispelTypeTexture, b.nDispelBtn, t)
                pcall(b.nDispelBtn.AddDispelTypeTexture, b.nDispelBtn, t, opts)
            end
        end
        b.nColorKey = key
    end
    nativeStyle(b)
end

-- style choisi (liseré / teinte / les deux) : par l opacite de la couleur
-- de base de nos textures (SetColorTexture). Le client colore lui-meme les
-- textures inscrites et rend secretes leur transparence et leur teinte
-- (AddSecretAspect Alpha / VertexColor) : un SetAlpha de l addon y est
-- refuse sans bruit (20/10 : teinte opaque, nom et vie caches). La couleur
-- de base reste a nous ; le client la multiplie par la couleur du type.
-- Le bouton du client (et nos textures posees dessus) peut etre interdit
-- aux addons (11/10 : "Attempt to access forbidden object" sur raid9, au
-- passage du pilote d etat) : on n y touche pas ; l opacite voulue est
-- reprise au passage suivant.
local function setAlphaSafe(t, a)
    local okF, forbidden = pcall(t.IsForbidden, t)
    if not okF or forbidden then return end
    pcall(t.SetColorTexture, t, 1, 1, 1, a)
end

nativeStyle = function(b)
    if not (hs and b.nEdges) then return end
    local okF, forbidden = pcall(b.nDispelBtn.IsForbidden, b.nDispelBtn)
    if not okF or forbidden then return end
    -- repartition en raid (Dissipation) : rien sur les groupes des autres
    local mine = b.dispelMine ~= false
    local edge = (mine and hs.dispelStyle ~= "tint") and DL.EdgeAlpha() or 0
    for i = 1, 4 do setAlphaSafe(b.nEdges[i], edge) end
    setAlphaSafe(b.nTint, (mine and hs.dispelStyle ~= "border") and DL.TintAlpha() or 0)
    -- icone ou symbole du type : a sa place, ou 0,001 px
    local aura, sym = mine and hs.dIcon == "aura", mine and hs.dIcon == "type"
    DL.PlaceIcon(b.nIcon, b, aura)
    DL.PlaceIcon(b.nSym, b, sym)
    if b.nIconEdge then pcall(b.nIconEdge.SetAlpha, b.nIconEdge, aura and 1 or 0) end
end

-- mes groupes (repartition du module Dissipation), hors combat
local function refreshMine()
    for _, b in pairs(buttons) do
        local mine = true
        if ns.Dispel and ns.Dispel.IsMine and not b.fakeIndex then mine = ns.Dispel.IsMine(b.realUnit) end
        b.dispelMine = mine
    end
end

-- Son d alerte : la case "debuff a dissiper" d un cadre vient d apparaitre
-- (visibilite de notre cadre, aucune aura lue : marche en combat)
local function dispelShown(b)
    if b.nDispelBtn then
        local ok, v = pcall(b.nDispelBtn.IsVisible, b.nDispelBtn)
        if ok and not issecret(v) then return v and true or false end
        return false
    end
    return b.legacyDispel and true or false
end

local function checkAlerts()
    if not (hs and hs.dispel and ns.Dispel and ns.Dispel.Alert) then return end
    for _, b in pairs(buttons) do
        local on = false
        if not b.fakeIndex and not b.down and b.dispelMine ~= false and b:IsVisible() then on = dispelShown(b) end
        if on and not b.alerted then ns.Dispel.Alert(b:GetAttribute("unit")) end
        b.alerted = on
    end
end

local dispelPending = false
-- reglages de dissipation ou repartition changes (module Dissipation)
function ns.GroupDispelRefresh()
    if InCombatLockdown() then
        dispelPending = true
    else
        dispelPending = false
        dispelCurve = nil   -- couleurs peut-etre changees
        refreshMine()
        for _, b in pairs(buttons) do
            b.nState, b.nSt = nil, nil
            DL.Look(b)
        end
    end
    for _, b in pairs(buttons) do
        if b:IsVisible() then update(b) end
    end
end

local function makeButton(parent, unit, big)
    local b = CreateFrame("Button", "CorpUI" .. unit .. "Frame", parent, "SecureActionButtonTemplate")
    b:SetSize(100, 30)
    b:SetAttribute("unit", unit)
    b:SetAttribute("type1", "target")
    b:SetAttribute("type2", "togglemenu")
    -- modele d action (et non "unite") : le modele "unite" passe chaque clic par
    -- les raccourcis de clic de Blizzard, qui ignorent ou bloquent nos reglages
    -- (Maj+clic "cibler" abandonne). Appui ET relachement : il agit a l appui
    -- si l option du jeu "action a l appui" est active.
    b:RegisterForClicks("AnyUp", "AnyDown")
    ns.RegisterUnitButton(b)
    UF.HoverTooltip(b)
    b.realUnit = unit
    b.big = big
    ns.UI.Skin(b, 0.9, big)
    -- tailles et positions : sizeButton (meme modele que les cadres d unite)
    b.hp = UF.Bar(b, 10)
    b.pw = UF.Bar(b, 3)
    local lv = b.hp:GetFrameLevel() or 1
    -- soins entrants : barre accrochee au bout du remplissage de la vie, dans
    -- un cadre qui la coupe au bord de la barre de vie
    b.healClip = CreateFrame("Frame", nil, b.hp)
    b.healClip:SetAllPoints(b.hp)
    b.healClip:SetFrameLevel(lv + 1)
    if b.healClip.SetClipsChildren then b.healClip:SetClipsChildren(true) end
    b.heal = CreateFrame("StatusBar", nil, b.healClip)
    b.heal:SetStatusBarTexture(ns.BAR_TEXTURE)
    b.heal:SetStatusBarColor(0.1, 0.9, 0.4, 0.55)
    b.heal:SetMinMaxValues(0, 1)
    b.heal:SetValue(0)
    b.heal:Hide()
    local fill = b.hp.GetStatusBarTexture and b.hp:GetStatusBarTexture()
    if fill then
        b.heal:SetPoint("TOPLEFT", fill, "TOPRIGHT", 0, 0)
        b.heal:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT", 0, 0)
        b.healOk = true
    end
    -- textes au-dessus des soins entrants ; teinte de dissipation dessous
    b.txt = CreateFrame("Frame", nil, b.hp)
    b.txt:SetAllPoints(b.hp)
    b.txt:SetFrameLevel(lv + 3)
    b.tint = b.txt:CreateTexture(nil, "BACKGROUND")
    b.tint:SetAllPoints(b.hp)
    b.tint:SetColorTexture(1, 1, 1, 1)
    b.tint:Hide()
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.name:SetWordWrap(false)
    b.name:SetJustifyH("LEFT")
    b.level = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.hpText = b.txt:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.pwText = b.pw:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.pwText:SetPoint("CENTER")
    b.pwText:Hide()
    -- calque du dessus : liserés, icones (enfants du bouton, jamais l inverse)
    b.ov = CreateFrame("Frame", nil, b)
    b.ov:SetAllPoints(b)
    b.ov:SetFrameLevel(lv + 5)
    b.dispel = makeEdge(b.ov, false, 2, 6)
    -- icone de la surbrillance : apercu et ancien chemin (le vrai : le client)
    b.dIcon = b.ov:CreateTexture(nil, "OVERLAY", nil, 7)
    b.dIcon:Hide()
    b.dIconEdge = b.ov:CreateTexture(nil, "OVERLAY", nil, 5)
    b.dIconEdge:SetPoint("TOPLEFT", b.dIcon, "TOPLEFT", -1, 1)
    b.dIconEdge:SetPoint("BOTTOMRIGHT", b.dIcon, "BOTTOMRIGHT", 1, -1)
    local ic = ns.COLORS.border
    b.dIconEdge:SetColorTexture(ic[1], ic[2], ic[3], 1)
    b.dIconEdge:Hide()
    b.dIconCd = CreateFrame("Cooldown", nil, b.ov, "CooldownFrameTemplate")
    b.dIconCd:SetAllPoints(b.dIcon)
    b.dIconCd:SetReverse(true)
    b.dIconCd:Hide()
    b.aggro = makeEdge(b.ov, true, 2, 7)
    b.aggro.Color(1, 0.1, 0.1, 1)
    b.roleIcon = b.ov:CreateTexture(nil, "OVERLAY")
    b.roleIcon:Hide()
    b.leadIcon = b.ov:CreateTexture(nil, "OVERLAY")
    b.leadIcon:Hide()
    b.markIcon = b.ov:CreateTexture(nil, "OVERLAY")
    b.markIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    b.markIcon:SetPoint("CENTER", b, "TOP", 0, 0)
    b.markIcon:Hide()
    -- icones de debuffs, creees d avance (rien a creer en combat)
    b.icons = {}
    for i = 1, ICON_MAX do
        local f = CreateFrame("Frame", nil, b.ov)
        f:SetSize(14, 14)
        f.border = f:CreateTexture(nil, "BACKGROUND")
        f.border:SetAllPoints()
        f.border:SetColorTexture(1, 1, 1, 1)
        f.tex = f:CreateTexture(nil, "ARTWORK")
        f.tex:SetPoint("TOPLEFT", 1, -1)
        f.tex:SetPoint("BOTTOMRIGHT", -1, 1)
        f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        f.count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.count:SetPoint("BOTTOMRIGHT", 1, -1)
        f:Hide()
        b.icons[i] = f
    end
    -- mes soins sur la duree : cases de l apercu (le vrai passe par le client)
    b.hotIcons = {}
    local bc = ns.COLORS.border
    for i = 1, HOT_MAX do
        local f = CreateFrame("Frame", nil, b.ov)
        f:SetSize(12, 12)
        f.border = f:CreateTexture(nil, "BACKGROUND")
        f.border:SetPoint("TOPLEFT", -1, 1)
        f.border:SetPoint("BOTTOMRIGHT", 1, -1)
        f.border:SetColorTexture(bc[1], bc[2], bc[3], 1)
        f.tex = f:CreateTexture(nil, "ARTWORK")
        f.tex:SetAllPoints()
        f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        f.time = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.time:SetPoint("CENTER", 0, 0)
        f:Hide()
        b.hotIcons[i] = f
    end
    -- sorts suivis : cases de l apercu (le vrai passe par le client)
    b.trackIcons = {}
    for i = 1, TRACK_MAX do
        local f = CreateFrame("Frame", nil, b.ov)
        f:SetSize(14, 14)
        f:SetFrameLevel(b.ov:GetFrameLevel() + 2)
        f.border = f:CreateTexture(nil, "BACKGROUND")
        f.border:SetPoint("TOPLEFT", -1, 1)
        f.border:SetPoint("BOTTOMRIGHT", 1, -1)
        f.border:SetColorTexture(bc[1], bc[2], bc[3], 1)
        f.tex = f:CreateTexture(nil, "ARTWORK")
        f.tex:SetAllPoints()
        f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        f.time = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.time:SetPoint("CENTER", 0, 0)
        f:Hide()
        b.trackIcons[i] = f
    end
    -- en combat, seul le client peut lire les auras : conteneurs a lui
    -- (icones + surbrillance de dissipation), habilles par nous
    if ns.NativeAuras then
        b.nIcons = ns.NativeAuras(b.ov, unit, iconSpec(b))
        b.nHots = ns.NativeAuras(b.ov, unit, hotSpec(b))
        if ns.NativeAuraSlots then b.nTrack = ns.NativeAuraSlots(b.ov, unit, TRACK_MAX) end
        b.nDispel = ns.NativeAuraSlot(b.ov, unit, "HARMFUL|RAID", function(btn) buildDispelSlot(b, btn) end)
        b.nUnit = unit
    end
    DL.Look(b)
    b:SetScript("OnShow", update)
    buttons[unit] = b
    return b
end

---------------------------------------------------------------------------
-- Disposition (hors combat)
---------------------------------------------------------------------------

-- hauteur d un cadre : bandeau du nom + vie + mana (+ liseré interieur)
local function frameHeight(s)
    return s.top + s.hp + (s.power > 0 and (s.power + 1) or 0) + 2
end

-- tailles, textes et polices d un bouton selon son reglage. Bandeau du nom
-- de moins de 8 px : le nom passe dans la barre de vie (style raid).
local function sizeButton(b, s)
    b:SetSize(s.width, frameHeight(s))
    b.hp:ClearAllPoints()
    b.hp:SetPoint("TOPLEFT", 1, -(s.top + 1))
    b.hp:SetPoint("TOPRIGHT", -1, -(s.top + 1))
    b.hp:SetHeight(s.hp)
    b.pw:ClearAllPoints()
    b.pw:SetPoint("TOPLEFT", b.hp, "BOTTOMLEFT", 0, -1)
    b.pw:SetPoint("TOPRIGHT", b.hp, "BOTTOMRIGHT", 0, -1)
    b.pw:SetHeight(math.max(1, s.power))
    b.pw:SetShown(s.power > 0)
    b.heal:SetWidth(math.max(1, s.width - 2))
    layoutIcons(b)
    local strip = s.top >= 8
    b.name:SetParent(strip and b or b.txt)
    b.name:SetDrawLayer("OVERLAY", 7)
    b.name:ClearAllPoints()
    b.hpText:ClearAllPoints()
    if strip then
        local y = -math.max(1, math.floor((s.top - s.nameSize) / 2))
        b.name:SetPoint("TOPLEFT", 4, y)
        b.name:SetPoint("RIGHT", -30, 0)
        b.level:ClearAllPoints()
        b.level:SetPoint("TOPRIGHT", -4, y - 1)
        b.level:Show()
        b.hpText:SetPoint("CENTER")
    else
        b.name:SetPoint("TOPLEFT", 3, -2)
        b.name:SetPoint("RIGHT", -3, 0)
        b.level:Hide()
        b.hpText:SetPoint("BOTTOMRIGHT", -3, 2)
    end
    local bold = (ns.FontFile and ns.FontFile("bold")) or STANDARD_TEXT_FONT
    local reg = (ns.FontFile and ns.FontFile("regular")) or STANDARD_TEXT_FONT
    pcall(b.name.SetFont, b.name, bold, s.nameSize, strip and "" or "OUTLINE")
    pcall(b.level.SetFont, b.level, reg, math.max(8, s.nameSize - 2), "")
    pcall(b.hpText.SetFont, b.hpText, reg, s.valueSize, "OUTLINE")
    pcall(b.pwText.SetFont, b.pwText, reg, math.max(7, s.valueSize - 2), "OUTLINE")
    b.pwText:SetShown(s.powerText and s.power >= 6)
    if b:IsVisible() then update(b) end
end

-- cadres du groupe dans l ordre : le joueur d abord s il y est (05/11),
-- puis party1 a party4 (toujours remplis dans l ordre : pas de trou)
local function partyButtons()
    local list = {}
    if db.partyPlayer then list[1] = buttons.player end
    for i = 1, 4 do list[#list + 1] = buttons["party" .. i] end
    return list
end

-- groupe : quatre cadres (cinq avec le joueur) en colonne ou en ligne
local function layoutParty()
    if InCombatLockdown() then layoutPending = true return end
    local s = db.partyStyle
    local h = frameHeight(s)
    local across = s.orient == "horizontal"
    local list = partyButtons()
    for i, b in ipairs(list) do
        sizeButton(b, s)
        b:ClearAllPoints()
        if across then
            b:SetPoint("TOPLEFT", party, "TOPLEFT", (i - 1) * (s.width + s.spacing), 0)
        else
            b:SetPoint("TOPLEFT", party, "TOPLEFT", 0, -(i - 1) * (h + s.spacing))
        end
    end
    local n = #list
    if across then
        party:SetSize(n * s.width + (n - 1) * s.spacing, h)
    else
        party:SetSize(s.width, n * h + (n - 1) * s.spacing)
    end
end

-- rosterOnly (changement de groupe) : tailles et polices ne dependent pas
-- du groupe, seules les places suivent les sous-groupes, et seulement s ils
-- ont change
local lastGroup = {}
local function layoutRaid(rosterOnly)
    if InCombatLockdown() then layoutPending = true return end
    if rosterOnly and layoutPending then rosterOnly = false end
    layoutPending = false
    local s = db.raidStyle
    -- groupes en colonnes (un groupe = une colonne) ou en lignes
    local rows = s.groups == "rows"
    local stepX, stepY = s.width + s.spacing, frameHeight(s) + s.spacing
    if rows then
        raid:SetSize(5 * stepX - s.spacing, 8 * stepY - s.spacing)
    else
        raid:SetSize(8 * stepX - s.spacing, 5 * stepY - s.spacing)
    end
    local count = {}
    local same = rosterOnly
    local groups = {}
    for i = 1, 40 do
        local g = 1
        if IsInRaid() and not ns.PreviewOn("raid") and not ns.moversShown then
            local _, _, subgroup = GetRaidRosterInfo(i)
            g = (subgroup and not issecret(subgroup)) and subgroup or math.ceil(i / 5)
        else
            g = math.ceil(i / 5)
        end
        groups[i] = g
        if lastGroup[i] ~= g then same = false end
    end
    if same then refreshMine() return end
    for i = 1, 40 do
        local b = buttons["raid" .. i]
        local g = groups[i]
        lastGroup[i] = g
        -- (hors raid : apercu, deverrouillage, rangement par paquets de 5)
        count[g] = (count[g] or 0) + 1
        if not rosterOnly then sizeButton(b, s) end
        b:ClearAllPoints()
        if rows then
            b:SetPoint("TOPLEFT", raid, "TOPLEFT", (count[g] - 1) * stepX, -(g - 1) * stepY)
        else
            b:SetPoint("TOPLEFT", raid, "TOPLEFT", (g - 1) * stepX, -(count[g] - 1) * stepY)
        end
    end
    refreshMine()
end

local function watch(b, on)
    if on then RegisterUnitWatch(b) else UnregisterUnitWatch(b) end
end

-- Pilote de visibilite ou apercu
local previewing = false     -- apercu : tous les cadres montrent "player"

local function applyVisibility()
    if InCombatLockdown() then layoutPending = true return end
    local partyOn, raidOn = db.showParty, db.showRaid
    UnregisterStateDriver(party, "visibility")
    UnregisterStateDriver(raid, "visibility")
    -- deverrouiller l interface montre les deux, pour pouvoir les placer
    local showParty = ns.PreviewOn("party") or ns.moversShown
    local showRaid = ns.PreviewOn("raid") or ns.moversShown
    previewing = (showParty or showRaid) and true or false
    if showParty or showRaid then
        party:SetShown(partyOn and showParty)
        raid:SetShown(raidOn and showRaid)
        for unit, b in pairs(buttons) do
            watch(b, false)
            b:SetAttribute("unit", "player")
            local n = tonumber(unit:match("%d+")) or 1
            if unit == "player" then
                -- le joueur : membre fictif 1, s il est dans le groupe
                b:SetShown(db.partyPlayer and true or false)
                b.fakeIndex = 1
            else
                b:SetShown(not unit:find("^raid") or n <= 25)
                -- membre fictif (le groupe : 2 a 5, le 1 etant le joueur)
                b.fakeIndex = b.big and (n + 1) or n
            end
            update(b)
        end
    else
        for unit, b in pairs(buttons) do
            b.fakeIndex = nil
            b:SetAttribute("unit", b.realUnit)
            -- le joueur dans le groupe : seulement si la case est cochee
            local on = unit ~= "player" or db.partyPlayer
            watch(b, on and true or false)
            if not on then b:Hide() end
        end
        if partyOn then
            RegisterStateDriver(party, "visibility", "[group:raid] hide; [group:party] show; hide")
        else
            party:Hide()
        end
        if raidOn then
            RegisterStateDriver(raid, "visibility", "[group:raid] show; hide")
        else
            raid:Hide()
        end
    end
    layoutParty()
    layoutRaid()
    if db.hideBlizzard or db.blizzardHidden then
        ns.HideBlizzard({ "PartyFrame", "CompactPartyFrame", "CompactRaidFrameContainer", "CompactRaidFrameManager" },
            db.hideBlizzard)
        db.blizzardHidden = db.hideBlizzard
    end
end

local function build()
    db.partyPos = db.partyPos or { point = "TOPLEFT", x = 30, y = -220 }
    db.raidPos = db.raidPos or { point = "TOPLEFT", x = 30, y = -440 }
    -- premiere version : raid et groupe au meme endroit, impossibles a separer
    -- une fois deverrouilles ; on decale le raid s il n a jamais ete deplace
    if db.raidPos.point == "TOPLEFT" and db.raidPos.y == -220 and not db.raidPos.rel then db.raidPos.y = -440 end

    party = CreateFrame("Frame", "CorpUIParty", UIParent, "SecureHandlerStateTemplate")
    party:SetSize(PARTY_W, 4 * (PARTY_H + 6))
    ns.ApplyPos(party, db.partyPos)
    for i = 1, 4 do makeButton(party, "party" .. i, true) end
    -- le joueur, en tete du groupe si la case est cochee (05/11) ; cree
    -- toujours (pas de cadre securise a creer plus tard, en combat)
    makeButton(party, "player", true)
    ns.UI.Mover(party, db.partyPos, L.MOD_GROUP .. " - " .. L.GROUP_PARTY, nil,
        function() if ns.OpenFrames then ns.OpenFrames("party") end end)

    raid = CreateFrame("Frame", "CorpUIRaid", UIParent, "SecureHandlerStateTemplate")
    raid:SetSize(8 * (RAID_W + RAID_GAP), 5 * (RAID_H + RAID_GAP))
    ns.ApplyPos(raid, db.raidPos)
    for i = 1, 40 do makeButton(raid, "raid" .. i, false) end
    ns.UI.Mover(raid, db.raidPos, L.MOD_GROUP .. " - " .. L.GROUP_RAID, nil,
        function() if ns.OpenFrames then ns.OpenFrames("raid") end end)

    applyVisibility()
end

---------------------------------------------------------------------------
-- Fenetre d options
---------------------------------------------------------------------------

-- Sections de l editeur des cadres (Cadres/Editeur.lua) : groupe ou raid,
-- puis les reglages pour les soigneurs (communs aux deux)
ns.FramesOpt = ns.FramesOpt or {}

local HP_TEXTS = { "both", "value", "pct", "cur", "none" }

function ns.FramesOpt.Group(parent, y, which)
    local raidMode = which == "raid"
    local function t() return raidMode and db.raidStyle or db.partyStyle end
    -- afficher / masquer et disposition : refuses en combat (cadres securises)
    local form = ns.UI.Form(parent, y, function()
        if InCombatLockdown() then ns.Say(L.COMBAT_BLOCKED) return end
        applyVisibility()
    end)
    form:Check(raidMode and L.GROUP_OPT_RAID or L.GROUP_OPT_PARTY,
        function() return db[raidMode and "showRaid" or "showParty"] end,
        function(v) db[raidMode and "showRaid" or "showParty"] = v end)
    if not raidMode then
        form:Check(L.GROUP_OPT_PLAYER, function() return db.partyPlayer end, function(v) db.partyPlayer = v end)
    end
    form:Check(L.GROUP_OPT_BLIZZ, function() return db.hideBlizzard end, function(v) db.hideBlizzard = v end)
    form:Header(raidMode and L.GROUP_RAID_HEAD or L.GROUP_PARTY_HEAD)
    form:Columns(2)
    if raidMode then
        form:Cycle(L.GROUP_GROUPS, { "columns", "rows" }, { columns = L.GROUP_COLUMNS, rows = L.GROUP_ROWS },
            function() return t().groups end, function(v) t().groups = v end)
    else
        form:Cycle(L.GROUP_ORIENT, { "vertical", "horizontal" }, { vertical = L.GROUP_VERTICAL, horizontal = L.GROUP_HORIZONTAL },
            function() return t().orient end, function(v) t().orient = v end)
    end
    local function num(fmt, key, lo, hi, step)
        form:Number(fmt, function() return t()[key] end, function(v) t()[key] = v end, lo, hi, step)
    end
    num(L.FRAMES_WIDTH, "width", 40, 400, 2)
    num(L.FRAMES_TOP, "top", 0, 40)
    num(L.FRAMES_HP_H, "hp", 6, 80)
    num(L.FRAMES_PW_H, "power", 0, 30)
    num(L.BARS_SPACING, "spacing", 0, 40)
    num(L.FRAMES_NAME_SIZE, "nameSize", 7, 24)
    num(L.FRAMES_VALUE_SIZE, "valueSize", 7, 24)
    form:Cycle(L.FRAMES_HP_TEXT, HP_TEXTS, { both = L.FRAMES_TXT_BOTH, value = L.FRAMES_TXT_VALUE, pct = L.FRAMES_TXT_PCT,
        cur = L.FRAMES_TXT_CUR, none = L.FRAMES_TXT_NONE }, function() return t().hpText end, function(v) t().hpText = v end)
    form:Cycle(L.FRAMES_HP_COLOR, { "class", "theme" }, { class = L.FRAMES_COLOR_CLASS, theme = L.FRAMES_COLOR_THEME },
        function() return t().color end, function(v) t().color = v end)
    form:Check(L.FRAMES_PW_TEXT, function() return t().powerText end, function(v) t().powerText = v end)
    form:EndColumns()
    local tip = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    tip:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, form.y - 4)
    tip:SetWidth(420)
    tip:SetJustifyH("LEFT")
    tip:SetText(L.GROUP_STYLE_HINT)
    form:Gap(30)
    parent:HookScript("OnShow", function() form:Refresh() end)
    return form.y
end

-- pour les soigneurs : reglages communs au groupe et au raid. Rien de
-- protege ici : applique tout de suite, meme en combat (sauf la taille
-- des icones, reprise a la sortie du combat).
function ns.FramesOpt.Healers(parent, y)
    local heal = ns.UI.Form(parent, y, function()
        if InCombatLockdown() then
            layoutPending = true
        else
            for _, b in pairs(buttons) do layoutIcons(b) end
        end
        for _, b in pairs(buttons) do if b:IsVisible() then update(b) end end
    end)
    local function hcheck(text, key)
        heal:Check(text, function() return hs[key] end, function(v) hs[key] = v end)
    end
    heal:Header(L.GROUP_HEAL_HEAD)
    heal:Columns(2)
    hcheck(L.GROUP_HEAL_PRED, "heal")
    hcheck(L.GROUP_HEAL_AGGRO, "aggro")
    hcheck(L.GROUP_HEAL_ROLE, "role")
    hcheck(L.GROUP_HEAL_LEADER, "leader")
    heal:Number(L.GROUP_RANGE_ALPHA, function() return hs.rangeAlpha or 45 end, function(v) hs.rangeAlpha = v end, 0, 100, 5)
    heal:EndColumns()
    -- icone de raid : la case, puis place, taille, decalage, opacite (16/10)
    heal:Header(L.FRAMES_MARK_HEAD)
    hcheck(L.FRAMES_MARK_SHOW, "marker")
    heal:Columns(2)
    local posNames = {}
    for _, p in ipairs(ns.RAID_MARK_POS) do posNames[p] = L["MARK_POS_" .. p:upper()] end
    heal:Cycle(L.FRAMES_MARK_POS, ns.RAID_MARK_POS, posNames,
        function() return hs.markPos or "top" end, function(v) hs.markPos = v end)
    heal:Number(L.FRAMES_MARK_SIZE, function() return hs.markSize end, function(v) hs.markSize = v end, 8, 40)
    heal:Number(L.FRAMES_MARK_X, function() return hs.markX end, function(v) hs.markX = v end, -60, 60)
    heal:Number(L.FRAMES_MARK_Y, function() return hs.markY end, function(v) hs.markY = v end, -60, 60)
    heal:Number(L.FRAMES_MARK_ALPHA, function() return hs.markAlpha end, function(v) hs.markAlpha = v end, 10, 100, 5)
    heal:EndColumns()
    heal:Header(L.GROUP_ICONS_HEAD)
    heal:Columns(2)
    hcheck(L.GROUP_HEAL_ICONS, "icons")
    hcheck(L.GROUP_HEAL_ICONS_DISPEL, "iconsDispel")
    heal:Number(L.GROUP_HEAL_ICON_MAX, function() return hs.iconMax end, function(v) hs.iconMax = v end, 1, ICON_MAX)
    heal:Number(L.GROUP_HEAL_ICON_SIZE, function() return hs.iconSize end, function(v) hs.iconSize = v end, 8, 30)
    heal:EndColumns()
    -- la grande icone du debuff a dissiper se regle dans Dissipation
    if ns.ModuleOn("dissipation") and ns.AddonLoaded and ns.AddonLoaded("CorpUI_Dissipation") then
        heal:Note(string.format(L.GROUP_ICONS_NOTE, L.PAGE_RAIDCARE, L.MOD_DISPEL))
    end
    -- mes soins sur la duree (19/10)
    heal:Header(L.GROUP_HOTS_HEAD)
    heal:Columns(2)
    hcheck(L.GROUP_HOTS, "hots")
    hcheck(L.GROUP_HOTS_TIME, "hotTime")
    local cornerNames = {}
    for _, p in ipairs(HOT_CORNERS) do cornerNames[p] = L["GROUP_CORNER_" .. p:upper()] end
    heal:Cycle(L.GROUP_HOTS_POS, HOT_CORNERS, cornerNames,
        function() return hs.hotPos or "topright" end, function(v) hs.hotPos = v end)
    heal:Number(L.GROUP_HOTS_MAX, function() return hs.hotMax end, function(v) hs.hotMax = v end, 1, HOT_MAX)
    heal:Number(L.GROUP_HEAL_ICON_SIZE, function() return hs.hotSize end, function(v) hs.hotSize = v end, 8, 30)
    heal:Number(L.GROUP_HOTS_DUR, function() return hs.hotDur end, function(v) hs.hotDur = v end, 5, 300, 5)
    heal:EndColumns()
    local hotTip = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hotTip:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, heal.y - 4)
    hotTip:SetWidth(420)
    hotTip:SetJustifyH("LEFT")
    hotTip:SetText(L.GROUP_HOTS_HINT)
    heal:Gap(30)
    -- sorts suivis (10/11) : un sort precis par icone, placee au pixel ;
    -- liste de la classe du personnage
    local className, classTok = UnitClass("player")
    heal:Header(string.format(L.GROUP_TRACK_HEAD, type(className) == "string" and className or "?"))
    hcheck(L.GROUP_TRACK_ON, "trackOn")
    local sel = 1                      -- sort regle
    local function cur() return trackList()[sel] end
    local function label(t)
        return "|T" .. trackIcon(t) .. ":14:14:0:0:64:64:5:59:5:59|t " .. t.name
    end
    local function added(t, why)
        if t then
            for i, x in ipairs(trackList()) do if x == t then sel = i end end
            ns.Say(string.format(L.GROUP_TRACK_ADDED, t.name))
        else
            ns.Say(why == "full" and string.format(L.GROUP_TRACK_FULL, TRACK_MAX) or L.GROUP_TRACK_UNKNOWN)
        end
        heal.Changed()
    end
    -- ajout : nom ou numero tape, ou sort glisse du grimoire
    local y0 = heal.y
    local edit = ns.UI.EditBox(parent, 150, 22)
    edit:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, y0 - 2)
    edit:SetMaxLetters(60)
    local ph = edit:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ph:SetPoint("LEFT", 6, 0)
    ph:SetText(L.GROUP_TRACK_INPUT)
    local function syncPh() ph:SetShown((edit:GetText() or "") == "" and not edit:HasFocus()) end
    edit:HookScript("OnEditFocusGained", syncPh)
    edit:HookScript("OnEditFocusLost", syncPh)
    edit:SetScript("OnTextChanged", syncPh)
    local function addTyped()
        local text = strtrim(edit:GetText() or "")
        edit:SetText("")
        edit:ClearFocus()
        if text == "" then return end
        local id = tonumber(text)
        added(trackAdd(id, not id and text or nil, "HELPFUL", true))
    end
    edit:SetScript("OnEnterPressed", addTyped)
    local function dropSpell()
        local ok, kind, a, b2, c = pcall(GetCursorInfo)
        if not ok or kind ~= "spell" then return end
        local id = c
        if not id and C_SpellBook and C_SpellBook.GetSpellBookItemInfo then
            local okI, info = pcall(C_SpellBook.GetSpellBookItemInfo, a, b2)
            if okI and type(info) == "table" then id = info.spellID end
        end
        ClearCursor()
        if type(id) == "number" and not issecret(id) then added(trackAdd(id, nil, "HELPFUL", true)) end
    end
    edit:SetScript("OnReceiveDrag", dropSpell)
    edit:HookScript("OnMouseDown", dropSpell)
    local addBtn = ns.UI.Button(parent, L.GROUP_TRACK_ADD, 70, addTyped)
    addBtn:SetPoint("LEFT", edit, "RIGHT", 6, 0)
    -- ou une aura de la cible (sinon du joueur), ou une suggestion de la classe
    local function auraEntry(id, name, kind, mine, icon)
        local tex = (type(icon) == "number" or type(icon) == "string") and not issecret(icon) and icon
            or "Interface\\Icons\\INV_Misc_QuestionMark"
        local txt = "|T" .. tex .. ":14:14:0:0:64:64:5:59:5:59|t " .. name
        if kind == "HARMFUL" then txt = txt .. " |cffff7070(" .. L.GROUP_TRACK_DEBUFF .. ")|r" end
        return { value = { id = id, name = name, kind = kind, mine = mine, icon = tex }, text = txt }
    end
    local function pickOptions()
        local out = { width = 260 }
        local unit = "player"
        if UnitExists("target") then
            local okA, can = pcall(UnitCanAssist, "player", "target")
            if okA and can == true then unit = "target" end
        end
        local okN, uname = pcall(UnitName, unit)
        out[#out + 1] = { title = true, text = string.format(L.GROUP_TRACK_FROM,
            (okN and type(uname) == "string" and not issecret(uname)) and uname or "?") }
        local n = 0
        if InCombatLockdown() then
            out[#out + 1] = { title = true, text = L.GROUP_TRACK_COMBAT }
        elseif C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            for _, kind in ipairs({ "HELPFUL", "HARMFUL" }) do
                for i = 1, 40 do
                    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, kind)
                    if not ok or type(a) ~= "table" then break end
                    local okR, name, id, icon, src = pcall(function() return a.name, a.spellId, a.icon, a.sourceUnit end)
                    if okR and type(name) == "string" and not issecret(name) and type(id) == "number" and not issecret(id) then
                        local mine = false
                        if type(src) == "string" and not issecret(src) then
                            local okU, same = pcall(UnitIsUnit, src, "player")
                            mine = okU and same == true
                        end
                        out[#out + 1] = auraEntry(id, name, kind, mine, icon)
                        n = n + 1
                    end
                end
            end
            if n == 0 then out[#out + 1] = { title = true, text = L.GROUP_TRACK_NONE } end
        end
        local sug = TRACK_SUGGEST[classTok]
        if sug then
            out[#out + 1] = { title = true, text = L.GROUP_TRACK_SUGGEST }
            for _, s in ipairs(sug) do
                local name = ns.SpellName(s[1])
                if type(name) == "string" and not issecret(name) then
                    out[#out + 1] = auraEntry(s[1], name, s[2], s[2] == "HELPFUL", ns.SpellIcon and ns.SpellIcon(s[1]))
                end
            end
        end
        return out
    end
    local pick = ns.UI.Select(parent, 170, pickOptions, function() return nil end, function(v)
        if type(v) == "table" then added(trackAdd(v.id, v.name, v.kind, v.mine, v.icon)) end
    end)
    pick:SetPoint("LEFT", addBtn, "RIGHT", 6, 0)
    function pick:Refresh() self:SetText(L.GROUP_TRACK_PICK) end
    pick:Refresh()
    -- sort a regler, et le retirer
    heal.y = y0 - 30
    local which = ns.UI.Select(parent, 236, function()
        local out = {}
        for i, t in ipairs(trackList()) do out[#out + 1] = { value = i, text = label(t) } end
        if #out == 0 then out[1] = { title = true, text = L.GROUP_TRACK_EMPTY } end
        return out
    end, function() return sel end, function(v) sel = v heal:Refresh() end)
    which:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, heal.y - 2)
    local remove = ns.UI.Button(parent, L.GROUP_TRACK_REMOVE, 90, function()
        local list = trackList()
        if list[sel] then table.remove(list, sel) end
        sel = math.max(1, math.min(sel, #list))
        heal.Changed()
    end)
    remove:SetPoint("LEFT", which, "RIGHT", 6, 0)
    heal.y = heal.y - 30
    -- reglages du sort choisi (rien sans sort : valeurs par defaut, sans effet)
    local function tget(k, def)
        return function()
            local t = cur()
            if not t or t[k] == nil then return def end
            return t[k]
        end
    end
    local function tset(k) return function(v) local t = cur() if t then t[k] = v end end end
    local trackPosNames = {}
    for _, p in ipairs(TRACK_POS) do trackPosNames[p] = L["GROUP_TRACK_P_" .. p] end
    heal:Columns(2)
    heal:Cycle(L.GROUP_TRACK_POS, TRACK_POS, trackPosNames, tget("pos", "CENTER"), tset("pos"))
    heal:Cycle(L.GROUP_TRACK_KIND, { "HELPFUL", "HARMFUL" }, { HELPFUL = L.GROUP_TRACK_BUFF, HARMFUL = L.GROUP_TRACK_DEBUFF },
        tget("kind", "HELPFUL"), tset("kind"))
    heal:Number(L.GROUP_TRACK_X, tget("x", 0), tset("x"), -60, 60)
    heal:Number(L.GROUP_TRACK_Y, tget("y", 0), tset("y"), -60, 60)
    heal:Number(L.GROUP_TRACK_SIZE, tget("size", 14), tset("size"), 6, 40)
    heal:Check(L.GROUP_TRACK_MINE, tget("mine", false), tset("mine"))
    heal:Check(L.GROUP_TRACK_TIME, tget("time", true), tset("time"))
    heal:EndColumns()
    local trackTip = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    trackTip:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, heal.y - 4)
    trackTip:SetWidth(420)
    trackTip:SetJustifyH("LEFT")
    table.insert(heal.refreshers, function()
        local list = trackList()
        if sel > #list then sel = math.max(1, #list) end
        local t = list[sel]
        which:SetText(t and label(t) or L.GROUP_TRACK_EMPTY)
        remove:SetEnabled(t ~= nil)
        local fallback = t and select(3, trackFilter(t))
        trackTip:SetText(L.GROUP_TRACK_HINT .. (fallback and ("\n|cffffd100" .. L.GROUP_TRACK_FALLBACK .. "|r") or ""))
    end)
    heal:Gap(70)
    local note = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, heal.y - 4)
    note:SetWidth(420)
    note:SetJustifyH("LEFT")
    note:SetText(L.GROUP_HEAL_HINT .. " " .. L.GROUP_DISPEL_MOVED)
    heal:Gap(44)
    parent:HookScript("OnShow", function() heal:Refresh() end)
    return heal.y
end

-- les filtres d auras ont change
function ns.GroupRefreshAuras()
    for _, b in pairs(buttons) do
        if b.nIcons and not InCombatLockdown() then b.nIcons:Apply(iconSpec(b)) end
        -- apercu : auras fictives (fakeAuras), sans rapport avec les listes ;
        -- updateAuras y montrerait les vraies auras du joueur
        if b:IsVisible() and not b.fakeIndex then updateAuras(b, b:GetAttribute("unit")) end
    end
end


---------------------------------------------------------------------------

local rosterQueued = false
local function rosterFlush()
    rosterQueued = false
    if not db then return end
    layoutRaid(true)
    for _, b in pairs(buttons) do if b:IsVisible() then update(b) end end
end

local ev = CreateFrame("Frame")
local trackSpellsQueued = false
ev:SetScript("OnEvent", function(_, event, unit, info)
    if ns.ModuleOff("groupe", ev) then return end
    if event == "PLAYER_LOGIN" then
        local root = ns.InitRoot()
        root.group = root.group or {}
        db = root.group
        if db.showParty == nil then db.showParty = true end
        if db.showRaid == nil then db.showRaid = true end
        -- disposition et tailles (reglables)
        db.partyStyle = db.partyStyle or {}
        db.raidStyle = db.raidStyle or {}
        -- (defauts = rendu d origine ; "height" des premiers reglages abandonnee)
        for k, v in pairs({ orient = "vertical", width = PARTY_W, spacing = 6, top = 16, hp = 16, power = 5,
                            nameSize = 13, valueSize = 10, hpText = "value", color = "class", powerText = false }) do
            if db.partyStyle[k] == nil then db.partyStyle[k] = v end
        end
        for k, v in pairs({ groups = "columns", width = RAID_W, spacing = RAID_GAP, top = 0, hp = 29, power = 3,
                            nameSize = 10, valueSize = 9, hpText = "pct", color = "class", powerText = false }) do
            if db.raidStyle[k] == nil then db.raidStyle[k] = v end
        end
        db.partyStyle.height, db.raidStyle.height = nil, nil
        -- pour les soigneurs (nouvelles cles seulement)
        db.heal = db.heal or {}
        hs = db.heal
        for k, v in pairs({ dispel = true, dispelAll = false, dispelStyle = "both", icons = true, iconsDispel = false,
                            iconMax = 3, iconSize = 14, heal = true, aggro = true, role = true, leader = true,
                            marker = true, tintAlpha = 35,
                            markPos = "top", markSize = 16, markX = 0, markY = 0, markAlpha = 100,
                            hots = true, hotTime = true, hotMax = 3, hotSize = 12, hotPos = "topright",
                            hotDur = 60, trackOn = true,
                            -- aspect de la surbrillance (20/11, module Dissipation)
                            edgeSize = 2, edgeAlpha = 100, edgeOut = false, tintArea = "hp",
                            dIcon = "none", dIconSize = 18, dIconPos = "CENTER", dIconTime = true }) do
            if hs[k] == nil then hs[k] = v end
        end
        -- demande du 06/10 : le cadre entier prend la couleur du debuff
        if not hs.dispelStyle2 then
            hs.dispelStyle2 = true
            if hs.dispelStyle == "border" then hs.dispelStyle = "both" end
        end
        -- l interface de Blizzard qu on remplace est masquee par defaut (une fois)
        if not db.blizzDefault2 then
            db.hideBlizzard = true
            db.blizzDefault2 = true
        end
        build()
    elseif not db then
        return
    elseif event == "GROUP_ROSTER_UPDATE" then
        -- rafale (invitations, connexions, deplacements) : un passage
        if not rosterQueued then
            rosterQueued = true
            C_Timer.After(0.2, rosterFlush)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if layoutPending then applyVisibility() end
        if dispelPending then ns.GroupDispelRefresh() end
    elseif event == "RAID_TARGET_UPDATE" or event == "PARTY_LEADER_CHANGED" or event == "PLAYER_ROLES_ASSIGNED" then
        -- marqueurs, chef, roles : sans unite, tous les cadres
        for _, b in pairs(buttons) do
            local u = b:GetAttribute("unit")
            if b:IsVisible() and u and UnitExists(u) and not b.fakeIndex then updateIcons(b, u) end
        end
    elseif event == "SPELLS_CHANGED" then
        -- nouveau rang appris : numeros des sorts suivis relus dans le
        -- grimoire (un passage, hors combat)
        if trackSpellsQueued then return end
        trackSpellsQueued = true
        C_Timer.After(1, function()
            trackSpellsQueued = false
            if InCombatLockdown() or not hs then return end
            for _, t in ipairs(trackList()) do spellbookIDs(t.name, t.ids) end
            for _, b in pairs(buttons) do applyTrack(b) end
        end)
    elseif unit then
        -- un evenement d unite : le cadre de cette unite (les cadres sont
        -- ranges par unite), seulement la partie concernee pour les
        -- evenements frequents. Apercu : tous montrent "player".
        if issecret(unit) or type(unit) ~= "string" then return end
        -- sorts suivis : numeros appris par le nom (hors combat, groupe)
        if event == "UNIT_AURA" and (unit == "player" or unit:find("^party%d") or unit:find("^raid%d"))
            and trackLearn(info) then
            for _, b in pairs(buttons) do applyTrack(b) end
        end
        if previewing then
            if unit ~= "player" then return end
            for _, b in pairs(buttons) do
                if b.fakeIndex and b:IsVisible() then fakeButton(b) end
            end
            return
        end
        local b = buttons[unit]
        if b and b:IsVisible() then
            if event == "UNIT_AURA" then
                updateAuras(b, unit)
            elseif event == "UNIT_HEAL_PREDICTION" then
                updateHeal(b, unit)
            elseif event == "UNIT_THREAT_SITUATION_UPDATE" then
                updateAggro(b, unit)
            elseif event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" or event == "UNIT_DISPLAYPOWER" then
                updatePower(b, unit)
            elseif event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" or event == "UNIT_FLAGS" then
                -- mort / resurrection : surbrillance et aggro suivent
                local was = b.down
                updateHealth(b, unit)
                if was ~= b.down then updateHealer(b, unit) elseif event ~= "UNIT_FLAGS" then updateHeal(b, unit) end
            else
                update(b)
            end
        end
    end
end)
for _, e in ipairs({ "PLAYER_LOGIN", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "UNIT_HEALTH",
                     "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_NAME_UPDATE",
                     "UNIT_CONNECTION", "UNIT_LEVEL", "UNIT_DISPLAYPOWER", "UNIT_FLAGS", "UNIT_AURA",
                     "UNIT_HEAL_PREDICTION", "UNIT_THREAT_SITUATION_UPDATE", "RAID_TARGET_UPDATE",
                     "PARTY_LEADER_CHANGED", "PLAYER_ROLES_ASSIGNED", "SPELLS_CHANGED" }) do
    pcall(ev.RegisterEvent, ev, e)
end

-- alertes (5 fois par seconde) et portee (2 fois) : planificateur commun,
-- rien hors groupe (sauf apercu)
local function grouped()
    return previewing or IsInGroup() or IsInRaid()
end
local alertsIdle = false
ns.Every(0.2, function()
    if not db then return end
    if not grouped() then
        -- hors groupe : alertes oubliees une fois (pas de rappel au retour)
        if not alertsIdle then
            alertsIdle = true
            for _, b in pairs(buttons) do b.alerted = false end
        end
        return
    end
    alertsIdle = false
    checkAlerts()
end, "Groupe : alertes", "groupe")
ns.Every(0.5, function()
    if not db or not grouped() then return end
    for _, b in pairs(buttons) do
        if b:IsVisible() then UF.Range(b, b:GetAttribute("unit"), (hs and hs.rangeAlpha or 45) / 100) end
    end
end, "Groupe : portee", "groupe")

-- reglages : editeur des cadres (Cadres/Editeur.lua), cadre "Groupe"
ns.RegisterModule({
    command = "groupe",
    title = function() return L.MOD_GROUP end,
    desc = function() return L.GROUP_DESC end,
    Slash = function() if ns.OpenFrames then ns.OpenFrames("party") end end,
})

-- Deverrouillage / verrouillage de l interface : afficher ou retirer l apercu
local lastMovers, lastPreview = false, "falsefalse"
ns.Listen(function()
    if not db or not party then return end
    local pv = tostring(ns.PreviewOn("party")) .. tostring(ns.PreviewOn("raid"))
    if ns.moversShown == lastMovers and pv == lastPreview then return end
    if InCombatLockdown() then
        layoutPending = true
        return
    end
    lastMovers, lastPreview = ns.moversShown, pv
    applyVisibility()
end)

-- banc d essai : sorts suivis (hs : reglages poses par le banc)
ns._groupTrack = { add = trackAdd, filter = trackFilter, apply = applyTrack, learn = trackLearn, list = trackList,
                   icon = trackIcon, hs = function(t) if t then hs = t end return hs end }
