--[[--------------------------------------------------------------------------
    CorpUI - module Encheres : briques communes des pages plein format
    (et du compagnon) : tableau, bandeau de detail, histogramme, tuile,
    compteur, champ, lien, libelle, intertitre.

    Charge apres Encheres.lua et AVANT Panneau.lua : les outils de Panneau
    (AH.QualityHex, AH.ItemLabel, AH.ItemTip, AH.Money...) ne servent qu a
    l execution, jamais au chargement. Rien de Blizzard ici : nos cadres
    seulement. Aucun texte en dur (sauf "−" et "+" du compteur, "×" du
    champ de filtre) : les textes viennent des appelants (L.CLE). Toutes
    les briques acceptent des tailles nulles ou absentes (bancs). Chaque
    fonction fournie par l appelant passe par pcall : une erreur va a
    geterrorhandler() (une seule fois par message, pas d avalanche a
    chaque rafraichissement).

    Couleurs communes (tables {r,g,b}) : AH.TINT.gray (libelles, #9d98a8),
    .good (gains, vert), .bad (pertes, rouge), .up / .down (barres
    positives / negatives), .badge (badges du menu et barres de
    progression, #8fd16a de la maquette). AH.Hex(teinte) : son code
    couleur "|cffrrggbb" (textes colores : jamais de vert ecrit en dur).
    Mesures communes des pages : AH.ROW_H (24, ligne des tableaux
    principaux), AH.TITLE_SIZE (16, titre d une page en police des
    titres), AH.FILTER_W (150, champ de filtre par nom).
    AH.Box(cadre, alpha) : fond de panneau (C.panel) et lisere noir de
    1 px, comme les blocs de la maquette.
    AH.TextWidth(fs) : largeur du texte ENTIER d une de nos FontString
    (GetUnboundedStringWidth, sinon GetStringWidth ; nil si illisible ou
    secrete). GetStringWidth seul rend la largeur affichee, bornee par la
    boite des que le texte est ancre sur deux cotes : un texte plus long
    que le precedent serait mesure coupe.

    -----------------------------------------------------------------------
    AH.Table(parent, def) -> t : tableau a colonnes triables
      def.rowH          hauteur d une ligne (20 ; en-tete 20, aide 18)
      def.cols          colonnes, de gauche a droite :
        key             identifiant (tri, store.sortCol)
        title           titre de l en-tete
        width           largeur fixe ; 0 ou nil : colonne souple (le reste)
        min             largeur mini d une colonne souple (40)
        flex            poids d une colonne souple dans le partage (1)
        align           "LEFT" (defaut), "RIGHT" (nombres), "CENTER"
        font            modele de police ("GameFontHighlightSmall")
        color           couleur par defaut du texte (sinon C.text)
        item(row)       -> itemID : icone + nom couleur de qualite ; si text
                        est donne aussi, il remplace le nom (l icone reste)
        text(row)       -> texte, r, g, b (nil : cellule vide)
        sortKey(row)    -> nombre ou texte : colonne triable. nil en bas
                        dans les deux sens ; textes sans casse ; nombres
                        avant textes ; tri stable (egalites : ordre de la
                        liste donnee)
        firstDesc       sens du premier clic sur l en-tete (defaut :
                        decroissant si align RIGHT, croissant sinon) ; un
                        second clic inverse
        tip(row, cell)  infobulle propre a la cellule (cell : cadre pose
                        sur la cellule, a donner a ns.Tooltip) ; renvoyer
                        false laisse l infobulle de la ligne
        headTip         texte (ou fonction) de l infobulle de l en-tete ;
                        sinon un titre coupe montre son texte entier
      def.sort          tri de depart { col = cle, desc = bool }
      def.store         table sauvee : store.sortCol / store.sortDesc lus a
                        la creation (avant def.sort), ecrits a chaque tri
      def.key(row)      identite d une ligne (defaut : la ligne elle-meme)
      def.onSelect(row, index, keyChanged)
                        ligne choisie (row nil : plus rien de choisi) ;
                        appele aussi quand SetData remplace la ligne choisie
                        par un nouvel objet de meme cle (keyChanged false) ;
                        jamais pendant son propre appel
      def.onClick(row, button)    apres la selection ; button :
                        "LeftButton" ou "RightButton"
      def.onEnter(rowFrame, row)  infobulle de la ligne ; sans lui, une
                        colonne item montre l infobulle de l objet
      def.onLeave(rowFrame, row)  facultatif (l infobulle est deja cachee)
      def.empty         texte (ou fonction) centre quand la liste est vide
      def.autoSelect    false : pas de 1re ligne choisie d office
      def.foot          texte (ou fonction) d une ligne d aide sous le
                        tableau (dans son cadre ; redemande a chaque dessin)
      def.dim(row)      vrai : ligne grisee (alpha 0.5, icone desaturee)
      def.bg            false : ni fond ni lisere (sinon AH.Box)
    t:SetData(list, top)  affiche une copie triee de list (list n est pas
                        modifiee) ; garde la selection par key (sinon 1re
                        ligne) et le defilement (top vrai : retour en haut)
    t:GetSelected()     row, index (index dans l ordre affiche) ou nil
    t:Select(key)       choisit la ligne de cette cle et la fait voir
                        (defile) ; renvoie vrai si elle existe
    t:Refresh()         redessine les lignes visibles (sans trier)
    t:SetSort(colKey, desc)  trie (colKey nil : ordre de la liste), revient
                        en haut en gardant la ligne choisie visible
    t:GetSort()         colKey, desc
    t:GetRows()         liste affichee, triee (lecture seule)
    t:ScrollTo(index)   fait voir la ligne index
    t:Layout()          largeurs et nombre de lignes (fait seul a
                        OnSizeChanged et OnShow)
    Molette : une ligne (Maj : une page). Seules les lignes visibles
    existent (recyclees) ; aucun tri hors de SetData / SetSort ; aucune
    table creee a chaque image.

    -----------------------------------------------------------------------
    AH.Detail(parent, height) -> d : bandeau de la ligne choisie
      (height nil : le donner par deux ancres). En haut : icone, titre,
      sous-titre ; dessous : les lignes, et d.extra a leur droite ; en bas
      a droite : les boutons (plusieurs rangees si la place manque).
    d:SetItem(itemID, titre, sousTitre, icone)  titre couleur de qualite si
                        itemID (titre nil : nom de l objet) ; sans itemID :
                        titre or, icone = texture facultative
    d:SetLines({ "texte", { "libelle", "valeur" }, ... })
                        texte seul : a gauche, sur 3 lignes au plus, codes
                        couleur permis ; paire : libelle gris a gauche et
                        valeur a droite
    d:SetButtons({ { text, onClick(bouton, souris), disabled, tip }, ... })
                        vrais boutons (4 conseilles) ; tip : texte ou
                        fonction, montre meme sur un bouton desactive
    d:SetEmpty(texte)   rien de choisi : un seul texte gris, le reste cache
    d:SetExtraWidth(w)  largeur de d.extra (0 : cache, les lignes prennent
                        toute la largeur)
    d.extra             cadre libre a droite des lignes (ex. un AH.Bars en
                        SetAllPoints) ; montre seulement si largeur > 0

    -----------------------------------------------------------------------
    AH.Bars(parent) -> c : histogramme a barres verticales (taille : celle
      du cadre, donnee par l appelant ; redessine a OnSizeChanged)
    c:SetValues(list, opts)
      list : { { v = nombre, color = {r,g,b}, tip = texte ou fonction,
             w = poids de largeur (1) }, ... } ou des nombres seuls
      opts : min (bas de l echelle, 0), max (haut ; nil : la plus grande
             valeur, ligne comprise), line (valeur d une ligne pointillee),
             lineColor (or), lineTip (ajoute a l infobulle de chaque
             barre), zero (vrai : barres negatives sous une ligne du
             zero, vertes / rouges par defaut), gap (ecart, 2 px)
      Sans zero, une valeur sous min ne se voit pas. Une valeur au-dessus
      de min a au moins 1 px. Les tables sont gardees (pas copiees).
      Survol d une colonne : son tip et lineTip.

    -----------------------------------------------------------------------
    AH.Tile(parent) -> tile : tuile de chiffre (hauteur 66 par defaut)
    tile:Set(libelle, valeur, sousTexte, couleur)  couleur de la valeur
    tile:SetOnClick(fn)   fn(tile, souris) ; nil : plus cliquable
    tile:SetTip(texte)    infobulle (texte ou fonction)

    AH.Stepper(parent, width, get, set, min, max, step, fmt) -> s
      − [valeur modifiable] + : get() lit, set(v) ecrit (seulement si la
      valeur change). min / max : bornes (nil : aucune) ; step (1) : pas,
      grille partant de min (ou 0). Les boutons vont a la valeur suivante
      de la grille (Maj : 5 pas), la molette aussi ; une valeur tapee est
      ramenee a la grille et aux bornes (Entree ou perte du focus ; Echap
      annule). fmt : format ("%d %%") ou fonction(v) -> texte, montre hors
      saisie ; en saisie, le nombre brut. Boutons grises aux bornes.
    s:Refresh()  s:SetEnabled(on)  s:GetValue()  s.edit, s.minus, s.plus

    AH.Field(parent, width, hint, onChange, onEnter) -> f : champ de saisie
      (ns.UI.EditBox) avec texte indicatif gris (vide et sans focus).
      onChange(texte, parUtilisateur) a chaque changement ; onEnter(texte)
      sur Entree (le focus part). Echap : le focus part.
    f:SetValue(texte)  f:GetValue()  f:SetHint(texte)
    AH.SearchField(parent, width, hint, onChange, onEnter) -> f : le meme
      champ avec la loupe d or et la croix de ns.UI.SearchBox (filtre par
      nom des pages ; width nil : AH.FILTER_W). La croix et Echap effacent
      (onChange("", vrai)).

    AH.LinkButton(parent, text, onClick) -> b : lien or ("Reglages de
      l objet >"), plus clair au survol ; largeur = celle du texte.
      onClick(b, souris). b:SetLabel(texte)  b:SetTip(texte)
    AH.Label(parent, text, font) -> fs : petit libelle gris (une ligne)
    AH.Section(parent, text) -> s : intertitre or + filet sous lui (cadre
      de 18 de haut, a ancrer a gauche et a droite).
      s:SetText(texte)  s:SetRight(texte, couleur) (texte gris a droite)
----------------------------------------------------------------------------]]

local _, ns = ...
if CorpUI and next(ns) == nil then ns = CorpUI end   -- espace de noms du noyau (addon CorpUI)
local C = ns.COLORS

local AH = ns.AH or {}
ns.AH = AH

local issecret = issecretvalue or function() return false end
local floor, max, min = math.floor, math.max, math.min
local EMPTY = {}          -- liste vide partagee (jamais ecrite)

local GRAY = { 0.62, 0.60, 0.66 }
AH.TINT = AH.TINT or {}
AH.TINT.gray = GRAY
AH.TINT.good = { 0.44, 0.88, 0.54 }
AH.TINT.bad = { 1.00, 0.54, 0.49 }
AH.TINT.up = { 0.31, 0.75, 0.40 }
AH.TINT.down = { 0.88, 0.38, 0.31 }
AH.TINT.badge = { 0.56, 0.82, 0.415 }    -- #8fd16a : badges du menu, barres de progression

-- code couleur "|cffrrggbb" d une teinte { r, g, b } (0 a 1)
function AH.Hex(c)
    if type(c) ~= "table" then return "|cffffffff" end
    local function byte(v)
        v = tonumber(v) or 1
        return math.floor(math.max(0, math.min(1, v)) * 255 + 0.5)
    end
    return string.format("|cff%02x%02x%02x", byte(c[1]), byte(c[2]), byte(c[3]))
end

-- mesures communes des pages (maquette a l echelle 1,25)
AH.ROW_H = 24            -- ligne des tableaux principaux (30 / 1,25)
AH.TITLE_SIZE = 16       -- titre d une page, police des titres (20 / 1,25)
AH.FILTER_W = 150        -- champ de filtre par nom (AH.SearchField, ns.UI.SearchBox)

---------------------------------------------------------------------------
-- Outils
---------------------------------------------------------------------------

-- erreur d une fonction de l appelant : au gestionnaire, une fois par
-- message (une colonne qui plante a chaque dessin ne noie pas le journal)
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

local function num(v)
    if not issecret(v) and type(v) == "number" and v == v then return v end
end

local function wid(f)
    local ok, v = pcall(f.GetWidth, f)
    return ok and num(v) or 0
end

local function hei(f)
    local ok, v = pcall(f.GetHeight, f)
    return ok and num(v) or 0
end

-- largeur du texte entier (sans la borne de sa boite) ; nil si illisible
local WIDTH_FNS = { "GetUnboundedStringWidth", "GetStringWidth" }
local function textWidth(fs)
    if type(fs) ~= "table" then return nil end
    for i = 1, #WIDTH_FNS do
        local fn = fs[WIDTH_FNS[i]]
        if type(fn) == "function" then
            local ok, w = pcall(fn, fs)
            if ok and num(w) then return w end
        end
    end
end
AH.TextWidth = textWidth

local function tostr(v)
    if v == nil then return "" end
    if type(v) == "string" then return v end
    return tostring(v)
end

local function newText(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function setColor(fs, c, a)
    fs:SetTextColor(c[1], c[2], c[3], a or 1)
end

local function noSnap(t)
    if ns.NoSnap then ns.NoSnap(t) end
    return t
end

local function hideTip()
    if ns.HideTooltip then ns.HideTooltip() end
end

-- infobulle d un texte (ou d une fonction qui le donne) ; vrai si montree
local function showTip(owner, text)
    if type(text) == "function" then text = call(text) end
    if type(text) ~= "string" or text == "" or not ns.Tooltip then return false end
    local tt = ns.Tooltip(owner, "ANCHOR_TOP")
    tt:AddLine(text, 1, 1, 1, true)
    tt:Show()
    return true
end

local function itemIcon(id)
    if ns.ItemIcon then return ns.ItemIcon(id) end
end

-- nom d objet (ou titre donne) dans la couleur de sa qualite
local function itemName(id, title)
    local hex = AH.QualityHex and AH.QualityHex(id) or "|cffffffff"
    local name = title or (AH.ItemLabel and AH.ItemLabel(id)) or (ns.ItemName and ns.ItemName(id)) or tostring(id)
    return hex .. name .. "|r"
end

-- fond de panneau (C.panel) et lisere noir de 1 px, a l interieur du cadre
function AH.Box(f, alpha)
    local edge = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    edge:SetAllPoints()
    edge:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)
    noSnap(edge)
    local bg = f:CreateTexture(nil, "BACKGROUND", nil, -6)
    bg:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    bg:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], alpha or 1)
    noSnap(bg)
    f.cuiEdge, f.cuiBg = edge, bg
    return bg, edge
end

---------------------------------------------------------------------------
-- Tableau
---------------------------------------------------------------------------

local HEAD_H, FOOT_H = 20, 18
local PADX, GAP = 6, 6          -- marge des lignes, ecart entre colonnes
local SCROLL_W, CHEV = 6, 10    -- place du filet de defilement, chevron de tri
local MIN_FLEX = 40             -- largeur mini d une colonne souple sans min

local paint, setSel             -- (plus bas)

-- largeurs : les fixes d abord ; le reste aux souples, au prorata de leur
-- poids, jamais sous leur min (une souple trop etroite est figee a son
-- min et le reste repart entre les autres)
local function layoutCols(t)
    local n = #t.cols
    local fw, fx, fmin, fwt, pin = t._w, t._flex, t._min, t._wt, t._pin
    local free = wid(t) - 2 * t.inset - 2 * PADX - SCROLL_W - GAP * max(0, n - 1)
    local weights = 0
    for i = 1, n do
        if fx[i] then
            pin[i] = false
            weights = weights + fwt[i]
        else
            free = free - fw[i]
        end
    end
    local again = true
    while again do
        again = false
        for i = 1, n do
            if fx[i] and not pin[i] and (weights <= 0 or free * fwt[i] / weights < fmin[i]) then
                pin[i] = true
                fw[i] = fmin[i]
                free = free - fmin[i]
                weights = weights - fwt[i]
                again = true
            end
        end
    end
    for i = 1, n do
        if fx[i] and not pin[i] then fw[i] = floor(free * fwt[i] / weights) end
    end
    local x = PADX
    for i = 1, n do
        t._x[i] = x
        x = x + fw[i] + GAP
    end
end

-- cellules d une ligne : texte (apres l icone) entre deux ancres
local function anchorCells(t, row)
    local s = t.iconSize
    for i = 1, #t.cols do
        local x, w = t._x[i], t._w[i]
        local fs, box = row.fs[i], row.icf[i]
        fs:ClearAllPoints()
        if box then
            box:ClearAllPoints()
            box:SetPoint("LEFT", row, "LEFT", x, 0)
            fs:SetPoint("LEFT", row, "LEFT", x + s + 4, 0)
        else
            fs:SetPoint("LEFT", row, "LEFT", x, 0)
        end
        fs:SetPoint("RIGHT", row, "LEFT", x + w, 0)
    end
end

-- en-tete d une colonne : titre, chevron de tri (DOWN = decroissant)
local function placeHead(t, i)
    local b, col = t.heads[i], t.cols[i]
    local x, w = t._x[i], t._w[i]
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", t.head, "TOPLEFT", x, 0)
    b:SetPoint("BOTTOMRIGHT", t.head, "BOTTOMLEFT", x + w, 0)
    local on = t.sortCol ~= nil and col.key == t.sortCol and col.sortKey ~= nil
    local fs, chev = b.text, b.chev
    local sw = min(textWidth(fs) or 0, max(0, w - CHEV - 2))
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", b, "LEFT", 0, 0)
    if col.align == "RIGHT" then
        fs:SetPoint("RIGHT", b, "RIGHT", on and -(CHEV + 1) or 0, 0)
    elseif col.align == "CENTER" then
        fs:SetPoint("RIGHT", b, "RIGHT", 0, 0)
    else
        fs:SetPoint("RIGHT", b, "RIGHT", -(CHEV + 1), 0)
    end
    if not chev then return end
    chev:ClearAllPoints()
    if col.align == "RIGHT" then
        chev:SetPoint("RIGHT", b, "RIGHT", 1, 0)
    elseif col.align == "CENTER" then
        chev:SetPoint("LEFT", b, "LEFT", (w + sw) / 2 + 1, 0)
    else
        chev:SetPoint("LEFT", b, "LEFT", sw + 1, 0)
    end
    chev:SetShown(on)
    if on and chev.SetDir then chev:SetDir(t.sortDesc and "DOWN" or "UP") end
end

local function keyOf(t, d)
    if t.def.key then return call(t.def.key, d) end
    return d
end

local function colIndex(t, key)
    if key == nil then return nil end
    for i = 1, #t.cols do
        if t.cols[i].key == key then return i end
    end
end

local function sortable(t, key)
    local i = colIndex(t, key)
    return i ~= nil and t.cols[i].sortKey ~= nil
end

-- cle de tri comparable : nombre, texte sans casse, ou nil
local function normKey(v)
    if issecret(v) then return nil end
    local tv = type(v)
    if tv == "number" then
        if v ~= v then return nil end
        return v
    end
    if tv == "string" then return string.lower(v) end
    if tv == "boolean" then return v and 1 or 0 end
    return nil
end

-- ordre strict et total (stable : a egalite, la position dans la liste)
local function less(t, a, b)
    local keys = t._k
    local ka, kb = keys[a], keys[b]
    if ka == nil or kb == nil then
        if ka ~= nil then return true end
        if kb ~= nil then return false end
        return a < b
    end
    local ta, tb = type(ka), type(kb)
    if ta ~= tb then return ta == "number" end
    if ka == kb then return a < b end
    if t.sortDesc then return ka > kb end
    return ka < kb
end

-- t.rows = copie de t.src dans l ordre du tri (tables reutilisees)
local function sortRows(t)
    local src, order, keys, rows = t.src, t._o, t._k, t.rows
    local n = #src
    local i = colIndex(t, t.sortCol)
    local fn = i and t.cols[i].sortKey
    for j = 1, n do
        order[j] = j
        if fn then keys[j] = normKey(call(fn, src[j])) end
    end
    for j = n + 1, #order do order[j] = nil end
    if fn and n > 1 then table.sort(order, t._cmp) end
    for j = 1, n do rows[j] = src[order[j]] end
    for j = n + 1, #rows do rows[j] = nil end
end

-- colonne survolee qui a sa propre infobulle (0 : la ligne)
local function hoverTarget(t, row)
    if not t.hasTip or not GetCursorPosition then return 0 end
    local cx = num((GetCursorPosition()))
    local okS, sc = pcall(row.GetEffectiveScale, row)
    local okL, left = pcall(row.GetLeft, row)
    sc, left = okS and num(sc), okL and num(left)
    if not (cx and sc and left and sc > 0) then return 0 end
    local x = cx / sc - left
    for i = 1, #t.cols do
        if x >= t._x[i] - GAP / 2 and x < t._x[i] + t._w[i] + GAP / 2 then
            return t.cols[i].tip and i or 0
        end
    end
    return 0
end

local function showHover(t, row, target)
    row.hoverT = target
    local d = row.data
    if d == nil then hideTip() return end
    if target > 0 then
        local cell = row.cell
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", row, "TOPLEFT", t._x[target], 0)
        cell:SetPoint("BOTTOMRIGHT", row, "BOTTOMLEFT", t._x[target] + t._w[target], 0)
        if call(t.cols[target].tip, d, cell) ~= false then return end
    end
    if t.def.onEnter then
        call(t.def.onEnter, row, d)
    elseif t.itemCol and AH.ItemTip then
        local id = call(t.cols[t.itemCol].item, d)
        if id then call(AH.ItemTip, row, id) else hideTip() end
    else
        hideTip()
    end
end

-- survol : la colonne sous le curseur, relue 20 fois par seconde
local function rowHoverTick(self, elapsed)
    self.tipAcc = (self.tipAcc or 0) + (num(elapsed) or 0)
    if self.tipAcc < 0.05 then return end
    self.tipAcc = 0
    local t = self.owner
    local target = hoverTarget(t, self)
    if target ~= self.hoverT then showHover(t, self, target) end
end

local function rowEnter(self)
    local t = self.owner
    self.hovered = true
    self.tipAcc = 0
    showHover(t, self, hoverTarget(t, self))
    if t.hasTip then self:SetScript("OnUpdate", rowHoverTick) end
end

local function rowLeave(self)
    local t = self.owner
    self.hovered = false
    self:SetScript("OnUpdate", nil)
    hideTip()
    if t.def.onLeave then call(t.def.onLeave, self, self.data) end
end

local function rowClick(self, button)
    local t, d = self.owner, self.data
    if d == nil then return end
    setSel(t, d, self.index, false)
    call(t.def.onClick, d, button)
end

local function makeCell(t, row, c)
    local col = t.cols[c]
    if col.item then
        local s = t.iconSize
        local box = row:CreateTexture(nil, "ARTWORK")
        box:SetSize(s, s)
        box:SetColorTexture(0, 0, 0, 1)
        local ic = row:CreateTexture(nil, "ARTWORK", nil, 1)
        ic:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -1)
        ic:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -1, 1)
        ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.icf[c], row.ic[c] = box, ic
    end
    row.fs[c] = newText(row, col.font, col.align)
