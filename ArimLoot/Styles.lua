local _, A = ...
-- Skins and the small widget kit shared by the lot window and the settings.
-- No glyph is ever drawn as text: custom font packs remap symbols such as
-- U+00D7 to Cyrillic letters, so every icon comes from a texture atlas.
local MEDIA = "Interface\\AddOns\\ArimLoot\\Media\\"
local WHITE = "Interface\\Buttons\\WHITE8X8"
A.media, A.white = MEDIA, WHITE

local function fontFile(object)
    local file = object and object.GetFont and object:GetFont()
    return file or "Fonts\\FRIZQT__.TTF"
end
local FRIZ = fontFile(GameFontNormal)
local NUM = fontFile(NumberFontNormal)
local QUEST = fontFile(QuestTitleFont)

local colors = {}
function A.rgb(hex)
    local c = colors[hex]
    if not c then
        c = {tonumber(hex:sub(1,2),16)/255, tonumber(hex:sub(3,4),16)/255, tonumber(hex:sub(5,6),16)/255}
        colors[hex] = c
    end
    return c[1], c[2], c[3]
end

local function backdrop(bg, edge, edgeSize, inset, tileSize)
    return {bgFile=bg, edgeFile=edge, edgeSize=edgeSize, tile=tileSize and true or false, tileSize=tileSize or 0,
        insets={left=inset, right=inset, top=inset, bottom=inset}}
end

-- The background of the game's own frames is not flat black: it is a dark stone, barely seen.
-- The classic skin wears a grey copy of it, Media\stone.tga (baked by tools/stone.py): the game's
-- own file is brown and lifts the window from black, and a darker tint would flatten its pattern.
-- The game's file is only the fallback, for a client that has not seen the new file yet (a new
-- file needs a restart of the game, /reload does not find it): tinted dark and pulled to grey.
-- A client with neither keeps the plain black background.
local STONE, ROCK = MEDIA .. "stone", "Interface\\FrameGeneral\\UI-Background-Rock"
local probe = UIParent:CreateTexture()
local bgFile, bgTile, bgColor = WHITE, nil, "000000"
if probe:SetTexture(STONE) then bgFile, bgTile, bgColor = STONE, 128, "ffffff"
elseif probe:SetTexture(ROCK) then bgFile, bgTile, bgColor = ROCK, 256, "4f5761" end
probe:SetTexture(nil); probe:Hide()
A.stoneBackground = bgFile ~= WHITE and bgFile

-- c: ink (text), dim (labels), accent, gold (own name, leader), good, warn, ep/roll (bar tints),
--    btn/btnOff (button captions), icon (header glyphs), row (list plate), edit (input plate)
-- Shipped with the addon (SIL Open Font License, see Media\PTSansNarrow-OFL.txt): the ElvUI typeface.
local NARROW = MEDIA .. "PTSansNarrow-Bold.ttf"
A.styles = {
    {key="blizzard", name="Классика Blizzard", note="Родные рамки и кнопки игры", native=true,
        frame=backdrop(bgFile, "Interface\\Tooltips\\UI-Tooltip-Border", 16, 4, bgTile), inset=6,
        bgColor=bgColor, edgeColor="d8b45a", opacity=85, bar="Interface\\TargetingFrame\\UI-StatusBar",
        fonts={title={FRIZ,13}, text={FRIZ,11}, small={FRIZ,10}, num={NUM,12}, big={NUM,15}, btn={FRIZ,11}},
        c={ink="ffffff", dim="b8ab8a", accent="ffd100", gold="ffd100", good="40e040", warn="ff4a3a", ep="c9a227", roll="4a78c8",
            btn="ffd100", btnOff="7f7f7f", icon="e6c35c", row="ffffff", edit="000000", line="c9a646"},
        a={row=.05, bar=.62, sel=.22, line=.6, shadow=1},
        m={width=320, pad=14, icon=32, head=48, row=18, button=23, gap=8, top=8}},
    {key="strict", name="Строгий", note="Под ElvUI: плоские панели, тонкие рамки", flat=true, elv=true,
        frame=backdrop(WHITE, WHITE, 1, 0), inset=1, bgColor="0f0f0f", edgeColor="000000", opacity=85,
        bar=MEDIA.."strict_bar", btn=MEDIA.."strict_btn",
        fonts={title={NARROW,15}, text={NARROW,13}, small={NARROW,12}, num={NARROW,13}, big={NARROW,16}, btn={NARROW,13}},
        c={ink="ffffff", dim="9a9a9a", accent="ffd100", gold="ffd100", good="5fd35f", warn="ff5a46", ep="1785d1", roll="6e6e6e",
            btn="ffd100", btnOff="6b6b6b", icon="d0d0d0", row="ffffff", edit="141414", line="2c2c2c"},
        a={row=.04, bar=.75, sel=.22, line=1, shadow=1},
        m={width=300, pad=10, icon=28, head=40, row=17, button=21, gap=6, top=7}},
}
A.themeByKey = {}
for _, t in ipairs(A.styles) do A.themeByKey[t.key] = t end

---------------------------------------------------------------- fonts
-- One set of Font objects is retuned on a theme change; every string follows.
local fonts = {}
for _, key in ipairs({"title", "text", "small", "num", "big", "btn"}) do
    fonts[key] = CreateFont("ArimLootFont_" .. key)
end
A.fonts = fonts
local function tuneFonts(t)
    for key, f in pairs(fonts) do
        local spec = t.fonts[key]
        if not f:SetFont(spec[1], spec[2], spec[3] or "") or not f:GetFont() then f:SetFont(FRIZ, spec[2], "") end
        f:SetTextColor(A.rgb(t.c.ink))
        f:SetShadowColor(0, 0, 0, t.a.shadow)
        f:SetShadowOffset(1, -1)
    end
    fonts.btn:SetTextColor(A.rgb(t.c.btn))
    fonts.btn:SetShadowColor(0, 0, 0, t.native and 1 or .85)
end

