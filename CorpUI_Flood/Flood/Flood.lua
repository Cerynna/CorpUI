--[[--------------------------------------------------------------------------
    CorpUI - module Flood : des messages a envoyer d un clic en capitale

    Le joueur enregistre des messages (pub, recrutement de guilde...),
    chacun avec son canal : un canal numerote (/1 a /10 : general,
    commerce...), dire, crier ou guilde ; et sa faction (les deux,
    Alliance ou Horde). Toutes les X minutes, tant qu il est dans une
    capitale, un bouton apparait ; un clic envoie UN des messages, tire au
    hasard, sur le canal de ce message.
      - clic gauche : envoie le message tire, puis le bouton se cache et le
        delai repart ;
      - clic droit : pas cette fois (le bouton se cache, le delai repart :
        il revient dans X minutes) ;
      - Maj + clic gauche : tire un autre message (rien n est envoye) ;
      - infobulle : le message qui partira, son canal, les trois clics.
    Le bouton reste tant qu on est en capitale et qu on n a pas clique ;
    quitter la capitale le cache (le delai continue de courir). Le tirage
    evite le dernier message envoye par ce personnage (des qu il y en a
    deux) ; le message tire reste le meme tant que le bouton est affiche
    (retire puis tire a nouveau s il est supprime ou desactive entre-temps).
    Envoi : C_ChatInfo.SendChatMessage est restreinte (HasRestrictions) :
      - refusee aux addons pendant le verrou des messages
        (C_ChatInfo.InChatMessagingLockdown, ns.Comm.ChatLocked) : lu avant
        d envoyer ;
      - un canal public numerote (et dire / crier dehors) demande un
        evenement materiel : on n envoie que dans le OnClick d un bouton
        ordinaire (jamais d un minuteur, d un evenement ni d une commande) ;
      - un refus quand meme (ADDON_ACTION_BLOCKED pendant l appel, comme
        Recharges) est signale, et rien n est note ;
      - un double-clic n envoie le message qu une fois (meme texte sur le
        meme canal moins de 3 s apres : refuse).
    Capitale : carte du joueur (C_Map.GetBestMapForUnit), en remontant les
    cartes de quartier (parentMapID) ; uiMapID des six capitales comme
    Podometre/Cartes.lua ; jamais en instance.
    Liste commune au compte (CorpUIDB.flood, pas dans les profils) ;
    dernier envoi et dernier message par personnage (cle ns.CharKey).
    Aucun code de Blizzard n est touche.
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local issecret = issecretvalue or function() return false end

local MAX_MSG = 20
local MAX_BYTES = 255                 -- limite d un message du jeu (octets)
local MIN_INTERVAL, MAX_INTERVAL, DEFAULT_INTERVAL = 1, 120, 15   -- minutes
local DEFAULT_CHAN = 2                -- /2 : commerce
local MAX_NUM_CHAN = 10
local CHECK_EVERY = 5                 -- secondes entre deux regards (capitale, delai)
local REPEAT_GAP = 3                  -- secondes : meme message, meme canal refuse (double-clic)
local BTN_SIZE = 40
local ICON = "Interface\\Icons\\Ability_Warrior_BattleShout"
-- uiMapID des capitales : Hurlevent, Orgrimmar, Forgefer, Les Pitons-du-Tonnerre,
-- Darnassus, Fossoyeuse (memes cartes que Podometre/Cartes.lua)
local CAPITALS = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }
local WORDS = { SAY = true, YELL = true, GUILD = true }   -- canaux sans numero

local db                              -- CorpUIDB.flood
local anchor, btn                     -- position (poignee) et bouton
local drawn                           -- message tire, tant que le bouton est affiche
local sendWatch, sendBlocked = false, false
local lastSend                        -- dernier envoi reussi : texte, canal, GetTime()
local panel, refreshList, refreshStatus   -- reglages (plus bas)

local function num(v)
    if not issecret(v) and type(v) == "number" then return v end
end

local function str(v)
    if not issecret(v) and type(v) == "string" then return v end
end

local function yes(fn, ...)
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn, ...)
    return ok and not issecret(v) and v and true or false
end

-- horloge fine (secondes, avec decimales) : time() est trop grossier pour
-- reconnaitre un double-clic
local function clock()
    if type(GetTime) ~= "function" then return nil end
    local ok, t = pcall(GetTime)
    return ok and num(t) or nil
end

---------------------------------------------------------------------------
-- Textes des messages
---------------------------------------------------------------------------