end

local function makeRow(t, i)
    local row = CreateFrame("Button", nil, t.body)
    row:SetHeight(t.rowH)
    row:SetPoint("TOPLEFT", t.body, "TOPLEFT", 0, -(i - 1) * t.rowH)
    row:SetPoint("RIGHT", t.body, "RIGHT", -SCROLL_W, 0)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.owner = t
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.025)
    -- ligne choisie : voile de l accent et trait a gauche
    row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(C.violet[1], C.violet[2], C.violet[3], 0.18)
    row.mark = row:CreateTexture(nil, "BORDER")
    row.mark:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    row.mark:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.mark:SetWidth(2)
    row.mark:SetColorTexture(C.violet[1], C.violet[2], C.violet[3], 0.9)
    noSnap(row.mark)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.05)
    row.fs, row.ic, row.icf = {}, {}, {}
    for c = 1, #t.cols do makeCell(t, row, c) end
    row.cell = CreateFrame("Frame", nil, row)     -- support des infobulles de cellule
    row:SetScript("OnClick", rowClick)
    row:SetScript("OnEnter", rowEnter)
    row:SetScript("OnLeave", rowLeave)
    anchorCells(t, row)
    return row
end

local function fillCell(t, row, c, d)
    local col = t.cols[c]
    local text, r, g, b
    local ic = row.ic[c]
    if ic then
        local id = call(col.item, d)
        local tex = id ~= nil and call(itemIcon, id) or nil
        if tex then
            ic:SetTexture(tex)
            ic:SetDesaturated(row.dim)
            ic:Show()
            row.icf[c]:Show()
        else
            ic:Hide()
            row.icf[c]:Hide()
        end
        if col.text then
            text, r, g, b = call(col.text, d)
        elseif id ~= nil then
            text = call(itemName, id)
        end
    elseif col.text then
        text, r, g, b = call(col.text, d)
    end
    local fs = row.fs[c]
    fs:SetText(tostr(text))
    if num(r) and num(g) and num(b) then
        fs:SetTextColor(r, g, b)
    else
        setColor(fs, type(col.color) == "table" and col.color or C.text)
    end