---------------------------------------------------------------- skin registry
local skinned = {}
local function register(widget, paint)
    widget.paint = paint
    skinned[#skinned+1] = widget
    if A.theme then paint(widget, A.theme) end
    return widget
end
function A.setTheme(key)
    local t = A.themeByKey[key] or A.styles[1]
    A.theme = t
    tuneFonts(t)
    for _, w in ipairs(skinned) do w:paint(t) end
    if A.repaintMarks then A.repaintMarks() end
    return t
end

local ui = {}
A.ui = ui

function ui.show(region, on) if on then region:Show() else region:Hide() end end
-- A click on a button does not take the keyboard away from a field in this client, and a field
-- applies what was typed only when it loses the keyboard. So every button, tile and checkbox
-- first makes the field with the keyboard apply its text: otherwise it would act on the number
-- the field held before, while the field shows the new one.
--
-- A field may refuse what was typed (0 where a sum is expected) and show its old number again.
-- ui.settle() then returns false, and a button does not act: its click was made looking at the
-- number the field has just thrown away. ui.refusals counts such refusals; an «are you sure»
-- remembers the count and does not survive one.
local focused, refused
ui.refusals = 0
function ui.settle()
    local e = focused
    if not e then return true end
    focused, refused = nil, nil
    e:ClearFocus()
    if e.focus then                      -- the client has not told the field yet: do it for it
        local lost = e:GetScript("OnEditFocusLost")
        if lost then lost(e) end
    end
    if refused == e then refused = nil; return false end
    return true
end
local function gained(e) focused = e end
local function lost(e) if focused == e then focused = nil end end

function ui.place(region, parent, x, y)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
end

function ui.text(parent, font, layer)
    local t = parent:CreateFontString(nil, layer or "OVERLAY")
    t:SetFontObject(fonts[font or "text"])
    t:SetJustifyH("LEFT")
    return t
end

-- One-line label: fixed box, no wrapping, the client appends dots when it overflows.
function ui.line(parent, font, width, layer)
    local t = ui.text(parent, font, layer)
    t:SetWidth(width or 100)
    t:SetHeight((A.styles[1].fonts[font or "text"][2] or 11) + 4)
    if t.SetWordWrap then t:SetWordWrap(false) end
    return t
end

function ui.solid(parent, layer)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND")
    t:SetTexture(WHITE)
    return t
end

function ui.tint(texture, hex, alpha)
    local r, g, b = A.rgb(hex)
    texture:SetVertexColor(r, g, b, alpha or 1)
end

function ui.tip(widget, title, body)
    widget.tipTitle, widget.tipBody = title, body
    if widget.tipBound then return end
    widget.tipBound = true
    widget:HookScript("OnEnter", function(self)
        if not self.tipTitle then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tipTitle)
        if self.tipBody then GameTooltip:AddLine(self.tipBody, .82, .86, .89, true) end
        GameTooltip:Show()
    end)
    widget:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------- icons
local iconIndex = {close=0, fold=1, unfold=2, gear=3, lock=4, unlock=5, crown=6, dice=7,
    coin=8, check=9, left=10, right=11, sand=12, warn=13, dot=14, flag=15, sync=16, search=17, caret=18, play=19, speaker=20,
    star=21, staroff=22, plus=23}
function ui.setIcon(texture, name)
    local i = iconIndex[name] or 14
    local col, row = i % 8, math.floor(i / 8)
    texture:SetTexture(MEDIA .. "icons")
    texture:SetTexCoord(col / 8, (col + 1) / 8, row / 4, (row + 1) / 4)
end
function ui.icon(parent, name, size, layer)
    local t = parent:CreateTexture(nil, layer or "OVERLAY")
    t:SetWidth(size); t:SetHeight(size)
    ui.setIcon(t, name)
    return t
end

---------------------------------------------------------------- the mark of EP
-- A full-colour sign that stands for EP wherever there is room for a picture: the journal, the
-- toasts, the header, the list of the guild. The player picks it on «Окно и вид»: the addon's
-- own coins (cells of the emblem atlas) or one of the game's icons. The one-colour glyph
-- "coin" of the atlas stays for schemes, where every sign is one colour.
local GAME = "Interface\\Icons\\"
A.epMarks = {
    {key="gold", name="Монета EP", cell=2},
    {key="ice", name="Ледяная монета", cell=3},
    {key="epic", name="Эпическая монета", cell=4},
    {key="jade", name="Нефритовая монета", cell=5},
    {key="coin", name="Золотой", icon="INV_Misc_Coin_17"},
    {key="pile", name="Горсть золота", icon="INV_Misc_Coin_02"},
    {key="frost", name="Эмблема льда", icon="INV_Misc_FrostEmblem_01"},
    {key="triumph", name="Эмблема триумфа", icon="Spell_Holy_SummonChampion"},
    {key="conquest", name="Эмблема завоевания", icon="Spell_Holy_ChampionsGrace"},
    {key="seal", name="Печать чемпиона", icon="Ability_Paladin_ArtofWar"},
    {key="crown", name="Корона", icon="Achievement_PVP_A_15"},
    {key="sun", name="Солнце", icon="INV_Jewelry_Talisman_08"},
    {key="ruby", name="Рубин", icon="INV_Jewelcrafting_DragonsEye05"},
    {key="sapphire", name="Сапфир", icon="INV_Misc_Gem_Sapphire_02"},
    {key="topaz", name="Топаз", icon="INV_Misc_Gem_Topaz_02"},
    {key="ribbon", name="Наградная лента", icon="INV_Misc_Ribbon_01"},
}
A.epMarkByKey = {}
for _, m in ipairs(A.epMarks) do A.epMarkByKey[m.key] = m end
function A.epMark()
    return A.epMarkByKey[A.opt().epMark] or A.epMarks[1]
end
-- mark: one of A.epMarks; without it, the one the player has picked
function ui.setMark(texture, mark)
    mark = mark or A.epMark()
    if mark.cell then
        local col, row = mark.cell % 4, math.floor(mark.cell / 4)
        texture:SetTexture(MEDIA .. "emblems")
        texture:SetTexCoord((col + .05) / 4, (col + .95) / 4, (row + .05) / 2, (row + .95) / 2)
    else
        texture:SetTexture(GAME .. mark.icon)
        texture:SetTexCoord(.07, .93, .07, .93)
    end
    texture:SetVertexColor(1, 1, 1, 1)
