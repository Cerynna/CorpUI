--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : fil d achat (compagnon "feed", a droite de
    l HV quand Blizzard est sur Acheter) et AH.StartFeed

    Une page de notre vue plein format (Bons plans, Listes d achats,
    Commissions, Essences...) lance un fil DANS UN CLIC :
      AH.StartFeed({
          id = itemID, text = texteCherche,           -- text facultatif (sinon le nom)
          qty = n, max = prixUnitaireMax,             -- facultatifs (cuivre)
          resale = prixUnitaireRevente, cut = 0.05,   -- facultatifs : profit prevu
          label = "Bon plan revente · rentabilite 90 %",
          source = "deals", page = "deals", sub = "resale",  -- lien « ‹ Bons plans »
          nextFn = function() return { feed, feed, ... } end, -- facultatif : les suivants
          onIgnore = function(feed) end,              -- facultatif : « Ignorer celui-ci »
          -- ajouts facultatifs (hors contrat) :
          back = "Bons plans",                        -- texte du lien (sinon le nom de la page)
          profit = cuivre,                            -- profit prevu, pour les lignes « Ensuite »
      }) -> vrai si le fil est lance (faux : pas d id, HV ferme)
      AH.Feed()      fil en cours (copie de la definition, champs du
                     contrat verifies) ou nil
      AH.StopFeed()  efface le fil

    AH.StartFeed ferme notre vue plein format ; si Blizzard est sur Acheter
    (leur barre de recherche visible), AH.Search(id, text) tout de suite ;
    sinon le fil est garde et un message dit de cliquer l onglet Acheter
    (le compagnon a un bouton « Chercher » ; compagnon coupe dans les
    reglages : le message dit seulement de relancer la recherche). Le
    compagnon (AH.AddCompanion, cle "feed", actif tant qu il y a un fil)
    montre :
      - l objet (icone, nom, raison du fil) et le bouton « Chercher » ;
      - « A faire » : N exemplaires a X max, et le geste chez Blizzard
        (taper N dans leur quantite puis Acheter ; objet non empilable :
        choisir une annonce puis Achat immediat ; fiche d un autre objet
        ouverte chez eux : chercher d abord celui-ci) ;
      - « Ce que l HV montre maintenant » : les annonces de la derniere
        recherche de cet objet (lues, rien n est ecrit), lesquelles prendre
        sous le plafond, et les totaux (cout, revente moins la commission,
        profit) ; avant : estimation du dernier scan (ns.AHCost), sinon
        « au plus » (plafond x N). Plafond : le max du fil ; sans max mais
        avec une revente, le seuil de rentabilite (revente moins la
        commission) ; ni l un ni l autre (et pas de quantite) : rien n est
        « a prendre », on montre le marche (le moins cher, nombre en vente) ;
      - la progression : achats vus (COMMODITY_PURCHASE_SUCCEEDED avec la
        quantite de leur fenetre d achat, AUCTION_HOUSE_PURCHASE_COMPLETED
        avec celle de l annonce lue, COMMODITY_PURCHASED / ITEM_PURCHASED)
        ou sacs depuis le depart : le plus grand, jamais la somme. Les
        achats de l HV arrivent par courrier : « au courrier » quand les
        achats vus depassent ce qui est arrive en sac ;
      - « Ensuite » : les 3 premiers de nextFn (un clic sur une ligne la
        lance), boutons « Suivant › » et « Ignorer celui-ci » (onIgnore
        puis suivant ; plus rien : le fil s arrete ; grise sans onIgnore
        ni suivant).
    Fil fini quand N exemplaires sont achetes : un message, et le suivant
    propose. Un fil lance par Suivant / Ignorer / une ligne herite des
    champs absents du precedent (page, sous-entree, nextFn, onIgnore,
    commission) ; les objets deja passes ne reviennent pas dans « Ensuite ».
    Le meme objet relance depuis la meme page (pas par Suivant) garde les
    achats deja vus. Fil efface par la croix du compagnon, a l ouverture et
    a la fermeture de l HV.

    Lecture seule de Blizzard : resultats par C_AuctionHouse (Get*), champs
    de leurs cadres par AH.field, leurs textes globaux (boutons, onglet)
    lus. Aucun achat : le clic final reste sur leurs boutons.
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local L = ns.L
local C = ns.COLORS
local AH = ns.AH

local issecret = issecretvalue or function() return false end
local num, call, field = AH.num, AH.call, AH.field
local floor, max, min = math.floor, math.max, math.min

local PAD = 10            -- marge interieure (12 / 1,25)
local GAP = 8             -- entre deux blocs
local HEAD_H = 28         -- en-tete (icone 28)
local TODO_H = 86         -- bloc « A faire » (consigne sur 3 lignes)
local ROWS = 6            -- annonces montrees
local ROW_H = 16
local KV_H = 15           -- lignes des totaux
local TOP_ROWS = 24       -- haut de la premiere annonce dans son bloc
local NEXT_MAX = 3        -- lignes « Ensuite »
local NEXT_H = 16
local READ_MAX = 200      -- annonces lues au plus
local CUT = 0.05          -- commission de l HV par defaut
local EPS = 0.005
local NEXT_EVERY = 1      -- liste des suivants redemandee au plus chaque seconde
local RIGHT_W = 80        -- place du compte d annonces tant qu il n est pas mesurable
local LOW = "|cffff8a7d"  -- rouge clair (pas assez sous le max)