end

local function fillRow(t, row, d, idx)
    local changed = row.data ~= d
    row.data, row.index = d, idx
    row.stripe:SetShown(idx % 2 == 0)
    local on = d == t.selRow
    row.sel:SetShown(on)
    row.mark:SetShown(on)
    row.dim = (t.def.dim ~= nil and call(t.def.dim, d)) and true or false
    row:SetAlpha(row.dim and 0.5 or 1)
    for c = 1, #t.cols do fillCell(t, row, c, d) end
    row:Show()
    if changed and row.hovered then showHover(t, row, hoverTarget(t, row)) end
end

-- filet de defilement (comme AH.List)
local function paintThumb(t, total)
    local n, h = t.visible, t.bodyH
    if total > n and h > 0 then
        local th = max(12, h * n / total)
        t.thumb:SetHeight(th)
        t.thumb:ClearAllPoints()
        t.thumb:SetPoint("TOPRIGHT", t.body, "TOPRIGHT", 0, -(h - th) * t.offset / (total - n))
        t.thumb:Show()
        t.track:Show()
    else
        t.thumb:Hide()
        t.track:Hide()
    end
end

local function textOf(v, arg)
    if type(v) == "function" then v = call(v, arg) end
    return type(v) == "string" and v or ""
end

local function paintExtras(t, total)
    if total == 0 then
        t.emptyText:SetText(textOf(t.def.empty, t))
        t.emptyText:Show()
    else
        t.emptyText:Hide()
    end
    if t.foot then t.foot:SetText(textOf(t.def.foot, t)) end