end
-- A mark that stays on screen: it follows the player's pick by itself.
local marks = {}
function ui.mark(parent, size, layer)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetWidth(size); t:SetHeight(size)
    ui.setMark(t)
    marks[#marks + 1] = t
    return t
end
function A.repaintMarks()
    for _, t in ipairs(marks) do ui.setMark(t) end
end
function A.setEPMark(key)
    if not A.epMarkByKey[key] then return end
    A.setOpt("epMark", key)                 -- redraws the windows; the theme repaints the marks
    A.repaintMarks()
end

-- Small square button that shows one atlas glyph (window header, steppers).
function ui.iconButton(parent, name, size, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(size); b:SetHeight(size)
    b.glyph = ui.icon(b, name, size - 2, "ARTWORK")
    b.glyph:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.on = true
    local function refresh(self)
        local t = A.theme
        if not t then return end
        if not self.on then ui.tint(self.glyph, t.c.btnOff, .6)
        elseif self.over then ui.tint(self.glyph, t.c.accent, 1)
        else ui.tint(self.glyph, self.hex or t.c.icon, 1) end
    end
    b.refresh = refresh
    b:SetScript("OnEnter", function(self) self.over = true; refresh(self) end)
    b:SetScript("OnLeave", function(self) self.over = nil; refresh(self) end)
    b:SetScript("OnMouseDown", function(self) if self.on then self.glyph:SetPoint("CENTER", self, "CENTER", 1, -1) end end)
    b:SetScript("OnMouseUp", function(self) self.glyph:SetPoint("CENTER", self, "CENTER", 0, 0) end)
    b:SetScript("OnClick", function(self, ...)
        ui.settle()
        if not self.on then return end
        PlaySound("igMainMenuOptionCheckBoxOn")
        onClick(self, ...)
    end)
    function b:SetIcon(n) ui.setIcon(self.glyph, n) end
    function b:SetOn(v) self.on = v and true or false; refresh(self) end
    return register(b, refresh)
end

---------------------------------------------------------------- buttons
local nativeFiles = {"Interface\\Buttons\\UI-Panel-Button-Up", "Interface\\Buttons\\UI-Panel-Button-Up",
    "Interface\\Buttons\\UI-Panel-Button-Down", "Interface\\Buttons\\UI-Panel-Button-Disabled"}
local function paintButton(b)
    local t = A.theme
    if not t then return end
    local state = (not b.on and 3) or (b.down and 2) or (b.over and 1) or 0
    local h = b:GetHeight()
    if t.native then
        -- UIPanelButton art: the plate occupies 80x22 of a 128x32 file
        local file = nativeFiles[state + 1]
        local cap = 12 / 128
        b.left:SetTexture(file); b.mid:SetTexture(file); b.right:SetTexture(file)
        b.left:SetTexCoord(0, cap, 0, .6875)
        b.mid:SetTexCoord(cap, .625 - cap, 0, .6875)
        b.right:SetTexCoord(.625 - cap, .625, 0, .6875)
        local capW = math.min(h * 12 / 22, b:GetWidth() / 2)      -- square buttons: the caps meet in the middle
        b.left:SetWidth(capW); b.right:SetWidth(capW)
        -- The game's button has one look, so a choice is told apart by light:
        -- the picked one glows, the others step back.
        local chosen = b.choice and b.primary and b.on
        local v = (b.choice and not b.primary and b.on) and .55 or 1
        b.left:SetVertexColor(v, v, v); b.mid:SetVertexColor(v, v, v); b.right:SetVertexColor(v, v, v)
        ui.show(b.glow, state == 1 or chosen or (b.lit and b.on))
    else
        b.left:SetVertexColor(1, 1, 1); b.mid:SetVertexColor(1, 1, 1); b.right:SetVertexColor(1, 1, 1)
        local row = (b.primary and 4 or 0) + state
        local v0, v1 = (row + .02) / 8, (row + .98) / 8
        local cap = 12 / 128
        b.left:SetTexture(t.btn); b.mid:SetTexture(t.btn); b.right:SetTexture(t.btn)
        b.left:SetTexCoord(0, cap, v0, v1)
        b.mid:SetTexCoord(cap, 1 - cap, v0, v1)
        b.right:SetTexCoord(1 - cap, 1, v0, v1)
        local capW = math.min(h * 12 / 32, b:GetWidth() / 2)
        b.left:SetWidth(capW); b.right:SetWidth(capW)
        b.glow:Hide()
    end
    local hex = b.on and (b.hex or t.c.btn) or t.c.btnOff
    if t.native and b.on and (state == 1 or (b.choice and b.primary)) then hex = "ffffff" end
    if t.native and b.on and b.choice and not b.primary and state ~= 1 then hex = t.c.dim end
    b.label:SetTextColor(A.rgb(hex))
    if not b.labelFixed then b.label:SetPoint("CENTER", b, "CENTER", b.iconPad or 0, state == 2 and -1 or 0) end
    if b.glyph then
        ui.tint(b.glyph, hex, b.on and 1 or .6)
        -- a button with no caption: the glyph itself is centred
        if b.glyphOnly then b.glyph:SetPoint("CENTER", b, "CENTER", 0, state == 2 and -1 or 0) end
    end
end

function ui.button(parent, caption, onClick, primary)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(100); b:SetHeight(24)
    b.on, b.primary = true, primary
    b.left = b:CreateTexture(nil, "BACKGROUND")
    b.right = b:CreateTexture(nil, "BACKGROUND")
    b.mid = b:CreateTexture(nil, "BACKGROUND")
    b.left:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0); b.left:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    b.right:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, 0); b.right:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    b.mid:SetPoint("TOPLEFT", b.left, "TOPRIGHT", 0, 0); b.mid:SetPoint("BOTTOMRIGHT", b.right, "BOTTOMLEFT", 0, 0)
    b.glow = b:CreateTexture(nil, "BORDER")
    b.glow:SetTexture("Interface\\Buttons\\UI-Panel-Button-Highlight")
    b.glow:SetTexCoord(0, .625, 0, .6875)
    b.glow:SetAllPoints(b); b.glow:SetBlendMode("ADD"); b.glow:Hide()
    b.label = ui.text(b, "btn")
    b.label:SetJustifyH("CENTER")
    b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.label:SetText(caption or "")
    b:SetScript("OnEnter", function(self) self.over = true; paintButton(self) end)
    b:SetScript("OnLeave", function(self) self.over = nil; self.down = nil; paintButton(self) end)
    b:SetScript("OnMouseDown", function(self) if self.on then self.down = true; paintButton(self) end end)
    b:SetScript("OnMouseUp", function(self) self.down = nil; paintButton(self) end)
    b:SetScript("OnClick", function(self, ...)
        local settled = ui.settle()
        if not self.on then return end
        if not settled then
            A.print("Нажатие не выполнено: число в поле не подошло и возвращено прежнее. Проверьте его и нажмите ещё раз.")
            return
        end
        PlaySound("igMainMenuOptionCheckBoxOn")
        if onClick then onClick(self, ...) end
    end)
    function b:SetLabel(s) self.label:SetText(s) end
    function b:SetOn(v) v = v and true or false; if self.on ~= v then self.on = v; paintButton(self) end end
    function b:SetPrimary(v) v = v and true or false; if self.primary ~= v then self.primary = v; paintButton(self) end end
    -- part of a pick-one group (tabs, presets): SetPrimary then marks the picked one
    function b:SetChoice() self.choice = true; paintButton(self) end
    function b:SetLit(v) v = v and true or false; if self.lit ~= v then self.lit = v; paintButton(self) end end
    function b:SetTone(hex) if self.hex ~= hex then self.hex = hex; paintButton(self) end end
    -- optional atlas glyph left of the caption
    function b:SetGlyph(name, size)
        if not name then if self.glyph then self.glyph:Hide() end; self.iconPad = 0; return paintButton(self) end
        if not self.glyph then self.glyph = ui.icon(self, name, size or 12, "OVERLAY") end
        ui.setIcon(self.glyph, name)
        self.glyph:SetWidth(size or 12); self.glyph:SetHeight(size or 12)
        self.glyph:ClearAllPoints()
        self.glyphOnly = (self.label:GetText() or "") == ""
        if self.glyphOnly then
            self.glyph:SetPoint("CENTER", self, "CENTER", 0, 0)
            self.iconPad = 0
        else
            self.glyph:SetPoint("RIGHT", self.label, "LEFT", -3, 0)
            self.iconPad = ((size or 12) + 3) / 2
        end
        self.glyph:Show()
        paintButton(self)
    end
    b.repaint = paintButton
    return register(b, paintButton)
