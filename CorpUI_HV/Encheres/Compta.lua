--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : comptabilite (page « Comptabilite » de la vue
    plein format de l HV et panneau /corp compta)

    Operations de l hotel des ventes, par royaume et faction, pour tous les
    persos du compte :
      - ventes et achats : lus dans les factures des courriers de l HV
        (GetInboxInvoiceInfo) a chaque mise a jour de la boite aux
        lettres ; un courrier deja lu n est pas compte deux fois (cle :
        type, objet, prix, quantite, argent, heure d expiration ; deux
        courriers identiques comptent pour deux) ;
      - encheres expirees et annulees : objet du courrier (sujets de
        Blizzard AUCTION_EXPIRED_MAIL_SUBJECT / AUCTION_REMOVED_MAIL_SUBJECT) ;
      - depots et frais d annulation : l argent qui part au moment ou une
        enchere est creee ou annulee (PLAYER_MONEY a 3 s pres) ; le depot
        rendu avec une vente vient en deduction.
    Bilan aujourd hui / 7 jours / 30 jours (ventes nettes de la commission,
    achats, frais, benefice), meilleures ventes, dernieres operations, et
    l or de tous les persos jour par jour (releve a chaque connexion et a
    chaque changement : un point par heure, un par jour apres 7 jours).
    Ligne "Derniere vente" dans les infobulles (option).
    Lecture seule du courrier : rien n est ouvert, pris ni supprime ; a
    chaque lecture, l etat de la boite du perso (or et objets encore
    joints aux courriers de l HV) est garde pour la note « Courrier ».

    Page « Comptabilite » (AH.AddPage, cle book, ordre 60) : sous-entrees
    Bilan (sum), Operations (ops), Or des persos (gold) ; liste deroulante
    du perso en haut a droite ; resume de l Accueil (AH.AddSummary book :
    benefice sur 7 jours, ventes a relever au courrier) ; AH.BookShowAll()
    (« Tout voir » de l Accueil : Operations, filtres remis a zero). Le panneau
    /corp compta garde l ancienne vue (buildView / fillView) et la case de
    l infobulle.
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local AH = ns.AH

local issecret = issecretvalue or function() return false end
local num, str, call = AH.num, AH.str, AH.call

local MAX_TX = 5000          -- operations gardees par royaume au plus
local SEEN_DAYS = 32         -- courriers deja comptes : gardes 32 jours
local MATCH = 3              -- argent parti a 3 s d une creation / annulation
local GOLD_DAYS = 400        -- historique de l or : 400 jours au plus
local DAY = 86400

---------------------------------------------------------------------------
-- Donnees : db.ledger[royaume] = { tx = {...}, seen = {...}, box = {...} } ;
-- db.gold[perso] = { { t, argent }, ... }
---------------------------------------------------------------------------

local function ledger()
    local db = AH.DB()
    if not db then return nil end
    if type(db.ledger) ~= "table" then db.ledger = {} end
    -- cle de l HV de faction meme a un HV neutre (15/12) : les courriers de
    -- ventes arrivent HV ferme, un seul livre de comptes par royaume
    local key = (ns.AHHomeKey and ns.AHHomeKey()) or (ns.AHRealmKey and ns.AHRealmKey()) or "?"
    local r = db.ledger[key]
    if type(r) ~= "table" then
        r = {}
        db.ledger[key] = r
    end
    if type(r.tx) ~= "table" then r.tx = {} end
    if type(r.seen) ~= "table" then r.seen = {} end
    return r
end
AH.Ledger = ledger

-- db.book : tip (infobulle), et pour la page : who (perso choisi, nil :
-- tous), kind (type d operation), goldDays (graphique de l or), opsSort
-- et goldSort (tris des tableaux)
local function bookOpts()
    local db = AH.DB()
    if not db then return {} end
    if type(db.book) ~= "table" then db.book = {} end
    if db.book.tip == nil then db.book.tip = true end
    return db.book
end

-- versions des donnees : la page ne recalcule que ce qui a change
local ver = { ledger = 0, gold = 0, mail = 0 }

local listeners = {}
local function changed()
    ver.ledger = ver.ledger + 1
    for _, fn in ipairs(listeners) do pcall(fn) end
    AH.Refresh("book")
end

-- k : "sale", "buy", "expired", "cancel", "deposit", "cancelfee"
-- pushTx ne previent pas les ecouteurs : la lecture du courrier les previent
-- une seule fois a la fin (avant : le panneau compta refait a chaque facture)
local txVer = 0              -- change a chaque ajout (registre plein : meme taille)
local function pushTx(tx)
    local r = ledger()
    if not r then return false end
    tx.t = tx.t or time()
    tx.char = tx.char or ns.CharKey()
    table.insert(r.tx, tx)
    while #r.tx > MAX_TX do table.remove(r.tx, 1) end
    txVer = txVer + 1
    return true
end
local function addTx(tx)
    if pushTx(tx) then changed() end
end
AH.LedgerAdd = addTx

---------------------------------------------------------------------------
-- Courrier : factures de l HV, expirees, annulees
---------------------------------------------------------------------------

-- "Auction expired: %s" -> motif qui capture l objet
local function subjectPattern(fmt)
    fmt = str(fmt)
    if not fmt or not fmt:find("%s", 1, true) then return nil end
    local p = fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
    p = p:gsub("%%s", "(.+)")
    return "^" .. p .. "$"
end

-- marque d un courrier compte : r.seen[cle] = heure d expiration. Cle :
-- type|objet|prix|quantite|argent|perso|tranche (demi-heure de l heure
-- d expiration) ; le 2e courrier identique de la meme tranche finit par
-- "#2", le 3e par "#3"... (05/12 : avant, deux courriers identiques
-- arrives a moins d une heure d ecart n etaient comptes qu une fois, meme
-- chez deux persos ; les cles d avant, sans perso, restent reconnues)
local function mailKey(base, bucket, n)
    local k = base .. "|" .. bucket
    if n and n > 1 then k = k .. "#" .. n end
    return k
end