end

paint = function(t)
    local data, frames = t.rows, t.frames
    local total, n = #data, t.visible
    local maxOff = max(0, total - n)
    if t.offset > maxOff then t.offset = maxOff end
    if t.offset < 0 then t.offset = 0 end
    for i = 1, n do
        local row = frames[i]
        if not row then
            row = makeRow(t, i)
            frames[i] = row
        end
        local idx = t.offset + i
        local d = data[idx]
        if d ~= nil then
            fillRow(t, row, d, idx)
        else
            row.data = nil
            row:Hide()
        end
    end
    for i = n + 1, #frames do
        frames[i].data = nil
        frames[i]:Hide()
    end
    paintThumb(t, total)
    paintExtras(t, total)
end

local function paintSel(t)
    local frames = t.frames
    for i = 1, #frames do
        local row = frames[i]
        local on = row.data ~= nil and row.data == t.selRow
        row.sel:SetShown(on)
        row.mark:SetShown(on)
    end
end

-- nouvelle selection ; onSelect si l objet choisi change (jamais pendant
-- son propre appel : un onSelect qui rappelle SetData ne boucle pas)
setSel = function(t, d, i, full)
    local old, oldKey = t.selRow, t.selKey
    t.selRow, t.selIndex = d, i
    if d ~= nil then t.selKey = keyOf(t, d) else t.selKey = nil end
    if full then paint(t) else paintSel(t) end
    if d ~= old and not t.firing then
        t.firing = true
        call(t.def.onSelect, d, i, t.selKey ~= oldKey)
        t.firing = false
    end
end

local function ensureVisible(t, idx)
    local n = t.visible or 1
    if idx <= t.offset then
        t.offset = idx - 1
    elseif idx > t.offset + n then
        t.offset = idx - n
    end
end

local function layout(t)
    layoutCols(t)
    for i = 1, #t.cols do placeHead(t, i) end
    local frames = t.frames
    for i = 1, #frames do anchorCells(t, frames[i]) end
    t.bodyH = max(0, hei(t) - 2 * t.inset - HEAD_H - t.footH)
    t.visible = max(1, floor(t.bodyH / t.rowH))
    paint(t)
end

local function tSetData(t, list, top)
    t.src = type(list) == "table" and list or EMPTY
    sortRows(t)
    local rows, old, oldKey = t.rows, t.selRow, t.selKey
    local found, at
    if old ~= nil then
        for i = 1, #rows do
            local d = rows[i]
            if d == old or (oldKey ~= nil and keyOf(t, d) == oldKey) then
                found, at = d, i
                break
            end
        end
    end
    if found == nil and t.def.autoSelect ~= false and rows[1] ~= nil then found, at = rows[1], 1 end
    if top then t.offset = 0 end
    setSel(t, found, at, true)
end

local function tGetSelected(t)
    return t.selRow, t.selIndex
end

local function tSelect(t, key)
    local rows = t.rows
    for i = 1, #rows do
        local d = rows[i]
        if keyOf(t, d) == key then
            ensureVisible(t, i)
            setSel(t, d, i, true)
            return true
        end
    end
    return false
end

local function tSetSort(t, key, desc)
    if key ~= nil and not sortable(t, key) then return end
    t.sortCol, t.sortDesc = key, desc and true or false
    local st = t.def.store
    if type(st) == "table" then st.sortCol, st.sortDesc = t.sortCol, t.sortDesc end
    for i = 1, #t.cols do placeHead(t, i) end
    sortRows(t)
    t.selIndex = nil
    local rows, sel = t.rows, t.selRow
    if sel ~= nil then
        for i = 1, #rows do
            if rows[i] == sel then
                t.selIndex = i
                break
            end
        end
    end
    t.offset = 0
    if t.selIndex then ensureVisible(t, t.selIndex) end
    paint(t)
end

local function tGetSort(t) return t.sortCol, t.sortDesc end
local function tGetRows(t) return t.rows end

local function tScrollTo(t, idx)
    idx = num(idx)
    if not idx then return end
    ensureVisible(t, idx)
    paint(t)
end

local function wheel(t, delta)
    local n = t.visible or 1
    local maxOff = max(0, #t.rows - n)
    local step = (IsShiftKeyDown and IsShiftKeyDown()) and n or 1
    local off = max(0, min(maxOff, t.offset - (num(delta) or 0) * step))
    if off ~= t.offset then
        t.offset = off
        paint(t)
    end
end

-- clic sur un en-tete : tri sur la colonne, un second clic inverse
local function headClick(self)
    local t, col = self.owner, self.col
    if not col.sortKey then return end
    local desc
    if t.sortCol == col.key then
        desc = not t.sortDesc
    elseif col.firstDesc ~= nil then
        desc = col.firstDesc and true or false
    else
        desc = col.align == "RIGHT"
    end
    tSetSort(t, col.key, desc)
end

local function headEnter(self)
    local col = self.col
    if col.headTip and showTip(self, col.headTip) then return end
    local ok, cut = pcall(self.text.IsTruncated, self.text)
    if ok and cut == true then showTip(self, col.title) end
end

local function makeHead(t, i)
    local col = t.cols[i]
    local b = CreateFrame("Button", nil, t.head)
    b.owner, b.col = t, col
    b.text = newText(b, "GameFontNormalSmall", col.align)
    setColor(b.text, C.gold)
    b.text:SetText(tostr(col.title))
    if col.sortKey then
        b.chev = ns.UI.Chevron(b, CHEV, "DOWN")
        b.chev:Hide()
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.05)
    end
    b:SetScript("OnClick", headClick)
    b:SetScript("OnEnter", headEnter)
    b:SetScript("OnLeave", hideTip)
    t.heads[i] = b
end

local function initCols(t, def)
    local cols = t.cols
    for _, c in ipairs(type(def.cols) == "table" and def.cols or EMPTY) do
        if type(c) == "table" then cols[#cols + 1] = c end
    end
    for i = 1, #cols do
        local c = cols[i]
        local w = num(c.width)
        local flex = not (w and w > 0)
        t._flex[i] = flex
        t._w[i] = flex and 0 or w
        t._min[i] = max(0, num(c.min) or (flex and MIN_FLEX or 0))
        local wt = num(c.flex)
        t._wt[i] = (wt and wt > 0) and wt or 1
        t._x[i] = PADX
        if c.item and not t.itemCol then t.itemCol = i end
        if c.tip then t.hasTip = true end
    end
end

local function initSort(t)
    local st, s = t.def.store, t.def.sort
    if type(st) == "table" and sortable(t, st.sortCol) then
        t.sortCol, t.sortDesc = st.sortCol, st.sortDesc and true or false
    elseif type(s) == "table" and sortable(t, s.col) then
        t.sortCol, t.sortDesc = s.col, s.desc and true or false
    end
end

-- bande des titres, corps des lignes, filet, texte du vide, ligne d aide
local function buildTable(t)
    local ins = t.inset
    if ins > 0 then AH.Box(t) end
    local head = CreateFrame("Frame", nil, t)
    head:SetPoint("TOPLEFT", t, "TOPLEFT", ins, -ins)
    head:SetPoint("TOPRIGHT", t, "TOPRIGHT", -ins, -ins)
    head:SetHeight(HEAD_H)
    local hb = head:CreateTexture(nil, "BACKGROUND")
    hb:SetAllPoints()
    hb:SetColorTexture(0.09, 0.094, 0.114, 1)
    local hline = head:CreateTexture(nil, "BORDER")
    hline:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", 0, 0)
    hline:SetPoint("BOTTOMRIGHT", head, "BOTTOMRIGHT", 0, 0)
    hline:SetHeight(1)
    hline:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)
    noSnap(hline)
    t.head = head
    local body = CreateFrame("Frame", nil, t)
    body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, 0)
    body:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -ins, ins + t.footH)
    t.body = body
    t.track = body:CreateTexture(nil, "BACKGROUND")
    t.track:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
    t.track:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
    t.track:SetWidth(3)
    t.track:SetColorTexture(1, 1, 1, 0.05)
    t.thumb = body:CreateTexture(nil, "ARTWORK")
    t.thumb:SetWidth(3)
    t.thumb:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.7)
    t.emptyText = newText(body, "GameFontHighlightSmall", "CENTER")
    t.emptyText:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -12)
    t.emptyText:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -12, 12)
    t.emptyText:SetWordWrap(true)
    t.emptyText:SetJustifyV("MIDDLE")
    setColor(t.emptyText, GRAY)
    t.emptyText:Hide()
    if t.footH > 0 then
        local fl = t:CreateTexture(nil, "BORDER")
        fl:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", ins, ins + FOOT_H)
        fl:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -ins, ins + FOOT_H)
        fl:SetHeight(1)
        fl:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)
        noSnap(fl)
        t.foot = newText(t, "GameFontHighlightSmall", "LEFT")
        t.foot:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", ins + PADX, ins)
        t.foot:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -ins - PADX, ins)
        t.foot:SetHeight(FOOT_H)
        setColor(t.foot, GRAY)
    end
    for i = 1, #t.cols do makeHead(t, i) end