end

---------------------------------------------------------------- panels
local function paintPanel(f, t)
    f:SetBackdrop(t.frame)
    local opacity = f.opacity or 1
    if t.bgColor then
        local r, g, b = A.rgb(t.bgColor)
        f:SetBackdropColor(r, g, b, opacity)
    else
        f:SetBackdropColor(1, 1, 1, opacity)
    end
    if t.edgeColor then f:SetBackdropBorderColor(A.rgb(t.edgeColor)) else f:SetBackdropBorderColor(1, 1, 1, 1) end
    -- header band sits inside the border
    local band, rule, innerLine = f.band, f.rule, f.innerLine
    if band then
        local inset, h = t.inset, (f.bandHeight or t.m.head) - t.inset
        band:ClearAllPoints()
        band:SetPoint("TOPLEFT", f, "TOPLEFT", inset, -inset)
        band:SetPoint("TOPRIGHT", f, "TOPRIGHT", -inset, -inset)
        band:SetHeight(h)
        rule:ClearAllPoints()
        rule:SetPoint("TOPLEFT", band, "BOTTOMLEFT", 0, 1)
        rule:SetPoint("TOPRIGHT", band, "BOTTOMRIGHT", 0, 1)
        rule:SetHeight(1)
        if t.head then
            band:SetTexture(t.head); band:SetVertexColor(1, 1, 1, 1); band:SetTexCoord(0, 1, 0, 1)
            rule:Hide()
        elseif t.native then
            band:SetTexture(WHITE); band:SetVertexColor(0, 0, 0, .28)
            rule:SetTexture(WHITE); ui.tint(rule, t.c.line, .75); rule:Show()
        else
            band:SetTexture(WHITE); band:SetVertexColor(1, 1, 1, .045)
            rule:SetTexture(WHITE); ui.tint(rule, t.c.line, 1); rule:Show()
        end
    end
    if innerLine then
        for _, l in ipairs(innerLine) do ui.show(l, t.flat); ui.tint(l, "2c2e34", 1) end
    end
end

function ui.panel(name, parent, withBand)
    local f = CreateFrame("Frame", name, parent or UIParent)
    f:SetFrameStrata("DIALOG"); f:SetClampedToScreen(true)
    f:SetMovable(true); f:EnableMouse(true)
    if withBand then
        f.band = f:CreateTexture(nil, "BORDER")
        f.rule = f:CreateTexture(nil, "ARTWORK")
    end
    -- hairline inside the outer pixel border of the flat skin
    f.innerLine = {}
    for i = 1, 4 do f.innerLine[i] = ui.solid(f, "BORDER") end
    local l = f.innerLine
    l[1]:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1); l[1]:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1); l[1]:SetHeight(1)
    l[2]:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1); l[2]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1); l[2]:SetHeight(1)
    l[3]:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1); l[3]:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1); l[3]:SetWidth(1)
    l[4]:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1); l[4]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1); l[4]:SetWidth(1)
    f:Hide()
    return register(f, paintPanel)
end

-- Horizontal ornament between sections.
function ui.divider(parent)
    local d = parent:CreateTexture(nil, "ARTWORK")
    d:SetHeight(8)
    d.isDivider = true
    return register(d, function(self, t)
        if t.div then
            self:SetTexture(t.div); self:SetTexCoord(0, 1, 0, 1); self:SetVertexColor(1, 1, 1, 1); self:SetHeight(8)
        else
            self:SetTexture(WHITE); self:SetHeight(1); ui.tint(self, t.c.line, t.native and .55 or 1)
        end
    end)
end

function ui.divHeight() return A.theme.div and 8 or 1 end

---------------------------------------------------------------- inputs
local function plate(frame, t, focus)
    frame:SetBackdrop({bgFile=WHITE, edgeFile=WHITE, edgeSize=1})
    local r, g, b = A.rgb(t.c.edit)
    frame:SetBackdropColor(r, g, b, t.elv and 1 or .55)
    if t.elv and not focus then frame:SetBackdropBorderColor(0, 0, 0, 1); return end
    if focus then frame:SetBackdropBorderColor(A.rgb(t.c.accent)) else
        local lr, lg, lb = A.rgb(t.c.line)
        frame:SetBackdropBorderColor(lr, lg, lb, .9)
    end
end