local GRAY = (AH.TINT and AH.TINT.gray) or { 0.62, 0.60, 0.66 }
local GOOD = (AH.TINT and AH.TINT.good) or { 0.44, 0.88, 0.54 }
local BAD = (AH.TINT and AH.TINT.bad) or { 1.00, 0.54, 0.49 }
local WHITE = { 1, 1, 1 }
local BAR = (AH.TINT and AH.TINT.badge) or { 0.56, 0.82, 0.415 }   -- barre de progression (#8fd16a)

-- nom des pages (si la definition n a pas de texte « back ») : le libelle
-- du menu, par AH.PageLabel (Plein.lua) ; cette table (cles des textes des
-- entrees du menu) ne sert que de repli, si la page n est pas enregistree
local PAGE_TEXT = { home = "AHH_HOME", deals = "DEAL_PAGE", shop = "BUYP_PAGE",
                    writs = "AHP_TAB_WRITS", ess = "AHP_TAB_ESS", mine = "MINE_TITLE",
                    book = "MOD_BOOK", sellcfg = "SCFG_TITLE" }

-- etat du fil : la definition copiee (F.feed) et ce qu on en a vu ;
-- auctions : annonces lues de l objet (auctionID -> quantite), paid :
-- annonces deja comptees achetees
local F = { seen = {}, auctions = {}, paid = {} }
local ui = {}

---------------------------------------------------------------------------
-- Outils
---------------------------------------------------------------------------

-- erreur d une fonction de page (nextFn) : signalee une fois par message
local seenErr = {}
local function report(err)
    local k = tostring(err)
    if seenErr[k] then return end
    seenErr[k] = true
    local h = geterrorhandler and geterrorhandler()
    if type(h) == "function" then h(err) end
end

local function setText(fs, t)
    t = t or ""
    if fs:GetText() ~= t then fs:SetText(t) end
end

local function paintColor(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

local function hideTip() if ns.HideTooltip then ns.HideTooltip() end end

local function gold(s) return "|cffffd140" .. tostring(s) .. "|r" end

local function coloredName(id) return AH.QualityHex(id) .. AH.ItemLabel(id) .. "|r" end

-- texte d un bouton ou d un onglet de Blizzard (leur globale, lue), sinon le notre
local function blizzText(global, fallback)
    local s = AH.str(_G[global])
    if s and s ~= "" then return s end
    return fallback
end

-- montant signe : "+12po" vert, "-3pa" rouge
local function signed(c)
    if c < 0 then return "-" .. AH.Money(-c), BAD end
    return "+" .. AH.Money(c), GOOD
end

local function widthOf(f)
    local ok, w = pcall(f.GetWidth, f)
    return ok and num(w) or 0
end

-- nom de la page d origine du fil (lien « ‹ ... »)
local function pageLabel(feed)
    local back = AH.str(feed.back)
    if back and back ~= "" then return back end
    local key = feed.page or feed.source
    if AH.PageLabel then
        local ok, t = pcall(AH.PageLabel, key)
        if ok and type(t) == "string" and t ~= "" then return t end
    end
    local k = PAGE_TEXT[key]
    local t = k and L[k]
    -- ns.L rend la cle elle-meme quand le texte manque
    if type(t) == "string" and t ~= "" and t ~= k then return t end
    return tostring(key)
end

-- plafond du prix unitaire « a prendre » : le max du fil ; sans max mais
-- avec une revente, le seuil de rentabilite (revente moins la commission,
-- strictement : au cuivre pres) ; ni l un ni l autre : nil.
-- -> plafond, implicite (vrai : seuil de revente)
local function capOf(feed)
    if feed.max then return feed.max, false end
    if feed.resale then
        local even = feed.resale * (1 - (feed.cut or CUT))
        return max(0, math.ceil(even - EPS) - 1), true
    end
    return nil, false
end

-- cadre de Blizzard visible (lu)
local function blizzShown(name)
    local ahf = ns.AHFrame and ns.AHFrame()
    return ahf ~= nil and AH.visible(field(ahf, name))
end

-- fiche d achat ouverte chez Blizzard : "commodity" / "item", itemID, cle
local function shownSheet()
    local ahf = ns.AHFrame and ns.AHFrame()
    if not ahf then return nil end
    local cb = field(ahf, "CommoditiesBuyFrame")
    if AH.visible(cb) then return "commodity", num(field(field(cb, "ItemList"), "itemID")) end
    local ib = field(ahf, "ItemBuyFrame")
    if AH.visible(ib) then
        local key = field(ib, "itemKey")
        if type(key) == "table" then return "item", num(field(key, "itemID")), key end
        return "item"
    end
end

-- marchandise (empilable : quantite a taper) ou objet (une annonce a choisir)
local function guessKind(id)
    local n
    if C_Item and C_Item.GetItemMaxStackSizeByID then n = num(call(C_Item.GetItemMaxStackSizeByID, id)) end
    if not n and GetItemInfo then
        local ok, _, _, _, _, _, _, _, stack = pcall(GetItemInfo, id)
        n = ok and num(stack) or nil
    end
    if n then return n > 1 and "commodity" or "item" end
    return "commodity"
end

---------------------------------------------------------------------------
-- Annonces de la derniere recherche de l objet (lecture seule)
---------------------------------------------------------------------------

-- { prix unitaire, a acheter, a toi } tries par prix, prix egaux fusionnes
local function mergeRows(raw)
    table.sort(raw, function(a, b) return a[1] < b[1] end)
    local rows = {}
    for _, r in ipairs(raw) do
        local last = rows[#rows]
        if last and math.abs(last[1] - r[1]) < EPS then
            last[2], last[3] = last[2] + r[2], last[3] + r[3]
        else
            rows[#rows + 1] = { r[1], r[2], r[3] }
        end
    end
    return rows
end

local function readCommodity(ah, id, raw)
    local n = num(call(ah.GetNumCommoditySearchResults, id)) or 0
    for i = 1, min(n, READ_MAX) do
        local r = call(ah.GetCommoditySearchResultInfo, id, i)
        if type(r) == "table" then
            local u, q = num(r.unitPrice), num(r.quantity) or 0
            local own = min(q, max(0, num(r.numOwnerItems) or 0))
            if u and u > 0 and q > 0 then raw[#raw + 1] = { u, q - own, own } end
        end
    end
    return n, call(ah.HasFullCommoditySearchResults, id) == false
end

-- annonces d objet ; auctions : auctionID -> quantite des annonces des
-- autres (achat reconnu par AUCTION_HOUSE_PURCHASE_COMPLETED)
local function readItems(ah, key, raw, auctions)
    local n = num(call(ah.GetNumItemSearchResults, key)) or 0
    for i = 1, min(n, READ_MAX) do
        local r = call(ah.GetItemSearchResultInfo, key, i)
        if type(r) == "table" then
            local u, q = num(r.buyoutAmount), num(r.quantity) or 1
            local own = r.containsOwnerItem
            own = not issecret(own) and own == true
            if u and u > 0 and q > 0 then
                raw[#raw + 1] = own and { u, 0, q } or { u, q, 0 }
                local aid = num(r.auctionID)
                if aid and not own then auctions[aid] = q end
            end
        end
    end
    return n, call(ah.HasFullItemSearchResults, key) == false
end

local function readOffers(kind, key)
    local feed, ah = F.feed, AH.api()
    if not (feed and ah) then return end
    local raw, n, waiting = {}, 0, false
    if kind == "commodity" then
        n, waiting = readCommodity(ah, feed.id, raw)
    elseif key ~= nil then
        n, waiting = readItems(ah, key, raw, F.auctions)
    else
        return
    end
    F.kind = kind
    -- rien encore et liste pas complete : la reponse du serveur n est pas
    -- arrivee (Blizzard montre sa roue) ; ce n est pas « rien en vente »
    if n == 0 and waiting then
        F.loading = true
        return
    end
    F.loading = false
    F.offers = { kind = kind, key = key, rows = mergeRows(raw), partial = waiting or n > READ_MAX }
end

-- ligne de l objet dans la liste des resultats de Blizzard (prix mini, nombre)
local function readBrowse()
    local feed, ah = F.feed, AH.api()
    local list = feed and ah and call(ah.GetBrowseResults)
    if type(list) ~= "table" then return end
    for _, res in ipairs(list) do
        local key = type(res) == "table" and res.itemKey
        if type(key) == "table" and num(key.itemID) == feed.id then
            F.browse = { min = num(res.minPrice), qty = num(res.totalQuantity) }
            return
        end
    end
end

-- fiche de l objet deja ouverte chez Blizzard (marchandise ou objet) ;
-- pas sa fiche : plus d attente de reponse a montrer
local function peekShown()
    local feed = F.feed
    if not feed then return end
    local kind, id, key = shownSheet()
    if not id or id ~= feed.id then
        F.loading = false
        return
    end
    readOffers(kind, key)
end

-- resultats arrives (par rafales) : lus au dessin suivant
local function flush()
    if F.wantBrowse then
        F.wantBrowse = false
        readBrowse()
        F.browseSeen = true
        -- leur liste est arrivee : le nom tape a ete cherche par le joueur
        if F.typed then F.typed, F.searched = false, true end
    end
    local p = F.pending
    if p then
        F.pending = nil
        readOffers(p.kind, p.key)
    elseif not F.offers then
        peekShown()
    end
end

local function onResults(kind, id, key)
    local feed = F.feed
    if not feed then return end
    if kind == "browse" then
        F.wantBrowse = true
    elseif id == feed.id and (kind == "commodity" or kind == "item") then
        F.pending = { kind = kind, key = key }
    end
end
if ns.AHResultsListen then ns.AHResultsListen(onResults) end

---------------------------------------------------------------------------
-- Offres a prendre : left exemplaires (nil : tout ce qui est sous le
-- plafond) ; neutral (ni quantite ni plafond) : rien n est « a prendre »
---------------------------------------------------------------------------

local function takeText(k, total)
    if k < total then return string.format(L.FEED_TAKE_PART, k, total) end
    if total == 1 then return L.FEED_TAKE_ONE end
    return string.format(L.FEED_TAKE_ALL, total)
end

-- -> { n, cost, under, low, total, lines = { { price, qty, take, color } } }
--    n, cost : a prendre ; under : achetables sous le plafond ; low : prix
--    le plus bas des autres ; total : exemplaires en vente (les miens aussi)
local function plan(rows, maxp, left, neutral)
    local out = { n = 0, cost = 0, under = 0, total = 0, lines = {} }
    for i, r in ipairs(rows) do
        local price, q, own = r[1], r[2], r[3]
        local take, color = "", GRAY
        out.total = out.total + q + own
        if q > 0 and not out.low then out.low = price end
        if q <= 0 then
            take = L.FEED_OWN
        elseif neutral then
            take = ""
        elseif maxp and price > maxp + EPS then
            take = L.FEED_TOO_HIGH
        else
            out.under = out.under + q
            if left and left <= 0 then
                take = L.FEED_ENOUGH
            else
                local k = left and min(q, left) or q
                out.n, out.cost = out.n + k, out.cost + k * price
                if left then left = left - k end
                take, color = takeText(k, q + own), GOOD
            end
        end
        out.lines[i] = { price = price, qty = q + own, take = take, color = color }
    end
    return out
end

---------------------------------------------------------------------------
-- Progression, suivants
---------------------------------------------------------------------------

-- exemplaires achetes : sacs depuis le depart, ou achats vus par les
-- evenements du jeu ; le plus grand, jamais la somme (un meme achat peut
-- etre vu par plusieurs evenements, ou arriver en sac). Les achats de l HV
-- partent au courrier : les sacs ne bougent pas tant qu on y est.
-- -> achetes, sacs, au courrier (achats vus au-dela de ce qui est en sac)
local function progress(feed)
    local bag = ns.ItemCount(feed.id) or 0
    local inBag = max(0, bag - (F.start or 0))
    local seen = max(F.bought or 0, F.boughtOk or 0)
    return max(inBag, seen), bag, seen > inBag
end

local function remaining(feed)
    if not feed.qty then return nil end
    return max(0, feed.qty - (progress(feed)))
end

-- suivants (nextFn), sans le fil en cours ni ceux deja passes ; garde 1 s
local function nextList()
    local feed = F.feed
    if not feed then return {} end
    local now = GetTime()
    if F.nextList and F.nextAt and now - F.nextAt < NEXT_EVERY then return F.nextList end
    local out = {}
    if type(feed.nextFn) == "function" then
        local ok, list = pcall(feed.nextFn)
        if not ok then
            report(list)
        elseif type(list) == "table" then
            for _, x in ipairs(list) do
                local id = type(x) == "table" and num(x.id)
                if id and id ~= feed.id and not F.seen[id] then out[#out + 1] = x end
            end
        end
    end
    F.nextList, F.nextAt = out, now
    return out
end

local function checkDone()
    local feed = F.feed
    if not (feed and feed.qty) or F.done then return end
    local got, _, mail = progress(feed)
    if got < feed.qty then return end
    F.done, F.nextAt = true, nil
    local msg = string.format(mail and L.FEED_DONE_SAY_MAIL or L.FEED_DONE_SAY, got, AH.ItemLabel(feed.id))
    local nx = nextList()[1]
    if nx then msg = msg .. " " .. string.format(L.FEED_DONE_NEXT, AH.ItemLabel(num(nx.id))) end
    ns.Say(msg)
end

---------------------------------------------------------------------------
-- Lancement et arret
---------------------------------------------------------------------------

-- copie de la definition, champs du contrat verifies
local function copyFeed(f)
    local t = {}
    for k, v in pairs(f) do t[k] = v end
    t.id = num(f.id)
    local q = num(f.qty)
    t.qty = (q and q >= 1) and floor(q) or nil
    local m = num(f.max)
    t.max = (m and m > 0) and m or nil
    local r = num(f.resale)
    t.resale = (r and r > 0) and r or nil
    local c = num(f.cut)
    t.cut = (c and c >= 0 and c < 1) and c or nil
    return t
end

-- fil lance par Suivant / Ignorer / une ligne : champs absents du precedent
local function inherit(feed, prev)
    if feed.page == nil and feed.source == nil then
        feed.page, feed.sub, feed.source = prev.page, prev.sub, prev.source
        if feed.back == nil then feed.back = prev.back end
    end
    if feed.nextFn == nil then feed.nextFn = prev.nextFn end
    if feed.onIgnore == nil then feed.onIgnore = prev.onIgnore end
    if feed.cut == nil then feed.cut = prev.cut end
end

-- ce que AH.Search va faire, lu avant l appel avec les memes tests :
-- "sent" (requete envoyee), "typed" (nom tape, leur liste cachee : fiche
-- d un objet ouverte), nil (rien : combat, nom pas encore connu, file
-- d attente pleine, pas sur Acheter)
local function searchState(feed)
    if InCombatLockdown() then return nil end
    local ahf = ns.AHFrame and ns.AHFrame()
    if not ahf then return nil end
    if not (AH.str(feed.text) or ns.ItemName(feed.id)) then return nil end
    if not AH.visible(field(ahf, "SearchBar")) then return nil end
    if not AH.visible(field(ahf, "BrowseResultsFrame")) then return "typed" end
    local ah = AH.api()
    if not (ah and ah.SendBrowseQuery) then return nil end
    if ah.IsThrottledMessageSystemReady and call(ah.IsThrottledMessageSystemReady) == false then return nil end
    return "sent"
end

-- recherche de l objet du fil dans l HV (AH.Search : jamais d achat)
local function search()
    local feed = F.feed
    if not feed then return end
    local st = searchState(feed)
    F.browse, F.browseSeen = nil, false
    local r = AH.Search(feed.id, feed.text)
    if r == "sent" or r == "typed" then st = r end   -- un AH.Search qui rendrait son etat
    F.searched, F.typed = st == "sent", st == "typed"
end

-- reglage du compagnon decoche : le fil ne se montre pas
local function companionOff()
    if not AH.CompanionReserved then return false end
    local ok, on = pcall(AH.CompanionReserved)
    return ok and on == false
end

local function startFeed(f, chained)
    if type(f) ~= "table" or not num(f.id) then return false end
    if not (ns.AHFrame and ns.AHFrame()) then return false end
    local prev = F.feed
    local feed = copyFeed(f)
    -- meme commande relancee (meme objet, meme page, pas par Suivant) : les
    -- achats deja vus restent comptes
    local same = not chained and prev ~= nil and prev.id == feed.id
                 and (prev.page or prev.source) == (feed.page or feed.source)
    if chained and prev then
        inherit(feed, prev)
        F.seen[prev.id] = true
    elseif not same then
        F.seen = {}
    end
    F.feed = feed
    if same then
        -- « fini » seulement si la nouvelle quantite est atteinte (pas de
        -- second message : checkDone ne redit rien tant que F.done reste vrai)
        F.done = F.done and feed.qty ~= nil and (progress(feed)) >= feed.qty
    else
        F.start, F.bought, F.boughtOk, F.done = ns.ItemCount(feed.id) or 0, 0, 0, false
        F.auctions, F.paid = {}, {}
    end
    F.offers, F.browse, F.pending, F.wantBrowse, F.loading = nil, nil, nil, false, false
    F.searched, F.typed, F.browseSeen, F.nextList, F.nextAt = false, false, false, nil, nil
    F.kind = guessKind(feed.id)
    if AH.FullShown and AH.FullShown() and AH.ShowFull then AH.ShowFull(false) end
    local tab = blizzText("AUCTION_HOUSE_BUY_TAB", L.FEED_TAB_BUY)
    if blizzShown("SearchBar") then
        search()
    elseif companionOff() then
        -- pas de compagnon, donc pas de bouton « Chercher » a citer
        ns.Say(string.format(L.FEED_GO_BUY_SOLO, AH.ItemLabel(feed.id), tab))
    else
        ns.Say(string.format(L.FEED_GO_BUY, AH.ItemLabel(feed.id), tab))
    end
    peekShown()
    -- le nouveau fil se montre meme apres la croix
    if AH.CompanionReset then AH.CompanionReset() else AH.Refresh("feed") end
    return true
end

function AH.StartFeed(f) return startFeed(f, false) end

function AH.Feed() return F.feed end

function AH.StopFeed()
    local had = F.feed ~= nil
    F.feed, F.offers, F.browse, F.pending, F.nextList = nil, nil, nil, nil, nil
    F.seen, F.auctions, F.paid, F.done = {}, {}, {}, false
    F.loading, F.searched, F.typed, F.browseSeen = false, false, false, false
    if had and AH.CompanionUpdate then AH.CompanionUpdate() end
end

-- « Ignorer celui-ci » a un effet : onIgnore, ou un suivant
local function canIgnore(feed)
    return type(feed.onIgnore) == "function" or nextList()[1] ~= nil
end

-- Suivant (ignore faux), Ignorer (ignore vrai), ou une ligne « Ensuite » (target)
local function goNext(ignore, target)
    local feed = F.feed
    if not feed then return end
    -- sans onIgnore ni suivant, Ignorer ne ferait que fermer le fil (la
    -- croix le fait) : rien (le bouton est grise)
    if ignore and not target and not canIgnore(feed) then return end
    if ignore and type(feed.onIgnore) == "function" then AH.Try(feed.onIgnore, feed) end
    if F.feed ~= feed then return end   -- onIgnore a lance ou arrete un fil
    F.seen[feed.id], F.nextAt = true, nil
    local x = target or nextList()[1]
    if x then return startFeed(x, true) end
    if ignore then
        ns.Say(L.FEED_NONE_LEFT)
        AH.StopFeed()
    end
end

---------------------------------------------------------------------------
-- Achats vus (lecture seule) : l interface de Blizzard confirme un achat
-- de marchandise par COMMODITY_PURCHASE_SUCCEEDED (sans charge : l objet
-- et la quantite sont ceux de leur fenetre d achat, BuyDialog, lus) et un
-- achat immediat d objet par AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID)
-- (quantite de l annonce lue) : compteur F.boughtOk. COMMODITY_PURCHASED /
-- ITEM_PURCHASED (documentes, jamais vus en jeu) : compteur F.bought. La
-- progression prend le plus grand des deux.
---------------------------------------------------------------------------

-- objet et quantite de la fenetre d achat des marchandises de Blizzard
local function dialogQuote()
    local ahf = ns.AHFrame and ns.AHFrame()
    local dlg = ahf and field(ahf, "BuyDialog")
    local item, qty = num(field(dlg, "itemID")), num(field(dlg, "quantity"))
    if item and qty and qty > 0 then return { item = item, qty = qty } end
end

-- quantite d une annonce achetee si elle est de l objet du fil : annonces
-- lues, sinon relues, sinon sa fiche (1)
local function auctionQty(feed, aid)
    local q = F.auctions[aid]
    if q then return q end
    local ah = AH.api()
    if not ah then return nil end
    local o = F.offers
    if o and o.kind == "item" and o.key ~= nil then
        local n = num(call(ah.GetNumItemSearchResults, o.key)) or 0
        for i = 1, min(n, READ_MAX) do
            local r = call(ah.GetItemSearchResultInfo, o.key, i)
            if type(r) == "table" and num(r.auctionID) == aid then return num(r.quantity) or 1 end
        end
    end
    local info = call(ah.GetAuctionInfoByID, aid)
    local key = type(info) == "table" and field(info, "itemKey")
    if type(key) == "table" and num(field(key, "itemID")) == feed.id then return 1 end
end

local function onPurchase(event, a, b)
    if event == "COMMODITY_PRICE_UPDATED" then
        F.quote = dialogQuote()
        return
    end
    local feed = F.feed
    if not feed then return end
    if event == "COMMODITY_PURCHASE_SUCCEEDED" then
        local q = dialogQuote() or F.quote
        F.quote = nil
        if q and q.item == feed.id then F.boughtOk = (F.boughtOk or 0) + q.qty end
    elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        local aid = num(a)
        local q = aid and not F.paid[aid] and auctionQty(feed, aid)
        if q then
            F.paid[aid], F.auctions[aid] = true, nil
            F.boughtOk = (F.boughtOk or 0) + max(1, q)
        end
    elseif event == "COMMODITY_PURCHASED" and num(a) == feed.id then
        F.bought = (F.bought or 0) + max(0, num(b) or 0)
    elseif event == "ITEM_PURCHASED" and num(a) == feed.id then
        F.bought = (F.bought or 0) + 1
    end
end

-- evenements du jeu : HV ouvert ou ferme, achats de l objet, sacs
local ev = CreateFrame("Frame")
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "COMMODITY_PRICE_UPDATED",
                     "COMMODITY_PURCHASE_SUCCEEDED", "AUCTION_HOUSE_PURCHASE_COMPLETED",
                     "COMMODITY_PURCHASED", "ITEM_PURCHASED", "BAG_UPDATE_DELAYED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, a, b)
    if event == "AUCTION_HOUSE_SHOW" or event == "AUCTION_HOUSE_CLOSED" then
        F.quote = nil
        AH.StopFeed()
        return
    end
    onPurchase(event, a, b)
    if not F.feed then return end
    checkDone()
    AH.Refresh("feed")
end)

---------------------------------------------------------------------------
-- Compagnon : construction
---------------------------------------------------------------------------

local function newText(parent, font, justify, color)
    local fs = AH.Text(parent, font, justify)
    if color then paintColor(fs, color) end
    return fs
end

local function tipOn(b, text)
    pcall(b.SetMotionScriptsWhileDisabled, b, true)
    b:HookScript("OnEnter", function(self)
        local t = ns.Tooltip(self, "ANCHOR_TOP")
        t:AddLine(text, 1, 1, 1, true)
        t:Show()
    end)
    b:HookScript("OnLeave", hideTip)
end

-- bloc a fond de panneau sous "above", toute la largeur
local function block(p, above, h)
    local b = CreateFrame("Frame", nil, p)
    b:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -GAP)
    b:SetPoint("RIGHT", p, "RIGHT", -PAD, 0)
    b:SetHeight(h)
    AH.Box(b)
    return b
end

local function headEnter(self)
    local feed = F.feed
    if not feed then return end
    local extra = {}
    local why = AH.str(feed.label)
    if why and why ~= "" then extra[1] = { why, 0.7, 0.7, 0.7 } end
    AH.ItemTip(self, feed.id, extra)
end

-- en-tete : icone, nom (couleur de qualite), raison ; « Chercher » a droite
local function buildHead(p)
    local h = CreateFrame("Frame", nil, p)
    h:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -PAD)
    h:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, -PAD)
    h:SetHeight(HEAD_H)
    h:EnableMouse(true)
    h:SetScript("OnEnter", headEnter)
    h:SetScript("OnLeave", hideTip)
    local edge = h:CreateTexture(nil, "ARTWORK")
    edge:SetSize(HEAD_H, HEAD_H)
    edge:SetPoint("LEFT", h, "LEFT", 0, 0)
    edge:SetColorTexture(0, 0, 0, 1)
    local icon = h:CreateTexture(nil, "ARTWORK", nil, 1)
    icon:SetPoint("TOPLEFT", edge, "TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", edge, "BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local b = ns.UI.Button(h, L.FEED_SEARCH, 70, function() search() end)
    b:SetPoint("RIGHT", h, "RIGHT", 0, 0)
    tipOn(b, L.FEED_SEARCH_TIP)
    local name = newText(h, "GameFontNormal", "LEFT")
    name:SetPoint("TOPLEFT", edge, "TOPRIGHT", 8, -1)
    name:SetPoint("RIGHT", b, "LEFT", -6, 0)
    local why = newText(h, "GameFontDisableSmall", "LEFT", GRAY)
    why:SetPoint("BOTTOMLEFT", edge, "BOTTOMRIGHT", 8, 1)
    why:SetPoint("RIGHT", b, "LEFT", -6, 0)
    ui.head, ui.icon, ui.name, ui.why, ui.search = h, icon, name, why, b
end

-- « A faire » : libelle gris, grand texte or, geste chez Blizzard
local function buildTodo(p)
    local b = block(p, ui.head, TODO_H)
    local lab = newText(b, "GameFontHighlightSmall", "LEFT", GRAY)
    lab:SetPoint("TOPLEFT", b, "TOPLEFT", 9, -8)
    lab:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9, -8)
    local big = newText(b, "GameFontNormal", "LEFT", C.gold)
    pcall(ns.UI.HeadFont, big, 14)
    paintColor(big, C.gold)
    big:SetPoint("TOPLEFT", lab, "BOTTOMLEFT", 0, -4)
    big:SetPoint("TOPRIGHT", lab, "BOTTOMRIGHT", 0, -4)
    local how = newText(b, "GameFontHighlightSmall", "LEFT")
    how:SetWordWrap(true)
    how:SetJustifyV("TOP")
    how:SetPoint("TOPLEFT", big, "BOTTOMLEFT", 0, -5)
    how:SetPoint("RIGHT", b, "RIGHT", -9, 0)
    how:SetPoint("BOTTOM", b, "BOTTOM", 0, 4)
    ui.todo, ui.todoLab, ui.todoBig, ui.todoHow = b, lab, big, how
end

-- une annonce : prix a gauche, nombre, a prendre (colonnes de la maquette)
local function offerRow(b, i)
    local y = -(TOP_ROWS + (i - 1) * ROW_H)
    local r = {}
    r.take = newText(b, "GameFontHighlightSmall", "RIGHT")
    r.take:SetPoint("TOPLEFT", b, "TOPRIGHT", -9 - 96, y)
    r.take:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9, y)
    r.qty = newText(b, "GameFontHighlightSmall", "RIGHT")
    r.qty:SetPoint("TOPLEFT", b, "TOPRIGHT", -9 - 96 - 6 - 44, y)
    r.qty:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9 - 96 - 6, y)
    r.price = newText(b, "GameFontHighlightSmall", "LEFT")
    r.price:SetPoint("TOPLEFT", b, "TOPLEFT", 9, y)
    r.price:SetPoint("RIGHT", r.qty, "LEFT", -6, 0)
    return r