end

function AH.Table(parent, def)
    def = type(def) == "table" and def or EMPTY
    local t = CreateFrame("Frame", nil, parent)
    t.def, t.cols = def, {}
    local rh = num(def.rowH)
    t.rowH = (rh and rh >= 8) and rh or 20
    t.iconSize = max(8, t.rowH - 4)
    t.inset = def.bg == false and 0 or 1
    t.footH = def.foot ~= nil and FOOT_H or 0
    t.rows, t.src, t.frames, t.heads = {}, EMPTY, {}, {}
    t._o, t._k, t._x, t._w = {}, {}, {}, {}
    t._flex, t._min, t._wt, t._pin = {}, {}, {}, {}
    t.offset, t.visible, t.bodyH = 0, 1, 0
    t._cmp = function(a, b) return less(t, a, b) end
    initCols(t, def)
    initSort(t)
    buildTable(t)
    t.SetData, t.GetSelected, t.Select, t.Refresh = tSetData, tGetSelected, tSelect, paint
    t.SetSort, t.GetSort, t.GetRows = tSetSort, tGetSort, tGetRows
    t.ScrollTo, t.Layout = tScrollTo, layout
    t:EnableMouseWheel(true)
    t:SetScript("OnMouseWheel", wheel)
    t:SetScript("OnSizeChanged", layout)
    t:SetScript("OnShow", layout)
    pcall(t.SetClipsChildren, t, true)
    layout(t)
    return t
end

---------------------------------------------------------------------------
-- Bandeau de detail
---------------------------------------------------------------------------

local DPAD, DICON, BTN_H = 8, 24, 22

local function anchorTitle(d, hasIcon, hasSub)
    local x = hasIcon and (DPAD + DICON + 8) or DPAD
    local title = d.title
    title:ClearAllPoints()
    if hasSub then
        title:SetPoint("TOPLEFT", d, "TOPLEFT", x, -DPAD - 1)
        title:SetPoint("TOPRIGHT", d, "TOPRIGHT", -DPAD, -DPAD - 1)
    else
        local y = -(DPAD + DICON / 2)
        title:SetPoint("LEFT", d, "TOPLEFT", x, y)
        title:SetPoint("RIGHT", d, "TOPRIGHT", -DPAD, y)
    end
end

-- 1re ligne : sous le titre, jusqu a d.extra (les autres la suivent)
local function anchorLines(d)
    local first = d.lines[1]
    if not first then return end
    local right = d.extraW > 0 and -(d.extraW + 10) or 0
    first.l:ClearAllPoints()
    first.l:SetPoint("TOPLEFT", d.body, "TOPLEFT", 0, 0)
    first.l:SetPoint("TOPRIGHT", d.body, "TOPRIGHT", right, 0)
end

local function newLine(d, i)
    local l = newText(d.body, "GameFontHighlightSmall", "LEFT")
    local r = newText(d.body, "GameFontHighlightSmall", "RIGHT")
    pcall(l.SetMaxLines, l, 3)
    local ln = { l = l, r = r }
    d.lines[i] = ln
    if i == 1 then
        anchorLines(d)
    else
        local p = d.lines[i - 1].l
        l:SetPoint("TOPLEFT", p, "BOTTOMLEFT", 0, -3)
        l:SetPoint("TOPRIGHT", p, "BOTTOMRIGHT", 0, -3)
    end
    r:SetPoint("TOPLEFT", l, "TOPLEFT", 0, 0)
    r:SetPoint("TOPRIGHT", l, "TOPRIGHT", 0, 0)
    return ln
end

-- boutons en rangees calees a droite (la 1re en haut), en bas du bandeau ;
-- les lignes s arretent au-dessus
local function detailFlow(d)
    local avail = wid(d) - 2 * DPAD
    local btns, n, rw = d.btns, d.nBtn, d._rw
    local rowsN, x = 0, 0
    for i = 1, n do
        local w = btns[i].cuiW
        if rowsN == 0 or (avail > 0 and x > 0 and x + w > avail) then
            rowsN = rowsN + 1
            x = 0
        end
        btns[i].cuiRow = rowsN
        x = x + w + 6
        rw[rowsN] = x - 6
    end
    local cur, cx = 0, 0
    for i = 1, n do
        local b = btns[i]
        if b.cuiRow ~= cur then
            cur = b.cuiRow
            cx = max(0, avail - rw[cur])
        end
        b:ClearAllPoints()
        b:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", DPAD + cx, DPAD + (rowsN - cur) * (BTN_H + 4))
        cx = cx + b.cuiW + 6
    end
    d.btnRows = rowsN
    local block = rowsN > 0 and (rowsN * BTN_H + (rowsN - 1) * 4 + 6) or 0
    d.body:ClearAllPoints()
    d.body:SetPoint("TOPLEFT", d, "TOPLEFT", DPAD, -(DPAD + DICON + 6))
    d.body:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -DPAD, DPAD + block)
end

local function detailShow(d, on)
    d.isEmpty = not on
    d.top:SetShown(on)
    d.body:SetShown(on)
    d.bar:SetShown(on)
    d.extra:SetShown(on and d.extraW > 0)
    d.emptyText:SetShown(not on)
end

local function dSetItem(d, id, title, sub, icon)
    detailShow(d, true)
    local tex = icon
    if id ~= nil then tex = call(itemIcon, id) or icon end
    d.icon:SetShown(tex ~= nil)
    d.iconBox:SetShown(tex ~= nil)
    if tex ~= nil then d.icon:SetTexture(tex) end
    local hasSub = sub ~= nil and sub ~= ""
    anchorTitle(d, tex ~= nil, hasSub)
    if id ~= nil then
        d.title:SetText(call(itemName, id, title) or tostr(title))
        d.title:SetTextColor(1, 1, 1)
    else
        d.title:SetText(tostr(title))
        setColor(d.title, C.gold)
    end
    d.sub:SetText(hasSub and tostr(sub) or "")
end

local function dSetEmpty(d, text)
    detailShow(d, false)
    d.emptyText:SetText(tostr(text))
end

local function dSetLines(d, list)
    if type(list) ~= "table" then list = EMPTY end
    local n = #list
    for i = 1, n do
        local e = list[i]
        local ln = d.lines[i] or newLine(d, i)
        if type(e) == "table" then
            ln.l:SetWordWrap(false)
            ln.l:SetText(tostr(e[1]))
            setColor(ln.l, GRAY)
            ln.r:SetText(tostr(e[2]))
            ln.r:Show()
        else
            ln.l:SetWordWrap(true)
            ln.l:SetText(tostr(e))
            setColor(ln.l, C.text)
            ln.r:SetText("")
            ln.r:Hide()
        end
        ln.l:Show()
    end
    for i = n + 1, #d.lines do
        d.lines[i].l:Hide()
        d.lines[i].r:Hide()
    end
    d.nLines = n
end

local function detailBtnClick(self, button)
    local e = self.cuiDef
    if e then call(e.onClick, self, button) end
end

local function detailBtnEnter(self)
    local e = self.cuiDef
    if e and e.tip then showTip(self, e.tip) end
end