-- coupe a n octets au plus, jamais au milieu d un caractere UTF-8
local function cutBytes(s, n)
    if #s <= n then return s end
    local i = n
    while i > 0 do
        -- octet de suite (10xxxxxx) juste apres : le caractere deborde, on recule
        local b = s:byte(i + 1)
        if b < 0x80 or b >= 0xC0 then break end
        i = i - 1
    end
    s = s:sub(1, i)
    -- echappement coupe en deux (un | seul a la fin) : retire
    if #(s:match("|*$")) % 2 == 1 then s = s:sub(1, -2) end
    return s
end

-- octet de suite d un caractere UTF-8 (10xxxxxx)
local function isCont(b)
    return b ~= nil and b >= 0x80 and b < 0xC0
end

-- Saisie trop longue (new, plus de n octets) : le surplus est retire de ce
-- qui vient d etre insere (difference avec old, le texte d avant la
-- frappe), jamais de la fin du message. Rend le texte et la position juste
-- apres l insertion gardee (octets ; nil si rien n est coupe).
local function fitInsert(old, new, n)
    if #new <= n then return new, nil end
    if type(old) ~= "string" or #old > n then return cutBytes(new, n), nil end
    -- debut commun, ramene au debut d un caractere
    local p, lim = 0, math.min(#old, #new)
    while p < lim and old:byte(p + 1) == new:byte(p + 1) do p = p + 1 end
    while p > 0 and isCont(new:byte(p + 1)) do p = p - 1 end
    -- fin commune (sans chevaucher le debut), ramenee au debut d un caractere
    local s = 0
    while s < lim - p and old:byte(#old - s) == new:byte(#new - s) do s = s + 1 end
    while s > 0 and isCont(new:byte(#new - s + 1)) do s = s - 1 end
    local ins = cutBytes(new:sub(p + 1, #new - s), n - p - s)
    return new:sub(1, p) .. ins .. new:sub(#new - s + 1), p + #ins
end

-- texte d un message : une seule ligne, sans espaces autour, 255 octets au plus
local function clean(text)
    text = str(text)
    if not text then return "" end
    text = strtrim((text:gsub("[\r\n\t]+", " ")))
    return strtrim(cutBytes(text, MAX_BYTES))
end

-- canal : numero 1 a 10, ou "SAY", "YELL", "GUILD" (nil sinon)
local function validChan(c)
    if type(c) == "string" and not WORDS[c] then c = tonumber(c) end
    if type(c) == "number" then
        if c ~= c then return nil end
        c = math.floor(c)
        if c >= 1 and c <= MAX_NUM_CHAN then return c end
        return nil
    end
    if WORDS[c] then return c end
    return nil
end

local function validFaction(f)
    if f == "Alliance" or f == "Horde" then return f end
    return "both"
end

-- sauvegarde lue (ou reparee) : reglages bornes, messages nettoyes, 20 au plus
local function initDb(root)
    if type(root.flood) ~= "table" then root.flood = {} end
    local d = root.flood
    if type(d.enabled) ~= "boolean" then d.enabled = true end
    local iv = tonumber(d.interval)
    if iv and iv == iv then
        d.interval = math.floor(math.max(MIN_INTERVAL, math.min(MAX_INTERVAL, iv)) + 0.5)
    else
        d.interval = DEFAULT_INTERVAL
    end
    -- messages : cles numeriques dans l ordre (trous et intrus ignores)
    local src = type(d.messages) == "table" and d.messages or {}
    local keys = {}
    for k in pairs(src) do
        if type(k) == "number" then keys[#keys + 1] = k end
    end
    table.sort(keys)
    local list = {}
    for _, k in ipairs(keys) do
        local m = src[k]
        if #list < MAX_MSG and type(m) == "table" then
            local text = clean(m.text)
            if text ~= "" then
                list[#list + 1] = { text = text, chan = validChan(m.chan) or DEFAULT_CHAN,
                                    faction = validFaction(m.faction), on = m.on ~= false }
            end
        end
    end
    d.messages = list
    -- par personnage : heure du dernier envoi (ou refus), dernier message envoye
    if type(d.last) ~= "table" then d.last = {} end
    for k, v in pairs(d.last) do
        if type(k) ~= "string" or type(v) ~= "number" or v ~= v then d.last[k] = nil end
    end
    if type(d.lastText) ~= "table" then d.lastText = {} end
    for k, v in pairs(d.lastText) do
        if type(k) ~= "string" or type(v) ~= "string" then d.lastText[k] = nil end
    end
    -- position du bouton (poignee de deplacement) : haut de l ecran, a droite
    -- de la barre d experience, loin des buffs et des jets de butin
    local p = d.pos
    if type(p) ~= "table" or type(p.x) ~= "number" or type(p.y) ~= "number" then
        d.pos = { point = "TOP", x = 300, y = -110 }
    end
    return d
end

-- liste : ajout, modification, retrait (nil : accepte ; sinon le message d erreur)
local function addMessage(text, chan, faction)
    text = clean(text)
    if text == "" then return L.FLOOD_EMPTY end
    if #db.messages >= MAX_MSG then return string.format(L.FLOOD_TOO_MANY, MAX_MSG) end
    table.insert(db.messages, { text = text, chan = validChan(chan) or DEFAULT_CHAN,
                                faction = validFaction(faction), on = true })
    return nil
end

local function updateMessage(m, text, chan, faction)
    text = clean(text)
    if text == "" then return L.FLOOD_EMPTY end
    m.text, m.chan, m.faction = text, validChan(chan) or m.chan, validFaction(faction)
    return nil
end

local function removeMessage(i)
    if not db or not db.messages[i] then return nil end
    return table.remove(db.messages, i)
end

---------------------------------------------------------------------------
-- Ou l on est, qui on est, ce qu on peut tirer
---------------------------------------------------------------------------

-- type de carte "zone" (une ville est une zone ; ses quartiers, des cartes en dessous)
local ZONE_TYPE = 3
do
    local ok, v = pcall(function() return Enum.UIMapType.Zone end)
    if ok and type(v) == "number" then ZONE_TYPE = v end
end

local function mapInfo(id)
    if not (C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, id)
    if ok and type(info) == "table" then return info end
    return nil
end

local function inCapital()
    -- donjon sous la ville (Ragefire, la Prison) : pas la capitale
    if yes(IsInInstance) then return false end
    if not (C_Map and C_Map.GetBestMapForUnit) then return false end
    local ok, m = pcall(C_Map.GetBestMapForUnit, "player")
    m = ok and num(m) or nil
    for _ = 1, 5 do
        if not m or m <= 0 then return false end
        if CAPITALS[m] then return true end
        local info = mapInfo(m)
        if not info then return false end
        -- une zone (ou plus grand) qui n est pas une capitale : on s arrete
        local t = num(info.mapType)
        if t and t <= ZONE_TYPE then return false end
        m = num(info.parentMapID)
    end
    return false
end

local function myFaction()
    if type(UnitFactionGroup) ~= "function" then return nil end
    local ok, f = pcall(UnitFactionGroup, "player")
    f = ok and str(f) or nil
    if f == "Alliance" or f == "Horde" then return f end
    return nil
end

-- message pour ce personnage (faction inconnue : seulement "les deux")
local function factionOk(m)
    return m.faction == "both" or m.faction == myFaction()
end

local function eligible()
    local out = {}
    if not db then return out end
    for _, m in ipairs(db.messages) do
        if m.on and m.text ~= "" and factionOk(m) then out[#out + 1] = m end
    end
    return out
end

local function isEligible(m)
    if not m then return false end
    for _, e in ipairs(eligible()) do
        if e == m then return true end
    end
    return false
end

-- un message au hasard parmi ceux qui peuvent partir, autre que avoid
-- (texte) s il y a le choix
local function draw(avoid)
    local list = eligible()
    if #list <= 1 then return list[1] end
    local pool = {}
    for _, m in ipairs(list) do
        if m.text ~= avoid then pool[#pool + 1] = m end
    end
    if #pool == 0 then pool = list end
    return pool[math.random(#pool)]
end

-- secondes avant le prochain bouton de ce personnage (0 : pret)
local function remaining()
    local key, now = ns.CharKey(), time()
    local last = db.last[key] or 0
    -- horloge reculee : un dernier envoi "dans le futur" compte pour maintenant
    if last > now then
        last = now
        db.last[key] = now
    end
    local left = db.interval * 60 - (now - last)
    return left > 0 and left or 0
end

local function shouldShow()
    if not db or not db.enabled then return false end
    if not ns.ModuleOn("flood") then return false end
    if #eligible() == 0 then return false end
    if remaining() > 0 then return false end
    return inCapital()
end

---------------------------------------------------------------------------
-- Canaux et envoi
---------------------------------------------------------------------------

-- canal numerote rejoint : son numero et son nom (nil sinon)
local function channelInfo(n)
    if type(GetChannelName) ~= "function" then return nil end
    local ok, id, name = pcall(GetChannelName, n)
    if not ok then return nil end
    id, name = num(id), str(name)
    if not id or id == 0 then return nil end
    return id, name
end

local function chanLabel(c)
    if type(c) == "number" then
        local id, name = channelInfo(c)
        if id and name and name ~= "" then return "/" .. c .. " " .. name end
        if id then return "/" .. c end
        return string.format(L.FLOOD_CH_UNJOINED, c)
    end
    if c == "SAY" then return L.FLOOD_CH_SAY end
    if c == "YELL" then return L.FLOOD_CH_YELL end
    return L.FLOOD_CH_GUILD
end

local function facLabel(f)
    if f == "Alliance" then return L.FLOOD_FAC_ALLIANCE end
    if f == "Horde" then return L.FLOOD_FAC_HORDE end
    return L.FLOOD_FAC_BOTH
end

-- Envoie le message m sur son canal. A n appeler que depuis un clic
-- (evenement materiel). Vrai si le message est parti : l heure et le texte
-- sont alors notes pour ce personnage (le delai repart).
-- Meme texte sur le meme canal moins de REPEAT_GAP s apres un envoi reussi :
-- refuse sans rien dire (double-clic sur Envoyer : chaque clic est un
-- evenement materiel, le jeu laisserait passer les deux).
local function send(m)
    if not db or type(m) ~= "table" then return false end
    local t = clock()
    if t and lastSend and lastSend.text == m.text and lastSend.chan == m.chan
       and t - lastSend.at < REPEAT_GAP then
        return false
    end
    if ns.Comm and ns.Comm.ChatLocked and ns.Comm.ChatLocked() then
        ns.Say(L.FLOOD_LOCKED)
        return false
    end
    local kind, target = m.chan, nil
    if type(m.chan) == "number" then
        if not channelInfo(m.chan) then
            ns.Say(string.format(L.FLOOD_NOT_JOINED, m.chan))
            return false
        end
        kind, target = "CHANNEL", m.chan
    elseif not WORDS[m.chan] then
        return false
    elseif m.chan == "GUILD" and not yes(IsInGuild) then
        ns.Say(L.FLOOD_NO_GUILD)
        return false
    end
    local fn = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if type(fn) ~= "function" then return false end
    sendBlocked, sendWatch = false, true
    local ok = pcall(fn, m.text, kind, nil, target)
    sendWatch = false
    if not ok or sendBlocked then
        ns.Say(L.FLOOD_BLOCKED)
        return false
    end
    -- note seulement apres un envoi reussi : un clic refuse se refait tout de suite
    lastSend = t and { text = m.text, chan = m.chan, at = t } or nil
    local key = ns.CharKey()
    db.last[key] = time()
    db.lastText[key] = m.text
    return true
end

---------------------------------------------------------------------------
-- Bouton
---------------------------------------------------------------------------

local function showTip(self)
    if not drawn or not db then return end
    local tip = ns.Tooltip(self, "ANCHOR_BOTTOM")
    tip:AddLine(L.MOD_FLOOD, C.gold[1], C.gold[2], C.gold[3])
    tip:AddLine(drawn.text, 1, 1, 1, true)
    tip:AddLine(string.format(L.FLOOD_TIP_CHANNEL, chanLabel(drawn.chan)), 0.7, 0.7, 0.75)
    tip:AddLine(" ")
    tip:AddLine(L.FLOOD_TIP_LEFT, 0.42, 0.88, 0.46)
    tip:AddLine(L.FLOOD_TIP_SHIFT, 0.42, 0.88, 0.46)
    tip:AddLine(string.format(L.FLOOD_TIP_RIGHT, db.interval), 1, 0.5, 0.3)
    tip:Show()
    self.tipShown = true
end

-- affiche ou cache le bouton selon la regle ; appele toutes les 5 s, aux
-- changements de zone, aux reglages et a la fin d un clic
local function update()
    if not db or not btn then return end
    -- bouton coupe (case, /corp flood off) : ni bouton ni poignee de
    -- placement (la poignee est un enfant de l ancre)
    if anchor then anchor:SetShown(db.enabled and true or false) end
    if ns.moversShown and db.enabled then
        -- placement de l interface : visible partout, pour etre place
        if btn.pulse then btn.pulse:Stop() end
        btn:SetAlpha(1)
        btn:Show()
    elseif shouldShow() then
        if not isEligible(drawn) then drawn = draw(db.lastText[ns.CharKey()]) end
        if not btn:IsShown() then btn:Show() end
        if btn.pulse and not btn.pulse:IsPlaying() then btn.pulse:Play() end
        if btn.tipShown then showTip(btn) end
    else
        drawn = nil
        if btn.pulse then btn.pulse:Stop() end
        if btn:IsShown() then
            if btn.tipShown then
                btn.tipShown = nil
                ns.HideTooltip()
            end
            btn:Hide()
        end
    end
    if refreshStatus and panel and panel:IsVisible() then refreshStatus() end
end

-- clic droit : pas cette fois, le delai repart
local function skip()
    db.last[ns.CharKey()] = time()
    drawn = nil
    ns.Say(string.format(L.FLOOD_SKIP, db.interval))
    update()
end

-- Maj + clic gauche : un autre message (rien n est envoye)
local function redraw()
    drawn = draw(drawn and drawn.text or db.lastText[ns.CharKey()])
    if btn and btn.tipShown then showTip(btn) end
end

local function onClick(button)
    if not db or ns.moversShown then return end
    if button == "RightButton" then
        skip()
    elseif yes(IsShiftKeyDown) then
        redraw()
    else
        if not isEligible(drawn) then drawn = draw(db.lastText[ns.CharKey()]) end
        if drawn and send(drawn) then
            drawn = nil
            update()
        end
    end
end

local function build()
    -- position portee par un cadre ordinaire, present tant que le bouton est
    -- active : sa poignee se voit en mode placement meme quand le bouton est
    -- cache (cache avec la case : voir update)
    anchor = CreateFrame("Frame", "CorpUIFloodAnchor", UIParent)
    anchor:SetSize(BTN_SIZE, BTN_SIZE)
    ns.ApplyPos(anchor, db.pos)
    anchor.mover = ns.UI.Mover(anchor, db.pos, L.MOD_FLOOD, nil, "flood")
    btn = CreateFrame("Button", "CorpUIFloodButton", UIParent)
    btn:SetSize(BTN_SIZE, BTN_SIZE)
    btn:SetPoint("CENTER", anchor, "CENTER", 0, 0)
    btn:SetFrameStrata("MEDIUM")
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    ns.UI.Skin(btn, 0.6, true)
    -- liseré d or : on le voit de loin
    if btn.cuiBorder then btn.cuiBorder:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1) end
    btn.icon = btn:CreateTexture(nil, "ARTWORK")
    btn.icon:SetPoint("TOPLEFT", 2, -2)
    btn.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    btn.icon:SetTexture(ICON)
    btn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(btn.icon)
    hl:SetColorTexture(1, 1, 1, 0.18)
    -- pulsation douce tant qu il attend un clic
    pcall(function()
        local g = btn:CreateAnimationGroup()
        g:SetLooping("BOUNCE")
        local a = g:CreateAnimation("Alpha")
        a:SetFromAlpha(1)
        a:SetToAlpha(0.55)
        a:SetDuration(0.9)
        btn.pulse = g
    end)
    btn:SetScript("OnEnter", showTip)
    btn:SetScript("OnLeave", function(self)
        self.tipShown = nil
        ns.HideTooltip()
    end)
    -- le clic : seul endroit d ou un message part (evenement materiel)
    btn:SetScript("OnClick", function(_, button) onClick(button) end)
    btn:Hide()
end

---------------------------------------------------------------------------
-- Reglages (/corp flood)
---------------------------------------------------------------------------

local ROW_H = 24
local EDIT_H = 74
local rows = {}
local editing                          -- message en cours de modification (nil : ajout)
local editChan, editFaction = DEFAULT_CHAN, "both"
local edit, hint, counter, chanSel, facSel, addBtn, cancelBtn
local typed = ""                       -- texte du champ avant la derniere frappe
local statusFs, header, empty, listTop

local function chanOptions()
    local list = { width = 200 }
    for n = 1, MAX_NUM_CHAN do list[#list + 1] = { value = n, text = chanLabel(n) } end
    list[#list + 1] = { value = "SAY", text = L.FLOOD_CH_SAY }
    list[#list + 1] = { value = "YELL", text = L.FLOOD_CH_YELL }
    list[#list + 1] = { value = "GUILD", text = L.FLOOD_CH_GUILD }
    return list
end

local function facOptions()
    return { { value = "both", text = L.FLOOD_FAC_BOTH }, { value = "Alliance", text = L.FLOOD_FAC_ALLIANCE },
             { value = "Horde", text = L.FLOOD_FAC_HORDE } }
end

refreshStatus = function()
    if not statusFs or not db then return end
    local text
    if not db.enabled then
        text = L.FLOOD_ST_OFF
    elseif #eligible() == 0 then
        text = L.FLOOD_ST_NONE
    else
        local left = remaining()
        if left > 0 then
            text = string.format(L.FLOOD_ST_WAIT, math.ceil(left / 60))
        elseif not inCapital() then
            text = L.FLOOD_ST_CITY
        else
            text = L.FLOOD_ST_SHOWN
        end
    end
    statusFs:SetText(text)
end

local function refreshEditor()
    if not (edit and addBtn and cancelBtn) then return end
    addBtn:SetText(editing and L.FLOOD_SAVE or L.FLOOD_ADD)
    cancelBtn:SetShown(editing ~= nil)
    chanSel:Refresh()
    facSel:Refresh()
    local text = edit:GetText() or ""
    counter:SetText(string.format(L.FLOOD_COUNT, #clean(text), MAX_BYTES))
    hint:SetShown(text == "" and not edit:HasFocus())
end

local function resetEditor()
    if not edit then return end
    editing, editChan, editFaction = nil, DEFAULT_CHAN, "both"
    edit:SetText("")
    edit:ClearFocus()
    refreshEditor()
end

local function startEdit(i)
    local m = db and db.messages[i]
    if not m or not edit then return end
    editing, editChan, editFaction = m, m.chan, m.faction
    edit:SetText(m.text)
    refreshEditor()
end

local function submit()
    if not db or not edit then return end
    local err
    if editing then
        err = updateMessage(editing, edit:GetText(), editChan, editFaction)
    else
        err = addMessage(edit:GetText(), editChan, editFaction)
    end
    if err then
        ns.Say(err)
        return
    end
    resetEditor()
    refreshList()
    update()
end

local function deleteRow(i)
    local m = removeMessage(i)
    if m and m == editing then resetEditor() end
    refreshList()
    update()
end

-- champ du message (plusieurs lignes, texte d aide, compteur d octets),
-- puis canal, faction, Ajouter / Enregistrer, Annuler ; rend le y suivant
local function buildEditor(y)
    local box = CreateFrame("Frame", nil, panel)
    box:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, y)
    box:SetPoint("RIGHT", panel, "RIGHT", -8, 0)
    box:SetHeight(EDIT_H)
    ns.UI.Skin(box, 0.8)
    pcall(box.SetClipsChildren, box, true)
    edit = CreateFrame("EditBox", nil, box)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject("GameFontHighlightSmall")
    edit:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -6)
    edit:SetPoint("TOPRIGHT", box, "TOPRIGHT", -6, -6)
    edit:SetHeight(EDIT_H - 22)
    edit:SetMaxLetters(MAX_BYTES)
    -- limite en octets : le jeu refuse lui-meme la frappe de trop (accents,
    -- emoji : SetMaxLetters compte des caracteres) ; + 1 pour le zero final
    -- s il le compte (sinon un octet de trop, retire ci-dessous)
    pcall(edit.SetMaxBytes, edit, MAX_BYTES + 1)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    -- une seule ligne, 255 octets : retours a la ligne remplaces ; un surplus
    -- est retire de ce qui vient d etre tape ou colle, jamais de la fin
    edit:SetScript("OnTextChanged", function(self, user)
        local t = self:GetText() or ""
        if user then
            local fixed, at = fitInsert(typed, (t:gsub("[\r\n]+", " ")), MAX_BYTES)
            if fixed ~= t then
                local okC, pos = pcall(self.GetCursorPosition, self)
                self:SetText(fixed)
                pcall(self.SetCursorPosition, self, at or math.min(okC and num(pos) or #fixed, #fixed))
                t = fixed
            end
        end
        typed = t
        refreshEditor()
    end)
    edit:HookScript("OnEditFocusGained", function()
        box.cuiBorder:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
        refreshEditor()
    end)
    edit:HookScript("OnEditFocusLost", function()
        box.cuiBorder:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)
        refreshEditor()
    end)
    -- un clic n importe ou dans le cadre : on ecrit
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() edit:SetFocus() end)
    hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", box, "TOPLEFT", 7, -6)
    hint:SetPoint("RIGHT", box, "RIGHT", -6, 0)
    hint:SetJustifyH("LEFT")
    hint:SetText(L.FLOOD_PLACEHOLDER)
    counter = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    counter:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -6, 4)
    y = y - EDIT_H - 6
    local lc = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lc:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, y)
    lc:SetText(L.FLOOD_CHANNEL)
    chanSel = ns.UI.Select(panel, 190, chanOptions, function() return editChan end,
        function(v) editChan = v end, refreshEditor)
    chanSel:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, y - 14)
    local lf = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lf:SetPoint("TOPLEFT", panel, "TOPLEFT", 206, y)
    lf:SetText(L.FLOOD_FACTION)
    facSel = ns.UI.Select(panel, 104, facOptions, function() return editFaction end,
        function(v) editFaction = v end, refreshEditor)
    facSel:SetPoint("TOPLEFT", panel, "TOPLEFT", 206, y - 14)
    addBtn = ns.UI.Button(panel, L.FLOOD_SAVE, 80, submit)
    -- assez large pour les deux libelles (Ajouter / Enregistrer)
    addBtn:SetWidth(math.max(80, (addBtn.cuiText:GetStringWidth() or 0) + 20))
    addBtn:SetPoint("LEFT", facSel, "RIGHT", 8, 0)
    cancelBtn = ns.UI.Button(panel, L.FLOOD_CANCEL, 60, resetEditor)
    cancelBtn:SetPoint("LEFT", addBtn, "RIGHT", 4, 0)
    return y - 14 - 22 - 10
end

local function rowTip(self)
    local m = db and db.messages[self.index]
    if not m then return end
    local tip = ns.Tooltip(self, "ANCHOR_TOP")
    tip:AddLine(m.text, 1, 1, 1, true)
    tip:AddLine(string.format(L.FLOOD_TIP_CHANNEL, chanLabel(m.chan)), C.gold[1], C.gold[2], C.gold[3])
    tip:AddLine(string.format(L.FLOOD_TIP_FACTION, facLabel(m.faction)), C.gold[1], C.gold[2], C.gold[3])
    if not m.on then
        tip:AddLine(L.FLOOD_TIP_OFF, 0.6, 0.6, 0.62, true)
    elseif not factionOk(m) then
        tip:AddLine(L.FLOOD_TIP_WRONG_FACTION, 1, 0.5, 0.3, true)
    end
    tip:Show()
end

-- les 20 lignes de la liste : case (actif), texte, canal, Modifier,
-- Envoyer (ce message, tout de suite : c est un clic), supprimer
local function buildRows(top)
    for i = 1, MAX_MSG do
        local r = CreateFrame("Frame", nil, panel)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, top - (i - 1) * ROW_H)
        r:SetPoint("RIGHT", panel, "RIGHT", -4, 0)
        if i % 2 == 0 then
            local bg = r:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(1, 1, 1, 0.03)
        end
        r.check = ns.UI.Check(r, "", function(v)
            local m = db.messages[i]
            if m then m.on = v end
            refreshList()
            update()
        end)
        r.check:SetPoint("LEFT", r, "LEFT", 0, 0)
        r.del = ns.UI.Button(r, "×", 22, function() deleteRow(i) end)
        r.del:SetSize(22, 20)
        r.del:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        r.send = ns.UI.Button(r, L.FLOOD_SEND, 56, function()
            local m = db.messages[i]
            if m and send(m) then update() end
        end)
        r.send:SetHeight(20)
        r.send:SetPoint("RIGHT", r.del, "LEFT", -4, 0)
        r.edit = ns.UI.Button(r, L.FLOOD_EDIT, 56, function() startEdit(i) end)
        r.edit:SetHeight(20)
        r.edit:SetPoint("RIGHT", r.send, "LEFT", -4, 0)
        r.chan = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        r.chan:SetWidth(118)
        r.chan:SetPoint("RIGHT", r.edit, "LEFT", -6, 0)
        r.chan:SetJustifyH("LEFT")
        r.chan:SetWordWrap(false)
        -- le texte, coupe ; en entier dans l infobulle
        local hit = CreateFrame("Frame", nil, r)
        hit:SetPoint("TOPLEFT", r, "TOPLEFT", 26, 0)
        hit:SetPoint("BOTTOM", r, "BOTTOM", 0, 0)
        hit:SetPoint("RIGHT", r.chan, "LEFT", -6, 0)
        hit:EnableMouse(true)
        hit.index = i
        hit:SetScript("OnEnter", rowTip)
        hit:SetScript("OnLeave", function() ns.HideTooltip() end)
        r.text = hit:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.text:SetPoint("LEFT", hit, "LEFT", 0, 0)
        r.text:SetPoint("RIGHT", hit, "RIGHT", 0, 0)
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        r:Hide()
        rows[i] = r
    end
    empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    empty:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, top - 5)
    empty:SetText(L.FLOOD_EMPTY_LIST)
end

refreshList = function()
    if not panel or not db then return end
    local n = #db.messages
    for i, r in ipairs(rows) do
        local m = db.messages[i]
        r:SetShown(m ~= nil)
        if m then
            r.check:SetChecked(m.on)
            r.text:SetText(m.text)
            if m.on and factionOk(m) then
                r.text:SetTextColor(1, 1, 1)
            else
                r.text:SetTextColor(0.5, 0.5, 0.53)
            end
            local tag = chanLabel(m.chan)
            if m.faction ~= "both" then tag = tag .. " · " .. facLabel(m.faction) end
            r.chan:SetText(tag)
        end
    end
    empty:SetShown(n == 0)
    header:SetText(string.format(L.FLOOD_MESSAGES, n, MAX_MSG))
    -- hauteur au contenu : la page se recale (liste qui grandit)
    panel:SetHeight(math.floor(-(listTop - math.max(1, n) * ROW_H - 10)))
end

local function buildPanel()
    panel = ns.UI.Window("CorpUIFloodOptions", ns.TITLE .. " - " .. L.MOD_FLOOD, nil, 470, 400)
    local form = ns.UI.Form(panel, -34, function() update() end, 470)
    form:Check(L.FLOOD_OPT_ENABLE, function() return db.enabled end, function(v) db.enabled = v end)
    form:Number(L.FLOOD_OPT_INTERVAL, function() return db.interval end, function(v)
        db.interval = math.floor(math.max(MIN_INTERVAL, math.min(MAX_INTERVAL, v)) + 0.5)
    end, MIN_INTERVAL, MAX_INTERVAL, 1)
    statusFs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statusFs:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, form.y - 2)
    statusFs:SetPoint("RIGHT", panel, "RIGHT", -8, 0)
    statusFs:SetJustifyH("LEFT")
    form.y = form.y - 22
    form:Note(L.FLOOD_NOTE)
    header = form:Header(string.format(L.FLOOD_MESSAGES, 0, MAX_MSG))
    listTop = buildEditor(form.y)
    buildRows(listTop)
    panel:HookScript("OnShow", function()
        form:Refresh()
        refreshEditor()
        refreshList()
        refreshStatus()
    end)
    form:Refresh()
    refreshEditor()
    refreshList()
    refreshStatus()
end

local function openPanel()
    if not db then return end
    if not panel then buildPanel() end
    ns.ShowPanel(panel)
end

---------------------------------------------------------------------------
-- Evenements
---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event)
    if ns.ModuleOff("flood", ev) then return end
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        -- refus pendant notre propre appel d envoi (voir send)
        if sendWatch then sendBlocked = true end
        return
    end
    if event == "PLAYER_LOGIN" then
        db = initDb(ns.InitRoot())
        build()
    end
    -- connexion, changement de zone : capitale ou pas
    update()
end)
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
                     "ZONE_CHANGED_NEW_AREA", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
    pcall(ev.RegisterEvent, ev, e)
end
-- delai ecoule pendant qu on reste en ville
ns.Every(CHECK_EVERY, update, "Flood", "flood")
-- reglages, mode placement
ns.Listen(update)

ns.RegisterModule({
    command = "flood",
    alias = "pub",
    panelName = "CorpUIFloodOptions",
    icon = ICON,
    title = function() return L.MOD_FLOOD end,
    desc = function() return L.FLOOD_DESC end,
    Slash = function(rest)
        rest = strlower(strtrim(rest or ""))
        if not db then return end
        if rest == "on" or rest == "off" then
            db.enabled = rest == "on"
            ns.Say(db.enabled and L.FLOOD_ON or L.FLOOD_OFF)
            ns.Changed()
            update()
        else
            openPanel()
        end
    end,
    Open = openPanel,
})

-- banc d essai
ns._flood = {
    clean = clean, cutBytes = cutBytes, fitInsert = fitInsert, initDb = initDb, inCapital = inCapital, eligible = eligible,
    draw = draw, remaining = remaining, shouldShow = shouldShow, update = update, send = send,
    onClick = onClick, skip = skip, redraw = redraw, chanLabel = chanLabel,
    addMessage = addMessage, updateMessage = updateMessage, removeMessage = removeMessage,
    openPanel = openPanel,
    state = function() return db end,
    button = function() return btn end,
    anchor = function() return anchor end,
    drawn = function() return drawn end,
    ui = function()
        return { panel = panel, edit = edit, submit = submit, startEdit = startEdit, resetEditor = resetEditor,
                 deleteRow = deleteRow, rows = rows, status = statusFs, header = header, counter = counter,
                 addBtn = addBtn, cancelBtn = cancelBtn,
                 setChan = function(v) editChan = v end, setFaction = function(v) editFaction = v end,
                 editing = function() return editing end }
    end,
}