-- marques deja posees pour base|tranche (1, #2, #3... a la suite), comptees
-- une fois par lecture, avant d en poser de nouvelles
local function marks(r, base, b, have)
    local bk = base .. "|" .. b
    local h = have[bk]
    if not h then
        h = 0
        while r.seen[mailKey(base, b, h + 1)] do h = h + 1 end
        have[bk] = h
    end
    return h, bk
end

-- deja compte : une marque de la tranche ou d une tranche voisine (l heure
-- d expiration lue bouge un peu d une lecture a l autre), pas encore prise
-- par un autre courrier de cette lecture. Une marque = un courrier : les
-- courriers identiques en plus sont nouveaux, un courrier relu ne l est pas.
-- Les courriers sont pris par heure d expiration croissante, chacun sur la
-- plus basse tranche libre. Limite (le jeu ne donne pas de numero de
-- courrier) : un courrier compte puis retire de la boite, suivi a moins
-- d une heure d un courrier identique : celui-ci prend sa marque.
local function claimMail(r, base, bucket, have, used)
    for d = -1, 1 do
        local h, bk = marks(r, base, bucket + d, have)
        local u = used[bk] or 0
        if u < h then
            used[bk] = u + 1
            return true
        end
    end
    return false
end

-- La cle ne contient plus l acheteur (13/10) : le jeu le donne parfois vide
-- a la premiere lecture, puis rempli, et la vente etait comptee deux fois.
-- Les cles d avant (avec l acheteur, vide ou non) sont encore reconnues,
-- une fois chacune.
local function legacyMail(r, parts, bucket, who, usedOld)
    local legacy = { parts[1], parts[2], who or "", parts[3], parts[4], parts[5] }
    for _, w in ipairs({ who or "", "" }) do
        legacy[3] = w
        local base = table.concat(legacy, "|")
        for d = -1, 1 do
            local k = mailKey(base, bucket + d)
            if r.seen[k] and not usedOld[k] then
                usedOld[k] = true
                return true
            end
        end
    end
    return false
end

local function markMail(r, base, bucket, expiry, have, fresh)
    local h, bk = marks(r, base, bucket, have)
    local n = (fresh[bk] or 0) + 1
    fresh[bk] = n
    r.seen[mailKey(base, bucket, h + n)] = math.floor(expiry)
end

-- etat de la boite du perso apres une lecture : r.box[perso] = { t,
-- n (ventes dont l or est encore joint), money, items (courriers avec un
-- objet joint), more (courriers pas encore charges par le jeu) }
local function noteBox(r, box)
    if type(r.box) ~= "table" then r.box = {} end
    r.box[tostring(ns.CharKey())] = box
    ver.mail = ver.mail + 1
end

local function scanInbox()
    local r = ledger()
    if not r or type(GetInboxNumItems) ~= "function" then return 0 end
    local n, total = call(GetInboxNumItems)
    n, total = num(n) or 0, num(total)
    local now = time()
    local added = 0
    local expPat = subjectPattern(AUCTION_EXPIRED_MAIL_SUBJECT)
    local canPat = subjectPattern(AUCTION_REMOVED_MAIL_SUBJECT)
    local mails = {}             -- { tx, parts, expiry } : courriers de l HV lus
    local box = { t = now, n = 0, money = 0, items = 0, more = (total and total > n) and (total - n) or nil }
    for i = 1, n do
        local ok, _, _, sender, subject, money, _, daysLeft, itemCount, _, _, _, _, _, firstQty = pcall(GetInboxHeaderInfo, i)
        daysLeft = ok and num(daysLeft)
        if daysLeft then
            local expiry = now + daysLeft * 86400
            local okI, kind, itemName, player, bid, _, deposit, consignment, _, _, _, count
            if type(GetInboxInvoiceInfo) == "function" then
                okI, kind, itemName, player, bid, _, deposit, consignment, _, _, _, count = pcall(GetInboxInvoiceInfo, i)
            end
            kind, itemName, player = okI and str(kind), okI and str(itemName), okI and str(player)
            bid, deposit, consignment, count = num(bid), num(deposit) or 0, num(consignment) or 0, num(count)
            local tx
            if kind == "seller" and itemName and bid then
                tx = { k = "sale", item = itemName, q = count or 1, p = bid, fee = consignment, dep = deposit, who = player }
            elseif kind == "buyer" and itemName and bid then
                tx = { k = "buy", item = itemName, q = count or 1, p = bid, who = player }
            else
                subject = ok and str(subject)
                local item = subject and ((expPat and subject:match(expPat)) or (canPat and subject:match(canPat)))
                if item then
                    local isExp = expPat and subject:match(expPat) ~= nil
                    tx = { k = isExp and "expired" or "cancel", item = item, q = 1 }
                end
            end
            if tx then
                -- objet joint (achat, expiree, annulee) : son numero et sa quantite
                local back, gotQ = tx.k == "expired" or tx.k == "cancel", false
                if tx.k ~= "sale" and type(GetInboxItem) == "function" then
                    local okG, _, id, _, q = pcall(GetInboxItem, i, 1)
                    if okG and num(id) then
                        tx.id = id
                        if back and num(q) then tx.q, gotQ = q, true end
                    end
                end
                -- objet rendu (expiree, annulee) : la quantite fait partie de
                -- la cle. Objet deja retire (le courrier reste affiche un
                -- moment, sans piece jointe) : rien a compter, il l a ete a
                -- la lecture d avant ; sinon la quantite retombait a 1 et le
                -- courrier etait compte une seconde fois (05/12). Quantite
                -- illisible (objet pas encore charge) : lu a la prochaine fois.
                if back then
                    local nItems, fq = num(itemCount), num(firstQty)
                    if not gotQ and fq and fq > 0 then tx.q, gotQ = fq, true end
                    if nItems == 0 or not gotQ then tx = nil end
                end
            end
            if tx then
                -- encore a relever : or d une vente, objet d un achat ou rendu
                local cashNow = num(money) or 0
                if tx.k == "sale" and cashNow > 0 then
                    box.n, box.money = box.n + 1, box.money + cashNow
                elseif tx.k ~= "sale" and (num(itemCount) or 0) > 0 then
                    box.items = box.items + 1
                end
                -- vente : l argent qu elle rapporte (prix - commission + depot,
                -- egal a l or joint), pas l or encore joint : une fois l or
                -- pris, le courrier reste affiche un moment a 0 et etait
                -- compte une seconde fois (05/12)
                local cash = cashNow
                if tx.k == "sale" then cash = (tx.p or 0) - (tx.fee or 0) + (tx.dep or 0) end
                mails[#mails + 1] = { tx = tx, parts = { tx.k, tx.item, tx.p or 0, tx.q or 1, cash }, expiry = expiry }
            end
        end
    end
    table.sort(mails, function(a, b) return a.expiry < b.expiry end)
    local have, used, fresh, usedOld = {}, {}, {}, {}
    local char = tostring(ns.CharKey())
    for _, m in ipairs(mails) do
        local old = table.concat(m.parts, "|")
        local base = old .. "|" .. char
        local bucket = math.floor(m.expiry / 1800)
        if not claimMail(r, base, bucket, have, used) and not claimMail(r, old, bucket, have, used)
           and not legacyMail(r, m.parts, bucket, m.tx.who, usedOld) then
            markMail(r, base, bucket, m.expiry, have, fresh)
            m.tx.t = now
            pushTx(m.tx)
            added = added + 1
        end
    end
    noteBox(r, box)
    -- une seule mise a jour des vues pour toute la boite
    if added > 0 then changed() end
    return added
end
AH.LedgerScanMail = scanInbox

-- menage des courriers deja comptes : un courrier expire n est plus dans
-- la boite, sa cle ne sert plus (un jour de marge)
-- doublons deja enregistres (bogues de la cle, voir legacyMail et l argent
-- d une vente dans scanInbox) : une vente sans acheteur suivie de la meme
-- vente avec acheteur (meme personnage, objet, prix, quantite, commission
-- et depot, a moins de 31 jours) : une seule gardee (la premiere, avec le
-- nom de l acheteur). Une seule fois par compta (r.dedup, 05/12) : les
-- causes de ces doublons sont corrigees, et refaite a chaque connexion la
-- fusion effacait de vraies ventes identiques (acheteur inconnu pour la
-- premiere, connu pour la seconde). Et operations de plus de 90 jours :
-- retirees, a chaque connexion.
local TX_DAYS = 90
-- 05/12 : en un seul passage. Avant, chaque vente sans acheteur (presque
-- toutes sur ce client) relisait toutes les operations des 31 jours
-- suivants : 3 000 operations = des millions de tours, "script ran too
-- long" a la connexion. Les ventes avec acheteur sont d abord rangees par
-- signature (perso, objet, prix, quantite, commission, depot), dans l ordre.
local function saleSig(a)
    return table.concat({ tostring(a.char), tostring(a.item), tostring(a.p), tostring(a.q or 1),
                          tostring(a.fee or 0), tostring(a.dep or 0) }, "\1")
end
-- indices des ventes avec acheteur a retirer (doublons d une vente sans
-- acheteur, qui prend leur nom)
local function findDups(list)
    local named, from = {}, {}     -- signature -> indices des ventes avec acheteur ; premier encore utile
    for j = 1, #list do
        local b = list[j]
        if b.k == "sale" and b.who and b.who ~= "" then
            local s = saleSig(b)
            local l = named[s]
            if not l then l = {} named[s] = l from[s] = 1 end
            l[#l + 1] = j
        end
    end
    local drop = {}
    for i = 1, #list do
        local a = list[i]
        if a.k == "sale" and (a.who == nil or a.who == "") then
            local s = saleSig(a)
            local l = named[s]
            if l then
                -- les ventes avec acheteur d avant celle-ci ne servent plus
                local p = from[s]
                while l[p] and l[p] <= i do p = p + 1 end
                from[s] = p
                for q = p, #l do
                    local j = l[q]
                    local b = list[j]
                    if (b.t or 0) - (a.t or 0) > 31 * 86400 then break end
                    if not drop[j] then
                        -- la premiere garde sa date et prend le nom de l acheteur
                        a.who = b.who
                        drop[j] = true
                        break
                    end
                end
            end
        end
    end
    return drop
end

local function cleanLedger()
    local r = ledger()
    if not r or type(r.tx) ~= "table" then return 0, 0 end
    local drop = r.dedup and {} or findDups(r.tx)
    local old = time() - TX_DAYS * 86400
    local kept, dups, aged = {}, 0, 0
    for i, tx in ipairs(r.tx) do
        if drop[i] then
            dups = dups + 1
        elseif (tx.t or 0) < old then
            aged = aged + 1
        else
            kept[#kept + 1] = tx
        end
    end
    if dups + aged > 0 then
        r.tx = kept
        changed()
    end
    -- pose a la fin : une fusion coupee par le jeu reprend a la connexion suivante
    r.dedup = true
    return dups, aged
end
AH.LedgerClean = cleanLedger

local function purgeSeen()
    local r = ledger()
    if not r then return end
    local now = time()
    local drop = {}
    for k, exp in pairs(r.seen) do
        if type(exp) ~= "number" or exp < now - 86400 or exp > now + SEEN_DAYS * 86400 then drop[#drop + 1] = k end
    end
    for _, k in ipairs(drop) do r.seen[k] = nil end
end

---------------------------------------------------------------------------
-- Depots et frais d annulation : argent parti pres d une creation /
-- annulation d enchere
---------------------------------------------------------------------------

local lastMoney
local drops = {}         -- { t, montant } recents
local pending = {}       -- { t, k } evenements HV en attente de l argent

local function matchDrop(k)
    local now = GetTime()
    for i, d in ipairs(drops) do
        if math.abs(now - d.t) <= MATCH then
            table.remove(drops, i)
            addTx({ k = k, p = d.amount })
            return true
        end
    end
    return false
end

local function onMoney()
    local m = num(call(GetMoney))
    if not m then return end
    if lastMoney and m < lastMoney and ns.AHFrame and ns.AHFrame() then
        local d = { t = GetTime(), amount = lastMoney - m }
        -- un evenement HV attendait cet argent ?
        local used = false
        for i, p in ipairs(pending) do
            if d.t - p.t <= MATCH then
                table.remove(pending, i)
                addTx({ k = p.k, p = d.amount })
                used = true
                break
            end
        end
        if not used then
            drops[#drops + 1] = d
            while #drops > 5 do table.remove(drops, 1) end
        end
    end
    lastMoney = m
end

local function onAuctionEvent(k)
    if not matchDrop(k) then
        pending[#pending + 1] = { t = GetTime(), k = k }
        while #pending > 10 do table.remove(pending, 1) end
    end
end

---------------------------------------------------------------------------
-- Or de tous les persos
---------------------------------------------------------------------------

local function goldDB()
    local db = AH.DB()
    if not db then return nil end
    if type(db.gold) ~= "table" then db.gold = {} end
    return db.gold
end

local function recordGold()
    local g = goldDB()
    local m = num(call(GetMoney))
    if not (g and m) then return end
    local key = ns.CharKey()
    local pts = g[key]
    if type(pts) ~= "table" then
        pts = {}
        g[key] = pts
    end
    local now = time()
    local last = pts[#pts]
    if last and last[2] == m then return end
    -- un point par heure : le dernier de l heure remplace le precedent
    if last and math.floor(last[1] / 3600) == math.floor(now / 3600) then
        last[1], last[2] = now, m
    else
        pts[#pts + 1] = { now, m }
    end
    ver.gold = ver.gold + 1
end

-- reparation (une fois) : l or etait aussi releve a la deconnexion, ou le
-- jeu le rend a 0 (vu le 09/10 : un 0 a chaque deconnexion et rechargement) ;
-- ces faux zeros sont retires de l historique
local function dropLogoutZeros()
    local db = AH.DB()
    local g = goldDB()
    if not (db and g) or db.goldZeroFix then return end
    db.goldZeroFix = true
    for _, pts in pairs(g) do
        if type(pts) == "table" then
            for i = #pts, 1, -1 do
                local p = pts[i]
                if type(p) == "table" and p[2] == 0 then table.remove(pts, i) end
            end
        end
    end
    ver.gold = ver.gold + 1
end

-- au-dela de 7 jours, un point par jour (le dernier du jour)
local function compactGold()
    local g = goldDB()
    if not g then return end
    local now = time()
    for key, pts in pairs(g) do
        if type(pts) == "table" then
            local out, lastDay = {}, nil
            for _, p in ipairs(pts) do
                if type(p) == "table" and num(p[1]) and num(p[2]) and now - p[1] < GOLD_DAYS * 86400 then
                    local day = math.floor(p[1] / 86400)
                    if now - p[1] > 7 * 86400 and lastDay == day then
                        out[#out] = p
                    else
                        out[#out + 1] = p
                    end
                    lastDay = day
                end
            end
            g[key] = out
        end
    end
    ver.gold = ver.gold + 1
end

-- or total (tous les persos, ou le seul perso who) a la fin de chacun des
-- `days` derniers jours : { { day, gold }, ... }, du plus ancien a aujourd hui
-- (gold nil : aucun point avant ce jour). Un seul passage par perso (les
-- points sont dans l ordre) : 365 jours sans relire tout l historique a
-- chaque jour.
function AH.GoldSeries(days, who)
    local g = goldDB() or {}
    local today = math.floor(time() / 86400)
    local out = {}
    for i = 1, days do out[i] = { day = today - days + i } end
    for key, pts in pairs(g) do
        if type(pts) == "table" and (who == nil or key == who) then
            local j, v = 1, nil
            for i = 1, days do
                local dayEnd = (out[i].day + 1) * 86400
                local p = pts[j]
                while type(p) == "table" and (num(p[1]) or 0) < dayEnd do
                    v = p[2]
                    j = j + 1
                    p = pts[j]
                end
                if v then out[i].gold = (out[i].gold or 0) + v end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Bilans
---------------------------------------------------------------------------

-- bilan depuis `since` (horodatage), pour tous les persos ou le seul perso
-- who : sales (net), buys, fees, profit, nSales, nBuys, nExpired
function AH.LedgerSummary(since, who)
    local r = ledger()
    local s = { sales = 0, buys = 0, fees = 0, nSales = 0, nBuys = 0, nExpired = 0 }
    for _, tx in ipairs(r and r.tx or {}) do
        if (tx.t or 0) >= since and (who == nil or tx.char == who) then
            if tx.k == "sale" then
                s.sales = s.sales + (tx.p or 0) - (tx.fee or 0)
                s.fees = s.fees - (tx.dep or 0)
                s.nSales = s.nSales + 1
            elseif tx.k == "buy" then
                s.buys, s.nBuys = s.buys + (tx.p or 0), s.nBuys + 1
            elseif tx.k == "deposit" or tx.k == "cancelfee" then
                s.fees = s.fees + (tx.p or 0)
            elseif tx.k == "expired" or tx.k == "cancel" then
                s.nExpired = s.nExpired + 1
            end
        end
    end
    s.fees = math.max(0, s.fees)
    s.profit = s.sales - s.buys - s.fees
    return s
end

-- meilleures ventes depuis `since` (tous les persos ou who) : { item, q, net }
-- par recette decroissante
function AH.LedgerTop(since, n, who)
    local r = ledger()
    local by, out = {}, {}
    for _, tx in ipairs(r and r.tx or {}) do
        if tx.k == "sale" and (tx.t or 0) >= since and (who == nil or tx.char == who) then
            local e = by[tx.item]
            if not e then
                e = { item = tx.item, q = 0, net = 0 }
                by[tx.item] = e
                out[#out + 1] = e
            end
            e.q, e.net = e.q + (tx.q or 1), e.net + (tx.p or 0) - (tx.fee or 0)
        end
    end
    table.sort(out, function(a, b) return a.net > b.net end)
    while #out > (n or 5) do table.remove(out) end
    return out
end

-- derniere vente d un objet (par son nom) : prix unitaire brut, horodatage
-- index nom -> derniere vente, refait quand le registre change (infobulles :
-- avant, tout le registre parcouru dix fois par seconde). txVer : registre
-- plein, un ajout en retire un, la taille ne bouge plus (index fige)
local saleIdx, saleIdxOf, saleIdxN, saleIdxVer = {}, nil, -1, -1
function AH.LastSale(name)
    local r = ledger()
    if not (r and name) then return nil end
    if saleIdxOf ~= r.tx or saleIdxN ~= #r.tx or saleIdxVer ~= txVer then
        saleIdx, saleIdxOf, saleIdxN, saleIdxVer = {}, r.tx, #r.tx, txVer
        for _, tx in ipairs(r.tx) do
            if tx.k == "sale" and tx.item then saleIdx[tx.item] = tx end
        end
    end
    local tx = saleIdx[name]
    if tx then return (tx.p or 0) / math.max(1, tx.q or 1), tx.t end
end

-- debut du jour local (minuit, heure locale comme les dates affichees ;
-- avant : minuit UTC, 1 h ou 2 h a Paris) ; repli sur l UTC
local function dayStart(now)
    local today = math.floor(now / DAY) * DAY
    local lt = date and date("*t", now)
    if type(lt) == "table" then
        local t0 = time({ year = lt.year, month = lt.month, day = lt.day, hour = 0 })
        if type(t0) == "number" then today = t0 end
    end
    return today
end

-- debuts des trois periodes du bilan : aujourd hui, 7 jours, 30 jours
local function periods(now)
    return { dayStart(now), now - 7 * DAY, now - 30 * DAY }
end

---------------------------------------------------------------------------
-- Vue du panneau /corp compta
---------------------------------------------------------------------------

-- vert des ventes : AH.TINT.good (Widgets.lua), en "rrggbb"
local SALE_RRGGBB = ((AH.Hex and AH.TINT and AH.TINT.good and AH.Hex(AH.TINT.good)) or "|cff70e08a"):sub(5)
local KIND = { sale = { "BOOK_K_SALE", SALE_RRGGBB }, buy = { "BOOK_K_BUY", "ff9060" }, expired = { "BOOK_K_EXPIRED", "9d9d9d" },
               cancel = { "BOOK_K_CANCEL", "9d9d9d" }, deposit = { "BOOK_K_DEPOSIT", "ffa040" }, cancelfee = { "BOOK_K_CANCELFEE", "ffa040" } }

local function signed(c)
    if c < 0 then return "|cffff6060-" .. AH.Money(-c) .. "|r" end
    return AH.Money(c)
end

local function txAmount(tx)
    if tx.k == "sale" then return (tx.p or 0) - (tx.fee or 0) end
    if tx.k == "buy" or tx.k == "deposit" or tx.k == "cancelfee" then return -(tx.p or 0) end
end

local views = {}

local function buildView(page, w, top)
    local v = { page = page, w = w }
    local PAD = 8
    local y = top
    AH.Header(page, L.BOOK_SEC_SUMMARY, y)
    y = y - 22
    -- tableau : libelle + 3 colonnes
    local colW = math.floor((w - PAD * 2 - 70) / 3)
    v.cells = {}
    local heads = { L.BOOK_TODAY, L.BOOK_7D, L.BOOK_30D }
    for c = 1, 3 do
        local fs = AH.Text(page, "GameFontNormalSmall", "RIGHT")
        fs:SetPoint("TOPLEFT", page, "TOPLEFT", PAD + 70 + (c - 1) * colW, y)
        fs:SetWidth(colW)
        fs:SetText(heads[c])
    end
    y = y - 15
    local rows = { "sales", "buys", "fees", "profit" }
    local labels = { sales = L.BOOK_SALES, buys = L.BOOK_BUYS, fees = L.BOOK_FEES, profit = L.BOOK_PROFIT }
    for _, key in ipairs(rows) do
        local lab = AH.Text(page, "GameFontHighlightSmall", "LEFT")
        lab:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, y)
        lab:SetWidth(70)
        lab:SetText(labels[key])
        v.cells[key] = {}
        for c = 1, 3 do
            local fs = AH.Text(page, "GameFontHighlightSmall", "RIGHT")
            fs:SetPoint("TOPLEFT", page, "TOPLEFT", PAD + 70 + (c - 1) * colW, y)
            fs:SetWidth(colW)
            v.cells[key][c] = fs
        end
        y = y - 15
    end
    y = y - 8
    -- or de tous les persos : 30 barres
    AH.Header(page, L.BOOK_SEC_GOLD, y)
    y = y - 22
    v.goldNow = AH.Text(page, "GameFontHighlightSmall", "LEFT")
    v.goldNow:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, y)
    y = y - 14
    local chartH = 60
    local chart = CreateFrame("Frame", nil, page)
    chart:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, y)
    chart:SetSize(w - PAD * 2, chartH)
    local back = chart:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.25)
    v.bars = {}
    local bw = (w - PAD * 2) / 30
    for i = 1, 30 do
        local b = CreateFrame("Frame", nil, chart)
        b:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", (i - 1) * bw, 0)
        b:SetSize(math.max(1, bw - 1), chartH)
        b:EnableMouse(true)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetPoint("BOTTOMLEFT")
        b.tex:SetPoint("BOTTOMRIGHT")
        b.tex:SetHeight(1)
        ns.NoSnap(b.tex)
        ns.UI.Gradient(b.tex, "VERTICAL", C.violet[1], C.violet[2], C.violet[3], 0.9, C.gold[1], C.gold[2], C.gold[3], 0.9)
        b:SetScript("OnEnter", function(self)
            if not self.data then return end
            local t = ns.Tooltip(self, "ANCHOR_TOP")
            t:AddLine(date and date("%d/%m", self.data.day * 86400 + 43200) or tostring(self.data.day))
            t:AddLine(self.data.gold and AH.Money(self.data.gold) or "?", 1, 1, 1)
            t:Show()
        end)
        b:SetScript("OnLeave", function() ns.HideTooltip() end)
        v.bars[i] = b
    end
    v.chartH = chartH
    y = y - chartH - 10
    -- meilleures ventes
    AH.Header(page, L.BOOK_SEC_TOP, y)
    y = y - 22
    v.top = {}
    for i = 1, 3 do
        local fs = AH.Text(page, "GameFontHighlightSmall", "LEFT")
        fs:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, y)
        fs:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)
        v.top[i] = fs
        y = y - 14
    end
    y = y - 6
    -- dernieres operations
    AH.Header(page, L.BOOK_SEC_LAST, y)
    y = y - 22
    v.list = AH.List(page, 16, function(list)
        local row = CreateFrame("Frame", nil, list)
        row.when = AH.Text(row, "GameFontDisableSmall", "LEFT")
        row.when:SetPoint("LEFT", 0, 0)
        row.when:SetWidth(34)
        row.kind = AH.Text(row, "GameFontHighlightSmall", "LEFT")
        row.kind:SetPoint("LEFT", row.when, "RIGHT", 2, 0)
        row.kind:SetWidth(54)
        row.amount = AH.Text(row, "GameFontHighlightSmall", "RIGHT")
        row.amount:SetPoint("RIGHT", 0, 0)
        row.item = AH.Text(row, "GameFontHighlightSmall", "LEFT")
        row.item:SetPoint("LEFT", row.kind, "RIGHT", 2, 0)
        row.item:SetPoint("RIGHT", row.amount, "LEFT", -4, 0)
        return row
    end, function(row, tx)
        row.when:SetText(date and date("%d/%m", tx.t) or "")
        local k = KIND[tx.k] or { "", "ffffff" }
        row.kind:SetText("|cff" .. k[2] .. (L[k[1]] or tx.k) .. "|r")
        local item = tx.item or ""
        if tx.q and tx.q > 1 then item = item .. " x" .. tx.q end
        if tx.who and tx.who ~= "" then item = item .. " |cff9d9d9d(" .. tx.who .. ")|r" end
        row.item:SetText(item)
        local a = txAmount(tx)
        row.amount:SetText(a and signed(a) or "")
    end)
    v.list:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, y)
    v.list:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -PAD, 8)
    v.empty = AH.Text(page, "GameFontDisableSmall", "LEFT")
    v.empty:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, y)
    v.empty:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)
    v.empty:SetHeight(44)
    v.empty:SetWordWrap(true)
    v.empty:SetJustifyV("TOP")
    v.empty:SetText(L.BOOK_EMPTY)
    views[#views + 1] = v
    return v
end

local function fillView(v)
    local now = time()
    -- "Aujourd hui" depuis minuit, heure locale comme les dates de la liste
    for c, since in ipairs(periods(now)) do
        local s = AH.LedgerSummary(since)
        v.cells.sales[c]:SetText(AH.Money(s.sales))
        v.cells.buys[c]:SetText(AH.Money(s.buys))
        v.cells.fees[c]:SetText(AH.Money(s.fees))
        v.cells.profit[c]:SetText(signed(s.profit))
    end
    local series = AH.GoldSeries(30)
    local max = 0
    for _, d in ipairs(series) do if d.gold and d.gold > max then max = d.gold end end
    for i, b in ipairs(v.bars) do
        local d = series[i]
        b.data = d
        local h = (d and d.gold and max > 0) and math.max(1, v.chartH * d.gold / max) or 1
        b.tex:SetHeight(h)
        b.tex:SetAlpha((d and d.gold) and 1 or 0.2)
    end
    local last = series[#series]
    v.goldNow:SetText(string.format(L.BOOK_GOLD_NOW, AH.Money(last and last.gold or 0)))
    local top = AH.LedgerTop(now - 30 * 86400, 3)
    for i, fs in ipairs(v.top) do
        local e = top[i]
        fs:SetText(e and string.format(L.BOOK_TOP_LINE, e.item, e.q, AH.Money(e.net)) or "")
    end
    local r = ledger()
    local list = {}
    for i = #(r and r.tx or {}), 1, -1 do list[#list + 1] = r.tx[i] end
    v.list:SetData(list)
    v.empty:SetShown(#list == 0)
end

---------------------------------------------------------------------------
-- Page « Comptabilite » de la vue plein format (cle book, ordre 60)
--   sous-entrees : sum (Bilan), ops (Operations), gold (Or des persos) ;
--   liste deroulante du perso en haut a droite (book.who, nil : tous) ;
--   filtres des operations : type (book.kind) et texte cherche (pas
--   garde) ; tris gardes (book.opsSort, book.goldSort) ; duree du
--   graphique de l or (book.goldDays : 30, 90 ou 365 jours). Plein.lua
--   appelle refresh chaque seconde : chaque bloc n est recalcule que si
--   ses donnees, ses filtres ou la demi-minute ont change.
--   Le bloc des operations (titre, recherche, type, tableau) sert aux deux
--   sous-entrees : en bas a droite du Bilan, sur toute la page (avec le
--   bandeau de detail) dans Operations.
--   Filtres des operations : perso, type, texte cherche (objet ou acheteur,
--   sans casse ni accents, UTF-8 compris : fold) ; « Cet objet seulement »
--   (bouton, clic droit, clic sur une meilleure vente) pose un filtre EXACT
--   sur le nom (P.item), retire des que le joueur tape dans le champ.
--   Toute la page est dans un bloc do ... end : ses locales (plus d une
--   centaine) ne comptent plus apres lui dans la limite de 200 locales
--   actives du bloc principal (Lua 5.1) ; le banc d essai prend ce qu il
--   lui faut dans bookPage. Mesures de la page : table K (une locale).
---------------------------------------------------------------------------

local bookPage = {}      -- fonctions de la page pour le banc d essai (AH._book)

do -- page « Comptabilite »

local K = {
    TOP_Y = -30,         -- haut du contenu, sous la ligne du titre
    DET_H = 120,         -- bandeau de detail (Operations)
    SUM_W = 312,         -- bloc du bilan (le graphique prend le reste)
    SUM_H = 116,         -- ligne du bilan et du graphique
    SUM_LAB = 96,        -- colonne des libelles du bilan
    SUM_ROW = 20,
    LEFT_W = 200,        -- colonne meilleures ventes + courrier (Bilan)
    TOP_N = 5,           -- meilleures ventes
    CHART_DAYS = 30,     -- benefice par jour
    GOLD_TABLE_H = 184,  -- tableau des persos (8 lignes)
    SPAN_W = 96,         -- liste de la duree du graphique de l or
    AMOUNT_W = 80,       -- colonne Montant (« depot perdu » des expirees)
    OPS_FIELD_W = 130,   -- filtre des operations dans le bloc du Bilan (404 px)
    DEP_ICON = "Interface\\Icons\\INV_Misc_Coin_02",
}
local GRAY = { 0.62, 0.60, 0.66 }
local GOOD = (AH.TINT and AH.TINT.good) or { 0.44, 0.88, 0.54 }
local BAD = (AH.TINT and AH.TINT.bad) or { 1.00, 0.54, 0.49 }
local KIND_SETS = { sale = { sale = true }, buy = { buy = true }, expired = { expired = true },
                    cancel = { cancel = true }, fees = { deposit = true, cancelfee = true } }
-- « Frais » (BOOK_FEES, comme l ancien bilan) : « Depots et frais » etait
-- coupe dans la liste de 110 px et dans la colonne des libelles (deDE, esES, itIT)
local KIND_OPTS = { { "all", "BOOK_KIND_ALL" }, { "sale", "BOOK_SALES" }, { "buy", "BOOK_BUYS" },
                    { "expired", "BOOK_KIND_EXPIRED" }, { "cancel", "BOOK_KIND_CANCEL" }, { "fees", "BOOK_FEES" } }
local SPANS = { { 30, "BOOK_30D" }, { 90, "BOOK_90D" }, { 365, "BOOK_365D" } }
local SUM_ROWS = { { "sales", "BOOK_NET_SALES" }, { "buys", "BOOK_BUYS" }, { "fees", "BOOK_FEES" }, { "profit", "BOOK_PROFIT" } }

-- etat de la page : cadres, filtres, tampons (une seule table : peu
-- d upvalues pour les fonctions qui s en servent)
local P = { sub = "sum", search = "", seen = {} }

-- couleurs des types d operation ({r,g,b} tires de KIND)
local KIND_RGB = {}
for k, e in pairs(KIND) do
    local h = e[2]
    KIND_RGB[k] = { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 }
end

local function kindName(k)
    local e = KIND[k]
    return (e and L[e[1]]) or tostring(k or "?")
end

-- montant signe : "+12po" (vert), "-3pa" (rouge), "0pc" (gris)
local function plusMinus(c)
    c = num(c) or 0
    if c < 0 then return "-" .. AH.Money(-c), BAD end
    if c > 0 then return "+" .. AH.Money(c), GOOD end
    return AH.Money(0), GRAY
end

-- montant a la piece d or pres des 1 po (sous-texte court de la tuile)
local function roundGold(c)
    c = num(c) or 0
    if c >= 10000 then return AH.Money(math.floor(c / 10000 + 0.5) * 10000) end
    return AH.Money(c)
end

-- "Nom-Royaume" -> "Nom"
local function charName(key)
    if type(key) ~= "string" or key == "" then return "?" end
    return key:match("^([^%-]+)") or key
end

-- couleur de classe du perso (module Persos : CorpUIDB.alts), sinon le texte
local function charColor(key)
    local alts = ns.root and ns.root.alts
    local a = type(alts) == "table" and alts[key]
    local class = type(a) == "table" and str(a.class)
    if class and ns.ClassColor then return ns.ClassColor(class) end
    return C.text[1], C.text[2], C.text[3]
end

local function ago(t)
    return (ns.FormatAgo and num(t)) and ns.FormatAgo(t) or "?"
end

local function fullDate(t)
    if not (date and num(t)) then return "" end
    return date("%d/%m/%Y %H:%M", t)
end

local function countText(n)
    if BreakUpLargeNumbers then
        local ok, s = pcall(BreakUpLargeNumbers, n)
        if ok and type(s) == "string" then return s end
    end
    return tostring(n)
end

-- texte au singulier pour 1 (« 1 vente »), sinon au pluriel (cles *1 :
-- meme texte que le pluriel dans les langues sans accord, ruRU zh ko)
local function nText(n, one, many)
    if n == 1 then return one end
    return many
end

-- Recherche sans casse ni accents, en UTF-8 : string.lower ne touche que
-- l ASCII (« etoffe » ne trouvait pas « Etoffe runique » accentue, ni le
-- russe tape en minuscules). Lettres latines de 2 octets (C3 xx, OE, Y
-- trema) -> lettre de base en minuscule ; cyrillique -> minuscule (Yo ->
-- Ie, comme on l ecrit souvent) ; puis :lower() pour l ASCII. Une table
-- d une sequence de 2 octets vers son remplacement ; formes repliees
-- gardees par nom (une seule fois par objet, pas a chaque frappe).
local fold
do -- repli (seul fold sert apres)
local FOLD_PAT = "[\195\197\208\209][\128-\191]"
local FOLD = {}
do
    local latin = { "a", "a", "a", "a", "a", "a", "ae", "c", "e", "e", "e", "e", "i", "i", "i", "i",
                    "d", "n", "o", "o", "o", "o", "o", false, "o", "u", "u", "u", "u", "y", false, "ss" }
    for i, v in ipairs(latin) do
        if v then
            FOLD["\195" .. string.char(127 + i)] = v          -- majuscules (80-9F)
            if i < 32 then FOLD["\195" .. string.char(159 + i)] = v end   -- minuscules (A0-BE)
        end
    end
    FOLD["\195\191"] = "y"
    FOLD["\197\146"], FOLD["\197\147"], FOLD["\197\184"] = "oe", "oe", "y"
    for b = 128, 143 do FOLD["\208" .. string.char(b)] = "\209" .. string.char(b + 16) end
    for b = 144, 159 do FOLD["\208" .. string.char(b)] = "\208" .. string.char(b + 32) end
    for b = 160, 175 do FOLD["\208" .. string.char(b)] = "\209" .. string.char(b - 32) end
    FOLD["\208\129"], FOLD["\209\145"] = "\208\181", "\208\181"
end
local folded, nFolded = {}, 0
function fold(s)
    if type(s) ~= "string" then return "" end
    local f = folded[s]
    if f then return f end
    f = s:gsub(FOLD_PAT, FOLD)
    f = f:lower()
    if nFolded >= 8000 then folded, nFolded = {}, 0 end
    folded[s], nFolded = f, nFolded + 1
    return f
end
end -- repli

-- numero d objet d une operation : celui du courrier, sinon par son nom
-- (objet dans le cache du jeu, ou noms vus par le module Persos)
local nameIds, revNames = {}, nil
local function idOfName(name)
    if type(name) ~= "string" then return nil end
    local id = nameIds[name]
    if id then return id end
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    id = fn and num(call(fn, name))
    if not id then
        if not revNames then
            revNames = {}
            local names = ns.root and ns.root.itemNames
            for k, n in pairs(type(names) == "table" and names or {}) do
                if type(n) == "string" then revNames[n] = tonumber(k) end
            end
        end
        id = revNames[name]
    end
    if id then nameIds[name] = id end
    return id
end

local function idOf(tx)
    return num(tx.id) or idOfName(tx.item)
end

local function itemText(id, name)
    if id and AH.QualityHex then return AH.QualityHex(id) .. name .. "|r" end
    return name
end

---------------------------------------------------------------------------
-- Page : filtres et listes
---------------------------------------------------------------------------

local function whoOf()
    local w = bookOpts().who
    if type(w) == "string" and w ~= "" then return w end
end

local function kindOf()
    local k = bookOpts().kind
    if KIND_SETS[k] then return k end
    return "all"
end

local function goldDays()
    local d = num(bookOpts().goldDays)
    for _, s in ipairs(SPANS) do if s[1] == d then return d end end
    return 30
end

local function sortStore(key)
    local o = bookOpts()
    if type(o[key]) ~= "table" then o[key] = {} end
    return o[key]
end

-- persos connus : celui-ci, ceux du registre (ce royaume), ceux de l or
local function knownChars()
    local me = ns.CharKey and ns.CharKey()
    local set, list = {}, {}
    local function add(k)
        if type(k) == "string" and k ~= "" and not set[k] then
            set[k] = true
            list[#list + 1] = k
        end
    end
    add(me)
    local r = ledger()
    for _, tx in ipairs(r and r.tx or {}) do add(type(tx) == "table" and tx.char or nil) end
    for k in pairs(goldDB() or {}) do add(k) end
    table.sort(list, function(a, b)
        if (a == me) ~= (b == me) then return a == me end
        local na, nb = charName(a):lower(), charName(b):lower()
        if na ~= nb then return na < nb end
        return a < b
    end)
    return list
end

local function whoOptions()
    local out = { { value = "", text = L.BOOK_WHO_ALL } }
    local chars, names = knownChars(), {}
    for _, k in ipairs(chars) do
        local n = charName(k)
        names[n] = (names[n] or 0) + 1
    end
    for _, k in ipairs(chars) do
        local n = charName(k)
        out[#out + 1] = { value = k, text = names[n] > 1 and k or n }
    end
    return out
end

local function kindOptions()
    local out = {}
    for i, o in ipairs(KIND_OPTS) do out[i] = { value = o[1], text = L[o[2]] } end
    return out
end

local function spanOptions()
    local out = {}
    for i, s in ipairs(SPANS) do out[i] = { value = s[1], text = L[s[2]] } end
    return out
end

-- benefice par jour local, du plus ancien a aujourd hui (t0 : minuit)
local function profitTip(e)
    local d = date and date("%d/%m", e.t + 43200) or ""
    return string.format(L.BOOK_BAR_TIP, d, (plusMinus(e.v))) .. "\n"
        .. string.format(L.BOOK_BAR_DETAIL, AH.Money(e.sales), AH.Money(e.buys), (plusMinus(-e.fees)))
end

-- debuts des `days` derniers jours locaux, le dernier = t0 (minuit
-- d aujourd hui) : par le calendrier (minuit du jour de chaque midi), pas
-- par pas de 24 h. Avant, un changement d heure dans les 30 jours (jours de
-- 23 h et de 25 h) faisait commencer les jours d avant lui a 23 h ou a 1 h :
-- une vente de 23 h 30 passait au lendemain pendant un mois.
local function dayStarts(t0, days)
    local out = {}
    for i = 1, days do out[i] = dayStart(t0 + 43200 - (days - i) * DAY) end
    return out
end

-- jour d une operation (t >= starts[1]) : par 24 h depuis le premier jour,
-- recale sur les vrais debuts (une heure d ecart au plus)
local function dayIndex(starts, t)
    local days = #starts
    local i = math.max(1, math.min(days, math.floor((t - starts[1]) / DAY) + 1))
    while i < days and t >= starts[i + 1] do i = i + 1 end
    while i > 1 and t < starts[i] do i = i - 1 end
    return i
end

local function dailyProfit(t0, who, days)
    local r = ledger()
    local starts = dayStarts(t0, days)
    local first = starts[1]
    local out = {}
    for i = 1, days do out[i] = { v = 0, sales = 0, buys = 0, fees = 0, t = starts[i], tip = profitTip } end
    for _, tx in ipairs(r and r.tx or {}) do
        local t = num(tx.t)
        if t and t >= first and (who == nil or tx.char == who) then
            local e = out[dayIndex(starts, t)]
            if tx.k == "sale" then
                e.sales = e.sales + (num(tx.p) or 0) - (num(tx.fee) or 0)
                e.fees = e.fees - (num(tx.dep) or 0)
            elseif tx.k == "buy" then
                e.buys = e.buys + (num(tx.p) or 0)
            elseif tx.k == "deposit" or tx.k == "cancelfee" then
                e.fees = e.fees + (num(tx.p) or 0)
            end
        end
    end
    -- depots et frais plafonnes a zero EN CUMUL depuis le premier jour (comme
    -- AH.LedgerSummary sur toute sa periode) : le depot rendu avec une vente
    -- compte le jour de la vente, a hauteur des depots deja payes dans le
    -- graphique, et la somme des barres = AH.LedgerSummary(premier jour).
    -- Avant, plafond jour par jour : un jour de vente sans mise en vente
    -- perdait son depot rendu, deja compte en frais le jour de la mise en
    -- vente (barres sous-estimees). La barre d aujourd hui peut donc
    -- depasser la case Aujourd hui (depot paye un autre jour, rendu ce jour).
    local cum, prev = 0, 0
    for i = 1, days do
        local e = out[i]
        cum = cum + e.fees
        local c = math.max(0, cum)
        e.fees, prev = c - prev, c
        e.v = e.sales - e.buys - e.fees
    end
    return out
end

-- operations du registre, filtrees : perso, type, puis soit l objet exact
-- (item : « Cet objet seulement », nom tel quel), soit le texte cherche
-- (objet ou acheteur, sans casse ni accents : fold)
local function opsRows(who, kind, search, item)
    local r = ledger()
    local set = KIND_SETS[kind]
    local s = (item == nil and type(search) == "string" and search ~= "") and fold(search) or nil
    local out = {}
    for _, tx in ipairs(r and r.tx or {}) do
        if type(tx) == "table" and (who == nil or tx.char == who) and (not set or set[tx.k]) then
            if item ~= nil then
                if tx.item == item then out[#out + 1] = tx end
            elseif not s or (type(tx.item) == "string" and fold(tx.item):find(s, 1, true))
               or (type(tx.who) == "string" and fold(tx.who):find(s, 1, true)) then
                out[#out + 1] = tx
            end
        end
    end
    return out
end

-- valeur de l or au plus tard a `at` (nil : rien de releve avant)
local function valueAt(pts, at)
    local v
    for _, p in ipairs(pts) do
        if type(p) == "table" and num(p[1]) and p[1] <= at then v = num(p[2]) else break end
    end
    return v
end

-- une ligne par perso (or, variation sur 7 et 30 jours, dernier releve) et
-- une ligne « Tous les persos » (cle "")
local function goldRows(now)
    local g = goldDB() or {}
    local rows = {}
    local total = { key = "", total = true, gold = 0 }
    for key, pts in pairs(g) do
        local last = type(pts) == "table" and pts[#pts]
        if type(last) == "table" and num(last[2]) then
            local row = { key = key, gold = last[2], t = num(last[1]) }
            local v7, v30 = valueAt(pts, now - 7 * DAY), valueAt(pts, now - 30 * DAY)
            row.d7 = v7 and (row.gold - v7) or nil
            row.d30 = v30 and (row.gold - v30) or nil
            rows[#rows + 1] = row
            total.gold = total.gold + row.gold
            if row.d7 then total.d7 = (total.d7 or 0) + row.d7 end
            if row.d30 then total.d30 = (total.d30 or 0) + row.d30 end
            if row.t and (not total.t or row.t > total.t) then total.t = row.t end
        end
    end
    if #rows > 0 then rows[#rows + 1] = total end
    return rows
end

---------------------------------------------------------------------------
-- Page : courrier (ventes pas encore comptees, or a relever)
---------------------------------------------------------------------------

local mailState, charMailLine, mailLines
do -- courrier (seuls mailState, charMailLine et mailLines servent apres)

-- encheres vendues de ce perso (l or arrive par courrier) : liste de
-- Blizzard (C_AuctionHouse, lecture seule), HV ouvert ; relue toutes les 2 s
local soldCache = { n = 0 }
local function soldWaiting()
    local now = GetTime and GetTime() or 0
    if soldCache.at and now - soldCache.at < 2 then return soldCache.n end
    soldCache.at = now
    local n = 0
    local ah = AH.api and AH.api()
    if ah and ns.AHFrame and ns.AHFrame() then
        local total = num(call(ah.GetNumOwnedAuctions)) or 0
        for i = 1, math.min(total, 500) do
            local a = call(ah.GetOwnedAuctionInfo, i)
            if type(a) == "table" and num(a.status) == 1 then n = n + 1 end
        end
    end
    soldCache.n = n
    return n
end

local function newMail()
    if type(HasNewMail) ~= "function" then return false end
    local ok, v = pcall(HasNewMail)
    return ok and not issecret(v) and v and true or false
end

-- persos qui ont quelque chose a relever : ce perso d abord, puis par nom
local function mailCharSort(a, b)
    if a.me ~= b.me then return a.me end
    return charName(a.key):lower() < charName(b.key):lower()
end

-- etat du courrier pour tous les persos (who nil) ou un seul : or et objets
-- vus dans la boite a sa derniere lecture (30 jours au plus), et par perso
-- (s.chars : { key, money, n, items, t } de ceux qui ont quelque chose a
-- relever ; s.others : vrai si un autre perso que celui-ci en fait partie,
-- tous les persos seulement) ; ventes en route et courrier non lu (ce perso
-- seulement). Courriers en attente de place (s.more) et date de lecture
-- (s.seen) : ceux de la boite du perso montre (who, sinon ce perso).
function mailState(who)
    local r = ledger()
    local me = ns.CharKey and ns.CharKey()
    local s = { money = 0, n = 0, items = 0, more = 0, sold = 0, new = false, known = false, chars = {}, others = false }
    local box = r and type(r.box) == "table" and r.box or {}
    local now = time()
    for key, b in pairs(box) do
        if type(b) == "table" and (who == nil or key == who) and num(b.t) and now - b.t < 30 * DAY then
            s.known = true
            local money, n, items = num(b.money) or 0, num(b.n) or 0, num(b.items) or 0
            s.money, s.n, s.items = s.money + money, s.n + n, s.items + items
            if n > 0 or items > 0 then
                s.chars[#s.chars + 1] = { key = key, money = money, n = n, items = items, t = b.t, me = key == me }
                if who == nil and key ~= me then s.others = true end
            end
        end
    end
    table.sort(s.chars, mailCharSort)
    local mine = box[who or me]
    s.seen = type(mine) == "table" and num(mine.t) or nil
    if s.seen and now - s.seen < 30 * DAY then s.more = num(mine.more) or 0 end
    if who == nil or who == me then
        s.sold = soldWaiting()
        s.new = newMail()
    end
    return s
end

-- « Herezia : 50 po dans la boite · 1 objet a retirer (boite lue il y a 10 j). »
function charMailLine(c)
    local parts = {}
    if c.n > 0 then parts[#parts + 1] = string.format(L.BOOK_TODO_MONEY, AH.Money(c.money)) end
    if c.items > 0 then parts[#parts + 1] = string.format(nText(c.items, L.BOOK_TODO_ITEMS1, L.BOOK_TODO_ITEMS), c.items) end
    return string.format(L.BOOK_MAIL_CHAR, charName(c.key), table.concat(parts, " · "), ago(c.t))
end

-- note « Courrier » du Bilan. Tous les persos, et un autre que celui-ci a
-- quelque chose a relever : une ligne par perso, avec sa date de lecture
-- (avant : un seul total, et la date de lecture de ce perso a cote)
function mailLines(who)
    local s = mailState(who)
    local out = {}
    if s.sold > 0 then out[#out + 1] = string.format(nText(s.sold, L.BOOK_MAIL_SOLD1, L.BOOK_MAIL_SOLD), s.sold) end
    if s.others then
        for _, c in ipairs(s.chars) do out[#out + 1] = charMailLine(c) end
    else
        if s.n > 0 then out[#out + 1] = string.format(nText(s.n, L.BOOK_MAIL_MONEY1, L.BOOK_MAIL_MONEY), AH.Money(s.money), s.n) end
        if s.items > 0 then out[#out + 1] = string.format(nText(s.items, L.BOOK_MAIL_ITEMS1, L.BOOK_MAIL_ITEMS), s.items) end
    end
    if s.more > 0 then out[#out + 1] = string.format(nText(s.more, L.BOOK_MAIL_MORE1, L.BOOK_MAIL_MORE), s.more) end
    if s.new then out[#out + 1] = L.BOOK_MAIL_NEW end
    if #out == 0 then out[1] = s.known and L.BOOK_MAIL_NONE or L.BOOK_MAIL_NEVER end
    if s.seen and not s.others then out[#out + 1] = string.format(L.BOOK_MAIL_SEEN, ago(s.seen)) end
    return out, s
end
end -- courrier

---------------------------------------------------------------------------
-- Page : actions (filtres, recherche a l HV)
---------------------------------------------------------------------------

local refreshPage            -- (plus bas)

local function setWho(v)
    local o = bookOpts()
    v = (type(v) == "string" and v ~= "") and v or nil
    if o.who == v then return end
    o.who = v
    if P.whoSel then P.whoSel:Refresh() end
    refreshPage()
end

local function setKind(v)
    bookOpts().kind = KIND_SETS[v] and v or "all"
    if P.kindSel then P.kindSel:Refresh() end
    refreshPage()
end

-- texte cherche (champ : onChange(texte, parUtilisateur)) : replie par fold
-- dans P.search. Le filtre exact P.item tombe des que le joueur tape, ou que
-- le champ ne montre plus le nom de l objet (B.search du banc, effacement)
local function setSearch(text, user)
    text = type(text) == "string" and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
    text = fold(text)
    local drop = P.item ~= nil and (user or text ~= fold(P.item))
    if drop then P.item = nil end
    if text == P.search and not drop then return end
    P.search = text
    refreshPage()
end

local function filtersOn()
    return P.item ~= nil or P.search ~= "" or kindOf() ~= "all"
end

local function clearFilters()
    bookOpts().kind = "all"
    P.item = nil
    if P.kindSel then P.kindSel:Refresh() end
    if P.field then P.field:SetValue("") end
    setSearch("")
    refreshPage()
end

-- les operations de cet objet seulement : filtre exact sur le nom (avant :
-- le nom dans le champ, et toute operation dont l objet ou l acheteur le
-- CONTENAIT passait : « Potion de soins » montrait aussi « Potion de soins
-- majeure »). Le champ montre le nom (SetValue : parUtilisateur faux, le
-- filtre reste) ; toujours redessine (meme texte deja tape, filtre nouveau)
local function onlyItem(name)
    if type(name) ~= "string" then return end
    P.item = name
    if P.field then P.field:SetValue(name) end
    P.search = fold(name)
    refreshPage()
end

-- recherche a l HV : le fil d achat de CorpUI s il est la (prix de
-- revente d une vente connu), sinon la recherche simple
local function searchItem(name, id, tx)
    if type(name) ~= "string" then return end
    if id and AH.StartFeed then
        local f = { id = id, text = name, source = "book", page = "book", sub = P.sub,
                    label = string.format(L.BOOK_FEED, kindName(tx and tx.k or "sale")) }
        local p, q = tx and num(tx.p), tx and math.max(1, num(tx.q) or 1)
        if tx and tx.k == "sale" and p and p > 0 then
            f.resale = p / q
            f.cut = (num(tx.fee) or 0) / p
        end
        AH.StartFeed(f)
    elseif AH.Search then
        AH.Search(id, name)
    end
end

local function searchTx(tx)
    if type(tx) == "table" then searchItem(tx.item, idOf(tx), tx) end
end

---------------------------------------------------------------------------
-- Page : cellules, infobulles et detail des operations
---------------------------------------------------------------------------

-- Cellules, detail et construction dans un bloc : seuls fillDetail (le
-- remplissage), layoutSub et buildPage (la page) servent apres lui.
local fillDetail, layoutSub, buildPage
do -- cellules et construction

local function whenCell(tx)
    local t = num(tx.t)
    if not t then return "" end
    local t0 = P.t0 or 0
    if t >= t0 then return ago(t) end   -- "il y a 2 h" (ns.FormatAgo)
    -- hier : depuis le minuit d hier (P.t1, par le calendrier : 23 h ou 25 h
    -- le lendemain d un changement d heure)
    if t >= (P.t1 or (t0 - DAY)) then return string.format(L.BOOK_WHEN_YDAY, date and date("%H:%M", t) or "") end
    return date and date("%d/%m", t) or ""
end

local function kindCell(tx)
    local c = KIND_RGB[tx.k] or GRAY
    return kindName(tx.k), c[1], c[2], c[3]
end

local function itemCell(tx)
    if type(tx.item) ~= "string" then
        local t = tx.k == "cancelfee" and L.BOOK_ITEM_CANCELFEE or L.BOOK_ITEM_DEPOSIT
        return t, GRAY[1], GRAY[2], GRAY[3]
    end
    local s = itemText(idOf(tx), tx.item)
    if type(tx.who) == "string" and tx.who ~= "" then s = s .. " |cff9d9d9d(" .. tx.who .. ")|r" end
    return s
end

local function qtyCell(tx)
    if tx.k == "deposit" or tx.k == "cancelfee" then return "" end
    return tostring(num(tx.q) or 1)
end

-- expiree, annulee : « depot perdu » en gris (le depot, paye a la mise en
-- vente, est sur sa propre ligne et deja compte : pas de montant ici, la
-- compta ne sait pas a quel objet il allait)
local function amountCell(tx)
    local a = txAmount(tx)
    if not a then
        if tx.k == "expired" or tx.k == "cancel" then return L.BOOK_AMT_LOST, GRAY[1], GRAY[2], GRAY[3] end
        return ""
    end
    local t, c = plusMinus(a)
    return t, c[1], c[2], c[3]
end

local function charCell(tx)
    return charName(tx.char), GRAY[1], GRAY[2], GRAY[3]
end

-- type · date · perso
local function txHead(tx)
    return kindName(tx.k) .. " · " .. fullDate(tx.t) .. " · " .. charName(tx.char)
end

-- lignes du detail (et de l infobulle) d une operation
local function txLines(tx)
    local p, q = num(tx.p) or 0, math.max(1, num(tx.q) or 1)
    local who = type(tx.who) == "string" and tx.who ~= "" and tx.who or nil
    local out = {}
    if tx.k == "sale" or tx.k == "buy" then
        local price = string.format(L.BOOK_DET_PRICE, AH.Money(p))
        if q > 1 then price = price .. " (" .. string.format(L.BOOK_DET_UNIT, AH.Money(p / q)) .. ")" end
        if tx.k == "sale" then
            local fee, dep = num(tx.fee) or 0, num(tx.dep) or 0
            out[1] = price .. " · " .. string.format(L.BOOK_DET_FEE, "-" .. AH.Money(fee))
                .. " · " .. string.format(L.BOOK_DET_DEP, "+" .. AH.Money(dep))
            out[2] = string.format(L.BOOK_DET_NET, AH.Money(p - fee + dep))
                .. (who and (" · " .. string.format(L.BOOK_DET_BUYER, who)) or "")
        else
            out[1] = price .. (who and (" · " .. string.format(L.BOOK_DET_SELLER, who)) or "")
        end
    elseif tx.k == "expired" or tx.k == "cancel" then
        out[1] = string.format(L.BOOK_DET_BACK, q)
        out[2] = tx.k == "expired" and L.BOOK_DET_EXPIRED or L.BOOK_DET_CANCELLED
    elseif tx.k == "deposit" or tx.k == "cancelfee" then
        out[1] = string.format(L.BOOK_DET_PAID, AH.Money(p))
        out[2] = tx.k == "deposit" and L.BOOK_DET_DEPOSIT or L.BOOK_DET_CANCELFEE
    end
    -- derniere vente connue de l objet (achat, expiree, annulee)
    if type(tx.item) == "string" and tx.k ~= "sale" then
        local lp, lt = AH.LastSale(tx.item)
        if lp then out[#out + 1] = L.BOOK_TIP_LAST .. " " .. AH.Money(lp) .. " (" .. ago(lt) .. ")" end
    end
    return out
end

local function opsHint()
    return P.sub == "ops" and L.BOOK_OPS_HINT or L.BOOK_OPS_HINT_SUM
end

local function opsEnter(rowFrame, tx)
    local extra = { { txHead(tx), 1, 0.82, 0.25 } }
    for _, l in ipairs(txLines(tx)) do extra[#extra + 1] = { l, 1, 1, 1 } end
    extra[#extra + 1] = { opsHint(), GRAY[1], GRAY[2], GRAY[3] }
    local id = type(tx.item) == "string" and idOf(tx) or nil
    if id and AH.ItemTip then
        AH.ItemTip(rowFrame, id, extra)
        return
    end
    local t = ns.Tooltip(rowFrame, "ANCHOR_RIGHT")
    t:AddLine((itemCell(tx)), 1, 1, 1)
    for _, e in ipairs(extra) do t:AddLine(e[1], e[2], e[3], e[4], true) end
    t:Show()
end

-- clic : detail (Bilan -> Operations) ; Maj-clic : chercher a l HV ;
-- clic droit : cet objet seulement
local function opsClick(tx, button)
    if button == "RightButton" then
        onlyItem(tx.item)
    elseif IsShiftKeyDown and IsShiftKeyDown() then
        searchTx(tx)
    elseif P.sub ~= "ops" and AH.ShowFull then
        AH.ShowFull(true, "book", "ops")
    end
end

-- pied du tableau : nombre d operations et aide. Au Bilan (bloc de ~390 px),
-- l aide courte (l aide entiere etait coupee : elle reste dans l infobulle
-- de chaque ligne, opsEnter)
local function opsFoot(t)
    local rows = t and t.GetRows and t:GetRows() or {}
    local n = #rows
    local hint = P.sub == "ops" and L.BOOK_OPS_HINT or L.BOOK_OPS_HINT_SHORT
    return string.format(nText(n, L.BOOK_OPS_COUNT1, L.BOOK_OPS_COUNT), countText(n)) .. "  ·  " .. hint
end

local function opsEmpty()
    return P.filtered and L.BOOK_OPS_NONE or L.BOOK_EMPTY
end

function fillDetail(tx)
    local d = P.detail
    if not d then return end
    if type(tx) ~= "table" then
        d:SetEmpty(L.BOOK_DET_NONE)
        return
    end
    local hasItem = type(tx.item) == "string"
    local id = hasItem and idOf(tx) or nil
    local title = hasItem and tx.item or (itemCell(tx))
    d:SetItem(id, title, txHead(tx), (not hasItem) and K.DEP_ICON or nil)
    d:SetLines(txLines(tx))
    d:SetButtons({
        { text = L.BOOK_BTN_SEARCH, onClick = function() searchTx(tx) end, disabled = not hasItem, tip = L.BOOK_BTN_SEARCH_TIP },
        { text = L.BOOK_BTN_ONLY, onClick = function() onlyItem(tx.item) end,
          disabled = not hasItem or P.item == tx.item },
        { text = L.BOOK_BTN_CLEAR, onClick = clearFilters, disabled = not filtersOn() },
    })
end

---------------------------------------------------------------------------
-- Page : construction
---------------------------------------------------------------------------

-- titre « Comptabilite » et liste du perso
local function buildHead(page)
    local sel = ns.UI.Select(page, 150, whoOptions, function() return whoOf() or "" end, setWho)
    sel:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
    P.whoSel = sel
    local lab = AH.Text(page, "GameFontHighlightSmall", "RIGHT")
    lab:SetPoint("TOPRIGHT", sel, "TOPLEFT", -6, 0)
    lab:SetPoint("BOTTOMLEFT", sel, "BOTTOMLEFT", -96, 0)
    lab:SetTextColor(GRAY[1], GRAY[2], GRAY[3])
    lab:SetText(L.BOOK_WHO)
    local title = AH.Text(page, "GameFontNormalLarge", "LEFT")
    pcall(ns.UI.HeadFont, title, AH.TITLE_SIZE or 16)
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    title:SetPoint("BOTTOMRIGHT", lab, "BOTTOMLEFT", -10, 0)
    title:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    title:SetText(L.MOD_BOOK)
    P.title = title
end

-- cellule du bilan : ligne r (0 = en-tete), colonne c (0 = libelles)
local function sumCell(box, r, c, font)
    local w = c == 0 and K.SUM_LAB or math.floor((K.SUM_W - 16 - K.SUM_LAB) / 3)
    local x = c == 0 and 8 or (8 + K.SUM_LAB + (c - 1) * w)
    local y = -6 - r * K.SUM_ROW
    local fs = AH.Text(box, font, c == 0 and "LEFT" or "RIGHT")
    fs:SetPoint("TOPLEFT", box, "TOPLEFT", x, y)
    fs:SetPoint("BOTTOMRIGHT", box, "TOPLEFT", x + w - (c == 0 and 0 or 4), y - K.SUM_ROW)
    return fs
end

local function buildSumTable(parent)
    local box = CreateFrame("Frame", nil, parent)
    box:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    box:SetSize(K.SUM_W, K.SUM_H)
    AH.Box(box)
    local heads = { L.BOOK_SEC_SUMMARY, L.BOOK_TODAY, L.BOOK_7D, L.BOOK_30D }
    for c = 0, 3 do
        local fs = sumCell(box, 0, c, "GameFontNormalSmall")
        fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
        fs:SetText(heads[c + 1])
    end
    P.cells = {}
    for r, row in ipairs(SUM_ROWS) do
        local last = r == #SUM_ROWS
        local font = last and "GameFontNormalSmall" or "GameFontHighlightSmall"
        if r % 2 == 0 then
            local st = box:CreateTexture(nil, "BACKGROUND", nil, 1)
            st:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -6 - r * K.SUM_ROW)
            st:SetPoint("BOTTOMRIGHT", box, "TOPRIGHT", -1, -6 - (r + 1) * K.SUM_ROW)
            st:SetColorTexture(1, 1, 1, 0.025)
        end
        local lab = sumCell(box, r, 0, font)
        local lc = last and C.gold or GRAY
        lab:SetTextColor(lc[1], lc[2], lc[3])
        lab:SetText(L[row[2]])
        local cells = {}
        for c = 1, 3 do cells[c] = sumCell(box, r, c, font) end
        P.cells[row[1]] = cells
    end
    -- filet au-dessus du benefice
    local line = box:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -6 - 4 * K.SUM_ROW)
    line:SetPoint("TOPRIGHT", box, "TOPRIGHT", -6, -6 - 4 * K.SUM_ROW)
    line:SetHeight(1)
    line:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.25)
    if ns.NoSnap then ns.NoSnap(line) end
    return box
end

local function buildProfitChart(parent, left)
    local box = CreateFrame("Frame", nil, parent)
    box:SetPoint("TOPLEFT", left, "TOPRIGHT", 10, 0)
    box:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    box:SetHeight(K.SUM_H)
    AH.Box(box)
    local sec = AH.Section(box, L.BOOK_CHART_PROFIT)
    sec:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -6)
    sec:SetPoint("TOPRIGHT", box, "TOPRIGHT", -8, -6)
    sec:SetRight(L.BOOK_30D)
    local bars = AH.Bars(box)
    bars:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -30)
    bars:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -8, 8)
    P.profitBars = bars
end

-- meilleure vente : clic = ses operations ; Maj-clic = la chercher a l HV
local function topClick(self, button)
    local e = self.data
    if not e then return end
    if button == "LeftButton" and IsShiftKeyDown and IsShiftKeyDown() then
        searchItem(e.item, idOfName(e.item), nil)
        return
    end
    -- toutes les operations de l objet : un type sans les ventes, garde
    -- d une autre fois (« Achats »), ne montrait rien ou pas la vente cliquee
    local k = kindOf()
    if k ~= "all" and k ~= "sale" then
        bookOpts().kind = "all"
        if P.kindSel then P.kindSel:Refresh() end
    end
    onlyItem(e.item)
    if AH.ShowFull then AH.ShowFull(true, "book", "ops") end
end

local function topEnter(self)
    local e = self.data
    if not e then return end
    local hint = { { L.BOOK_TOP_TIP, GRAY[1], GRAY[2], GRAY[3] } }
    local id = idOfName(e.item)
    if id and AH.ItemTip then
        AH.ItemTip(self, id, hint)
        return
    end
    local t = ns.Tooltip(self, "ANCHOR_RIGHT")
    t:AddLine(e.item, 1, 1, 1)
    t:AddLine(hint[1][1], GRAY[1], GRAY[2], GRAY[3], true)
    t:Show()
end

local function hideTip()
    if ns.HideTooltip then ns.HideTooltip() end
end

local function topLine(box, y)
    local b = CreateFrame("Button", nil, box)
    b:SetPoint("TOPLEFT", box, "TOPLEFT", 8, y)
    b:SetPoint("TOPRIGHT", box, "TOPRIGHT", -8, y)
    b:SetHeight(16)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.05)
    b.money = AH.Text(b, "GameFontHighlightSmall", "RIGHT")
    b.money:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    b.money:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    b.name = AH.Text(b, "GameFontHighlightSmall", "LEFT")
    b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    b.name:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -60, 0)
    b:SetScript("OnClick", topClick)
    b:SetScript("OnEnter", topEnter)
    b:SetScript("OnLeave", hideTip)
    b:Hide()
    return b
end

-- colonne de gauche du Bilan : meilleures ventes, courrier
local function buildLeftCol(parent)
    local box = CreateFrame("Frame", nil, parent)
    box:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(K.SUM_H + 10))
    box:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    box:SetWidth(K.LEFT_W)
    AH.Box(box)
    P.left = box
    local sec = AH.Section(box, L.BOOK_SEC_TOP)
    sec:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -8)
    sec:SetPoint("TOPRIGHT", box, "TOPRIGHT", -8, -8)
    P.top = {}
    for i = 1, K.TOP_N do P.top[i] = topLine(box, -32 - (i - 1) * 18) end
    local none = AH.Text(box, "GameFontHighlightSmall", "LEFT")
    none:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -32)
    none:SetPoint("TOPRIGHT", box, "TOPRIGHT", -8, -32)
    none:SetTextColor(GRAY[1], GRAY[2], GRAY[3])
    none:SetText(L.BOOK_TOP_NONE)
    P.topNone = none
    local y = -32 - K.TOP_N * 18 - 10
    local msec = AH.Section(box, L.BOOK_SEC_MAIL)
    msec:SetPoint("TOPLEFT", box, "TOPLEFT", 8, y)
    msec:SetPoint("TOPRIGHT", box, "TOPRIGHT", -8, y)
    local note = AH.Text(box, "GameFontHighlightSmall", "LEFT")
    note:SetPoint("TOPLEFT", box, "TOPLEFT", 8, y - 24)
    note:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -8, 8)
    note:SetWordWrap(true)
    note:SetJustifyV("TOP")
    note:SetTextColor(GRAY[1], GRAY[2], GRAY[3])
    P.mailNote = note
end

local opsDef
do -- cles de tri des operations (dans un bloc : locales de la page)
local function tKey(tx) return num(tx.t) end
local function kKey(tx) return kindName(tx.k) end
local function iKey(tx) return tx.item end
local function qKey(tx) return num(tx.q) end
local function cKey(tx) return charName(tx.char) end

function opsDef()
    return {
        rowH = 20, bg = false,
        cols = {
            { key = "when", title = L.BOOK_COL_WHEN, width = 64, text = whenCell, color = GRAY, sortKey = tKey, firstDesc = true },
            { key = "kind", title = L.BOOK_COL_KIND, width = 50, text = kindCell, sortKey = kKey },
            { key = "item", title = L.BOOK_COL_ITEM, width = 0, min = 90, item = idOf, text = itemCell, sortKey = iKey },
            { key = "qty", title = L.BOOK_COL_QTY, width = 28, align = "RIGHT", text = qtyCell, sortKey = qKey },
            { key = "amount", title = L.BOOK_COL_AMOUNT, width = K.AMOUNT_W, align = "RIGHT", text = amountCell, sortKey = txAmount },
            { key = "char", title = L.BOOK_COL_CHAR, width = 50, text = charCell, sortKey = cKey },
        },
        sort = { col = "when", desc = true },
        store = sortStore("opsSort"),
        onSelect = fillDetail, onClick = opsClick, onEnter = opsEnter,
        empty = opsEmpty, foot = opsFoot,
    }
end
end -- cles de tri des operations

-- bloc des operations : titre, recherche, type, tableau
local function buildOps(page)
    local box = CreateFrame("Frame", nil, page)
    AH.Box(box)
    P.opsBox = box
    local kindSel = ns.UI.Select(box, 110, kindOptions, kindOf, setKind)
    kindSel:SetPoint("TOPRIGHT", box, "TOPRIGHT", -6, -5)
    P.kindSel = kindSel
    -- champ de filtre commun (loupe, croix) ; largeur dans layoutSub
    local field = (AH.SearchField or AH.Field)(box, K.OPS_FIELD_W, L.BOOK_SEARCH_HINT, setSearch)   -- (texte, parUtilisateur)
    field:SetPoint("RIGHT", kindSel, "LEFT", -6, 0)
    P.field = field
    local title = AH.Text(box, "GameFontNormal", "LEFT")
    title:SetPoint("LEFT", box, "TOPLEFT", 8, -16)
    title:SetPoint("RIGHT", field, "LEFT", -8, 0)
    title:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    title:SetText(L.BOOK_SEC_LAST)
    local t = AH.Table(box, opsDef())
    t:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -32)
    t:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -1, 1)
    P.opsTable = t
    kindSel:Refresh()
end

-- ligne choisie dans le tableau de l or : le perso de toute la page (pas
-- pendant fillGold : SetData rappelle onSelect avec l ancienne ligne
-- choisie, qui ecraserait le perso pris dans la liste deroulante)
local function goldSelect(row)
    if P.goldFilling then return end
    if type(row) == "table" then setWho(row.key) end
end

local goldDef
do -- cellules et cles de tri du tableau de l or (dans un bloc : locales de la page)
local function goldNameCell(row)
    if row.total then return L.BOOK_WHO_ALL, C.gold[1], C.gold[2], C.gold[3] end
    return charName(row.key), charColor(row.key)
end
local function goldNameKey(row) return row.total and "" or charName(row.key):lower() end
local function goldCell(row) return row.gold and AH.Money(row.gold) or "" end
local function goldKey(row) return row.gold end
local function deltaCell(v)
    if not v then return "" end
    local t, c = plusMinus(v)
    return t, c[1], c[2], c[3]
end
local function d7Cell(row) return deltaCell(row.d7) end
local function d7Key(row) return row.d7 end
local function d30Cell(row) return deltaCell(row.d30) end
local function d30Key(row) return row.d30 end
local function seenCell(row) return row.t and ago(row.t) or "", GRAY[1], GRAY[2], GRAY[3] end
local function seenKey(row) return row.t end
local function goldRowKey(row) return row.key end
local function goldEmpty() return L.BOOK_GOLD_EMPTY end

function goldDef()
    return {
        rowH = 20, autoSelect = false,
        cols = {
            { key = "name", title = L.BOOK_COL_CHAR, width = 0, min = 120, text = goldNameCell, sortKey = goldNameKey },
            { key = "gold", title = L.BOOK_COL_GOLD, width = 104, align = "RIGHT", text = goldCell, sortKey = goldKey },
            { key = "d7", title = L.BOOK_7D, width = 96, align = "RIGHT", text = d7Cell, sortKey = d7Key },
            { key = "d30", title = L.BOOK_30D, width = 96, align = "RIGHT", text = d30Cell, sortKey = d30Key },
            { key = "seen", title = L.BOOK_COL_SEEN, width = 80, align = "RIGHT", text = seenCell, sortKey = seenKey },
        },
        sort = { col = "gold", desc = true },
        store = sortStore("goldSort"),
        key = goldRowKey,
        onSelect = goldSelect,
        empty = goldEmpty,
    }
end
end -- tableau de l or

local function setSpan(v)
    bookOpts().goldDays = v
    if P.spanSel then P.spanSel:Refresh() end
    refreshPage()
end

local function showOps() if AH.ShowFull then AH.ShowFull(true, "book", "ops") end end

-- Or des persos : tableau, graphique de l or (30 jours, 90 jours, 1 an)
local function buildGold(page)
    local box = CreateFrame("Frame", nil, page)
    box:SetPoint("TOPLEFT", page, "TOPLEFT", 0, K.TOP_Y)
    box:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    P.goldBox = box
    local sec = AH.Section(box, L.BOOK_SUB_GOLD)
    sec:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
    sec:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, 0)
    local link = AH.LinkButton(box, L.BOOK_GOLD_OPS, showOps)
    link:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, 0)
    local t = AH.Table(box, goldDef())
    t:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -24)
    t:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, -24)
    t:SetHeight(K.GOLD_TABLE_H)
    P.goldTable = t
    local y = -24 - K.GOLD_TABLE_H - 12
    local span = ns.UI.Select(box, K.SPAN_W, spanOptions, goldDays, setSpan)
    span:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, y + 2)
    P.spanSel = span
    local sec2 = AH.Section(box, "")
    sec2:SetPoint("TOPLEFT", box, "TOPLEFT", 0, y)
    sec2:SetPoint("TOPRIGHT", box, "TOPRIGHT", -(K.SPAN_W + 10), y)
    P.goldSec = sec2
    local bars = AH.Bars(box)
    bars:SetPoint("TOPLEFT", box, "TOPLEFT", 0, y - 26)
    bars:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 16)
    P.goldBars = bars
    local from = AH.Text(box, "GameFontHighlightSmall", "LEFT")
    from:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 0, 0)
    from:SetPoint("TOPRIGHT", box, "BOTTOM", 0, 14)
    from:SetTextColor(GRAY[1], GRAY[2], GRAY[3])
    local to = AH.Text(box, "GameFontHighlightSmall", "RIGHT")
    to:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
    to:SetPoint("TOPLEFT", box, "BOTTOM", 0, 14)
    to:SetTextColor(GRAY[1], GRAY[2], GRAY[3])
    P.goldFrom, P.goldTo = from, to
    span:Refresh()
end

-- place du bloc des operations et cadres de la sous-entree
function layoutSub(sub)
    if sub ~= "ops" and sub ~= "gold" then sub = "sum" end
    P.sub = sub
    local box = P.opsBox
    if not box then return end
    box:ClearAllPoints()
    if sub == "ops" then
        box:SetPoint("TOPLEFT", P.page, "TOPLEFT", 0, K.TOP_Y)
        box:SetPoint("BOTTOMRIGHT", P.page, "BOTTOMRIGHT", 0, K.DET_H + 8)
    else
        box:SetPoint("TOPLEFT", P.left, "TOPRIGHT", 10, 0)
        box:SetPoint("BOTTOMRIGHT", P.page, "BOTTOMRIGHT", 0, 0)
    end
    box:SetShown(sub ~= "gold")
    -- champ : largeur commune (AH.FILTER_W) en pleine largeur ; plus etroit
    -- dans le bloc du Bilan (404 px), le titre du bloc garde sa place
    if P.field then P.field:SetWidth(sub == "ops" and (AH.FILTER_W or 150) or K.OPS_FIELD_W) end
    P.sumBox:SetShown(sub == "sum")
    P.detail:SetShown(sub == "ops")
    P.goldBox:SetShown(sub == "gold")
    -- la ligne choisie reste en vue quand le tableau change de taille
    local _, idx = P.opsTable:GetSelected()
    if idx then P.opsTable:ScrollTo(idx) end
end

function buildPage(page)
    P.page = page
    buildHead(page)
    local sum = CreateFrame("Frame", nil, page)
    sum:SetPoint("TOPLEFT", page, "TOPLEFT", 0, K.TOP_Y)
    sum:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    P.sumBox = sum
    local tbox = buildSumTable(sum)
    buildProfitChart(sum, tbox)
    buildLeftCol(sum)
    buildOps(page)
    local d = AH.Detail(page, K.DET_H)
    d:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
    d:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    d:SetEmpty(L.BOOK_DET_NONE)
    P.detail = d
    buildGold(page)
    layoutSub(P.sub)
end
end -- cellules et construction

---------------------------------------------------------------------------
-- Page : remplissage
---------------------------------------------------------------------------

local function fillTop(list)
    for i, b in ipairs(P.top) do
        local e = list[i]
        b.data = e
        if e then
            b.money:SetText(AH.Money(e.net))
            local mw = (AH.TextWidth and AH.TextWidth(b.money)) or 56
            b.name:ClearAllPoints()
            b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
            b.name:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -(mw + 6), 0)
            b.name:SetText(itemText(idOfName(e.item), tostring(e.item)) .. " |cff9d9d9d×" .. tostring(e.q) .. "|r")
            b:Show()
        else
            b:Hide()
        end
    end
    P.topNone:SetShown(#list == 0)
end

local function fillSum(now, who)
    local per = periods(now)
    for c = 1, 3 do
        local s = AH.LedgerSummary(per[c], who)
        P.cells.sales[c]:SetText(AH.Money(s.sales))
        P.cells.buys[c]:SetText(s.buys > 0 and ("-" .. AH.Money(s.buys)) or AH.Money(0))
        P.cells.fees[c]:SetText(s.fees > 0 and ("-" .. AH.Money(s.fees)) or AH.Money(0))
        local txt, col = plusMinus(s.profit)
        local cell = P.cells.profit[c]
        cell:SetText(txt)
        cell:SetTextColor(col[1], col[2], col[3])
    end
    P.profitBars:SetValues(dailyProfit(per[1], who, K.CHART_DAYS), { zero = true })
    fillTop(AH.LedgerTop(now - 30 * DAY, K.TOP_N, who))
end

local function fillOps(who)
    local rows = opsRows(who, kindOf(), P.search, P.item)
    local r = ledger()
    P.filtered = #rows == 0 and r ~= nil and #r.tx > 0
    P.opsTable:SetData(rows)
    fillDetail((P.opsTable:GetSelected()))
end

local function fillMail(who)
    P.mailNote:SetText(table.concat((mailLines(who)), "\n"))
end

local function goldTip(e)
    local d = date and date("%d/%m", e.day * DAY + 43200) or tostring(e.day)
    return string.format(L.BOOK_BAR_TIP, d, e.v and AH.Money(e.v) or "?")
end

local function fillGold(now, who)
    local t = P.goldTable
    P.goldFilling = true
    local ok, err = pcall(function()
        t:SetData(goldRows(now))
        t:Select(who or "")
    end)
    P.goldFilling = false
    if not ok then error(err, 0) end
    local days = goldDays()
    local series = AH.GoldSeries(days, who)
    local vals = {}
    for i, s in ipairs(series) do vals[i] = { v = s.gold, day = s.day, tip = goldTip } end
    P.goldBars:SetValues(vals, { min = 0 })
    local last = series[#series]
    local name = who and charName(who) or L.BOOK_WHO_ALL
    P.goldSec:SetText(string.format(L.BOOK_GOLD_CHART, name))
    P.goldSec:SetRight(string.format(L.BOOK_GOLD_DAY, AH.Money(last and last.gold or 0)))
    local first = series[1]
    P.goldFrom:SetText(first and date and date("%d/%m/%Y", first.day * DAY + 43200) or "")
    P.goldTo:SetText(last and date and date("%d/%m/%Y", last.day * DAY + 43200) or "")
end

-- vrai si la signature d un bloc a change (et la retient)
local function stale(part, sig)
    if P.seen[part] == sig then return false end
    P.seen[part] = sig
    return true
end

refreshPage = function()
    if not P.page then return end
    local now = time()
    P.now, P.t0 = now, dayStart(now)
    P.t1 = dayStart(P.t0 - 43200)     -- minuit d hier (calendrier : changement d heure)
    local who = whoOf()
    local w = tostring(who)
    local slot = math.floor(now / 30)
    local sub = P.sub
    if stale("head", w .. "|" .. ver.ledger .. "|" .. ver.gold) then P.whoSel:Refresh() end
    if sub == "sum" and stale("sum", w .. "|" .. ver.ledger .. "|" .. slot) then fillSum(now, who) end
    if sub ~= "gold" then
        if stale("ops", w .. "|" .. ver.ledger .. "|" .. kindOf() .. "|" .. P.search .. "|" .. tostring(P.item)) then
            fillOps(who)
            P.opsSlot = slot
        elseif P.opsSlot ~= slot then
            -- dates relatives (« il y a 5 min ») a jour, sans retrier
            P.opsSlot = slot
            P.opsTable:Refresh()
        end
    end
    local tick = math.floor((GetTime and GetTime() or 0) / 2)
    if sub == "sum" and stale("mail", w .. "|" .. ver.mail .. "|" .. tick) then fillMail(who) end
    if sub == "gold" and stale("gold", w .. "|" .. ver.gold .. "|" .. goldDays() .. "|" .. slot) then fillGold(now, who) end
end

---------------------------------------------------------------------------
-- Page et resume de l Accueil
---------------------------------------------------------------------------

local SUBS = { { key = "sum" }, { key = "ops" }, { key = "gold" } }
local function bookSubs()
    local r = ledger()
    SUBS[1].label = L.BOOK_SEC_SUMMARY
    SUBS[2].label = L.BOOK_SUB_OPS
    SUBS[2].badge = (r and #r.tx > 0) and countText(#r.tx) or nil
    SUBS[3].label = L.BOOK_SUB_GOLD
    return SUBS
end

if AH.AddPage then
    AH.AddPage({
        key = "book", order = 60,
        label = function() return L.MOD_BOOK end,
        subs = bookSubs,
        build = buildPage,
        show = function(page, sub)
            layoutSub(sub)
            P.seen = {}
        end,
        refresh = function() refreshPage() end,
    })
end

-- « Tout voir » de l Accueil : toutes les operations, filtres remis a zero
-- (perso, type, recherche, objet exact), puis la page sur Operations. Le
-- champ est vide avant SetValue : son onChange (setSearch) ne redessine pas
-- une seconde fois. Rend ce que rend AH.ShowFull.
function AH.BookShowAll()
    local o = bookOpts()
    o.who, o.kind = nil, "all"
    P.item, P.search = nil, ""
    if P.field then P.field:SetValue("") end
    if P.whoSel then P.whoSel:Refresh() end
    if P.kindSel then P.kindSel:Refresh() end
    if AH.ShowFull then return AH.ShowFull(true, "book", "ops") end
end

-- bilan des 7 derniers jours (tuile), garde une minute ou jusqu au
-- prochain changement du registre
local tileCache = {}
local function bookTile()
    if not AH.DB() then return nil end
    local now = time()
    local slot = math.floor(now / 60)
    if tileCache.ver ~= ver.ledger or tileCache.slot ~= slot then
        tileCache.ver, tileCache.slot = ver.ledger, slot
        tileCache.s = AH.LedgerSummary(now - 7 * DAY)
    end
    local s = tileCache.s
    local txt, col = plusMinus(s.profit)
    -- sous-texte : ventes, achats ET frais (ventes - achats - frais = la
    -- valeur ; avant, sans les frais, le compte ne tombait pas juste), a la
    -- piece d or pres pour tenir dans la tuile ; le detail exact en infobulle
    return { label = L.BOOK_TILE, value = txt, color = col,
             sub = string.format(L.BOOK_TILE_SUB, roundGold(s.sales), roundGold(s.buys), roundGold(s.fees)),
             tip = string.format(L.BOOK_BAR_DETAIL, AH.Money(s.sales), AH.Money(s.buys), AH.Money(s.fees))
                 .. "\n" .. L.BOOK_TILE_TIP }
end

local function openSum() if AH.ShowFull then AH.ShowFull(true, "book", "sum") end end

-- a faire : relever le courrier (or ou objets encore joints ; les ventes en
-- route seules ne font pas de tache : rien a relever tant que l or n est pas
-- arrive). Titre « Ventes... » s il y a de l or, sinon « Objets... ». Un
-- autre perso que celui-ci a quelque chose a relever : les persos en tete du
-- sous-texte et le detail par perso en infobulle. La ligne ouvre le Bilan
-- (sa note « Courrier »), comme le bouton.
local function bookTodo()
    if not AH.DB() then return {} end
    local s = mailState(nil)
    if s.n <= 0 and s.items <= 0 then return {} end
    local parts, tip = {}, nil
    if s.others then
        local names, lines = {}, {}
        for i, c in ipairs(s.chars) do
            names[i] = charName(c.key)
            lines[i] = charMailLine(c)
        end
        parts[1] = table.concat(names, ", ")
        tip = table.concat(lines, "\n")
    end
    if s.sold > 0 then parts[#parts + 1] = string.format(L.BOOK_TODO_SOLD, s.sold) end
    if s.n > 0 then parts[#parts + 1] = string.format(L.BOOK_TODO_MONEY, AH.Money(s.money)) end
    if s.items > 0 then parts[#parts + 1] = string.format(nText(s.items, L.BOOK_TODO_ITEMS1, L.BOOK_TODO_ITEMS), s.items) end
    return { { text = s.n > 0 and L.BOOK_TODO_MAIL or L.BOOK_TODO_MAIL_ITEMS, sub = table.concat(parts, " · "),
               tip = tip, button = L.BOOK_TODO_SEE, onClick = openSum, page = "book", pageSub = "sum", prio = 40 } }
end

if AH.AddSummary then
    AH.AddSummary({ key = "book", order = 10, page = "book", tile = bookTile, todo = bookTodo })
end

-- pour le banc d essai (AH._book, plus bas : hors du bloc de la page)
bookPage.page, bookPage.refresh = P, function() refreshPage() end
bookPage.daily, bookPage.ops, bookPage.goldRows, bookPage.mail = dailyProfit, opsRows, goldRows, mailLines
bookPage.tile, bookPage.todo, bookPage.subs, bookPage.chars = bookTile, bookTodo, bookSubs, knownChars
bookPage.who, bookPage.kind, bookPage.search, bookPage.only = setWho, setKind, setSearch, onlyItem
bookPage.fold, bookPage.starts, bookPage.mailState = fold, dayStarts, mailState

end -- page « Comptabilite »

---------------------------------------------------------------------------
-- Panneau /corp compta (fenetre principale, page Hotel des ventes)
---------------------------------------------------------------------------

local panel

local function buildPanel()
    panel = ns.UI.Window("CorpUIAccountingOptions", ns.TITLE .. " - " .. L.MOD_BOOK, nil, 440, 548)
    -- son reglage en tete de sa section (avant : dans celle de l Hotel des ventes)
    local form = ns.UI.Form(panel, -34)
    form:Check(L.BOOK_OPT_TIP, function() return bookOpts().tip end, function(v) bookOpts().tip = v end)
    panel:HookScript("OnShow", function() form:Refresh() end)
    panel.view = buildView(panel, 440, form.y - 4)
    panel:HookScript("OnShow", function() fillView(panel.view) end)
    listeners[#listeners + 1] = function() if panel:IsVisible() then fillView(panel.view) end end
end

local function toggle()
    if not AH.DB() then return end
    if not panel then buildPanel() end
    ns.ShowPanel(panel)
end

ns.RegisterModule({
    command = "compta",
    alias = "ledger",
    panelName = "CorpUIAccountingOptions",
    icon = "Interface\\Icons\\INV_Misc_Note_01",
    title = function() return L.MOD_BOOK end,
    desc = function() return L.BOOK_DESC end,
    Slash = function() toggle() end,
    Open = toggle,
})


---------------------------------------------------------------------------
-- Infobulle : derniere vente de l objet
---------------------------------------------------------------------------

ns.tipItemProviders = ns.tipItemProviders or {}
table.insert(ns.tipItemProviders, function(tip, link, out)
    if not AH.DB() or not bookOpts().tip or issecret(link) or type(link) ~= "string" then return end
    local name = link:match("|h%[(.-)%]|h")
    if not name then return end
    local p, t = AH.LastSale(name)
    if p then
        out[#out + 1] = "|cffffd100" .. L.BOOK_TIP_LAST .. "|r " .. AH.Money(p) .. " |cff9d9d9d(" .. ns.FormatAgo(t) .. ")|r"
    end
end)

---------------------------------------------------------------------------
-- Evenements
---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
local scanQueued = false
-- Menage de connexion (05/12) : une tache par passage, a 0,2 s d ecart.
-- Avant, les six dans un seul minuteur : la compta trop longue coupee par le
-- jeu, la purge des vieux prix de l HV qui suivait ne se faisait pas. Jamais
-- en combat (un /reload en raid) : la file reprend a la sortie du combat.
local loginTasks
local taskTimer = false
local function nextTask()
    taskTimer = false
    if not loginTasks or InCombatLockdown() then return end
    local fn = table.remove(loginTasks, 1)
    if not fn then loginTasks = nil return end
    -- la suivante est posee avant : une erreur ici n arrete pas la file
    taskTimer = true
    C_Timer.After(0.2, nextTask)
    fn()
end

ev:SetScript("OnEvent", function(_, event)
    if ns.ModuleOff("hv", ev) then return end
    if event == "PLAYER_LOGIN" then
        lastMoney = num(call(GetMoney))
        loginTasks = { dropLogoutZeros, compactGold, recordGold, purgeSeen, cleanLedger,
                       function() if ns.AHPurgeOld then ns.AHPurgeOld() end end }
        taskTimer = true
        C_Timer.After(5, nextTask)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if loginTasks and not taskTimer then
            taskTimer = true
            C_Timer.After(1, nextTask)
        end
    elseif event == "PLAYER_MONEY" then
        onMoney()
        recordGold()
    elseif event == "MAIL_INBOX_UPDATE" or event == "MAIL_SHOW" then
        if not scanQueued then
            scanQueued = true
            C_Timer.After(0.5, function()
                scanQueued = false
                scanInbox()
            end)
        end
    elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
        onAuctionEvent("deposit")
    elseif event == "AUCTION_CANCELED" then
        onAuctionEvent("cancelfee")
    end
end)
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "PLAYER_MONEY", "MAIL_INBOX_UPDATE", "MAIL_SHOW",
                     "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_CANCELED" }) do
    pcall(ev.RegisterEvent, ev, e)
end

-- banc d essai (les fonctions de la page viennent de bookPage)
AH._book = bookPage
bookPage.scan, bookPage.money, bookPage.auction, bookPage.gold = scanInbox, onMoney, onAuctionEvent, recordGold
bookPage.compact, bookPage.periods, bookPage.ver = compactGold, periods, ver
bookPage.fill = function() for _, v in ipairs(views) do fillView(v) end end
bookPage.panel = function() return panel end
bookPage.toggle = toggle