local function newDetailBtn(d)
    local b = ns.UI.Button(d.bar, "", 64, detailBtnClick)
    b:SetHeight(BTN_H)
    pcall(b.SetMotionScriptsWhileDisabled, b, true)
    b:HookScript("OnEnter", detailBtnEnter)
    b:HookScript("OnLeave", hideTip)
    d.btns[#d.btns + 1] = b
    return b
end

local function dSetButtons(d, list)
    if type(list) ~= "table" then list = EMPTY end
    local n = 0
    for i = 1, #list do
        local e = list[i]
        if type(e) == "table" then
            n = n + 1
            local b = d.btns[n] or newDetailBtn(d)
            b.cuiDef = e
            b:SetText(tostr(e.text))
            local sw = textWidth(b.cuiText) or 0
            b.cuiW = max(64, floor(sw + 20))
            b:SetWidth(b.cuiW)
            b:SetEnabled(not e.disabled)
            b:Show()
        end
    end
    for i = n + 1, #d.btns do
        d.btns[i].cuiDef = nil
        d.btns[i]:Hide()
    end
    d.nBtn = n
    detailFlow(d)
end

local function dSetExtraWidth(d, w)
    w = num(w) or 0
    d.extraW = w > 0 and w or 0
    d.extra:SetWidth(max(1, d.extraW))
    d.extra:SetShown(d.extraW > 0 and not d.isEmpty)
    anchorLines(d)
end

local function buildDetailTop(d)
    local top = CreateFrame("Frame", nil, d)
    top:SetAllPoints()
    d.top = top
    d.iconBox = top:CreateTexture(nil, "ARTWORK")
    d.iconBox:SetPoint("TOPLEFT", d, "TOPLEFT", DPAD, -DPAD)
    d.iconBox:SetSize(DICON, DICON)
    d.iconBox:SetColorTexture(0, 0, 0, 1)
    d.icon = top:CreateTexture(nil, "ARTWORK", nil, 1)
    d.icon:SetPoint("TOPLEFT", d.iconBox, "TOPLEFT", 1, -1)
    d.icon:SetPoint("BOTTOMRIGHT", d.iconBox, "BOTTOMRIGHT", -1, 1)
    d.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    d.title = newText(top, "GameFontNormal", "LEFT")
    d.sub = newText(top, "GameFontHighlightSmall", "LEFT")
    d.sub:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -2)
    d.sub:SetPoint("TOPRIGHT", d.title, "BOTTOMRIGHT", 0, -2)
    setColor(d.sub, GRAY)
    anchorTitle(d, true, true)
end

function AH.Detail(parent, height)
    local d = CreateFrame("Frame", nil, parent)
    local h = num(height)
    if h and h > 0 then d:SetHeight(h) end
    AH.Box(d)
    d.lines, d.btns, d._rw = {}, {}, {}
    d.nBtn, d.nLines, d.extraW, d.btnRows = 0, 0, 0, 0
    buildDetailTop(d)
    d.body = CreateFrame("Frame", nil, d)
    d.bar = CreateFrame("Frame", nil, d)
    d.bar:SetAllPoints()
    d.extra = CreateFrame("Frame", nil, d)
    d.extra:SetPoint("TOPRIGHT", d.body, "TOPRIGHT", 0, 0)
    d.extra:SetPoint("BOTTOMRIGHT", d.body, "BOTTOMRIGHT", 0, 0)
    d.extra:SetWidth(1)
    d.emptyText = newText(d, "GameFontHighlightSmall", "CENTER")
    d.emptyText:SetPoint("TOPLEFT", d, "TOPLEFT", DPAD, -DPAD)
    d.emptyText:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -DPAD, DPAD)
    d.emptyText:SetWordWrap(true)
    d.emptyText:SetJustifyV("MIDDLE")
    setColor(d.emptyText, GRAY)
    d.SetItem, d.SetLines, d.SetButtons, d.SetEmpty = dSetItem, dSetLines, dSetButtons, dSetEmpty
    d.SetExtraWidth = dSetExtraWidth
    d:SetScript("OnSizeChanged", detailFlow)
    detailFlow(d)
    dSetEmpty(d, "")
    return d
end

---------------------------------------------------------------------------
-- Histogramme
---------------------------------------------------------------------------

local function barVal(e)
    if type(e) == "table" then return num(e.v) end
    return num(e)
end

local function barWeight(e)
    local w = type(e) == "table" and num(e.w)
    return (w and w > 0) and w or 1
end

-- bas et haut de l echelle
local function barsScale(list, o)
    local vmin, vmax
    for i = 1, #list do
        local v = barVal(list[i])
        if v then
            if not vmin or v < vmin then vmin = v end
            if not vmax or v > vmax then vmax = v end
        end
    end
    local line = num(o.line)
    if line then
        if not vmin or line < vmin then vmin = line end
        if not vmax or line > vmax then vmax = line end
    end
    vmin, vmax = vmin or 0, vmax or 0
    local lo, hi
    if o.zero then
        lo = min(0, vmin)
        local m = num(o.min)
        if m and m < lo then lo = m end
        hi = num(o.max) or max(0, vmax)
    else
        lo = num(o.min) or 0
        hi = num(o.max) or vmax
    end
    if hi <= lo then hi = lo + 1 end
    return lo, hi
end

local function barEnter(self)
    local c = self.owner
    local e = c.vals[self.i]
    local tip = type(e) == "table" and e.tip or nil
    if type(tip) == "function" then tip = call(tip, e) end
    local lt = c.opts.lineTip
    if not ns.Tooltip or (tip == nil and lt == nil) then return end
    local tt = ns.Tooltip(self, "ANCHOR_TOP")
    if tip ~= nil then tt:AddLine(tostr(tip), 1, 1, 1, true) end
    if lt ~= nil then tt:AddLine(tostr(lt), C.gold[1], C.gold[2], C.gold[3], true) end
    tt:Show()
end

local function newBar(c, i)
    local bar = noSnap(c:CreateTexture(nil, "ARTWORK"))
    local hit = CreateFrame("Button", nil, c)
    hit.owner = c
    local hl = hit:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.06)
    hit:SetScript("OnEnter", barEnter)
    hit:SetScript("OnLeave", hideTip)
    c.bars[i], c.hits[i] = bar, hit
    return bar, hit
end

local function barColor(bar, e, zero, down)
    local col = type(e) == "table" and e.color
    if type(col) == "table" then
        bar:SetColorTexture(col[1] or 1, col[2] or 1, col[3] or 1, col[4] or 1)
    elseif zero then
        local tc = down and AH.TINT.down or AH.TINT.up
        bar:SetColorTexture(tc[1], tc[2], tc[3], 1)
    else
        -- neutre : l accent assombri
        local a = C.violet
        bar:SetColorTexture(a[1] * 0.5 + 0.05, a[2] * 0.5 + 0.05, a[3] * 0.5 + 0.05, 1)
    end
end

local function placeBar(c, i, e, x, bw)
    local bar, hit = c.bars[i], c.hits[i]
    if not bar then bar, hit = newBar(c, i) end
    local v, H, y0, zero = barVal(e), c._H, c._y0, c._zero
    local h, down = 0, false
    if v then
        if zero then
            down = v < 0
            h = min(math.abs(v) * c._k, down and y0 or (H - y0))
        else
            h = min(max(0, (v - c._lo) * c._k), H)
        end
        if h > 0 and h < 1 then h = 1 end
    end
    c._h[i] = down and -h or h
    barColor(bar, e, zero, down)
    bar:ClearAllPoints()
    if h < 0.5 or bw < 0.5 then
        bar:Hide()
    else
        bar:SetPoint(down and "TOPLEFT" or "BOTTOMLEFT", c, "BOTTOMLEFT", x, y0)
        bar:SetSize(bw, h)
        bar:Show()
    end
    hit.i = i
    hit:ClearAllPoints()
    hit:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", x, 0)
    hit:SetSize(max(1, bw), max(1, H))
    hit:EnableMouse(c.tips)
    hit:Show()
end

-- ligne pointillee (tirets de 4 px tous les 7 px)
local function placeLine(c)
    local line, dashes = num(c.opts.line), c.dashes
    local count, W = 0, min(c._W, 4000)
    c._lineY = nil
    if line and W > 0 then
        local y = c._zero and (c._y0 + line * c._k) or ((line - c._lo) * c._k)
        y = min(max(y, 0), c._H)
        c._lineY = y
        local col = type(c.opts.lineColor) == "table" and c.opts.lineColor or C.gold
        local x = 0
        while x < W do
            count = count + 1
            local dt = dashes[count]
            if not dt then
                dt = noSnap(c:CreateTexture(nil, "OVERLAY"))
                dashes[count] = dt
            end
            dt:ClearAllPoints()
            dt:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", x, y)
            dt:SetSize(min(4, W - x), 1)
            dt:SetColorTexture(col[1], col[2], col[3], 0.9)
            dt:Show()
            x = x + 7
        end
    end
    for i = count + 1, #dashes do dashes[i]:Hide() end
end