function ui.check(parent, caption, onChange)
    local c = CreateFrame("Button", nil, parent)
    c:SetHeight(18); c:SetWidth(200)
    c.box = CreateFrame("Frame", nil, c)
    c.box:SetWidth(14); c.box:SetHeight(14)
    c.box:SetPoint("LEFT", c, "LEFT", 0, 0)
    c.mark = ui.icon(c.box, "check", 14, "OVERLAY")
    c.mark:SetPoint("CENTER", c.box, "CENTER", 0, 0)
    c.fill = ui.solid(c.box, "ARTWORK")
    c.fill:SetPoint("TOPLEFT", c.box, "TOPLEFT", 2, -2)
    c.fill:SetPoint("BOTTOMRIGHT", c.box, "BOTTOMRIGHT", -2, 2)
    c.label = ui.text(c, "text")
    c.label:SetPoint("LEFT", c.box, "RIGHT", 7, 0)
    c.label:SetText(caption)
    c.on = true
    local function refresh(self)
        local t = A.theme
        if not t then return end
        plate(self.box, t, self.over)
        ui.show(self.mark, self.value and not t.elv)
        ui.show(self.fill, self.value and t.elv)
        ui.tint(self.mark, self.on and t.c.accent or t.c.btnOff, 1)
        if t.elv then
            local r, g, b = A.rgb(self.on and "d9ac00" or "5a5a5a")
            self.fill:SetGradientAlpha("VERTICAL", r * .8, g * .8, b * .8, 1, r, g, b, 1)
        end
        self.label:SetTextColor(A.rgb(self.on and t.c.ink or t.c.btnOff))
        self:Fit()
    end
    c:SetScript("OnEnter", function(self) self.over = true; refresh(self) end)
    c:SetScript("OnLeave", function(self) self.over = nil; refresh(self) end)
    c:SetScript("OnClick", function(self)
        ui.settle()
        if not self.on then return end
        self.value = not self.value
        PlaySound(self.value and "igMainMenuOptionCheckBoxOn" or "igMainMenuOptionCheckBoxOff")
        refresh(self)
        onChange(self.value)
    end)
    function c:Set(v) self.value = v and true or false; refresh(self) end
    function c:SetOn(v) self.on = v and true or false; refresh(self) end
    -- The click area is the box with its whole caption, whatever the font of the theme: a caption
    -- longer than a fixed width would stick out of it and not answer a click on its last words.
    -- SetSpan(w) gives a fixed width instead: a column, a row shared with another widget.
    function c:Fit()
        if self.span then return self:SetWidth(self.span) end
        self:SetWidth(math.max(40, 22 + math.ceil(self.label:GetStringWidth() or 0)))
    end
    function c:SetSpan(w) self.span = w; self:SetWidth(w) end
    return register(c, refresh)
end

function ui.edit(parent, width, digits, onCommit)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetWidth(width); e:SetHeight(20)
    e:SetFontObject(fonts.num)
    e:SetAutoFocus(false); e:SetNumeric(true); e:SetMaxLetters(digits)
    e:SetTextInsets(6, 6, 0, 0)
    e:SetJustifyH("RIGHT")
    local function refresh(self)
        local t = A.theme
        if not t then return end
        plate(self, t, self.focus)
        self:SetTextColor(A.rgb(t.c.ink))
    end
    local function commit(self)
        if self.committing then return end
        self.committing = true
        local typed = self:GetText() or ""
        local accepted = onCommit(tonumber(typed))
        if accepted then self.saved = accepted end
        local kept = tostring(self.saved or "")
        self:SetText(kept)
        self.committing = nil
        if not accepted and typed ~= kept then
            -- the field is back to its old number: say so, and stop the click that came with it
            refused = self
            ui.refusals = ui.refusals + 1
            A.print("«" .. typed .. "» не подходит" .. (self.range and (": нужно " .. self.range) or "") .. ". В поле осталось " .. (kept ~= "" and kept or "прежнее значение") .. ".")
        end
    end
    e:SetScript("OnEditFocusGained", function(self) self.focus = true; gained(self); refresh(self); self:HighlightText() end)
    e:SetScript("OnEditFocusLost", function(self) self.focus = nil; lost(self); refresh(self); commit(self) end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEscapePressed", function(self)
        self.committing = true
        self:SetText(tostring(self.saved or ""))
        self.committing = nil
        self:ClearFocus()
    end)
    function e:Set(v) self.saved = v; self:SetText(tostring(v)) end
    return register(e, refresh)
end

-- Slider with a value read-out. Applies while dragging so the lot window follows the hand.
function ui.slider(parent, width, low, high, step, format, onChange)
    local s = CreateFrame("Frame", nil, parent)
    s:SetWidth(width); s:SetHeight(18); s:EnableMouse(true)
    local trackW = width - 46
    s.track = ui.solid(s, "BACKGROUND")
    s.track:SetPoint("LEFT", s, "LEFT", 0, 0); s.track:SetWidth(trackW); s.track:SetHeight(4)
    s.fill = ui.solid(s, "BORDER")
    s.fill:SetPoint("LEFT", s.track, "LEFT", 0, 0); s.fill:SetHeight(4)
    s.thumb = ui.solid(s, "ARTWORK")
    s.thumb:SetWidth(7); s.thumb:SetHeight(14)
    s.core = ui.solid(s, "OVERLAY")
    s.core:SetWidth(5); s.core:SetHeight(12)
    s.core:SetPoint("CENTER", s.thumb, "CENTER", 0, 0)
    s.read = ui.text(s, "num")
    s.read:SetJustifyH("RIGHT")
    s.read:SetWidth(40)
    s.read:SetPoint("RIGHT", s, "RIGHT", 0, 0)
    local function refresh(self)
        local t = A.theme
        if not t then return end
        local frac = (self.value - low) / (high - low)
        self.fill:SetWidth(math.max(1, trackW * frac))
        self.thumb:ClearAllPoints()
        self.thumb:SetPoint("CENTER", self.track, "LEFT", trackW * frac, 0)
        self.read:SetText(format(self.value))
        if t.elv then
            self.track:SetHeight(10); self.thumb:SetWidth(10); self.thumb:SetHeight(14)
            self.core:SetWidth(8); self.core:SetHeight(12)
            ui.tint(self.track, "141414", 1); self.fill:Hide()
            ui.tint(self.thumb, "000000", 1)
            ui.tint(self.core, (self.drag or self.over) and "ffd100" or "d9ac00", 1)
            if not self.edge then
                self.edge = ui.solid(self, "BACKGROUND")
                self.edge:SetPoint("TOPLEFT", self.track, "TOPLEFT", -1, 1)
                self.edge:SetPoint("BOTTOMRIGHT", self.track, "BOTTOMRIGHT", 1, -1)
                self.track:SetDrawLayer("BORDER")
            end
            self.edge:Show(); ui.tint(self.edge, "000000", 1)
        else
            self.track:SetHeight(4); self.thumb:SetWidth(7); self.thumb:SetHeight(14)
            self.core:SetWidth(5); self.core:SetHeight(12)
            if self.edge then self.edge:Hide() end
            self.fill:Show()
            ui.tint(self.track, t.c.line, t.light and .45 or .6)
            ui.tint(self.fill, t.c.accent, .9)
            ui.tint(self.thumb, t.light and "2b1e12" or "000000", 1)
            ui.tint(self.core, (self.drag or self.over) and t.c.accent or t.c.ink, 1)
        end
        self.read:SetTextColor(A.rgb(t.c.ink))
    end
    local function set(self, v, silent)
        v = math.floor((v - low) / step + .5) * step + low
        v = math.max(low, math.min(high, v))
        if v == self.value then return end
        self.value = v
        refresh(self)
        if not silent then onChange(v) end
    end
    local function follow(self)
        local x = GetCursorPosition() / self:GetEffectiveScale()
        local left = self:GetLeft()
        if left then set(self, low + (x - left) / trackW * (high - low)) end
    end
    s:SetScript("OnMouseDown", function(self) self.drag = true; follow(self); refresh(self) end)
    s:SetScript("OnMouseUp", function(self) self.drag = nil; refresh(self) end)
    s:SetScript("OnEnter", function(self) self.over = true; refresh(self) end)
    s:SetScript("OnLeave", function(self) self.over = nil; refresh(self) end)
    s:SetScript("OnUpdate", function(self) if self.drag then follow(self) end end)
    s:SetScript("OnHide", function(self) self.drag = nil end)
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(self, delta) set(self, self.value + delta * step) end)
    s.value = low
    function s:Set(v) self.value = nil; set(self, v, true) end
    return register(s, refresh)