end

-- ligne libelle (gris) / valeur (a droite)
local function kvLine(b, y)
    local k = {}
    k.val = newText(b, "GameFontHighlightSmall", "RIGHT")
    k.val:SetPoint("TOPLEFT", b, "TOPRIGHT", -9 - 120, y)
    k.val:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9, y)
    k.lab = newText(b, "GameFontHighlightSmall", "LEFT", GRAY)
    k.lab:SetPoint("TOPLEFT", b, "TOPLEFT", 9, y)
    k.lab:SetPoint("RIGHT", k.val, "LEFT", -6, 0)
    return k
end

-- « Ce que l HV montre maintenant » : annonces, message, totaux
local function buildNow(p)
    local rowsBottom = TOP_ROWS + ROWS * ROW_H
    local b = block(p, ui.todo, rowsBottom + 8 + 3 * KV_H + 6)
    -- compte d annonces : sa largeur suit son texte (fitRight), le titre
    -- prend le reste
    local right = newText(b, "GameFontHighlightSmall", "RIGHT", GRAY)
    right:SetPoint("TOPLEFT", b, "TOPRIGHT", -9, -8)
    right:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9, -8)
    ui.nowRightW = 0
    local title = newText(b, "GameFontNormal", "LEFT", C.gold)
    title:SetPoint("TOPLEFT", b, "TOPLEFT", 9, -6)
    title:SetPoint("RIGHT", right, "LEFT", -6, 0)
    title:SetText(L.FEED_NOW)
    ui.now, ui.nowRight, ui.rows, ui.kv = b, right, {}, {}
    for i = 1, ROWS do ui.rows[i] = offerRow(b, i) end
    local msg = newText(b, "GameFontHighlightSmall", "LEFT", GRAY)
    msg:SetWordWrap(true)
    msg:SetJustifyV("TOP")
    msg:SetPoint("TOPLEFT", b, "TOPLEFT", 9, -TOP_ROWS)
    msg:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9, -TOP_ROWS)
    msg:SetHeight(ROWS * ROW_H)
    msg:Hide()
    ui.nowMsg = msg
    local sep = b:CreateTexture(nil, "ARTWORK")
    sep:SetHeight(1)
    sep:SetPoint("TOPLEFT", b, "TOPLEFT", 9, -(rowsBottom + 3))
    sep:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9, -(rowsBottom + 3))
    sep:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.22)
    if ns.NoSnap then ns.NoSnap(sep) end
    for i = 1, 3 do ui.kv[i] = kvLine(b, -(rowsBottom + 8 + (i - 1) * KV_H)) end
