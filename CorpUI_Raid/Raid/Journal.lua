--[[--------------------------------------------------------------------------
    CorpUI - module Raid : journal de combat automatique
    En entrant dans une instance de raid, lance le journal de combat du jeu
    (fichier Logs\WoWCombatLog-<date>_<heure>.txt, celui que lit Warcraft
    Logs).
      - Le jeu l eteint a chaque fermeture : il faut le relancer a chaque
        session (un /reload le garde).
      - On ne l eteint jamais : un seul fichier par soiree, meme apres un
        aller-retour hors de l instance. /combatlog l arrete a la main.
      - Warcraft Logs refuse un fichier dont la PREMIERE ligne dit
        ADVANCED_LOG_ENABLED,0, meme si tout le reste est au format avance
        (log du 10/12 : mode avance coche juste apres /combatlog). Le CVar
        advancedCombatLogging passe donc a 1 AVANT de lancer le journal ; si
        le journal tournait deja sans lui, on le relance une fois pour ouvrir
        un fichier propre.
    LoggingCombat n est pas restreinte sur ce client (BigWigs et Details
    l appellent aussi) ; C_ChatInfo.IsLoggingCombat rend (actif, avance).
    Le type d instance vient de GetInstanceInfo ("raid", lisible en raid :
    releve par la sonde de CorpBossMod le 11/12). Le CVar ne change que hors
    combat : sinon tout est differe a PLAYER_REGEN_ENABLED.
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L

local issecret = issecretvalue or function() return false end
local CVAR = "advancedCombatLogging"
local RESTART_GAP = 12 * 3600     -- une relance « format avance » au plus par 12 h

local db
local pending = false             -- a refaire apres le combat
local warnedAdv = false           -- "mode avance impossible" deja dit cette session

-- nom de la commande dans ce client (localise), sinon le nom anglais
local function command()
    local v = _G.SLASH_COMBATLOG1
    if not issecret(v) and type(v) == "string" and v:sub(1, 1) == "/" then return v end
    return "/combatlog"
end

-- (actif, avance) ; avance = nil quand le jeu ne le dit pas ; rien du tout
-- quand l etat est illisible
local function state()
    local f = C_ChatInfo and C_ChatInfo.IsLoggingCombat
    if type(f) == "function" then
        local ok, on, adv = pcall(f)
        if ok and not issecret(on) and not issecret(adv) then
            local a
            if adv ~= nil then a = adv and true or false end
            return on and true or false, a
        end
    end
    if type(LoggingCombat) == "function" then
        local ok, on = pcall(LoggingCombat)
        if ok and not issecret(on) then return on and true or false, nil end
    end
    return nil
end

-- CVar du mode avance : vrai, faux, ou nil si illisible
local function advancedOn()
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    if type(get) ~= "function" then return nil end
    local ok, v = pcall(get, CVAR)
    if not ok or issecret(v) or v == nil then return nil end
    return v == "1" or v == 1 or v == true
end

local function setAdvanced()
    local set = (C_CVar and C_CVar.SetCVar) or SetCVar
    if type(set) == "function" then pcall(set, CVAR, "1") end
    return advancedOn()
end

local function inRaid()
    if type(GetInstanceInfo) ~= "function" then return false end
    local ok, _, kind = pcall(GetInstanceInfo)
    if not ok or issecret(kind) then return false end
    return kind == "raid"
end

local function start()
    pcall(LoggingCombat, true)
    return (state())
end

local function check()
    if not db or not db.autoLog or type(LoggingCombat) ~= "function" or not inRaid() then return end
    local on, adv = state()
    if on == nil then return end
    local cv = advancedOn()
    -- deja lance, au format avance (ou le jeu ne dit rien de contraire)
    if on and adv ~= false and cv ~= false then return end
    if InCombatLockdown() then pending = true return end
    pending = false
    local changed = false
    if cv == false then
        cv = setAdvanced()
        changed = cv and true or false
        if not cv and not warnedAdv then
            warnedAdv = true
            ns.Say(L.RAID_LOG_NOADV)
        end
    end
    if not on then
        if start() then
            ns.Say(string.format(L.RAID_LOG_ON, command()))
        else
            ns.Say(string.format(L.RAID_LOG_FAIL, command()))
        end
        return
    end
    -- lance sans le mode avance : le fichier en cours sera refuse par
    -- Warcraft Logs, on en ouvre un neuf (une fois par 12 h au plus, au cas
    -- ou le jeu dirait toujours "pas avance")
    if not cv then return end
    if not changed and adv ~= false then return end
    local now = time()
    if type(db.logRestart) == "number" and now - db.logRestart < RESTART_GAP then return end
    db.logRestart = now
    pcall(LoggingCombat, false)
    if start() then
        ns.Say(string.format(L.RAID_LOG_RESTART, command()))
    else
        ns.Say(string.format(L.RAID_LOG_FAIL, command()))
    end
end

-- la case du panneau Raid la coche : on regarde tout de suite
function ns.RaidLogCheck()
    check()
end

-- /corp raid diag
function ns.RaidLogDiag()
    local on, adv = state()
    return string.format("combat log: auto=%s on=%s advanced=%s cvar=%s raid=%s pending=%s",
        tostring(db and db.autoLog), tostring(on), tostring(adv), tostring(advancedOn()), tostring(inRaid()),
        tostring(pending))
end

---------------------------------------------------------------------------
-- Evenements
---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event)
    if ns.ModuleOff("raid", ev) then return end
    if event == "PLAYER_LOGIN" then
        local root = ns.InitRoot()
        root.raid = root.raid or {}
        db = root.raid
        if db.autoLog == nil then db.autoLog = true end
    elseif not db then
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pending then check() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- infos d instance pretes un peu apres l ecran de chargement
        C_Timer.After(2, check)
    else
        check()
    end
end)
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_ENABLED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