local function barsLayout(c)
    local list, o = c.vals, c.opts
    local n = #list
    c._W, c._H = wid(c), hei(c)
    local lo, hi = barsScale(list, o)
    c._lo, c._k, c._zero = lo, c._H / (hi - lo), o.zero and true or false
    c._y0 = c._zero and (0 - lo) * c._k or 0
    local gap, sumW = num(o.gap) or 2, 0
    for i = 1, n do sumW = sumW + barWeight(list[i]) end
    if n > 1 and gap * (n - 1) >= c._W then gap = 0 end
    local avail, x = c._W - gap * max(0, n - 1), 0
    for i = 1, n do
        local bw = sumW > 0 and max(0, avail) * barWeight(list[i]) / sumW or 0
        placeBar(c, i, list[i], x, bw)
        x = x + bw + gap
    end
    for i = n + 1, #c.bars do
        c.bars[i]:Hide()
        c.hits[i]:Hide()
        c._h[i] = nil
    end
    local z = c.zeroLine
    if c._zero and n > 0 then
        z:ClearAllPoints()
        z:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 0, c._y0)
        z:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, c._y0)
        z:Show()
    else
        z:Hide()
    end
    placeLine(c)
end

local function barsSet(c, list, opts)
    c.vals = type(list) == "table" and list or EMPTY
    c.opts = type(opts) == "table" and opts or EMPTY
    local tips = c.opts.lineTip ~= nil
    for i = 1, #c.vals do
        local e = c.vals[i]
        if type(e) == "table" and e.tip ~= nil then tips = true end
    end
    c.tips = tips
    barsLayout(c)
end

function AH.Bars(parent)
    local c = CreateFrame("Frame", nil, parent)
    c.bars, c.hits, c.dashes, c._h = {}, {}, {}, {}
    c.vals, c.opts, c.tips = EMPTY, EMPTY, false
    c.zeroLine = noSnap(c:CreateTexture(nil, "OVERLAY"))
    c.zeroLine:SetHeight(1)
    c.zeroLine:SetColorTexture(0.35, 0.35, 0.40, 1)
    c.zeroLine:Hide()
    c.SetValues, c.Layout = barsSet, barsLayout
    c:SetScript("OnSizeChanged", barsLayout)
    return c
end

---------------------------------------------------------------------------
-- Tuile de chiffre
---------------------------------------------------------------------------

local function tileSet(t, label, value, sub, color)
    t.label:SetText(tostr(label))
    t.value:SetText(tostr(value))
    if type(color) == "table" then
        t.value:SetTextColor(color[1] or 1, color[2] or 1, color[3] or 1)
    else
        t.value:SetTextColor(1, 1, 1)
    end
    t.sub:SetText(tostr(sub))
end

local function tileSetOnClick(t, fn)
    t.cuiClick = fn
    t.hl:SetShown(fn ~= nil)
    t:EnableMouse(fn ~= nil or t.cuiTip ~= nil)
end

local function tileSetTip(t, tip)
    t.cuiTip = tip
    t:EnableMouse(t.cuiClick ~= nil or tip ~= nil)
end

local function tileClick(self, button) call(self.cuiClick, self, button) end
local function tileEnter(self) if self.cuiTip ~= nil then showTip(self, self.cuiTip) end end

function AH.Tile(parent)
    local t = CreateFrame("Button", nil, parent)
    t:SetHeight(66)
    AH.Box(t)
    t:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    t.hl = t:CreateTexture(nil, "HIGHLIGHT")
    t.hl:SetPoint("TOPLEFT", t, "TOPLEFT", 1, -1)
    t.hl:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -1, 1)
    t.hl:SetColorTexture(1, 1, 1, 0.04)
    t.hl:Hide()
    t.label = newText(t, "GameFontHighlightSmall", "LEFT")
    t.label:SetPoint("TOPLEFT", t, "TOPLEFT", 10, -9)
    t.label:SetPoint("TOPRIGHT", t, "TOPRIGHT", -10, -9)
    setColor(t.label, GRAY)
    t.value = newText(t, "GameFontHighlightLarge", "LEFT")
    if ns.UI and ns.UI.HeadFont then ns.UI.HeadFont(t.value, 18) end
    t.value:SetPoint("TOPLEFT", t.label, "BOTTOMLEFT", 0, -4)
    t.value:SetPoint("TOPRIGHT", t.label, "BOTTOMRIGHT", 0, -4)
    t.sub = newText(t, "GameFontHighlightSmall", "LEFT")
    t.sub:SetPoint("TOPLEFT", t.value, "BOTTOMLEFT", 0, -4)
    t.sub:SetPoint("TOPRIGHT", t.value, "BOTTOMRIGHT", 0, -4)
    setColor(t.sub, GRAY)
    t:SetScript("OnClick", tileClick)
    t:SetScript("OnEnter", tileEnter)
    t:SetScript("OnLeave", hideTip)
    t:EnableMouse(false)
    t.Set, t.SetOnClick, t.SetTip = tileSet, tileSetOnClick, tileSetTip
    return t
end

---------------------------------------------------------------------------
-- Compteur − valeur +
---------------------------------------------------------------------------

local function decimalsOf(step)
    local dec, x = 0, step
    while dec < 4 and math.abs(x - floor(x + 0.5)) > 1e-9 do
        x = x * 10
        dec = dec + 1
    end
    return dec
end

local function stepGet(s)
    return num(call(s.get)) or s.min or 0
end

local function stepRaw(s, v)
    if s.dec > 0 then return string.format(s.dfmt, v) end
    return tostring(floor(v + 0.5))
end

local function stepText(s, v)
    local f = s.fmt
    if type(f) == "function" then
        local r = call(f, v)
        if r ~= nil then return tostr(r) end
    elseif type(f) == "string" then
        local ok, r = pcall(string.format, f, v)
        if ok then return r end
    end
    return stepRaw(s, v)
end

local function stepRefresh(s)
    local v = stepGet(s)
    local e = s.edit
    local ok, focus = pcall(e.HasFocus, e)
    if not (ok and focus == true) then
        local txt = stepText(s, v)
        s.shown = txt
        e:SetText(txt)
    end
    s.minus:SetEnabled(s.on and not (s.min and v <= s.min))
    s.plus:SetEnabled(s.on and not (s.max and v >= s.max))
end

local function stepApply(s, v)
    v = floor(v * 1e6 + 0.5) / 1e6
    if s.min and v < s.min then v = s.min end
    if s.max and v > s.max then v = s.max end
    if v ~= stepGet(s) then call(s.set, v) end
    stepRefresh(s)
end

-- valeur suivante (dir > 0) ou precedente de la grille ; Maj : 5 pas
local function stepBump(s, dir)
    if not s.on then return end
    local mult = (IsShiftKeyDown and IsShiftKeyDown()) and 5 or 1
    local base, st = s.min or 0, s.step
    local q = (stepGet(s) - base) / st
    local k
    if dir > 0 then
        k = floor(q + 1e-7) + mult
    else
        k = math.ceil(q - 1e-7) - mult
    end
    stepApply(s, base + k * st)
end

-- texte saisi : ramene a la grille et aux bornes ; illisible : inchange
local function stepCommit(s)
    local txt = s.edit:GetText() or ""
    if txt == s.shown then
        stepRefresh(s)
        return
    end
    local n = tonumber(txt:gsub(",", "."):match("%-?%d+%.?%d*") or "")
    if not n then
        stepRefresh(s)
        return
    end
    local base = s.min or 0
    stepApply(s, base + floor((n - base) / s.step + 0.5) * s.step)
end

local function stepMinusClick(self) stepBump(self.stepper, -1) end
local function stepPlusClick(self) stepBump(self.stepper, 1) end

local function stepWheel(self, delta)
    delta = num(delta) or 0
    if delta ~= 0 then stepBump(self.stepper, delta > 0 and 1 or -1) end
end

local function stepEnterPressed(self)
    self:ClearFocus()
    stepCommit(self.stepper)
end

local function stepEscape(self)
    self.stepper.cancel = true
    self:ClearFocus()
    stepRefresh(self.stepper)
end

local function stepFocusGained(self)
    local s = self.stepper
    s.cancel = false
    local raw = stepRaw(s, stepGet(s))
    s.shown = raw
    self:SetText(raw)
    self:HighlightText()
end

local function stepFocusLost(self)
    local s = self.stepper
    if s.cancel then
        s.cancel = false
        stepRefresh(s)
    else
        stepCommit(s)
    end
end

local function stepSetEnabled(s, on)
    s.on = on and true or false
    pcall(s.edit.SetEnabled, s.edit, s.on)
    s:SetAlpha(s.on and 1 or 0.5)
    stepRefresh(s)
end