end

-- progression : « Achete (au courrier) », « 5 / 12 », barre
local function buildProgress(p)
    local f = CreateFrame("Frame", nil, p)
    f:SetPoint("TOPLEFT", ui.now, "BOTTOMLEFT", 0, -GAP)
    f:SetPoint("RIGHT", p, "RIGHT", -PAD, 0)
    f:SetHeight(24)
    local val = newText(f, "GameFontHighlightSmall", "RIGHT")
    val:SetPoint("TOPLEFT", f, "TOPRIGHT", -90, 0)
    val:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    local lab = newText(f, "GameFontHighlightSmall", "LEFT", GRAY)
    lab:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    lab:SetPoint("RIGHT", val, "LEFT", -6, 0)
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 2)
    bar:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 2)
    bar:SetHeight(8)
    AH.Box(bar)
    local fill = bar:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 1, 1)
    fill:SetWidth(1)
    fill:SetColorTexture(BAR[1], BAR[2], BAR[3], 1)
    fill:Hide()
    ui.prog, ui.progLab, ui.progVal, ui.bar, ui.fill = f, lab, val, bar, fill
end

local function nextRowClick(self)
    if self.feed then goNext(false, self.feed) end
end

local function nextRowEnter(self)
    local x = self.feed
    if not x then return end
    local extra = {}
    local why = AH.str(x.label)
    if why and why ~= "" then extra[#extra + 1] = { why, 0.7, 0.7, 0.7 } end
    extra[#extra + 1] = { L.FEED_NEXT_LINE_TIP, 0.7, 0.7, 0.7 }
    AH.ItemTip(self, num(x.id), extra)
end

-- ligne « Ensuite » : un clic lance ce fil
local function nextRow(b, i)
    local y = -(24 + (i - 1) * NEXT_H)
    local r = CreateFrame("Button", nil, b)
    r:SetHeight(NEXT_H)
    r:SetPoint("TOPLEFT", b, "TOPLEFT", 5, y)
    r:SetPoint("TOPRIGHT", b, "TOPRIGHT", -5, y)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(C.violet[1], C.violet[2], C.violet[3], 0.18)
    r.val = newText(r, "GameFontHighlightSmall", "RIGHT")
    r.val:SetPoint("TOPLEFT", r, "TOPRIGHT", -4 - 100, -2)
    r.val:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -2)
    r.lab = newText(r, "GameFontHighlightSmall", "LEFT")
    r.lab:SetPoint("TOPLEFT", r, "TOPLEFT", 4, -2)
    r.lab:SetPoint("RIGHT", r.val, "LEFT", -6, 0)
    r:RegisterForClicks("LeftButtonUp")
    r:SetScript("OnClick", nextRowClick)
    r:SetScript("OnEnter", nextRowEnter)
    r:SetScript("OnLeave", hideTip)
    r:Hide()
    return r
end

local function buildNext(p)
    local b = block(p, ui.prog, 24 + NEXT_MAX * NEXT_H + 6)
    local title = newText(b, "GameFontNormal", "LEFT", C.gold)
    title:SetPoint("TOPLEFT", b, "TOPLEFT", 9, -6)
    title:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9, -6)
    title:SetText(L.FEED_NEXT_HEAD)
    ui.nextRows = {}
    for i = 1, NEXT_MAX do ui.nextRows[i] = nextRow(b, i) end
    local none = newText(b, "GameFontHighlightSmall", "LEFT", GRAY)
    none:SetPoint("TOPLEFT", b, "TOPLEFT", 9, -26)
    none:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9, -26)
    ui.nextBox, ui.nextNone = b, none