end

-- Pick-one list: full captions, one per line, so the current choice is never in doubt.
function ui.radio(parent, width, options, onChange)
    local s = CreateFrame("Frame", nil, parent)
    s:SetWidth(width); s:SetHeight(#options * 21)
    s.items = {}
    for i, option in ipairs(options) do
        local c = ui.check(s, option[2], function()
            local changed = s.value ~= option[1]
            s:Set(option[1])
            if changed then onChange(option[1]) end
        end)
        c:SetSpan(width)
        c:SetPoint("TOPLEFT", s, "TOPLEFT", 0, -(i - 1) * 21)
        c.key = option[1]
        s.items[i] = c
    end
    function s:Set(v)
        self.value = v
        for _, c in ipairs(self.items) do c:Set(c.key == v) end
    end
    return s
end

-- Text field with a search glyph, a placeholder and a clear cross. onChange fires on every key.
function ui.search(parent, width, placeholder, onChange)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetWidth(width); e:SetHeight(20)
    e:SetFontObject(fonts.text)
    e:SetAutoFocus(false)
    e:SetMaxLetters(40)
    e:SetTextInsets(20, 20, 0, 0)
    e.glass = ui.icon(e, "search", 12, "OVERLAY")
    e.glass:SetPoint("LEFT", e, "LEFT", 5, 0)
    e.hint = ui.text(e, "small")
    e.hint:SetPoint("LEFT", e, "LEFT", 21, 0)
    e.hint:SetText(placeholder)
    e.clear = ui.iconButton(e, "close", 14, function() e:SetText(""); e:ClearFocus() end)
    e.clear:SetPoint("RIGHT", e, "RIGHT", -3, 0)
    local function refresh(self)
        local t = A.theme
        if not t then return end
        plate(self, t, self.focus)
        self:SetTextColor(A.rgb(t.c.ink))
        ui.tint(self.glass, t.c.dim, 1)
        self.hint:SetTextColor(A.rgb(t.c.dim))
        local empty = (self:GetText() or "") == ""
        ui.show(self.hint, empty and not self.focus)
        ui.show(self.clear, not empty)
    end
    e:SetScript("OnEditFocusGained", function(self) self.focus = true; refresh(self) end)
    e:SetScript("OnEditFocusLost", function(self) self.focus = nil; refresh(self) end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnTextChanged", function(self) refresh(self); onChange(self:GetText() or "") end)
    return register(e, refresh)
end

-- One line of free text with a placeholder. onCommit(text) fires when the text is settled:
-- Enter or the focus leaving the field.
function ui.input(parent, width, placeholder, letters, onCommit)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetWidth(width); e:SetHeight(20)
    e:SetFontObject(fonts.text)
    e:SetAutoFocus(false)
    e:SetMaxLetters(letters or 40)
    e:SetTextInsets(6, 6, 0, 0)
    e.hint = ui.text(e, "small")
    e.hint:SetPoint("LEFT", e, "LEFT", 7, 0)
    e.hint:SetText(placeholder or "")
    local function refresh(self)
        local t = A.theme
        if not t then return end
        plate(self, t, self.focus)
        self:SetTextColor(A.rgb(t.c.ink))
        self.hint:SetTextColor(A.rgb(t.c.dim))
        ui.show(self.hint, (self:GetText() or "") == "" and not self.focus)
    end
    e:SetScript("OnEditFocusGained", function(self) self.focus = true; gained(self); refresh(self) end)
    e:SetScript("OnEditFocusLost", function(self)
        self.focus = nil; lost(self); refresh(self)
        if onCommit then onCommit(self:GetText() or "") end
    end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnTextChanged", function(self) refresh(self) end)
    function e:Set(v) self:SetText(v or ""); refresh(self) end
    return register(e, refresh)
end

-- A quiet entry of a menu: small plain text with no plate, a thin mark when it is the open one.
-- For the tabs that are rarely needed, so they do not compete with the main ones.
function ui.link(parent, caption, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(100); b:SetHeight(18)
    b.mark = ui.solid(b, "ARTWORK")
    b.mark:SetWidth(2)
    b.mark:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -3); b.mark:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1, 3)
    b.label = ui.text(b, "small")
    b.label:SetJustifyH("LEFT")
    b.label:SetPoint("LEFT", b, "LEFT", 9, 0)
    b.label:SetText(caption or "")
    local function refresh(self)
        local t = A.theme
        if not t then return end
        self.label:SetTextColor(A.rgb(self.primary and t.c.gold or (self.over and t.c.ink or t.c.dim)))
        ui.tint(self.mark, t.c.accent, self.primary and 1 or 0)
    end
    b:SetScript("OnEnter", function(self) self.over = true; refresh(self) end)
    b:SetScript("OnLeave", function(self) self.over = nil; refresh(self) end)
    b:SetScript("OnClick", function(self)
        ui.settle()
        PlaySound("igMainMenuOptionCheckBoxOn")
        if onClick then onClick(self) end
    end)
    function b:SetPrimary(v) v = v and true or false; if self.primary ~= v then self.primary = v; refresh(self) end end
    return register(b, refresh)
end

-- A row of small pick-one buttons: a filter that is switched with one click.
-- options: {key, caption, width, tip title, tip body}
function ui.segments(parent, options, onChange)
    local s = CreateFrame("Frame", nil, parent)
    s.items = {}
    local x = 0
    for i, o in ipairs(options) do
        local b = ui.button(s, o[2], function()
            if s.value == o[1] then return end
            s:Set(o[1])
            onChange(o[1])
        end)
        b:SetWidth(o[3]); b:SetHeight(20)
        b:SetChoice()
        b:SetPoint("TOPLEFT", s, "TOPLEFT", x, 0)
        if o[4] then ui.tip(b, o[4], o[5]) end
        b.key = o[1]
        x = x + o[3] + 2
        s.items[i] = b
    end
    s:SetWidth(math.max(x - 2, 1)); s:SetHeight(20)
    function s:Set(v)
        self.value = v
        for _, b in ipairs(self.items) do b:SetPrimary(b.key == v) end
    end
    return s
end

-- A large choice button: a plate with a thin rim. What is drawn on it is the caller's
-- (tile.dress(tile, theme, picked, over) is called on every repaint to colour it).
-- SetPicked marks the chosen one of a group.
function ui.tile(parent, width, height, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(width); b:SetHeight(height)
    b.on = true
    b.plate = ui.solid(b, "BACKGROUND"); b.plate:SetAllPoints(b)
    b.rim = {}
    for i = 1, 4 do b.rim[i] = ui.solid(b, "BORDER") end
    local l = b.rim
    l[1]:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0); l[1]:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, 0); l[1]:SetHeight(1)
    l[2]:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0); l[2]:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0); l[2]:SetHeight(1)
    l[3]:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0); l[3]:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0); l[3]:SetWidth(1)
    l[4]:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, 0); l[4]:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0); l[4]:SetWidth(1)
    local function refresh(self)
        local t = A.theme
        if not t then return end
        local picked, over = self.picked and true or false, self.over and self.on and true or false
        if picked then ui.tint(self.plate, t.c.accent, t.light and .20 or .16)
        else ui.tint(self.plate, t.light and "3a2a1a" or "ffffff", over and .10 or .04) end
        for _, line in ipairs(self.rim) do
            if picked then ui.tint(line, t.c.accent, 1) else ui.tint(line, t.c.line, over and 1 or .6) end
        end
        if self.dress then self.dress(self, t, picked, over) end
    end
    b:SetScript("OnEnter", function(self) self.over = true; refresh(self) end)
    b:SetScript("OnLeave", function(self) self.over = nil; refresh(self) end)
    b:SetScript("OnClick", function(self)
        ui.settle()
        if not self.on then return end
        PlaySound("igMainMenuOptionCheckBoxOn")
        if onClick then onClick(self) end
    end)
    function b:SetPicked(v) v = v and true or false; if self.picked ~= v then self.picked = v; refresh(self) end end
    function b:SetOn(v) self.on = v and true or false; refresh(self) end
    b.repaint = refresh
    return register(b, refresh)