local function buildStepper(s, w)
    local minus = ns.UI.Button(s, "−", 20, stepMinusClick)
    minus:SetSize(20, 20)
    minus:SetPoint("LEFT", s, "LEFT", 0, 0)
    local plus = ns.UI.Button(s, "+", 20, stepPlusClick)
    plus:SetSize(20, 20)
    plus:SetPoint("RIGHT", s, "RIGHT", 0, 0)
    local edit = ns.UI.EditBox(s, max(16, w - 44), 20)
    edit:ClearAllPoints()
    edit:SetPoint("TOPLEFT", minus, "TOPRIGHT", 2, 0)
    edit:SetPoint("BOTTOMRIGHT", plus, "BOTTOMLEFT", -2, 0)
    edit:SetJustifyH("CENTER")
    edit:SetTextInsets(2, 2, 0, 0)
    edit:SetMaxLetters(24)
    edit:EnableMouseWheel(true)
    minus.stepper, plus.stepper, edit.stepper = s, s, s
    edit:SetScript("OnEnterPressed", stepEnterPressed)
    edit:SetScript("OnEscapePressed", stepEscape)
    edit:SetScript("OnMouseWheel", stepWheel)
    edit:HookScript("OnEditFocusGained", stepFocusGained)
    edit:HookScript("OnEditFocusLost", stepFocusLost)
    s.minus, s.plus, s.edit = minus, plus, edit
end

function AH.Stepper(parent, width, get, set, lo, hi, step, fmt)
    local s = CreateFrame("Frame", nil, parent)
    local w = num(width)
    w = (w and w > 0) and max(w, 50) or 90
    s:SetSize(w, 20)
    s.get, s.set, s.fmt = get, set, fmt
    s.min, s.max = num(lo), num(hi)
    if s.min and s.max and s.max < s.min then s.max = s.min end
    local st = num(step)
    s.step = (st and st > 0) and st or 1
    s.dec = decimalsOf(s.step)
    s.dfmt = "%." .. s.dec .. "f"
    s.on = true
    buildStepper(s, w)
    s.Refresh, s.SetEnabled, s.GetValue = stepRefresh, stepSetEnabled, stepGet
    stepRefresh(s)
    return s
end

---------------------------------------------------------------------------
-- Champ de saisie avec texte indicatif
---------------------------------------------------------------------------

local function fieldSync(e)
    local empty = (e:GetText() or "") == ""
    local ok, focus = pcall(e.HasFocus, e)
    e.hint:SetShown(empty and not (ok and focus == true))
    if e.cuiClear then e.cuiClear:SetShown(not empty) end
end

local function fieldChanged(self, user)
    fieldSync(self)
    call(self.cuiOnChange, self:GetText() or "", user and true or false)
end

local function fieldEnter(self)
    local txt = self:GetText() or ""
    self:ClearFocus()
    call(self.cuiOnEnter, txt)
end

local function fieldSetValue(e, text)
    e:SetText(tostr(text))
    fieldSync(e)
end

local function fieldGetValue(e) return e:GetText() or "" end

local function fieldSetHint(e, text) e.hint:SetText(tostr(text)) end

function AH.Field(parent, width, hint, onChange, onEnter)
    local w = num(width)
    local e = ns.UI.EditBox(parent, (w and w > 0) and w or 120, 20)
    e:SetMaxLetters(80)
    local h = e:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h:SetPoint("LEFT", e, "LEFT", 6, 0)
    h:SetPoint("RIGHT", e, "RIGHT", -6, 0)
    h:SetJustifyH("LEFT")
    h:SetWordWrap(false)
    h:SetText(tostr(hint))
    e.hint = h
    e.cuiOnChange, e.cuiOnEnter = onChange, onEnter
    e:SetScript("OnTextChanged", fieldChanged)
    e:SetScript("OnEnterPressed", fieldEnter)
    e:HookScript("OnEditFocusGained", fieldSync)
    e:HookScript("OnEditFocusLost", fieldSync)
    e.SetValue, e.GetValue, e.SetHint = fieldSetValue, fieldGetValue, fieldSetHint
    fieldSync(e)
    return e
end

-- champ de filtre : AH.Field avec la loupe d or et la croix de
-- ns.UI.SearchBox (meme aspect sur toutes les pages) ; la croix et Echap
-- effacent : onChange("", vrai), comme la croix de ns.UI.SearchBox
local function searchWipe(self)
    local e = self.cuiField or self
    e:SetText("")
    e:ClearFocus()
    fieldSync(e)
    call(e.cuiOnChange, "", true)
end

function AH.SearchField(parent, width, hint, onChange, onEnter)
    local w = num(width)
    local e = AH.Field(parent, (w and w > 0) and w or AH.FILTER_W, hint, onChange, onEnter)
    e:SetTextInsets(20, 18, 0, 0)
    local glass = e:CreateTexture(nil, "OVERLAY")
    glass:SetSize(12, 12)
    glass:SetPoint("LEFT", e, "LEFT", 5, 0)
    glass:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    glass:SetVertexColor(C.gold[1], C.gold[2], C.gold[3])
    e.hint:ClearAllPoints()
    e.hint:SetPoint("LEFT", e, "LEFT", 20, 0)
    e.hint:SetPoint("RIGHT", e, "RIGHT", -18, 0)
    local x = CreateFrame("Button", nil, e)
    x:SetSize(14, 14)
    x:SetPoint("RIGHT", e, "RIGHT", -3, 0)
    local fs = x:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER", x, "CENTER", 0, 0)
    fs:SetText("×")
    x.cuiField = e
    x:SetScript("OnClick", searchWipe)
    e:SetScript("OnEscapePressed", searchWipe)
    e.cuiClear = x
    fieldSync(e)
    return e
end

---------------------------------------------------------------------------
-- Lien, libelle, intertitre
---------------------------------------------------------------------------

local LINK_HOVER = { 1, 0.89, 0.54 }

local function linkPaint(self)
    local fs = self.cuiText
    local ok, en = pcall(self.IsEnabled, self)
    if ok and en == false then
        fs:SetTextColor(0.5, 0.5, 0.5)
    elseif self.cuiOver then
        setColor(fs, LINK_HOVER)
    else
        setColor(fs, C.gold)
    end
end

local function linkEnter(self)
    self.cuiOver = true
    linkPaint(self)
    if self.cuiTip ~= nil then showTip(self, self.cuiTip) end
end

local function linkLeave(self)
    self.cuiOver = false
    linkPaint(self)
    hideTip()
end

local function linkClick(self, button) call(self.cuiClick, self, button) end

local function linkSetLabel(b, text)
    b.cuiText:SetText(tostr(text))
    b:SetWidth(max(8, (textWidth(b.cuiText) or 0) + 2))
end

local function linkSetTip(b, tip) b.cuiTip = tip end

function AH.LinkButton(parent, text, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(16)
    local fs = newText(b, "GameFontNormalSmall", "LEFT")
    fs:SetPoint("LEFT", b, "LEFT", 0, 0)
    fs:SetPoint("RIGHT", b, "RIGHT", 0, 0)
    b.cuiText, b.cuiClick = fs, onClick
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick", linkClick)
    b:SetScript("OnEnter", linkEnter)
    b:SetScript("OnLeave", linkLeave)
    b:SetScript("OnEnable", linkPaint)
    b:SetScript("OnDisable", linkPaint)
    pcall(b.SetMotionScriptsWhileDisabled, b, true)
    b.SetLabel, b.SetTip = linkSetLabel, linkSetTip
    linkSetLabel(b, text)
    linkPaint(b)
    return b
end

function AH.Label(parent, text, font)
    local fs = newText(parent, font or "GameFontHighlightSmall", "LEFT")
    setColor(fs, GRAY)
    fs:SetText(tostr(text))
    return fs
end

local function secSetText(s, text) s.text:SetText(tostr(text)) end

local function secSetRight(s, text, color)
    s.right:SetText(tostr(text))
    setColor(s.right, type(color) == "table" and color or GRAY)
end

function AH.Section(parent, text)
    local s = CreateFrame("Frame", nil, parent)
    s:SetHeight(18)
    s.text = newText(s, "GameFontNormal", "LEFT")
    s.text:SetPoint("TOPLEFT", s, "TOPLEFT", 0, 0)
    s.text:SetPoint("TOPRIGHT", s, "TOPRIGHT", 0, 0)
    setColor(s.text, C.gold)
    s.right = newText(s, "GameFontHighlightSmall", "RIGHT")
    s.right:SetPoint("TOPLEFT", s, "TOPLEFT", 0, -1)
    s.right:SetPoint("TOPRIGHT", s, "TOPRIGHT", 0, -1)
    setColor(s.right, GRAY)
    -- filet : l or attenue (#3d3420 sur le fond des panneaux)
    local line = s:CreateTexture(nil, "ARTWORK")
    line:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", 0, 0)
    line:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", 0, 0)
    line:SetHeight(1)
    line:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.22)
    noSnap(line)
    s.line = line
    s.SetText, s.SetRight = secSetText, secSetRight
    secSetText(s, text)
    return s
end