end

-- Suivant, Ignorer ; pied (rappel : aucun achat par CorpUI)
local function buildButtons(p)
    local nb = ns.UI.Button(p, L.FEED_NEXT, 96, function() goNext(false) end)
    nb:SetPoint("TOPLEFT", ui.nextBox, "BOTTOMLEFT", 0, -GAP)
    tipOn(nb, L.FEED_NEXT_TIP)
    local ib = ns.UI.Button(p, L.FEED_IGNORE, 120, function() goNext(true) end)
    ib:SetPoint("LEFT", nb, "RIGHT", 6, 0)
    tipOn(ib, L.FEED_IGNORE_TIP)
    local foot = newText(p, "GameFontDisableSmall", "LEFT", GRAY)
    foot:SetWordWrap(true)
    foot:SetJustifyV("BOTTOM")
    foot:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", PAD, PAD)
    foot:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -PAD, PAD)
    foot:SetText(L.FEED_FOOT)
    ui.nextBtn, ui.ignoreBtn, ui.foot = nb, ib, foot
end

local function build(p)
    ui.page = p
    buildHead(p)
    buildTodo(p)
    buildNow(p)
    buildProgress(p)
    buildNext(p)
    buildButtons(p)
end

---------------------------------------------------------------------------
-- Compagnon : dessin (toutes les 0,25 s tant qu il est affiche)
---------------------------------------------------------------------------