end

-- A player's name in the colour of the class; darker on a light skin, where the bright ones fade.
function ui.classHex(token, t)
    local c = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if not c then return t.c.ink end
    local r, g, b = c.r, c.g, c.b
    if t.light then local k = .62 - .34 * math.max(r, g, b) * ((r + g + b) / 3); r, g, b = r * k, g * k, b * k end
    return string.format("%02x%02x%02x", r * 255, g * 255, b * 255)
end

-- Compact pick list: a button with the current choice; the options drop below it.
local openList
function ui.closeDropdowns() if openList then openList:Hide(); openList = nil end end
function ui.dropdown(parent, width, options, onChange)
    local d = ui.button(parent, "", function(self)
        if openList == self.list then ui.closeDropdowns(); return end
        ui.closeDropdowns()
        if self.build then self.build(); self.build = nil end
        self.list:ClearAllPoints()
        self.list:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
        self.list:Show()
        openList = self.list
    end)
    d:SetWidth(width); d:SetHeight(20)
    d.labelFixed = true
    d.label:ClearAllPoints()
    d.label:SetPoint("LEFT", d, "LEFT", 8, 0)
    d.label:SetPoint("RIGHT", d, "RIGHT", -18, 0)
    d.label:SetJustifyH("LEFT")
    if d.label.SetWordWrap then d.label:SetWordWrap(false) end
    d.label:SetHeight(14)
    d.caret = ui.icon(d, "caret", 12, "OVERLAY")
    d.caret:SetPoint("RIGHT", d, "RIGHT", -5, 0)
    local list = CreateFrame("Frame", nil, UIParent)
    list:SetFrameStrata("FULLSCREEN_DIALOG"); list:SetFrameLevel(60)
    list:SetClampedToScreen(true); list:EnableMouse(true)
    list:SetWidth(math.max(width, 150)); list:SetHeight(#options * 18 + 6)
    list:Hide()
    d.list = list
    list.rows = {}
    -- the rows cost memory, and most lists are never opened: they appear on the first click
    d.build = function()
    for i, option in ipairs(options) do
        local r = CreateFrame("Button", nil, list)
        r:SetHeight(18)
        r:SetPoint("TOPLEFT", list, "TOPLEFT", 3, -3 - (i - 1) * 18)
        r:SetPoint("TOPRIGHT", list, "TOPRIGHT", -3, -3 - (i - 1) * 18)
        r.over = ui.solid(r, "HIGHLIGHT"); r.over:SetAllPoints(r)
        r.mark = ui.icon(r, "check", 11, "OVERLAY")
        r.mark:SetPoint("LEFT", r, "LEFT", 3, 0)
        r.text = ui.line(r, "small", math.max(width, 150) - 26)
        r.text:SetPoint("LEFT", r, "LEFT", 18, 0)
        r.text:SetText(option[2])
        r.key = option[1]
        r:SetScript("OnClick", function()
            PlaySound("igMainMenuOptionCheckBoxOn")
            ui.closeDropdowns()
            if d.value ~= option[1] then d:Set(option[1]); onChange(option[1]) end
        end)
        list.rows[i] = r
    end
    if A.theme then list:paint(A.theme) end
    end
    if not options[1] then d.build = nil end
    register(list, function(self, t)
        self:SetBackdrop({bgFile=WHITE, edgeFile=WHITE, edgeSize=1})
        local r, g, b = A.rgb(t.elv and "0f0f0f" or "0d0f12")
        self:SetBackdropColor(r, g, b, 1)
        if t.elv then self:SetBackdropBorderColor(0, 0, 0, 1) else self:SetBackdropBorderColor(A.rgb(t.c.line)) end
        for _, row in ipairs(self.rows) do
            ui.tint(row.over, t.c.accent, .18)
            ui.tint(row.mark, t.c.accent, 1)
            row.text:SetTextColor(A.rgb(row.key == d.value and t.c.gold or t.c.ink))
            ui.show(row.mark, row.key == d.value)
        end
    end)
    function d:Set(v)
        self.value = v
        for _, option in ipairs(options) do if option[1] == v then self:SetLabel(option[2]) end end
        list:paint(A.theme)
    end
    local paintCaret = d.paint
    d.paint = function(self, t) paintCaret(self, t); ui.tint(self.caret, self.on and t.c.btn or t.c.btnOff, 1) end
    d.label:SetFontObject(fonts.small)
    return d
end

-- Long pick list: the button shows the choice; the list can have a filter field, group
-- captions ({header=true}), scrolls with the wheel and may give each line a speaker
-- to listen without choosing (signals).
--   cfg: {search=placeholder or nil, preview=fn or nil, rows=12, listWidth=230}
function ui.listPicker(parent, width, getOptions, onPick, cfg)
    cfg = cfg or {}
    local ROWS, RH = cfg.rows or 12, 19
    local onPreview = cfg.preview
    local d = ui.dropdown(parent, width, {}, function() end)
    local list = d.list
    local LW = math.max(width, cfg.listWidth or 230)
    local top = cfg.search and 28 or 4
    list:SetWidth(LW); list:SetHeight(top + ROWS * RH + 6)
    list:EnableMouseWheel(true)
    local opts, view, offset, query = {}, {}, 0, ""
    if cfg.search then
        local filter = ui.search(list, LW - 8, cfg.search, function(text) query = text; offset = 0; list:Fill() end)
        filter:SetPoint("TOPLEFT", list, "TOPLEFT", 4, -4)
        d.filter = filter
    end
    local rows = {}
    local scroll
    local function build()
    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, list)
        r:SetHeight(RH)
        r:SetPoint("TOPLEFT", list, "TOPLEFT", 3, -top - (i - 1) * RH)
        r:SetPoint("TOPRIGHT", list, "TOPRIGHT", -9, -top - (i - 1) * RH)
        r.over = ui.solid(r, "HIGHLIGHT"); r.over:SetAllPoints(r)
        r.mark = ui.icon(r, "check", 11, "OVERLAY")
        r.mark:SetPoint("LEFT", r, "LEFT", 3, 0)
        r.text = ui.line(r, "small", LW - (onPreview and 64 or 34))
        r.text:SetPoint("LEFT", r, "LEFT", 18, 0)
        if onPreview then
            r.play = ui.iconButton(r, "speaker", 17, function(self) if self:GetParent().entry then onPreview(self:GetParent().entry.key) end end)
            r.play:SetPoint("RIGHT", r, "RIGHT", -2, 0)
            ui.tip(r.play, "Прослушать", "Звук не выбирается, только играет.")
        end
        r:SetScript("OnClick", function(self)
            if not self.entry or self.entry.header then return end
            PlaySound("igMainMenuOptionCheckBoxOn")
            ui.closeDropdowns()
            onPick(self.entry.key)
        end)
        r:EnableMouseWheel(true)
        r:SetScript("OnMouseWheel", scroll)
        rows[i] = r
    end
    end
    local track = ui.solid(list, "ARTWORK"); track:SetWidth(3)
    local thumb = ui.solid(list, "OVERLAY"); thumb:SetWidth(3)
    scroll = function(_, delta)
        local n = math.max(0, math.min(#view - ROWS, offset - delta * 2))
        if n ~= offset then offset = n; list:Fill() end
    end
    list:SetScript("OnMouseWheel", scroll)
    function list:Fill()
        if not rows[1] then build() end
        local t = A.theme
        view = {}
        local q = query ~= "" and A.lower(query) or nil
        for _, e in ipairs(opts) do
            if not q then view[#view + 1] = e
            elseif not e.header and A.lower(e.label):find(q, 1, true) then view[#view + 1] = e end
        end
        offset = math.max(0, math.min(offset, #view - ROWS))
        local shown = math.max(1, math.min(ROWS, #view))
        list:SetHeight(top + shown * RH + 6)
        for i, r in ipairs(rows) do
            local e = view[i + offset]
            r.entry = e
            ui.show(r, e)
            if e and t then
                local chosen = not e.header and e.key == d.value
                r.text:SetText(e.label .. (e.lsm and ("  |cff" .. t.c.dim .. "SharedMedia|r") or ""))
                r.text:SetFontObject(e.header and fonts.text or fonts.small)
                r.text:ClearAllPoints(); r.text:SetPoint("LEFT", r, "LEFT", e.header and 4 or (e.indent and 26 or 18), 0)
                r.text:SetTextColor(A.rgb(e.header and t.c.accent or (chosen and t.c.gold or t.c.ink)))
                ui.show(r.mark, chosen); ui.tint(r.mark, t.c.accent, 1)
                r.mark:ClearAllPoints(); r.mark:SetPoint("LEFT", r, "LEFT", e.indent and 11 or 3, 0)
                ui.tint(r.over, t.c.accent, e.header and 0 or .18)
                if r.play then ui.show(r.play, not e.header) end
            end
        end
        local over = #view > ROWS
        ui.show(track, over); ui.show(thumb, over)
        if over and t then
            local h = ROWS * RH
            local part = math.max(12, h * ROWS / #view)
            track:ClearAllPoints(); track:SetPoint("TOPRIGHT", list, "TOPRIGHT", -3, -top); track:SetHeight(h)
            thumb:ClearAllPoints(); thumb:SetPoint("TOPRIGHT", list, "TOPRIGHT", -3, -top - (h - part) * offset / (#view - ROWS)); thumb:SetHeight(part)
            ui.tint(track, "000000", .5); ui.tint(thumb, t.c.accent, .95)
        end
    end
    local open = d:GetScript("OnClick")
    d:SetScript("OnClick", function(self, ...)
        if not self.on then return end
        opts = getOptions()
        -- show the current choice when the list opens
        offset = 0
        for i, e in ipairs(opts) do if not e.header and e.key == self.value then offset = math.max(0, i - 3) end end
        list:Fill()
        open(self, ...)
    end)
    -- called on every redraw: the options are only walked when the choice changes
    function d:Set(key)
        if key ~= self.value or not self.labelled then
            self.value, self.labelled = key, nil
            for _, e in ipairs(getOptions()) do
                if not e.header and e.key == key then self:SetLabel(e.label); self.labelled = true end
            end
        end
        if list:IsShown() then list:Fill() end
    end
    return d
end
function ui.longPicker(parent, width, getOptions, onPick, onPreview)
    return ui.listPicker(parent, width, getOptions, onPick, {search="Поиск звука", preview=onPreview, rows=12})
end

-- Emblem of a skin, used on its card in the settings.
local emblemIndex = {blizzard=0, strict=1}
function ui.setEmblem(texture, key)
    local i = emblemIndex[key] or 0
    local col, row = i % 4, math.floor(i / 4)
    texture:SetTexture(MEDIA .. "emblems")
    texture:SetTexCoord(col / 4, (col + 1) / 4, row / 2, (row + 1) / 2)
end

-- Fonts must exist before the windows are built; the saved skin is applied on login.
A.setTheme("blizzard")