local function paintHead(feed)
    ui.icon:SetTexture(ns.ItemIcon(feed.id))
    setText(ui.name, coloredName(feed.id))
    setText(ui.why, AH.str(feed.label) or "")
end

local function nowMessage(text)
    setText(ui.nowMsg, text)
    ui.nowMsg:Show()
    for i = 1, ROWS do
        local r = ui.rows[i]
        setText(r.price, "") setText(r.qty, "") setText(r.take, "")
    end
end

local function nowRows(lines)
    ui.nowMsg:Hide()
    local n = #lines
    for i = 1, ROWS do
        local r, l = ui.rows[i], lines[i]
        if l and i == ROWS and n > ROWS then
            -- derniere ligne : le reste (vert s il y a encore a prendre)
            local any = false
            for j = ROWS, n do if lines[j].color == GOOD then any = true end end
            setText(r.price, string.format(L.FEED_MORE, n - ROWS + 1))
            paintColor(r.price, any and GOOD or GRAY)
            setText(r.qty, "") setText(r.take, "")
        elseif l then
            setText(r.price, AH.Money(l.price))
            paintColor(r.price, WHITE)
            setText(r.qty, "×" .. floor(l.qty))
            setText(r.take, l.take)
            paintColor(r.take, l.color)
        else
            setText(r.price, "") setText(r.qty, "") setText(r.take, "")
        end
    end
end

-- le compte d annonces a droite du titre : sa place suit son texte entier
-- (le titre, ancre a sa gauche, prend le reste)
local function fitRight()
    local fs = ui.nowRight
    local t = fs:GetText()
    local w = 0
    if t and t ~= "" then
        w = num(AH.TextWidth and AH.TextWidth(fs)) or 0
        w = (w > 0) and (math.ceil(w) + 2) or RIGHT_W
    end
    if ui.nowRightW ~= w then
        ui.nowRightW = w
        fs:SetPoint("TOPLEFT", ui.now, "TOPRIGHT", -9 - w, -8)
    end
end

-- pas encore d annonces : ce que montre Blizzard, ce qu il faut faire
local function nowHint()
    if F.loading then return L.FEED_NOW_LOADING end
    if F.browse then return L.FEED_NOW_PICK end
    if F.typed then return L.FEED_NOW_TYPED end
    if F.searched then
        -- leur liste est arrivee sans l objet
        if F.browseSeen and blizzShown("BrowseResultsFrame") then return L.FEED_NOW_ABSENT end
        return L.FEED_NOW_PICK
    end
    return L.FEED_NOW_SEARCH
end

-- annonces lues (plan rendu), sinon ce qu il faut faire pour les voir
local function paintNow(feed, left)
    local o = F.offers
    if not o then
        setText(ui.nowRight, "")
        fitRight()
        local msg = nowHint()
        local b = F.browse
        if b and b.qty and b.min then
            msg = msg .. "\n\n" .. string.format(L.FEED_NOW_BROWSE, floor(b.qty), AH.Money(b.min))
        end
        nowMessage(msg)
        return nil
    end
    local cap = capOf(feed)
    local pl = plan(o.rows, cap, left, left == nil and cap == nil)
    setText(ui.nowRight, string.format(L.FEED_NOW_N, #o.rows) .. (o.partial and "+" or ""))
    fitRight()
    if #o.rows == 0 then nowMessage(L.FEED_NOW_NONE) else nowRows(pl.lines) end
    return pl
end

local function kvSet(i, lab, val, lc, vc)
    local k = ui.kv[i]
    setText(k.lab, lab)
    setText(k.val, val)
    paintColor(k.lab, lc or GRAY)
    paintColor(k.val, vc or WHITE)
end

-- avant les annonces : cout des moins chers du dernier scan ("scan"),
-- sinon plafond x N ("max" : au plus, pas une estimation)
local function estimate(feed, left, cap)
    local want = left or feed.qty
    if not want or want <= 0 then return nil end
    local c, got
    if ns.AHCost then c, got = ns.AHCost(feed.id, want) end
    if num(c) then return num(got) or want, num(c), "scan" end
    if cap then return want, want * cap, "max" end
end

-- ni quantite ni plafond : le marche seulement (le moins cher, en vente)
local function paintMarket(pl)
    kvSet(1, pl and pl.low and L.FEED_LOWEST or "", pl and pl.low and AH.Money(pl.low) or "")
    local total = pl and pl.total or 0
    kvSet(2, total > 0 and L.FEED_ON_SALE or "", total > 0 and tostring(floor(total)) or "")
    kvSet(3, "", "")
end

-- totaux : cout pour n, revente prevue moins la commission, profit
local function paintTotals(feed, pl, left)
    local cap, implicit = capOf(feed)
    if left == nil and cap == nil then
        paintMarket(pl)
        return
    end
    local n, cost, src
    if pl then n, cost = pl.n, pl.cost else n, cost, src = estimate(feed, left, cap) end
    if not n or n <= 0 then
        -- « rien sous le max » seulement si aucune offre ne l est (fil fini :
        -- des offres sous le max restent, « en trop »)
        local none = ""
        if pl and cap and pl.under == 0 and #pl.lines > 0 then
            none = implicit and L.FEED_NONE_CAP or L.FEED_NONE_UNDER
        end
        kvSet(1, none, "") kvSet(2, "", "") kvSet(3, "", "")
        return
    end
    local lab = pl and L.FEED_FOR_N or (src == "max" and L.FEED_FOR_MAX or L.FEED_FOR_EST)
    lab = string.format(lab, n)
    if pl and left and n < left then lab = lab .. " " .. LOW .. "(" .. L.FEED_SHORT .. ")|r" end
    kvSet(1, lab, AH.Money(cost))
    if feed.resale then
        local cut = feed.cut or CUT
        local rev = n * feed.resale * (1 - cut)
        kvSet(2, string.format(L.FEED_RESALE, floor(cut * 100 + 0.5)), AH.Money(rev))
        local t, c = signed(rev - cost)
        kvSet(3, src == "max" and L.FEED_PROFIT_MIN or L.FEED_PROFIT, t, C.gold, c)
    elseif src == "max" then
        -- le prix moyen serait le plafond, deja dit dans « A faire »
        kvSet(2, "", "") kvSet(3, "", "")
    else
        kvSet(2, L.FEED_AVG, AH.Money(cost / n))
        kvSet(3, "", "")
    end
end

local function todoBig(feed, left)
    local cap, implicit = capOf(feed)
    local m = cap and AH.Money(cap)
    if implicit then
        if left then
            return left == 1 and string.format(L.FEED_TODO_1CAP, m) or string.format(L.FEED_TODO_QCAP, left, m)
        end
        return string.format(L.FEED_TODO_CAP, m)
    end
    if left and m then
        return left == 1 and string.format(L.FEED_TODO_1M, m) or string.format(L.FEED_TODO_QM, left, m)
    end
    if left then return left == 1 and L.FEED_TODO_1 or string.format(L.FEED_TODO_Q, left) end
    if m then return string.format(L.FEED_TODO_M, m) end
    return L.FEED_TODO_ANY
end

-- le geste chez Blizzard
local function todoHow(feed, left, pl)
    -- leur fiche ouverte est celle d un autre objet : ne pas dire d acheter
    local _, sid = shownSheet()
    if sid and sid > 0 and sid ~= feed.id then return L.FEED_DO_OTHER end
    local cap, implicit = capOf(feed)
    local kind = (F.offers and F.offers.kind) or F.kind
    if pl and cap and pl.under == 0 and #pl.lines > 0 then
        return implicit and L.FEED_DO_NONE_CAP or L.FEED_DO_NONE_UNDER
    end
    if kind == "item" then
        local btn = blizzText("AUCTION_HOUSE_BUYOUT_BUTTON", L.FEED_BTN_BUYOUT)
        if cap then return string.format(L.FEED_DO_ITEM, AH.Money(cap), btn) end
        return string.format(L.FEED_DO_ITEM_ANY, btn)
    end
    local btn = blizzText("AUCTION_HOUSE_BUY_BUTTON", L.FEED_BTN_BUY)
    -- pas plus que ce qui est sous le plafond : au-dela, Blizzard prendrait
    -- les annonces plus cheres
    local n = left
    if pl then n = left and min(left, pl.n) or (cap and pl.n or nil) end
    if n and n > 0 then return string.format(L.FEED_DO_COMMODITY, gold(n), btn) end
    if cap and not implicit then return string.format(L.FEED_DO_COMMODITY_MAX, btn) end
    return string.format(L.FEED_DO_COMMODITY_ANY, btn)
end

local function paintTodo(feed, left, pl)
    if F.done then
        setText(ui.todoLab, L.FEED_DONE)
        paintColor(ui.todoLab, GOOD)
        setText(ui.todoBig, string.format(L.FEED_DONE_BIG, (progress(feed)), feed.qty))
        paintColor(ui.todoBig, GOOD)
        setText(ui.todoHow, nextList()[1] and L.FEED_DO_DONE_NEXT or L.FEED_DO_DONE_END)
        return
    end
    setText(ui.todoLab, L.FEED_TODO)
    paintColor(ui.todoLab, GRAY)
    setText(ui.todoBig, todoBig(feed, left))
    paintColor(ui.todoBig, C.gold)
    setText(ui.todoHow, todoHow(feed, left, pl))
end

local function paintProgress(feed)
    local got, _, mail = progress(feed)
    setText(ui.progLab, mail and L.FEED_BOUGHT_MAIL or L.FEED_BOUGHT)
    if not feed.qty then
        setText(ui.progVal, tostring(got))
        ui.bar:Hide()
        return
    end
    setText(ui.progVal, got .. " / " .. feed.qty)
    ui.bar:Show()
    local w = widthOf(ui.bar) - 2
    local frac = min(1, got / feed.qty)
    if w > 0 and frac > 0 then
        ui.fill:SetWidth(max(1, w * frac))
        ui.fill:Show()
    else
        ui.fill:Hide()
    end
end

-- « Nom · 40 × 18pa max »
local function nextText(x)
    local id = num(x.id)
    local name = coloredName(id)
    local q, m = num(x.qty), num(x.max)
    q = q and q >= 1 and floor(q) or nil
    m = m and m > 0 and AH.Money(m) or nil
    if q and m then return string.format(L.FEED_NEXT_QM, name, q, m) end
    if q then return string.format(L.FEED_NEXT_Q, name, q) end
    if m then return string.format(L.FEED_NEXT_M, name, m) end
    return name
end

-- profit prevu (vert / rouge), sinon cout estime (gris)
local function nextValue(x)
    local p = num(x.profit)
    local q = num(x.qty)
    if not p and q and q >= 1 then
        local cost = ns.AHCost and num((ns.AHCost(num(x.id), floor(q))))
        local resale = num(x.resale)
        if cost and resale then
            local cut = num(x.cut) or (F.feed and F.feed.cut) or CUT
            p = floor(q) * resale * (1 - cut) - cost
        elseif cost then
            return "~" .. AH.Money(cost), GRAY
        end
    end
    if p then return signed(p) end
    return "", GRAY
end

local function paintNext()
    local list = nextList()
    for i = 1, NEXT_MAX do
        local r, x = ui.nextRows[i], list[i]
        if x then
            r.feed = x
            setText(r.lab, nextText(x))
            local t, c = nextValue(x)
            setText(r.val, t)
            paintColor(r.val, c)
            r:Show()
        else
            r.feed = nil
            r:Hide()
        end
    end
    setText(ui.nextNone, #list == 0 and L.FEED_NEXT_NONE or "")
    ui.nextBtn:SetEnabled(list[1] ~= nil)
    -- Ignorer : grise s il ne ferait que fermer le fil (ni onIgnore ni suivant)
    local feed = F.feed
    ui.ignoreBtn:SetEnabled(list[1] ~= nil or (feed ~= nil and type(feed.onIgnore) == "function"))
end

local function paint()
    local feed = F.feed
    if not (feed and ui.head) then return end
    flush()
    checkDone()
    local left = remaining(feed)
    paintHead(feed)
    local pl = paintNow(feed, left)
    paintTotals(feed, pl, left)
    paintTodo(feed, left, pl)
    paintProgress(feed)
    paintNext()
end

-- lien « ‹ Bons plans » : retour a la page d origine (le fil reste)
local function backClick()
    local f = F.feed
    if f and AH.ShowFull then AH.ShowFull(true, f.page or f.source, f.sub) end
end

local function backLink()
    local feed = F.feed
    if not (feed and (feed.page or feed.source)) then return nil end
    return string.format(L.FEED_BACK, pageLabel(feed)), backClick
end

AH.AddCompanion({
    key = "feed",
    title = function() return L.FEED_TITLE end,
    link = backLink,
    active = function() return F.feed ~= nil end,
    build = build,
    show = function()
        F.nextAt = nil
        paint()
    end,
    refresh = paint,
    close = function() AH.StopFeed() end,
})

-- bancs hors jeu
AH._feedState = F
AH._feedUI = ui
AH._feedPlan = plan
AH._feedCap = capOf
