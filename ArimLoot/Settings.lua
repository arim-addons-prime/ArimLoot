local _, A = ...
local ui = A.ui
local show, place = ui.show, ui.place
-- Settings apply at once: there is nothing to save or cancel.
-- Sections: lot rules (for whoever opens lots), the lot window, looks, alerts, service.
local W, H, NAV, PAD = 474, 388, 122, 15
local CX = PAD + NAV + 14               -- content origin
local CW = W - CX - PAD - 2             -- content width

local s = ui.panel("ArimLootSettings", UIParent, true)
s:SetWidth(W); s:SetHeight(H)
s:SetFrameStrata("FULLSCREEN_DIALOG")
s.bandHeight = 44
A.anchorFrame(s, -math.min(410, UIParent:GetWidth()/2 - W/2 - 8), 200)
A.dragHandle(s, s)
tinsert(UISpecialFrames, "ArimLootSettings")

local head = ui.line(s, "title", 200)
place(head, s, PAD, 10); head:SetText("Arim Loot")
local by = ui.line(s, "small", 80)
by:SetText("by Кдр")
local version = ui.line(s, "small", 170)
place(version, s, PAD, 27); version:SetText("настройки, версия " .. A.version)
local close = ui.iconButton(s, "close", 16, function() s:Hide() end)
place(close, s, W - PAD - 14, 11)
-- on the right of the header: who is playing and what is on the balance (the main's, for an alt)
local meName = ui.line(s, "text", 190)
meName:SetJustifyH("RIGHT")
meName:SetPoint("TOPRIGHT", s, "TOPRIGHT", -(PAD + 26), -9)
local meEP = ui.line(s, "small", 190)
meEP:SetJustifyH("RIGHT")
meEP:SetPoint("TOPRIGHT", s, "TOPRIGHT", -(PAD + 26), -26)
local meMark = ui.mark(s, 14, "ARTWORK")
local function drawMe(t)
    local _, class = UnitClass("player")
    local me = A.me()
    meName:SetText("|cff" .. ui.classHex(class, t) .. me .. "|r")
    local ep, _, _, _, _, main = A.guildEntry(me)
    show(meMark, ep)
    if ep then
        meEP:SetText((main and ("|cff" .. t.c.dim .. "мейн " .. main .. "  |r") or "") .. "|cff" .. t.c.ep .. A.money(ep) .. " EP|r")
        meMark:ClearAllPoints()
        meMark:SetPoint("RIGHT", meEP, "RIGHT", -(math.ceil(meEP:GetStringWidth()) + 5), 0)
    elseif not IsInGuild() then
        meEP:SetText("|cff" .. t.c.dim .. "не в гильдии|r")
    elseif not CanViewOfficerNote() then
        meEP:SetText("|cff" .. t.c.dim .. "баланс EP вам не виден|r")
    else
        meEP:SetText("|cff" .. t.c.dim .. "EP нет|r")
    end
end
-- Guild logo above the tabs.
local LOGO = {tex=A.media .. "logo_badge", u0=20/256, u1=235/256, v0=0, v1=1, ratio=215/128}
local logo = s:CreateTexture(nil, "ARTWORK")
logo:SetTexture(LOGO.tex); logo:SetTexCoord(LOGO.u0, LOGO.u1, LOGO.v0, LOGO.v1)
logo:SetWidth(NAV); logo:SetHeight(math.floor(NAV / LOGO.ratio))
logo:SetPoint("TOPLEFT", s, "TOPLEFT", PAD, -54)
local logoHit = CreateFrame("Frame", nil, s)
logoHit:EnableMouse(true); logoHit:SetAllPoints(logo)
ui.tip(logoHit, "Гильдия Prime")
local tabTop = 54 + math.floor(NAV / LOGO.ratio) + 6
local function placeLogo() end
local pages, tabs, current = {}, {}, 1
-- The tabs stand in the order of their ranks, not in the order the pages were made. The quiet
-- ones (service, help) come last, as plain links under a thin line.
local sorted
local function order()
    if not sorted or #sorted ~= #pages then
        sorted = {}
        for i = 1, #pages do sorted[i] = i end
        table.sort(sorted, function(a, b)
            if pages[a].rank ~= pages[b].rank then return pages[a].rank < pages[b].rank end
            return a < b
        end)
    end
    return sorted
end
local navLine = ui.solid(s, "ARTWORK")
navLine:SetWidth(NAV); navLine:SetHeight(1)
-- Every refresher belongs to the page being built when it is registered (0 = the frame itself).
-- A redraw runs the shared ones and those of the open page only: a scroll tick in one tab
-- no longer recomputes all the others.
local refPage, building = {}, 0
local refreshers = setmetatable({}, {__newindex = function(t, k, v) rawset(t, k, v); refPage[k] = building end})
local function refresh()
    if not A.theme then return end
    local t = A.theme
    head:SetTextColor(A.rgb(t.c.gold)); version:SetTextColor(A.rgb(t.c.dim))
    place(by, s, PAD + math.ceil(head:GetStringWidth()) + 6, 13)
    local r, g, b = A.rgb(t.c.dim)
    by:SetTextColor(r, g, b, .65)
    placeLogo(t)
    drawMe(t)
    local shownTabs, y, quiet = 0, tabTop, false
    local lit = current
    if pages[current].hidden and pages[current].hidden() and pages[current].via then lit = pages[current].via() or current end
    for _, i in ipairs(order()) do
        local tab, page = tabs[i], pages[i]
        local hidden = page.hidden and page.hidden() and true or false
        show(tab, not hidden)
        if not hidden then
            if page.quiet and not quiet then
                quiet = true
                place(navLine, s, PAD, y + 5)
                y = y + 12
            end
            tab:SetPrimary(i == lit)
            place(tab, s, PAD, y)
            y = y + (page.quiet and 19 or 28)
            shownTabs = shownTabs + 1
        end
    end
    show(navLine, quiet)
    ui.tint(navLine, t.c.line, t.a.line * .55)
    local tabsChanged = s.shownTabs and s.shownTabs ~= shownTabs
    s.shownTabs, s.navBottom = shownTabs, y
    for i, fn in ipairs(refreshers) do
        local page = refPage[i]
        if page == 0 or page == current then fn(t) end
    end
    -- a tab appeared or went (the role, the EP module, guild rights that came with the roster),
    -- or the open page is as tall as its list: the window takes the new size
    if s.fit and (tabsChanged or pages[current].fits) then s.fit() end
end
A.refreshSettings = function() if s:IsShown() then refresh() end end
local meSince, ticking = 0, {}             -- ticking: what the pages want done every two seconds
-- what the pages want done when their page is left or the window is closed: an «are you sure»
-- that was asked there is not waiting when the page is opened again
s.leaving = {}
local function leave()
    for _, fn in ipairs(s.leaving) do fn() end
end
s:SetScript("OnUpdate", function(_, elapsed)
    meSince = meSince + elapsed
    if meSince < 2 then return end
    meSince = 0
    if A.theme then drawMe(A.theme) end
    for _, fn in ipairs(ticking) do fn() end
end)

-- vertical flow inside a page
-- hidden: a function that says the page is not for this player now (its tab is not shown)
-- opt.rank: where the tab stands among the others; opt.quiet: a plain link at the bottom
-- opt.via: for a page whose tab is hidden, the index of the tab it can still be opened from
-- (by a button there); that tab stays lit while it is open. nil = the page is not for this player.
local function newPage(caption, width, hidden, opt)
    opt = opt or {}
    local index = #pages + 1
    local p = CreateFrame("Frame", nil, s)
    p.hidden, p.via = hidden, opt.via
    p.rank, p.quiet = opt.rank or index * 10, opt.quiet
    p.w = width or W
    p.cw = p.w - CX - PAD - 2
    p:SetPoint("TOPLEFT", s, "TOPLEFT", CX, -56)
    p:SetWidth(p.cw); p:SetHeight(H - 56 - PAD)
    p.y = 0
    pages[index] = p
    building = index
    local tab
    if opt.quiet then
        tab = ui.link(s, caption, function() A.showSettings(index) end)
        tab:SetWidth(NAV)
    else
        tab = ui.button(s, caption, function() A.showSettings(index) end)
        tab:SetWidth(NAV); tab:SetHeight(24)
        tab:SetChoice()
    end
    place(tab, s, PAD, tabTop + (index - 1) * 28)
    tabs[index] = tab
    function p:Row(widget, height, indent)
        place(widget, self, indent or 0, self.y)
        self.y = self.y + height
        return widget
    end
    function p:Gap(h) self.y = self.y + h end
    -- lines: space to keep for notes whose text changes later
    function p:Note(text, lines)
        local n = ui.text(self, "small")
        n:SetWidth(CW); n:SetJustifyH("LEFT"); n:SetJustifyV("TOP")
        n:SetText(text)
        local h = not lines and n:GetStringHeight() or 0
        if h < 8 then h = 12 * (lines or 1) end
        h = math.ceil(h) + 2
        n:SetHeight(h)
        -- The room was reserved with the font this file loaded with. A skin with a taller font
        -- needs a little more, and a line that does not fit a font string's height is not drawn
        -- at all: the text takes what it needs, into the gap left under it.
        local function fitNote()
            n:SetHeight(400)
            local real = n:GetStringHeight() or 0
            n:SetHeight(math.max(h, math.ceil(real) + 2))
        end
        local setText = n.SetText
        function n:SetText(v) setText(self, v); fitNote() end
        refreshers[#refreshers+1] = function(t) n:SetTextColor(A.rgb(t.c.dim)); fitNote() end
        self:Row(n, h + 6)
        return n
    end
    function p:Label(text, font)
        local l = ui.line(self, font or "text", CW)
        l:SetText(text)
        refreshers[#refreshers+1] = function(t) l:SetTextColor(A.rgb(t.c.ink)) end
        return l
    end
    function p:Rule()
        local d = ui.divider(self)
        d:SetWidth(CW)
        self:Gap(2); self:Row(d, 13)
    end
    return p, index
end
local navRule = ui.solid(s, "ARTWORK")
navRule:SetPoint("TOPLEFT", s, "TOPLEFT", PAD + NAV + 6, -56)
navRule:SetWidth(1); navRule:SetHeight(H - 56 - PAD)
refreshers[#refreshers+1] = function(t) ui.tint(navRule, t.c.line, t.a.line * .55) end
-- the window takes the size of the page on show (pages differ in height, the wishlist is wider)
local fit
fit = function()
    local page = pages[current]
    local tall = math.max(page.y + 56, (s.navBottom or (tabTop + #pages * 28)) - 4) + PAD
    if s:GetHeight() ~= tall then s:SetHeight(tall); navRule:SetHeight(tall - 56 - PAD) end
    if s:GetWidth() ~= page.w then
        s:SetWidth(page.w); place(close, s, page.w - PAD - 14, 11)
        -- a wider page must not push the window off the screen
        local l, r, room = s:GetLeft(), s:GetRight(), UIParent:GetWidth()
        if l and r then
            local shift = (l < 4 and 4 - l) or (r > room - 4 and room - 4 - r) or 0
            if shift ~= 0 then
                local scale = s:GetScale()
                local cx = s:GetCenter() * scale - room / 2 + shift * scale
                A.anchorFrame(s, cx, s:GetTop() * scale - UIParent:GetHeight() / 2)
            end
        end
    end
    page:SetHeight(math.max(page.y, 10))
end
s.fit = fit

---------------------------------------------------------------- 1. lot rules
-- only for whoever runs the raid: a raider who bids has nothing to set here
local rules = newPage("Розыгрыш", nil, function() return A.role() ~= "leader" end, {rank = 10})
local stepEdit, timeEdit, timeLabel
local function setStep(v)
    local r = A.rules(v, 0)
    if not r then A.print("Шаг ставки: целое число от 1 до 2 000 000 000."); return end
    ArimLootDB.step = r.step
    return r.step
end
local function setSeconds(v)
    local r = A.rules(1, v)
    if not r or r.seconds < 1 then A.print("Таймер: от 1 до 3600 секунд."); return end
    ArimLootDB.rollSeconds = r.seconds
    return r.seconds
end
local stepLabel = rules:Label("Шаг ставки, EP")
rules:Row(stepLabel, 0)
stepEdit = ui.edit(rules, 96, 10, function(v) local ok = setStep(v); if ok then refresh() end; return ok end)
rules:Row(stepEdit, 28, CW - 96)
rules:Row(rules:Label("Порядок лота"), 18)
-- Tiles: the glyphs of each show what is open while the timer runs and, after the arrow, what
-- is open when it has run out (dice: the roll, coin: EP bids, hourglass: the timer).
local ORDER = {
    {key="RE", icons={"dice", "sand", "right", "coin"}, title="Сначала ролл", sub="ставки EP после таймера",
        tip="Пока идёт таймер, можно только бросить кости. Когда он закончится, ролл закрывается и открываются ставки EP."},
    {key="ER", icons={"coin", "sand", "right", "dice"}, title="Сначала ставки EP", sub="ролл после таймера",
        tip="Пока идёт таймер, принимаются только ставки EP. Когда он закончится, ставки закрываются и открывается ролл. С галочкой ниже первая же ставка закрывает ролл совсем."},
    {key="BR", icons={"dice", "coin", "sand", "right", "coin"}, title="Всё сразу", sub="таймер закрывает ролл",
        tip="Ролл и ставки EP открыты с самого начала. Когда таймер закончится, ролл закрывается, ставки продолжаются."},
    {key="BE", icons={"dice", "coin", "sand", "right", "dice"}, title="Всё сразу", sub="таймер закрывает ставки",
        tip="Ролл и ставки EP открыты с самого начала. Когда таймер закончится, ставки закрываются, ролл продолжается."},
    {key="off", icons={"dice", "coin"}, title="Без таймера", sub="ролл и ставки открыты до конца лота",
        tip="Таймера нет: и ролл, и ставки EP открыты, пока ведущий не отдаст вещь."},
}
local TW, TH, WIDE = math.floor((CW - 6) / 2), 60, 42
local orderPick = CreateFrame("Frame", nil, rules)
orderPick:SetWidth(CW); orderPick:SetHeight(TH * 2 + WIDE + 12)
orderPick.tiles = {}
for i, o in ipairs(ORDER) do
    local wide = o.key == "off"
    local tile = ui.tile(orderPick, wide and CW or TW, wide and WIDE or TH, function()
        if o.key == "off" then ArimLootDB.timerOff = true else ArimLootDB.timerOff = false; ArimLootDB.lotMode = o.key end
        refresh()
    end)
    place(tile, orderPick, wide and 0 or ((i - 1) % 2) * (TW + 6), math.floor((i - 1) / 2) * (TH + 6))
    tile.icons = {}
    local x = 9
    for k, name in ipairs(o.icons) do
        local small = name == "sand" or name == "right"
        local glyph = ui.icon(tile, name, small and 12 or 18, "ARTWORK")
        glyph:SetPoint("LEFT", tile, "TOPLEFT", x, wide and -21 or -17)
        glyph.kind = name
        tile.icons[k] = glyph
        x = x + (small and 15 or 21)
    end
    if wide then
        tile.title = ui.line(tile, "text", CW - x - 14)
        tile.sub = ui.line(tile, "small", CW - x - 14)
        tile.title:SetPoint("TOPLEFT", tile, "TOPLEFT", x + 6, -6); tile.sub:SetPoint("TOPLEFT", tile, "TOPLEFT", x + 6, -22)
    else
        tile.title = ui.line(tile, "text", TW - 16)
        tile.sub = ui.line(tile, "small", TW - 16)
        tile.title:SetPoint("TOPLEFT", tile, "TOPLEFT", 9, -29); tile.sub:SetPoint("TOPLEFT", tile, "TOPLEFT", 9, -43)
    end
    tile.title:SetText(o.title); tile.sub:SetText(o.sub)
    tile.dress = function(self, t, picked, over)
        for _, glyph in ipairs(self.icons) do
            local hex = glyph.kind == "dice" and t.c.roll or glyph.kind == "coin" and t.c.ep or t.c.icon
            ui.tint(glyph, hex, (picked or over) and 1 or .7)
        end
        self.title:SetTextColor(A.rgb(picked and t.c.gold or t.c.ink))
        self.sub:SetTextColor(A.rgb(t.c.dim))
    end
    tile.repaint(tile)
    ui.tip(tile, o.title .. ", " .. o.sub, o.tip)
    tile.key = o.key
    orderPick.tiles[i] = tile
end
function orderPick:Set(v)
    for _, tile in ipairs(self.tiles) do tile:SetPicked(tile.key == v) end
end
rules:Row(orderPick, TH * 2 + WIDE + 12 + 8)
timeLabel = rules:Label("Таймер, секунд")
rules:Row(timeLabel, 0)
timeEdit = ui.edit(rules, 96, 4, function(v) local ok = setSeconds(v); if ok then refresh() end; return ok end)
rules:Row(timeEdit, 26, CW - 96)
rules:Rule()
local lockCheck2 = ui.check(rules, "После первой ставки EP ролл закрывается", function(v) ArimLootDB.epLock = v end)
rules:Row(lockCheck2, 21)
rules:Note("Для любого порядка лота. После первой ставки ставки EP таймером уже не закрываются.")
-- the «EPGP» edition only
local epgpCheck, epgpNote
if A.epgpCharge then
    epgpCheck = ui.check(rules, "Списывать EP через аддон EPGP", function(v) ArimLootDB.useEPGP = v end)
    rules:Row(epgpCheck, 21)
    epgpNote = rules:Note("", 2)
end
do
    rules:Rule()
    rules:Row(rules:Label("Кому ушла вещь, писать"), 18)
    local half = math.floor((CW - 2) / 2)
    local chat = ui.segments(rules, {
        {"GUILD", "В чат гильдии", half, "В чат гильдии", "Вся гильдия увидит «Воин получает [вещь] за 500 EP». Если вы не в гильдии, сообщение идёт в чат рейда."},
        {"RAID", "В чат рейда", half, "В чат рейда", "Сообщение о выдаче увидят только те, кто в рейде или группе."},
    }, function(v) ArimLootDB.lootChat = v == "RAID" and v or nil; refresh() end)
    rules:Row(chat, 25)
    local note = rules:Note("", 2)
    refreshers[#refreshers+1] = function()
        chat:Set(ArimLootDB.lootChat == "RAID" and "RAID" or "GUILD")
        note:SetText(ArimLootDB.lootChat ~= "RAID" and not IsInGuild() and "Вы не в гильдии: пока сообщения идут в чат рейда."
            or "Объявление о розыгрыше всегда идёт в рейд: его должны видеть все, кто может участвовать.")
    end
end
refreshers[#refreshers+1] = function(t)
    local r = A.settings()
    local timerOn = ArimLootDB.timerOff ~= true
    orderPick:Set(timerOn and r.mode or "off")
    timeLabel:SetTextColor(A.rgb(timerOn and t.c.ink or t.c.btnOff))
    show(timeEdit, timerOn)
    lockCheck2:Set(r.epLock == true)
    if epgpCheck then
        local has = A.epgpReady()
        epgpCheck:Set(has and ArimLootDB.useEPGP ~= false); epgpCheck:SetOn(has)
        epgpNote:SetText(has and "Списание попадёт и в журнал EPGP. Если EPGP не готов, заметка правится напрямую."
            or "EPGP не загружен: заметка правится напрямую.")
    end
end

---------------------------------------------------------------- 2. the lot window and its looks
-- one tab: the skin, the size and what the lot window shows
local window, looksPage = newPage("Окно и вид", nil, nil, {rank = 60})
local looks = window
local cards = {}
local function preview()
    if not A.s and A.demo then A.demo(true) end
end
for i, style in ipairs(A.styles) do
    local c = CreateFrame("Button", nil, looks)
    c:SetWidth(CW); c:SetHeight(33)
    c.plate = ui.solid(c, "BACKGROUND"); c.plate:SetAllPoints(c)
    c.over = ui.solid(c, "HIGHLIGHT"); c.over:SetAllPoints(c)
    c.emblem = c:CreateTexture(nil, "ARTWORK")
    c.emblem:SetWidth(30); c.emblem:SetHeight(30)
    c.emblem:SetPoint("LEFT", c, "LEFT", 2, 0)
    ui.setEmblem(c.emblem, style.key)
    c.name = ui.line(c, "text", CW - 60)
    c.name:SetPoint("TOPLEFT", c, "TOPLEFT", 38, -3)
    c.name:SetText(style.name)
    c.note = ui.line(c, "small", CW - 60)
    c.note:SetPoint("TOPLEFT", c, "TOPLEFT", 38, -17)
    c.note:SetText(style.note)
    c.mark = ui.icon(c, "check", 14)
    c.mark:SetPoint("RIGHT", c, "RIGHT", -6, 0)
    c:SetScript("OnClick", function()
        ui.settle()
        PlaySound("igMainMenuOptionCheckBoxOn")
        A.setOpt("style", style.key)
        preview()
    end)
    looks:Row(c, 35)
    cards[i] = c
end
looks:Gap(5)
looks:Row(looks:Label("Масштаб окна"), 0)
local scaleSlider = ui.slider(looks, 170, 70, 140, 5, function(v) return v .. "%" end, function(v) A.setOpt("scale", v); preview() end)
looks:Row(scaleSlider, 25, CW - 170)
looks:Row(looks:Label("Непрозрачность фона"), 0)
local opacitySlider = ui.slider(looks, 170, 30, 100, 5, function(v) return v .. "%" end, function(v) A.setOpt("opacity", v); preview() end)
looks:Row(opacitySlider, 26, CW - 170)
-- the sign that stands for EP: the addon's own coins first, then icons of the game
looks:Row(looks:Label("Значок EP"), 19)
local markCells = {}
do
local MS, MG, MPER = 33, 6, 8
for i, m in ipairs(A.epMarks) do
    local b = CreateFrame("Button", nil, looks)
    b:SetWidth(MS); b:SetHeight(MS)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2); b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    ui.setMark(b.icon, m)
    b.rim = b:CreateTexture(nil, "OVERLAY")
    b.rim:SetTexture(A.media .. "iconborder"); b.rim:SetAllPoints(b)
    b.over = ui.solid(b, "HIGHLIGHT")
    b.over:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2); b.over:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    b.key, b.markName = m.key, m.name
    ui.tip(b, m.name, "Так EP отмечены в журнале, во всплывающих окнах и в шапке настроек.")
    b:SetScript("OnClick", function()
        ui.settle()
        PlaySound("igMainMenuOptionCheckBoxOn")
        A.setEPMark(m.key)
        -- how it looks where it matters most: a sample of the toast, without its sound
        if A.pointsToastDemo and A.pointsOn() and A.pointsOpt("toast") then A.pointsToastDemo(false, true) end
    end)
    place(b, looks, ((i - 1) % MPER) * (MS + MG), looks.y + math.floor((i - 1) / MPER) * (MS + MG))
    markCells[i] = b
end
looks:Gap(math.ceil(#A.epMarks / MPER) * (MS + MG) + 3)
end
window:Row(window:Label("Строк в колонке"), 0)
local rowsSlider = ui.slider(window, 170, 2, 8, 1, function(v) return tostring(v) end, function(v) A.setOpt("rows", v) end)
window:Row(rowsSlider, 24, CW - 170)
window:Rule()
-- both extras always ask for a second click
local halfW = math.floor(CW / 2)
local beatCheck = ui.check(window, "Кнопка «Перебить»", function(v) A.setOpt("beat", v) end)
local allinCheck = ui.check(window, "Кнопка All in", function(v) A.setOpt("allin", v and "confirm" or "off") end)
beatCheck:SetSpan(halfW - 4); allinCheck:SetSpan(halfW - 4)
place(beatCheck, window, 0, window.y); place(allinCheck, window, halfW + 4, window.y)
window:Gap(23)
local foldCheck = ui.check(window, "Открывать новый лот свёрнутым", function(v) A.setOpt("folded", v) end)
window:Row(foldCheck, 22)
local lockCheck = ui.check(window, "Закрепить окно на месте", function(v) ArimLootDB.locked = v end)
window:Row(lockCheck, 27)
local resetPos = ui.button(window, "Окно в центр экрана", function()
    A.resetPosition()
    A.print("Окно лота возвращено в центр экрана.")
end)
local demoBtn = ui.button(window, "Тестовый лот", function() if A.demo then A.demo() end end)
resetPos:SetWidth(halfW - 3); resetPos:SetHeight(22); demoBtn:SetWidth(CW - halfW - 3); demoBtn:SetHeight(22)
place(resetPos, window, 0, window.y); place(demoBtn, window, halfW + 3, window.y)
window:Gap(24)
refreshers[#refreshers+1] = function(t)
    local o = A.opt()
    for i, c in ipairs(cards) do
        local chosen = A.styles[i].key == o.style
        ui.tint(c.plate, chosen and t.c.accent or t.c.row, chosen and t.a.sel or (t.light and 0 or t.a.row))
        ui.tint(c.over, t.light and "3a2a1a" or "ffffff", .08)
        c.name:SetTextColor(A.rgb(chosen and t.c.gold or t.c.ink))
        c.note:SetTextColor(A.rgb(t.c.dim))
        show(c.mark, chosen); ui.tint(c.mark, t.c.accent, 1)
    end
    scaleSlider:Set(o.scale); opacitySlider:Set(o.opacity)
    local picked = A.epMark().key
    for _, b in ipairs(markCells) do
        local chosen = b.key == picked
        b.chosen = chosen
        ui.tint(b.rim, chosen and t.c.accent or "5a5a5a", 1)
        ui.tint(b.over, "ffffff", .14)
    end
    beatCheck:Set(o.beat); allinCheck:Set(o.allin ~= "off"); rowsSlider:Set(o.rows)
    foldCheck:Set(o.folded); lockCheck:Set(ArimLootDB.locked == true)
end

---------------------------------------------------------------- 4. alerts
local alerts = newPage("Оповещения", nil, nil, {rank = 50})
local soundCheck = ui.check(alerts, "Звук, когда открывается новый лот", function(v) A.setOpt("sound", v) end)
alerts:Row(soundCheck, 25)
local kitLabel = alerts:Label("Сигнал")
kitLabel:SetWidth(70)
alerts:Row(kitLabel, 0, 22)
local kitPick = ui.longPicker(alerts, CW - 120, A.soundOptions, function(key) A.setOpt("soundKey", key); A.playSound(key) end, A.playSound)
local kitPlay = ui.iconButton(alerts, "speaker", 18, function() A.playSound(A.opt().soundKey) end)
ui.tip(kitPlay, "Прослушать выбранный сигнал")
place(kitPick, alerts, 92, alerts.y - 2)
place(kitPlay, alerts, CW - 20, alerts.y)
alerts:Gap(28)
local outbidCheck = ui.check(alerts, "Звук, когда вашу ставку перебили", function(v) A.setOpt("outbid", v) end)
alerts:Row(outbidCheck, 24)
alerts:Rule()
local rrCheck = ui.check(alerts, "Не показывать RaidRoll во время лота", function(v) ArimLootDB.muteRaidRoll = v end)
alerts:Row(rrCheck, 23)
-- the edition with the EP module: a card when my own EP change
local toastCheck, toastSound, toastTry, toastFlip
if A.pointsToastDemo then
    alerts:Rule()
    toastCheck = ui.check(alerts, "Окно, когда мне начислили или сняли EP", function(v) A.pointsSetOpt("toast", v); refresh() end)
    alerts:Row(toastCheck, 23)
    toastSound = ui.check(alerts, "Со звуком монет", function(v) A.pointsSetOpt("toastSound", v) end)
    toastSound:SetSpan(150)
    alerts:Row(toastSound, 0, 22)
    toastTry = ui.button(alerts, "Показать пример", function()
        toastFlip = not toastFlip
        A.pointsToastDemo(not toastFlip)
    end)
    toastTry:SetWidth(120); toastTry:SetHeight(20)
    ui.tip(toastTry, "Как это выглядит", "Показывает пример окна: по очереди начисление и списание. Окно можно перетащить, место запомнится.")
    alerts:Row(toastTry, 24, CW - 120)
end
refreshers[#refreshers+1] = function(t)
    local o = A.opt()
    soundCheck:Set(o.sound); outbidCheck:Set(o.outbid)
    kitPick:Set(o.soundKey); kitPick:SetOn(o.sound); kitPlay:SetOn(o.sound)
    kitLabel:SetTextColor(A.rgb(o.sound and t.c.ink or t.c.btnOff))
    rrCheck:Set(ArimLootDB.muteRaidRoll ~= false)
    if toastCheck then
        local on = A.pointsOn()
        show(toastCheck, on); show(toastSound, on); show(toastTry, on)
        toastCheck:Set(A.pointsOpt("toast")); toastSound:Set(A.pointsOpt("toastSound"))
        toastSound:SetOn(A.pointsOpt("toast")); toastTry:SetOn(A.pointsOpt("toast"))
    end
end

---------------------------------------------------------------- 5. journal: items given and EP changes
-- One list for both: what was handed out (Journal.lua) and, in the edition with the EP module,
-- every award and deduction (Points.lua). Filters are one click each.
local journal = newPage("Журнал", nil, nil, {rank = 30})
A.journalPage = #pages
A.pointsLogPage = A.journalPage
local JROWS, JH = 7, 31
local jOffset, jList = 0, {}
local jFilter = {who = "all", kind = "*", days = 45, slot = "*", text = ""}
local function withEP() return A.pointsLogList ~= nil and A.pointsOn() end
local function jReset() jOffset = 0; refresh() end
local jSearch = ui.search(journal, CW - 26, "Игрок, предмет или причина", function(text) jFilter.text = text; jReset() end)
journal:Row(jSearch, 0)
local jSync = ui.iconButton(journal, "sync", 18, function(self)
    if A.journalRequest(45) then
        if withEP() then A.pointsRequest(jFilter.days) end
        A.print("Журнал запрошен у гильдии: те, кто выдавал вещи или менял EP и сейчас в сети, пришлют свои записи.")
        self.cool = GetTime() + 20; self:SetOn(false)
    else
        A.print("Журналом делятся внутри гильдии, а вы сейчас не в гильдии.")
    end
end)
ui.tip(jSync, "Запросить журнал у гильдии", "")
journal:Row(jSync, 26, CW - 20)
-- the button comes back by itself when its pause is over, not only when something redraws the page
ticking[#ticking+1] = function()
    if jSync.cool and GetTime() > jSync.cool then jSync.cool = nil; jSync:SetOn(true) end
end
local jWho = ui.segments(journal, {
    {"all", "Все", 44, "Записи всей гильдии"},
    {"me", "Я", 32, "Только мои", "Что получил я и что начислили или сняли у меня, включая моих альтов."}},
    function(v) jFilter.who = v; jReset() end)
local jKind = ui.segments(journal, {
    {"*", "Всё", 44, "Вещи и изменения EP"},
    {"items", "Вещи", 54, "Только выданные вещи"},
    {"plus", "+ EP", 56, "Только начисления EP"},
    {"minus", "- EP", 54, "Только списания EP", "Штрафы, списания и вещи, купленные за EP."}},
    function(v) jFilter.kind = v; jReset() end)
-- a short upright stroke between the two groups: whose records | what kind of records
local jSplit = ui.solid(journal, "ARTWORK")
jSplit:SetWidth(1); jSplit:SetHeight(14)
place(jWho, journal, 0, journal.y); place(jSplit, journal, 85, journal.y + 3); place(jKind, journal, CW - 214, journal.y)
journal:Gap(25)
-- the period, and next to it which guild's records
local half = math.floor((CW - 5) / 2)
local jDays = ui.dropdown(journal, half, {{7, "Последние 7 дней"}, {45, "Последние 45 дней"}, {365, "За год"}}, function(v) jFilter.days = v; jReset() end)
local mineCheck = ui.check(journal, "Только моя гильдия", function(v) ArimLootDB.logAll = not v; jReset() end)
ui.tip(mineCheck, "Только моя гильдия", "Без галочки видны и выдачи, записанные, пока вы были в другой гильдии или вне гильдии.")
mineCheck:SetSpan(CW - half - 9)
place(jDays, journal, 0, journal.y); place(mineCheck, journal, half + 9, journal.y + 2)
journal:Gap(25)
-- the kind of item (only where items alone are listed) and how many records there are
local jSlot = ui.dropdown(journal, half, A.journalSlots, function(v) jFilter.slot = v; jReset() end)
journal:Row(jSlot, 0)
local jCount = ui.line(journal, "small", 130)
jCount:SetJustifyH("RIGHT")
journal:Row(jCount, 25, CW - 130)
local jEmpty = ui.text(journal, "small")
jEmpty:SetWidth(CW); jEmpty:SetJustifyH("LEFT")
place(jEmpty, journal, 2, journal.y + 4)
local autoText = {A="списано автоматически", N="EP не списано", F="без EP", U="списание не подтверждено",
    R="получатель не подтверждён, EP не снимались"}
local classHex = ui.classHex
local function whom(e)
    if e.scope == "R" then return "Весь рейд" end
    if e.scope == "G" then return "Вся гильдия" end
    return e.who or "?"
end
-- the two journals in one list, newest first (each comes already sorted)
local function jBuild()
    local me = jFilter.who == "me"
    local items, eps = {}, {}
    -- the kind of item is asked for where only items are listed
    local bySlot = jFilter.kind == "items" or not withEP()
    if jFilter.kind ~= "plus" then
        items = A.journalList({mine = ArimLootDB.logAll ~= true, days = jFilter.days, text = jFilter.text,
            slot = bySlot and jFilter.slot or "*", me = me, paid = jFilter.kind == "minus"})
    end
    if withEP() and jFilter.kind ~= "items" then
        eps = A.pointsLogList({days = jFilter.days, kind = jFilter.kind, text = jFilter.text, mine = me})
    end
    if not eps[1] then return items end
    local out, i, k = {}, 1, 1
    while items[i] or eps[k] do
        local a, b = items[i], eps[k]
        if a and (not b or a.t >= b.t) then out[#out + 1] = a; i = i + 1 else out[#out + 1] = b; k = k + 1 end
    end
    return out
end
local function jScroll(_, delta)
    local n = math.max(0, math.min(#jList - JROWS, jOffset - delta))
    if n ~= jOffset then jOffset = n; refresh() end
end
local function jTip(self)
    local e = self.entry
    if not e then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local function row(k, v) GameTooltip:AddDoubleLine(k, v, .82, .86, .89, 1, 1, 1) end
    if e.scope then
        GameTooltip:SetText(A.pointsAmountText(e) .. "  " .. whom(e))
        if e.main then row("Мейн", e.main) end
        if e.reason and e.reason ~= "" then row("Причина", e.reason) end
        row("Кто изменил", e.by)
        row("Когда", date("%d.%m.%Y %H:%M", e.t))
        if e.scope ~= "P" then row("Затронуто игроков", tostring(e.n or 0)) end
        if e.pct or e.scope ~= "P" then row("Всего EP", A.pointsSigned(e.sum or 0)) end
        if A.pointsAsked(e) then row("Назначено", A.pointsSigned(e.amount) .. " EP: на балансе было меньше") end
        if e.ep then row("Стало у игрока", A.money(e.ep) .. " EP") end
        row("Состояние", e.state == "A" and "записано" or "не подтверждено, сверьте заметки")
        if e.cut then row("Операция", "записана не всем: часть игроков пропущена") end
        if e.undo then row("Это", "отмена предыдущего изменения") end
        if e.imp then row("Источник", "перенесено из журнала EPGP") end
        if e.names and e.names ~= "" then GameTooltip:AddLine((e.names:gsub(" ", ", ")), .82, .86, .89, true) end
    else
        GameTooltip:SetHyperlink(A.journalLink(e))
        if GameTooltip:NumLines() == 0 then GameTooltip:AddLine("|cff" .. e.color .. e.name .. "|r") end
        GameTooltip:AddLine(" ")
        row("Получил", "|cff" .. classHex(A.journalClass(e, "whoClass"), {c={ink="ffffff"}}) .. e.who .. "|r")
        row("Выдал", "|cff" .. classHex(A.journalClass(e, "byClass"), {c={ink="ffffff"}}) .. e.by .. "|r")
        row("Когда", date("%d.%m.%Y %H:%M", e.t))
        row("Откуда", e.src == "S" and "из сумки ведущего" or "с босса")
        if e.roll then row("Ролл", tostring(e.roll)) end
        row("Цена", e.price > 0 and (A.money(e.price) .. " EP") or "бесплатно")
        row("Списание", autoText[e.auto] or "?")
        row("EP после выдачи", e.ep and A.money(e.ep) or "неизвестно")
        if e.guild and e.guild ~= "" then row("Гильдия", e.guild) end
        GameTooltip:AddLine("Shift — сравнить, Shift + щелчок — ссылка в чат.", .6, .6, .6, true)
    end
    GameTooltip:Show()
end
local jRows = {}
for i = 1, JROWS do
    local b = CreateFrame("Button", nil, journal)
    b:SetWidth(CW - 5); b:SetHeight(JH - 1)
    b.plate = ui.solid(b, "BACKGROUND"); b.plate:SetAllPoints(b)
    b.over = ui.solid(b, "HIGHLIGHT"); b.over:SetAllPoints(b)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetWidth(23); b.icon:SetHeight(23)
    b.icon:SetPoint("LEFT", b, "LEFT", 4, 0)
    b.icon:SetTexCoord(.07, .93, .07, .93)
    b.rim = b:CreateTexture(nil, "OVERLAY")
    b.rim:SetTexture(A.media .. "iconborder")
    b.rim:SetWidth(26); b.rim:SetHeight(26)
    b.rim:SetPoint("CENTER", b.icon, "CENTER", 0, 0)
    -- an EP change has no item: the mark of EP stands in the icon's place, its rim in the
    -- colour of the sign
    b.price = ui.text(b, "num")
    b.price:SetJustifyH("RIGHT")
    b.price:SetPoint("TOPRIGHT", b, "TOPRIGHT", -5, -3)
    b.item = ui.line(b, "text", 100)
    b.item:SetPoint("TOPLEFT", b, "TOPLEFT", 33, -2)
    b.meta = ui.line(b, "small", CW - 43)
    b.meta:SetPoint("TOPLEFT", b, "TOPLEFT", 33, -16)
    b:EnableMouseWheel(true); b:SetScript("OnMouseWheel", jScroll)
    ui.bindItemTip(b, jTip)
    b:SetScript("OnClick", function(self)
        local e = self.entry
        if e and not e.scope and HandleModifiedItemClick then HandleModifiedItemClick(A.journalLink(e)) end
    end)
    journal:Row(b, JH)
    jRows[i] = b
end
local jTrack = ui.solid(journal, "ARTWORK"); jTrack:SetWidth(2)
local jThumb = ui.solid(journal, "OVERLAY"); jThumb:SetWidth(2)
journal:EnableMouseWheel(true); journal:SetScript("OnMouseWheel", jScroll)
refreshers[#refreshers+1] = function(t)
    if current ~= A.journalPage then return end
    if jSync.cool and GetTime() > jSync.cool then jSync.cool = nil; jSync:SetOn(true) end
    local ep = withEP()
    -- without the EP module there are only items: nothing to choose between
    if not ep and jFilter.kind ~= "items" then jFilter.kind = "*" end
    show(jKind, ep); show(jSplit, ep)
    ui.tint(jSplit, t.c.dim, .6)
    jWho:Set(jFilter.who); jKind:Set(jFilter.kind)
    mineCheck:Set(ArimLootDB.logAll ~= true)
    jDays:Set(jFilter.days); jSlot:Set(jFilter.slot)
    show(jSlot, jFilter.kind == "items" or not ep)
    local givers = A.trustedGivers()
    jSync.tipBody = "Те, кто сейчас в сети, пришлют свои записи: выдачи за 45 дней" .. (ep and " и изменения EP за выбранный срок" or "") .. ". " ..
        (givers and ("Записи принимаются только от: " .. givers .. ".")
            or "Записи принимаются от любого согильдийца. Чтобы ограничить список ведущих, добавьте в информацию гильдии строку «ArimLoot: ник, ник».")
    jList = jBuild()
    jOffset = math.max(0, math.min(jOffset, #jList - JROWS))
    jCount:SetText(#jList > JROWS and ((jOffset + 1) .. "-" .. (jOffset + JROWS) .. " из " .. #jList) or (#jList > 0 and ("записей: " .. #jList) or ""))
    jCount:SetTextColor(A.rgb(t.c.dim))
    local filtered = jFilter.text ~= "" or (jFilter.slot ~= "*" and (jFilter.kind == "items" or not ep)) or jFilter.days < 45
        or jFilter.who ~= "all" or jFilter.kind ~= "*"
    jEmpty:SetText(filtered and "Под эти условия записей нет."
        or ("Записей пока нет. Сюда попадает каждая выдача через Arim Loot" .. (ep and " и каждое начисление или списание EP" or "")
            .. ", записи сами расходятся по гильдии."))
    jEmpty:SetTextColor(A.rgb(t.c.dim))
    show(jEmpty, #jList == 0)
    local dim = "|cff" .. t.c.dim
    for i, b in ipairs(jRows) do
        local e = jList[i + jOffset]
        local previous = b.entry
        b.entry = e
        show(b, e)
        if e and e ~= previous then ui.refreshItemTip(b) end
        if e and e.scope then
            -- an award or a deduction of EP
            local plus = (e.sum or 0) >= 0
            local tone = e.state ~= "A" and t.c.dim or (plus and t.c.good or t.c.warn)
            ui.setMark(b.icon)
            b.icon:SetDesaturated(e.state ~= "A")
            ui.tint(b.rim, tone, 1)
            local amount = A.pointsAmountText(e)
            if e.pct and e.scope == "P" and e.sum then amount = amount .. " (" .. A.pointsSigned(e.sum) .. ")" end
            b.price:SetText(amount); b.price:SetTextColor(A.rgb(tone))
            local who = whom(e)
            if e.scope == "P" then who = "|cff" .. classHex(A.classByName(e.who), t) .. who .. "|r" end
            b.item:SetText(who .. (e.main and (" " .. dim .. "> " .. e.main .. "|r") or ""))
            b.item:SetTextColor(A.rgb(t.c.ink))
            b.item:SetWidth(CW - 50 - b.price:GetStringWidth())
            local reason = (e.reason and e.reason ~= "") and e.reason or "без причины"
            b.meta:SetText(dim .. date("%d.%m %H:%M", e.t) .. "|r  " .. reason .. "  " .. dim .. "от " .. e.by
                .. (e.scope ~= "P" and (", игроков: " .. (e.n or 0)) or "") .. (e.state ~= "A" and ", не подтверждено" or "") .. "|r")
            b.meta:SetTextColor(A.rgb(t.c.ink))
            ui.tint(b.plate, t.c.row, t.light and .07 or t.a.row)
            ui.tint(b.over, t.light and "3a2a1a" or "ffffff", .08)
        elseif e then
            -- an item handed out
            local r, g, bl = A.rgb(e.color)
            b.icon:SetTexture(GetItemIcon(e.item) or "Interface\\Icons\\INV_Misc_QuestionMark")
            b.icon:SetTexCoord(.07, .93, .07, .93)
            b.icon:SetDesaturated(false)
            b.rim:SetVertexColor(r, g, bl, 1)
            if t.light then r, g, bl = r * .55, g * .55, bl * .55 end
            local charged = e.auto == "A" or e.auto == "U"
            if e.roll and e.price == 0 then b.price:SetText("ролл " .. e.roll)
            else b.price:SetText(e.price > 0 and ((charged and "-" or "") .. A.money(e.price) .. " EP") or "без EP") end
            b.price:SetTextColor(A.rgb(e.auto == "A" and t.c.ink or (e.price > 0 and t.c.warn or t.c.dim)))
            b.item:SetText(e.name); b.item:SetTextColor(r, g, bl)
            b.item:SetWidth(CW - 50 - b.price:GetStringWidth())
            b.meta:SetText(dim .. date("%d.%m %H:%M", e.t) .. "|r  |cff" .. classHex(A.journalClass(e, "whoClass"), t) .. e.who ..
                "|r  " .. dim .. "от|r |cff" .. classHex(A.journalClass(e, "byClass"), t) .. e.by .. "|r" .. dim .. (e.src == "S" and ", сумка" or ", босс")
                .. (e.auto == "U" and ", списание не подтверждено" or e.auto == "R" and ", получатель не подтверждён" or "") .. "|r")
            b.meta:SetTextColor(A.rgb(t.c.dim))
            ui.tint(b.plate, t.c.row, t.light and .07 or t.a.row)
            ui.tint(b.over, t.light and "3a2a1a" or "ffffff", .08)
        end
    end
    local over = #jList > JROWS
    show(jTrack, over); show(jThumb, over)
    if over then
        local hgt = JROWS * JH - 1
        local part = math.max(10, hgt * JROWS / #jList)
        jTrack:ClearAllPoints(); jTrack:SetPoint("TOPRIGHT", jRows[1], "TOPRIGHT", 5, 0); jTrack:SetHeight(hgt)
        jThumb:ClearAllPoints(); jThumb:SetPoint("TOPRIGHT", jRows[1], "TOPRIGHT", 5, -(hgt - part) * jOffset / (#jList - JROWS)); jThumb:SetHeight(part)
        ui.tint(jTrack, t.light and "3a2a1a" or "000000", .35); ui.tint(jThumb, t.c.accent, .95)
    end
end
A.journalChanged = function() if s:IsShown() and current == A.journalPage then refresh() end end
-- from the EP toast: the journal on what is mine
A.journalShowMine = function()
    jFilter.who, jFilter.kind, jOffset = "me", "*", 0
    if jFilter.text ~= "" then jSearch:SetText("") end
    A.showSettings(A.journalPage)
end
A.pointsLogChanged = A.journalChanged

---------------------------------------------------------------- the EP module's pages
-- PointsUI.lua (the edition with its own EP module) builds the page «EP» here.
if A.pointsPages then
    A.pointsPages({newPage = newPage, refreshers = refreshers, refresh = refresh, CW = CW, leaving = s.leaving,
        isCurrent = function(i) return current == i end, isShown = function() return s:IsShown() end})
end

---------------------------------------------------------------- 6. wishlist
-- The list is kept by Arim Armory (the star of an item in its item picker adds it); here it
-- is shown, with where each item drops and what was got, and the star of a row takes the
-- item off (a second click puts it back while the page is open). Behind the gear: how a wished item
-- sounds and glows. Without Arim Armory there is no list: the page says so.
local wish = newPage("Список желаний", nil, nil, {rank = 40})
A.wishPage = #pages
local MAXROWS, WH = 10, 30
local wView = "list"
local wRows, wList, wN, wOffset, wDirty, holdRows = {}, {}, 0, 0, true, false
local removed = {}                      -- taken off here: kept on screen (and where it was) for an undo
A.wishListChanged = function()
    if not holdRows then wDirty = true end
    if s:IsShown() and current == A.wishPage then refresh() end
end
local wHead = ui.line(wish, "small", CW - 28)
place(wHead, wish, 0, 4)
local wGear = ui.button(wish, "", function()
    wView = wView == "options" and "list" or "options"
    ui.closeDropdowns()
    wOffset, wDirty = 0, true
    refresh()
end)
wGear:SetWidth(21); wGear:SetHeight(21); wGear:SetChoice(); wGear:SetGlyph("gear", 13)
place(wGear, wish, CW - 21, 0)
ui.tip(wGear, "Звук и свечение", "Как звучит и светится лот с вещью из вашего списка.")
local LIST_Y = 26
local wEmpty = ui.text(wish, "small")
wEmpty:SetWidth(CW - 12); wEmpty:SetJustifyH("LEFT")
local function wScroll(_, delta)
    local n = math.max(0, math.min(wN - MAXROWS, wOffset - delta))
    if n ~= wOffset then wOffset = n; refresh() end
end
-- rows are made the first time the tab opens: nobody pays for them otherwise
local function buildRows()
    for i = 1, MAXROWS do
        local b = CreateFrame("Button", nil, wish)
        b:SetWidth(CW - 5); b:SetHeight(WH - 1)
        b.plate = ui.solid(b, "BACKGROUND"); b.plate:SetAllPoints(b)
        b.over = ui.solid(b, "HIGHLIGHT"); b.over:SetAllPoints(b)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetWidth(22); b.icon:SetHeight(22)
        b.icon:SetPoint("LEFT", b, "LEFT", 4, 0)
        b.icon:SetTexCoord(.07, .93, .07, .93)
        b.rim = b:CreateTexture(nil, "OVERLAY")
        b.rim:SetTexture(A.media .. "iconborder")
        b.rim:SetWidth(25); b.rim:SetHeight(25)
        b.rim:SetPoint("CENTER", b.icon, "CENTER", 0, 0)
        b.item = ui.line(b, "text", CW - 60)
        b.item:SetPoint("TOPLEFT", b, "TOPLEFT", 31, -1)
        b.meta = ui.line(b, "small", CW - 60)
        b.meta:SetPoint("TOPLEFT", b, "TOPLEFT", 31, -15)
        -- the star takes the item off the list (Arim Armory keeps it); again - back on
        b.star = ui.iconButton(b, "star", 18, function(self)
            local e = self:GetParent().entry
            local W = ArimArmory and ArimArmory.wish
            if not e or not W then return end
            holdRows = true
            if removed[e] then W.restore(e, removed[e]); removed[e] = nil
            else
                for i, x in ipairs(A.wishItems()) do if x == e then removed[e] = i end end
                W.remove(e)
            end
            holdRows = false
            refresh()
        end)
        b.star:SetPoint("RIGHT", b, "RIGHT", -4, 0)
        b:EnableMouseWheel(true); b:SetScript("OnMouseWheel", wScroll)
        ui.bindItemTip(b, function(self)
            local e, id = self.entry, self.id
            if not (e or id) then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if id then GameTooltip:SetHyperlink("item:" .. id)
            else
                GameTooltip:SetText(e.name)
                GameTooltip:AddLine("Добавлено по названию: подсветится любая вещь с таким именем.", .82, .86, .89, true)
            end
            if e and e.seenN then GameTooltip:AddLine("Выпадала при вас: " .. e.seenN .. ", последний раз " .. date("%d.%m %H:%M", e.seen), .82, .86, .89) end
            if id then GameTooltip:AddLine("Shift — сравнить, Shift + щелчок — ссылка в чат, Ctrl + щелчок — примерить.", .6, .6, .6, true) end
            GameTooltip:AddLine("Звезда справа убирает из списка. Добавить - звездочкой в Arim Armory.", .6, .6, .6)
            GameTooltip:Show()
        end)
        b:SetScript("OnClick", function(self)
            local link = self.id and A.wishLink(self.id, self.name)
            if link and (IsShiftKeyDown() or IsControlKeyDown()) and HandleModifiedItemClick then return HandleModifiedItemClick(link) end
        end)
        wRows[i] = b
    end
end
local wTrack = ui.solid(wish, "ARTWORK"); wTrack:SetWidth(2)
local wThumb = ui.solid(wish, "OVERLAY"); wThumb:SetWidth(2)
wish:EnableMouseWheel(true); wish:SetScript("OnMouseWheel", wScroll)
-- The page is as tall as its list, so nothing gapes under three items. (The window itself is
-- never shorter than the column of tabs on its left.)
wish.fits = true
local OPTIONS_H = 244                   -- what stands behind the gear
local wFoot = ui.line(wish, "small", CW - 74)
local wCount = ui.line(wish, "small", 70)
wCount:SetJustifyH("RIGHT")
local function wishTall(body)           -- body: the height of what stands under the header line
    local foot = LIST_Y + body + 4
    place(wFoot, wish, 0, foot); place(wCount, wish, CW - 70, foot)
    wish.y = foot + 16
end
wishTall(MAXROWS * WH)

-- behind the gear: sound, colour and glow of a wished item (made on the first click)
local wo, oSound, oKit, oPlay, oKitLabel, oBright, oSize, oAnim, oShare, oTip
local swatches = {}
local function buildOptions()
local was = building
building = A.wishPage
wo = CreateFrame("Frame", nil, wish)
place(wo, wish, 0, LIST_Y); wo:SetWidth(CW); wo:SetHeight(OPTIONS_H)
local oy = 2
local function olabel(text, y)
    local l = ui.line(wo, "text", 130)
    l:SetText(text)
    place(l, wo, 0, y)
    refreshers[#refreshers + 1] = function(t) l:SetTextColor(A.rgb(t.c.ink)) end
    if A.theme then l:SetTextColor(A.rgb(A.theme.c.ink)) end
    return l
end
oSound = ui.check(wo, "Свой звук вместо обычного", function(v) A.setWishOpt("sound", v) end)
oSound:SetSpan(CW); place(oSound, wo, 0, oy); oy = oy + 24
oKitLabel = olabel("Сигнал", oy + 2)
oKit = ui.longPicker(wo, CW - 120, A.soundOptions, function(key) A.setWishOpt("soundKey", key); A.playSound(key) end, A.playSound)
place(oKit, wo, 92, oy)
oPlay = ui.iconButton(wo, "speaker", 18, function() A.playSound(A.wishOpt().soundKey) end)
ui.tip(oPlay, "Прослушать выбранный сигнал")
place(oPlay, wo, CW - 20, oy + 1); oy = oy + 30
olabel("Цвет", oy + 1)
local swW = math.floor((CW - 92 - 5 * 4) / 6)
for i, c in ipairs(A.wishColors) do
    local b = CreateFrame("Button", nil, wo)
    b:SetWidth(swW); b:SetHeight(18)
    place(b, wo, 92 + (i - 1) * (swW + 4), oy)
    b.edge = ui.solid(b, "BACKGROUND"); b.edge:SetAllPoints(b)
    b.fill = ui.solid(b, "BORDER")
    b.fill:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2); b.fill:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    b.mark = ui.icon(b, "check", 12, "OVERLAY")
    b.mark:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.key, b.hex = c[1], c[2]
    ui.tip(b, c[3])
    b:SetScript("OnClick", function() PlaySound("igMainMenuOptionCheckBoxOn"); A.setWishOpt("color", c[1]) end)
    swatches[i] = b
end
oy = oy + 27
olabel("Яркость свечения", oy)
oBright = ui.slider(wo, 170, 20, 100, 5, function(v) return v .. "%" end, function(v) A.setWishOpt("bright", v) end)
place(oBright, wo, CW - 170, oy); oy = oy + 25
olabel("Размер свечения", oy)
oSize = ui.slider(wo, 170, 6, 26, 2, function(v) return tostring(v) end, function(v) A.setWishOpt("size", v) end)
place(oSize, wo, CW - 170, oy); oy = oy + 25
olabel("Анимация", oy + 2)
oAnim = ui.dropdown(wo, 170, A.wishAnims, function(v) A.setWishOpt("anim", v) end)
place(oAnim, wo, CW - 170, oy); oy = oy + 28
local oRule = ui.divider(wo); oRule:SetWidth(CW)
place(oRule, wo, 0, oy); oy = oy + 9
oShare = ui.check(wo, "Показывать рейду, что вещь у меня в списке", function(v) A.setWishOpt("share", v) end)
oShare:SetSpan(CW); place(oShare, wo, 0, oy); oy = oy + 21
oTip = ui.check(wo, "В подсказке предмета писать, где он падает", function(v) A.setWishOpt("tip", v) end)
oTip:SetSpan(CW); place(oTip, wo, 0, oy); oy = oy + 27
local oHalf = math.floor((CW - 6) / 2)
local oDemo = ui.button(wo, "Пример лота", function() if A.demo then A.demo(false, true) end end)
oDemo:SetWidth(oHalf); oDemo:SetHeight(22)
ui.tip(oDemo, "Пример лота", "Тестовый лот с вещью из списка, со звуком. Виден только вам.")
place(oDemo, wo, 0, oy)
local oToast = ui.button(wo, "Пример «Выпало»", function()
    local id
    for _, e in ipairs(A.wishItems()) do if e.id and not e.got then id = e.id; break end end
    local o = A.wishOpt()
    if o.sound then A.playSound(o.soundKey) end
    A.wishToast({id or 49623})
end)
oToast:SetWidth(CW - oHalf - 6); oToast:SetHeight(22)
ui.tip(oToast, "Пример окошка «Выпало»", "Так выглядит сообщение, когда вещь из списка выпала с босса.")
place(oToast, wo, oHalf + 6, oy)
building = was
end
-- while the gear view is open a silent lot shows every change at once
local function glowPreview()
    local lot = A.s
    if lot and not lot.localControls then return end
    if lot and not lot.localControls.preview then return end
    if lot and lot.wish then return end
    if lot then A.endRound() end
    if A.demo then A.demo(true, true) end
end

local function listRows()
    wN = 0
    for _, e in ipairs(A.wishItems()) do if type(e) == "table" and not e.got then wN = wN + 1; wList[wN] = e end end
    for _, e in ipairs(A.wishItems()) do if type(e) == "table" and e.got then wN = wN + 1; wList[wN] = e end end
    -- rows taken off a moment ago stay where they were, so a slip can be undone
    for e in pairs(removed) do wN = wN + 1; wList[wN] = e end
    for i = wN + 1, #wList do wList[i] = nil end
end
refreshers[#refreshers + 1] = function(t)
    if not wRows[1] then buildRows() end
    local o = A.wishOpt()
    local options = wView == "options"
    wGear:SetPrimary(options)
    if options and not wo then buildOptions() end
    if wo then show(wo, options) end
    local armory = A.wishSource()
    local mine = 0
    for _, e in ipairs(A.wishItems()) do if type(e) == "table" and not e.got then mine = mine + 1 end end
    wHead:SetText(options and "Звук и свечение вещи из списка" or not armory and "Список желаний: нужен Arim Armory"
        or (mine > 0 and ("Вещи из Arim Armory: " .. mine) or "Вещи из Arim Armory"))
    wHead:SetTextColor(A.rgb(armory and t.c.dim or t.c.warn))
    if options then
        for _, b in ipairs(wRows) do b:Hide() end
        show(wEmpty, false); show(wTrack, false); show(wThumb, false)
        wFoot:SetText(""); wCount:SetText("")
        oSound:Set(o.sound); oKit:Set(o.soundKey); oKit:SetOn(o.sound); oPlay:SetOn(o.sound)
        oKitLabel:SetTextColor(A.rgb(o.sound and t.c.ink or t.c.btnOff))
        for _, b in ipairs(swatches) do
            local chosen = b.key == o.color
            ui.tint(b.fill, b.hex, 1)
            ui.tint(b.edge, chosen and "ffffff" or "000000", chosen and 1 or .8)
            show(b.mark, chosen); ui.tint(b.mark, "000000", .85)
        end
        oBright:Set(o.bright); oSize:Set(o.size); oAnim:Set(o.anim)
        oShare:Set(o.share); oTip:Set(o.tip)
        wish.y = LIST_Y + OPTIONS_H
        glowPreview()
        return
    end
    if wDirty then wDirty = false; listRows() end
    wOffset = math.max(0, math.min(wOffset, wN - MAXROWS))
    wCount:SetText(wN > MAXROWS and ((wOffset + 1) .. "-" .. (wOffset + MAXROWS) .. " из " .. wN) or "")
    wCount:SetTextColor(A.rgb(t.c.dim))
    if not armory then
        wEmpty:SetText("Список желаний ведется в аддоне Arim Armory, а его нет или он выключен. Установите Arim Armory: вещи добавляются звездочкой в окне выбора предмета, а здесь видно, что в списке, что выпадало и что получено.")
    else
        wEmpty:SetText("Список пуст. Вещи добавляются в Arim Armory: звездочка у вещи в окне выбора предмета или «В списке желаний» в меню слота (правый щелчок по значку).")
    end
    wEmpty:SetTextColor(A.rgb(armory and t.c.dim or t.c.ink))
    place(wEmpty, wish, 4, LIST_Y + 6)
    show(wEmpty, wN == 0)
    local rowsShown = math.min(wN, MAXROWS)
    wishTall(rowsShown > 0 and rowsShown * WH or math.max(40, math.ceil(wEmpty:GetStringHeight() or 0) + 14))
    local dim = "|cff" .. t.c.dim
    for i, b in ipairs(wRows) do
        local n = i + wOffset
        local on = n <= wN
        show(b, on)
        local previous, previousId = b.entry, b.id
        b.entry, b.id, b.name = nil, nil, nil
        if on then
            place(b, wish, 0, LIST_Y + (i - 1) * WH)
            local e = wList[n]
            local id = e.id
            local name, q
            if id then name, q = A.itemFacts(id, e.name) else name, q = e.name, 4 end
            name = name or ("предмет " .. tostring(id))
            local where = A.wishWhere(e)
            local meta = where and where ~= "" and where or (id and "узнаётся по ID и названию" or "любая вещь с таким названием")
            if removed[e] then meta = "|cff" .. t.c.warn .. "убрано из списка, звезда вернёт|r"
            elseif e.got then meta = meta .. dim .. ",|r |cff" .. t.c.good .. "получено " .. date("%d.%m", e.got) .. "|r"
            elseif e.seenN then meta = meta .. dim .. ", выпадала: " .. e.seenN .. "|r" end
            b.entry, b.id, b.name = e, id, name
            if e ~= previous or id ~= previousId then ui.refreshItemTip(b) end
            local cr, cg, cb = A.rgb(A.qualityHex[q or 4] or "a335ee")
            b.icon:SetTexture(id and GetItemIcon(id) or "Interface\\Icons\\INV_Misc_QuestionMark")
            b.rim:SetVertexColor(cr, cg, cb, 1)
            if e.got or removed[e] then cr, cg, cb = cr * .55, cg * .55, cb * .55 end
            b.item:SetText(name); b.item:SetTextColor(cr, cg, cb)
            b.meta:SetText(meta); b.meta:SetTextColor(A.rgb(t.c.dim))
            b.star:SetIcon(removed[e] and "staroff" or "star")
            b.star.hex = (not removed[e] and not e.got) and o.hex or nil
            b.star:refresh()
            ui.tip(b.star, removed[e] and "Вернуть в список" or "Убрать из списка")
            ui.tint(b.plate, t.c.row, t.light and .07 or t.a.row)
            ui.tint(b.over, t.light and "3a2a1a" or "ffffff", .08)
        end
    end
    local over = wN > MAXROWS
    show(wTrack, over); show(wThumb, over)
    if over then
        local hgt = MAXROWS * WH - 1
        local part = math.max(10, hgt * MAXROWS / wN)
        wTrack:ClearAllPoints(); wTrack:SetPoint("TOPRIGHT", wRows[1], "TOPRIGHT", 5, 0); wTrack:SetHeight(hgt)
        wThumb:ClearAllPoints(); wThumb:SetPoint("TOPRIGHT", wRows[1], "TOPRIGHT", 5, -(hgt - part) * wOffset / (wN - MAXROWS)); wThumb:SetHeight(part)
        ui.tint(wTrack, t.light and "3a2a1a" or "000000", .35); ui.tint(wThumb, t.c.accent, .95)
    end
    wFoot:SetText(armory and "Подсветится при выпадении и на розыгрыше." or "")
    wFoot:SetTextColor(A.rgb(t.c.dim))
end
-- closing the settings forgets the scroll and the view
local function wishClosed()
    wView, wN, wOffset, wDirty, removed = "list", 0, 0, true, {}
    for i = #wList, 1, -1 do wList[i] = nil end
    for _, b in ipairs(wRows) do b.entry, b.id, b.name = nil, nil, nil end
end

---------------------------------------------------------------- 6a. EP of the guild
-- For a raider: everyone who has EP, the richest first, and a search by name. (Whoever runs the
-- raid has the page «EP» in this place.) An alt is not a row of its own - its EP are the main's -
-- but a search for the alt's name finds the main. The search also finds those with no EP yet.
-- Whoever runs the raid and may write officer notes also gives and takes EP here (3.4.0): one sum
-- and one reason above the list, «-» and «+» in every row, one click each, like in the raid's
-- window. All of it goes through A.pointsChange: the queue, the journal, the toast, the undo.
do
-- whoever runs the raid has no tab for it, but opens it with a button on the page «EP»
local guild = newPage("EP гильдии", nil, function() return A.role() == "leader" end,
    {rank = 20, via = function() return A.pointsPage end})
A.guildPage = #pages
guild.fits = true
local GROWS, GH = 12, 21
local gAll, gList, gOffset, gText, gBuilt, gDirty, gWith = {}, {}, 0, "", -100, true, 0
local gSearch = ui.search(guild, CW, "Поиск по нику", function(text) gText = text; gOffset = 0; refresh() end)
guild:Row(gSearch, 26)
local GLIST_Y = guild.y
-- the fields and buttons of a change; nil in the edition without the EP module
local pay = A.pointsChange and {on = false} or nil
if pay then
    pay.label = guild:Label("Сумма"); pay.label:SetWidth(42)
    place(pay.label, guild, 0, GLIST_Y + 3)
    pay.sum = ui.edit(guild, 72, 7, function(v)
        if v and v >= 1 and v % 1 == 0 then A.pointsSetOpt("one", v); return v end
    end)
    pay.sum.range = "целое число от 1"
    place(pay.sum, guild, 44, GLIST_Y)
    pay.reason = ui.input(guild, CW - 122, "Причина (необязательно)", 40)
    place(pay.reason, guild, 122, GLIST_Y)
    pay.why = ui.text(guild, "small")               -- why there are no buttons
    pay.why:SetWidth(CW); pay.why:SetJustifyH("LEFT")
    place(pay.why, guild, 0, GLIST_Y + 1)
    pay.undo = ui.button(guild, "Отменить", function()
        local ok, err = A.pointsUndo()
        if not ok then A.print(err) end
    end)
    pay.undo:SetWidth(84); pay.undo:SetHeight(20)
    pay.state = ui.line(guild, "small", CW - 92)
    -- a reason typed for one player must not stick to somebody else's change the next day
    s.leaving[#s.leaving + 1] = function() pay.reason:Set("") end
end
-- While the cursor is over the page the rows keep their places. A change moves its player up or
-- down the list, and the next click would meet somebody else there.
local function gHeld() return pay and pay.on and guild.IsMouseOver and guild:IsMouseOver() end
-- A row is reused for whoever stands at its place: the change goes to the player the button showed
-- when it was pressed, and if another one stands there by the release, to nobody.
local function gPressed(self)
    local e = self:GetParent().entry
    self.pressedFor = e and e.name
end
local function gChange(self)
    local e, was = self:GetParent().entry, self.pressedFor
    self.pressedFor = nil
    if not e or not pay.on then return end
    if was and was ~= e.name then
        return A.print("Список сдвинулся под курсором: кнопка была нажата у " .. was .. ", а отпущена у " .. e.name .. ". EP не тронуты, нажмите ещё раз.")
    end
    local sum = A.pointsOpt("one")
    local ok, err = A.pointsChange({scope = "P", who = e.name, amount = self.minus and -sum or sum, reason = pay.reason:GetText() or ""})
    if not ok then A.print(err) end
end
local function gPayTip(self)
    local e = self:GetParent().entry
    if not e or not self.on then return end
    local sum = A.pointsOpt("one")
    local after = math.max(0, e.ep + (e.wait or 0)) + (self.minus and -sum or sum)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText((self.minus and "Списать " or "Начислить ") .. A.money(sum) .. " EP: " .. e.name)
    GameTooltip:AddLine("Станет " .. A.money(math.max(0, after)) .. " EP." .. (after < 0 and " На балансе меньше этой суммы, спишется всё." or ""), 1, 1, 1, true)
    if e.alts then GameTooltip:AddLine("EP общие с альтами: " .. table.concat(e.alts, ", ") .. ".", .82, .86, .89, true) end
    local why = pay.reason:GetText() or ""
    GameTooltip:AddLine(why ~= "" and ("Причина: " .. why) or "Причина не указана.", .82, .86, .89, true)
    GameTooltip:Show()
end
local gEmpty = ui.text(guild, "small")
gEmpty:SetWidth(CW - 12); gEmpty:SetJustifyH("LEFT")
place(gEmpty, guild, 4, GLIST_Y + 6)
local gFoot = ui.line(guild, "small", CW - 100)
local gCount = ui.line(guild, "small", 96)
gCount:SetJustifyH("RIGHT")
local function gScroll(_, delta)
    local n = math.max(0, math.min(#gList - GROWS, gOffset - delta))
    if n ~= gOffset then gOffset = n; GameTooltip:Hide(); refresh() end
end
local function gTip(self)
    local e = self.entry
    if not e then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(e.name)
    local function row(k, v) GameTooltip:AddDoubleLine(k, v, .82, .86, .89, 1, 1, 1) end
    row("EP", A.money(e.ep))
    if e.ep > 0 then row("Место в гильдии", e.place .. " из " .. gWith) end
    row("Сейчас", e.online and "в сети" or "не в сети")
    if e.alts then GameTooltip:AddLine("Альты, их EP общие с этим игроком: " .. table.concat(e.alts, ", ") .. ".", .82, .86, .89, true) end
    GameTooltip:Show()
end
local gRows, gTop, gPlaced, gStuck = {}, 0, nil, false
for i = 1, GROWS do
    local b = CreateFrame("Button", nil, guild)
    b:SetWidth(CW - 5); b:SetHeight(GH - 1)
    b.plate = ui.solid(b, "BACKGROUND"); b.plate:SetAllPoints(b)
    b.bar = ui.solid(b, "BORDER")           -- the share of the richest player's EP
    b.bar:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0); b.bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    b.over = ui.solid(b, "HIGHLIGHT"); b.over:SetAllPoints(b)
    b.no = ui.line(b, "small", 24)
    b.no:SetJustifyH("RIGHT")
    b.no:SetPoint("LEFT", b, "LEFT", 0, 0)
    b.who = ui.line(b, "text", CW - 120)
    b.who:SetPoint("LEFT", b, "LEFT", 31, 0)
    b.ep = ui.text(b, "num")
    b.ep:SetJustifyH("RIGHT")
    b.ep:SetPoint("RIGHT", b, "RIGHT", -6, 0)
    b:EnableMouseWheel(true); b:SetScript("OnMouseWheel", gScroll)
    b:SetScript("OnEnter", gTip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if pay then
        b.take, b.give = ui.button(b, "-", gChange), ui.button(b, "+", gChange)
        b.take.minus = true
        for k, x in ipairs({b.take, b.give}) do
            x:SetWidth(25); x:SetHeight(GH - 3)
            x:SetPoint("RIGHT", b, "RIGHT", k == 1 and -27 or -1, 0)
            x:HookScript("OnMouseDown", gPressed)
            x:HookScript("OnEnter", gPayTip)
            x:HookScript("OnLeave", function() GameTooltip:Hide() end)
        end
    end
    gRows[i] = b
end
-- the list starts under what stands above it; with the buttons the balance and the name give way
local function gPlace(top, buttons)
    local key = top .. (buttons and "+" or "")
    if key == gPlaced then return end
    gPlaced = key
    place(gEmpty, guild, 4, top + 6)
    for i, b in ipairs(gRows) do
        place(b, guild, 0, top + (i - 1) * GH)
        b.ep:ClearAllPoints()
        b.ep:SetPoint("RIGHT", b, "RIGHT", buttons and -59 or -6, 0)
        b.who:SetWidth(buttons and CW - 173 or CW - 120)
    end
end
local gTrack = ui.solid(guild, "ARTWORK"); gTrack:SetWidth(2)
local gThumb = ui.solid(guild, "OVERLAY"); gThumb:SetWidth(2)
guild:EnableMouseWheel(true); guild:SetScript("OnMouseWheel", gScroll)
-- the whole roster in one pass: who holds EP, and whose alt is whose
local function gBuild()
    local before = gAll
    gAll, gWith = {}, 0
    local byName, alts = {}, {}
    for i = 1, GetNumGuildMembers(true) do
        local who, _, _, _, _, _, _, note, online, _, class = GetGuildRosterInfo(i)
        who = A.name(who)
        if who then
            local ep = A.parseNote(note)
            if ep then
                local e = {name = who, low = A.lower(who), ep = ep, class = class, online = online and true or false}
                byName[who] = e
                gAll[#gAll + 1] = e
                if ep > 0 then gWith = gWith + 1 end
            elseif type(note) == "string" then
                local main = note:match("^[ \t]*(.-)[ \t]*$")
                if main ~= "" and main ~= who then alts[#alts + 1] = {who, main} end
            end
        end
    end
    for _, a in ipairs(alts) do
        local e = byName[a[2]]
        if e then
            e.alts = e.alts or {}
            e.alts[#e.alts + 1] = a[1]
        end
    end
    table.sort(gAll, function(a, b)
        if a.ep ~= b.ep then return a.ep > b.ep end
        return a.name < b.name
    end)
    for i, e in ipairs(gAll) do e.place = i end
    gTop = gAll[1] and gAll[1].ep or 0
    gStuck = gHeld() and #before > 0
    if not gStuck then return end
    -- under the cursor: the old order with the new numbers, newcomers at the end; whoever was in
    -- the list stays in it, even with nothing left
    local now, kept = {}, {}
    for _, e in ipairs(gAll) do now[e.name] = e end
    for _, old in ipairs(before) do
        local e = now[old.name]
        if e then
            e.stay = old.stay or old.ep > 0
            kept[#kept + 1] = e
            now[old.name] = nil
        end
    end
    for _, e in ipairs(gAll) do if now[e.name] == e then kept[#kept + 1] = e end end
    gAll = kept
end
-- without a search: those who have EP; with one: anyone whose name, or whose alt's name, fits
local function gFilter()
    gList = {}
    local q = gText ~= "" and A.lower(gText) or nil
    for _, e in ipairs(gAll) do
        e.hitAlt = nil
        if not q then
            if e.ep > 0 or e.stay then gList[#gList + 1] = e end
        elseif e.low:find(q, 1, true) then
            gList[#gList + 1] = e
        elseif e.alts then
            for _, a in ipairs(e.alts) do
                if A.lower(a):find(q, 1, true) then e.hitAlt = a; gList[#gList + 1] = e; break end
            end
        end
    end
end
refreshers[#refreshers + 1] = function(t)
    if current ~= A.guildPage then return end
    local why
    if not IsInGuild() then
        why = "Вы не в гильдии. EP записаны в заметках гильдии, показать нечего."
    elseif not CanViewOfficerNote() then
        why = "EP вам не видны: они записаны в офицерских заметках, а ваше звание их не читает. Попросите офицеров открыть вашему званию чтение офицерских заметок."
    elseif GetNumGuildMembers(true) == 0 then
        why = "Список гильдии загружается..."
    end
    if why then
        gList, gBuilt = {}, -100
    else
        local now = GetTime()
        -- a change has just been written: the new balance is shown at once, not a second later
        if pay and pay.waiting ~= A.queueLength() then pay.waiting = A.queueLength(); gBuilt = -100 end
        if gBuilt < 0 or (gDirty and now - gBuilt >= 1) then
            gBuild()
            gBuilt, gDirty = now, false
        end
        gFilter()
    end
    -- what the player may do here, and the room it takes above the list
    local top, pending = GLIST_Y, nil
    if pay then
        local leads = A.role() == "leader" and not why
        pay.on = leads and A.pointsCanEdit() or false
        for _, x in ipairs({pay.label, pay.sum, pay.reason, pay.undo, pay.state}) do show(x, pay.on) end
        show(pay.why, leads and not pay.on)
        if pay.on then
            pending = A.pointsPending()
            if not pay.sum.focus then pay.sum:Set(A.pointsOpt("one")) end
            top = top + 26
        elseif leads then
            pay.why:SetText(A.pointsOn() and "Только просмотр: менять EP может тот, кому гильдия разрешила править офицерские заметки."
                or "Модуль EP выключен на вкладке «EP»: менять EP отсюда нельзя.")
            pay.why:SetTextColor(A.rgb(t.c.dim))
            top = top + math.max(24, math.ceil(pay.why:GetStringHeight() or 0)) + 6
        end
    end
    gPlace(top, pay and pay.on)
    local n = #gList
    gOffset = math.max(0, math.min(gOffset, n - GROWS))
    local me = A.me()
    local mine = A.mainOf(me)
    local myPlace
    for _, e in ipairs(gAll) do
        if e.name == mine then myPlace = e.ep > 0 and e.place or nil; break end
    end
    local dim = "|cff" .. t.c.dim
    for i, b in ipairs(gRows) do
        local e = gList[i + gOffset]
        b.entry = e
        show(b, e)
        if e then
            local own = e.name == mine
            b.no:SetText(e.ep > 0 and tostring(e.place) or "-")
            b.no:SetTextColor(A.rgb(e.ep > 0 and e.place <= 3 and t.c.gold or t.c.dim))
            local extra = ""
            if e.hitAlt then extra = "  " .. dim .. "альт " .. e.hitAlt .. "|r"
            elseif own then extra = "  " .. dim .. (mine ~= me and "ваш мейн" or "это вы") .. "|r" end
            -- asked for and not written yet: the note changes a few seconds after the click
            e.wait = pending and pending[e.name]
            if e.wait then extra = "  |cff" .. (e.wait < 0 and t.c.warn or t.c.good) .. (e.wait < 0 and "-" or "+") .. A.money(math.abs(e.wait)) .. "...|r" end
            b.who:SetText("|cff" .. classHex(e.class, t) .. e.name .. "|r" .. extra)
            b.who:SetAlpha(e.online and 1 or .6)
            b.ep:SetText(A.money(e.ep))
            b.ep:SetTextColor(A.rgb(e.ep > 0 and t.c.ep or t.c.dim))
            ui.tint(b.plate, own and t.c.accent or t.c.row, own and t.a.sel or (t.light and .07 or t.a.row))
            ui.tint(b.over, t.light and "3a2a1a" or "ffffff", .08)
            if pay then
                show(b.take, pay.on); show(b.give, pay.on)
                b.take:SetTone(t.c.warn); b.give:SetTone(t.c.good)
                b.take:SetOn(e.ep > 0)
            end
            local wide = gTop > 0 and math.floor((CW - 5) * e.ep / gTop + .5) or 0
            show(b.bar, wide >= 1)
            if wide >= 1 then
                b.bar:SetWidth(wide)
                ui.tint(b.bar, t.c.ep, .13)
            end
        end
    end
    gEmpty:SetText(why or (gText ~= "" and "В гильдии нет игрока с таким ником, или в его заметке нет EP." or "Пока ни у кого в гильдии нет EP."))
    gEmpty:SetTextColor(A.rgb(t.c.dim))
    show(gEmpty, n == 0)
    -- as tall as the list
    local rowsShown = math.min(n, GROWS)
    local foot = top + (rowsShown > 0 and rowsShown * GH or math.max(40, math.ceil(gEmpty:GetStringHeight() or 0) + 14)) + 4
    place(gFoot, guild, 0, foot); place(gCount, guild, CW - 96, foot)
    guild.y = foot + 16
    if pay and pay.on then
        place(pay.undo, guild, 0, foot + 18); place(pay.state, guild, 92, foot + 21)
        guild.y = foot + 40
        local last, waiting = A.pointsUndoLine(), pay.waiting
        pay.undo:SetOn(last ~= nil and not A.pointsBusy())
        ui.tip(pay.undo, "Отменить последнее изменение", last and ("Вернёт обратно: " .. last)
            or "Отменять нечего: в этом сеансе вы ещё ничего не меняли или последнее изменение не подтверждено.")
        pay.state:SetText(waiting > 0 and ("Записывается, в очереди: " .. waiting) or (last and ("Записано: " .. last) or ""))
        pay.state:SetTextColor(A.rgb(waiting > 0 and t.c.accent or t.c.dim))
    end
    gFoot:SetText(why and "" or ("Игроков с EP: " .. gWith .. (myPlace and (", ваше место: " .. myPlace) or "")))
    gFoot:SetTextColor(A.rgb(t.c.dim))
    gCount:SetText(n > GROWS and ((gOffset + 1) .. "-" .. (gOffset + GROWS) .. " из " .. n) or "")
    gCount:SetTextColor(A.rgb(t.c.dim))
    local over = n > GROWS
    show(gTrack, over); show(gThumb, over)
    if over then
        local hgt = GROWS * GH - 1
        local part = math.max(10, hgt * GROWS / n)
        gTrack:ClearAllPoints(); gTrack:SetPoint("TOPRIGHT", gRows[1], "TOPRIGHT", 5, 0); gTrack:SetHeight(hgt)
        gThumb:ClearAllPoints(); gThumb:SetPoint("TOPRIGHT", gRows[1], "TOPRIGHT", 5, -(hgt - part) * gOffset / (n - GROWS)); gThumb:SetHeight(part)
        ui.tint(gTrack, t.light and "3a2a1a" or "000000", .35); ui.tint(gThumb, t.c.accent, .95)
    end
end
-- the roster has come: the list is redrawn at most once a second, the rest waits for the tick
A.guildListChanged = function()
    gDirty = true
    if s:IsShown() and current == A.guildPage and GetTime() - gBuilt >= 1 then refresh() end
end
ticking[#ticking + 1] = function()
    if gStuck and not gHeld() then gDirty = true end        -- the cursor has left: back to the order by EP
    if gDirty and current == A.guildPage and GetTime() - gBuilt >= 1 then refresh() end
end
end

---------------------------------------------------------------- 7. service
local service, servicePage = newPage("Сервис", nil, nil, {rank = 90, quiet = true})
A.servicePage = servicePage
local demo2 = ui.button(service, "Запустить тестовый лот", function() if A.demo then A.demo() end end, true)
demo2:SetWidth(CW); demo2:SetHeight(24)
service:Row(demo2, 28)
service:Note("Лот виден только вам: можно спокойно нажимать все кнопки, включая All in и выдачу. В рейд ничего не отправляется, EP не списывается.")
service:Rule()
service:Row(service:Label("Если что-то пошло не так"), 17)
service:Note("Аддон сам записывает свои ошибки и шаги лотов. Откройте отчёт и отправьте текст тому, кто чинит аддон.")
local report = ui.button(service, "Показать отчёт об ошибках", function() A.showReport() end)
report:SetWidth(CW); report:SetHeight(22)
ui.tip(report, "Отчёт об ошибках", "Тот же журнал лежит в файле WTF\\Account\\<аккаунт>\\SavedVariables\\ArimLoot.lua. Файл обновляется при выходе из игры и при /reload.")
service:Row(report, 26)
service:Rule()
-- The guild's key to the award journal: a line in the guild information that names the loot leaders.
service:Row(service:Label("Журнал гильдии: чьим выдачам верить"), 17)
service:Note("Отдельная строка в «Информации о гильдии» оставляет в журнале выдачи только ваших ведущих. Пример (ники условные):")
local KEY_SAMPLE = "ArimLoot: Вася, Петя, Маша"
local keySample = CreateFrame("EditBox", nil, service)
keySample:SetWidth(CW); keySample:SetHeight(20)
keySample:SetFontObject(A.fonts.text); keySample:SetAutoFocus(false)
keySample:SetTextInsets(6, 6, 0, 0)
keySample:SetText(KEY_SAMPLE)
-- for copying only: whatever is typed is put back
keySample:SetScript("OnTextChanged", function(self, user) if user then self:SetText(KEY_SAMPLE); self:HighlightText() end end)
keySample:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
keySample:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
keySample:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
ui.tip(keySample, "Строка для информации гильдии", "Щёлкните по строке, нажмите Ctrl+C и вставьте её в информацию гильдии, заменив ники своими. Новый ник начинает работать без перезахода: у каждого игрока - как только его игра получит свежий список гильдии (вход, экран загрузки, окно гильдии или любой лот Arim Loot).")
service:Row(keySample, 25)
local keyNote = service:Note("", 3)
refreshers[#refreshers+1] = function(t)
    -- the same plate as the number fields
    keySample:SetBackdrop({bgFile=A.white, edgeFile=A.white, edgeSize=1})
    local r, g, b = A.rgb(t.c.edit)
    keySample:SetBackdropColor(r, g, b, t.elv and 1 or .55)
    if t.elv then keySample:SetBackdropBorderColor(0, 0, 0, 1) else
        local lr, lg, lb = A.rgb(t.c.line)
        keySample:SetBackdropBorderColor(lr, lg, lb, .9)
    end
    keySample:SetTextColor(A.rgb(t.c.ink))
    local givers = A.trustedGivers()
    if givers and #givers > 90 then givers = givers:sub(1, 90):gsub("[\128-\191]*$", ""):gsub("[\192-\255]$", "") .. "..." end
    keyNote:SetText((givers and ("Сейчас у вас действует список: " .. givers .. ".")
        or "Сейчас такой строки нет: в журнал принимаются выдачи любого согильдийца.")
        .. " После правки строки перезаходить в игру никому не нужно.")
end
service:Rule()
service:Row(service:Label("Команды"), 17)
for _, c in ipairs({{"/arim", "идущий лот, а без лота - эти настройки"}, {"/arim [предмет]", "разыграть вещь из сумки"},
        {"/arim test", "тестовый лот"}, {"/arim log", "журнал выдач"},
        {"/arim ep", "окно EP рейда"},
        {"/arim wish", "список желаний"}, {"/arim last", "последняя выдача"}, {"/arim cancel", "отменить свой скрытый лот"}, {"/arim report", "отчёт об ошибках для починки"}}) do
    if c[1] ~= "/arim ep" or A.pointsChange then
        local cmd = service:Label(c[1], "small")
        cmd:SetWidth(100)
        service:Row(cmd, 0)
        local what = ui.line(service, "small", CW - 104)
        what:SetText(c[2])
        refreshers[#refreshers+1] = function(t) what:SetTextColor(A.rgb(t.c.dim)) end
        service:Row(what, 14, 104)
    end
end
service:Gap(4)
local wipe = ui.button(service, "Сбросить все настройки", function(self)
    if not self.armed or GetTime() > self.armed then
        self.armed = GetTime() + 4
        self:SetLabel("Нажмите ещё раз для сброса")
        return
    end
    self.armed = nil
    self:SetLabel("Сбросить все настройки")
    ArimLootDB.display, ArimLootDB.step, ArimLootDB.rollSeconds, ArimLootDB.timerOff = nil, nil, nil, nil
    ArimLootDB.muteRaidRoll, ArimLootDB.locked, ArimLootDB.lootChat = nil, nil, nil
    ArimLootDB.lotMode, ArimLootDB.epLock, ArimLootDB.useEPGP, ArimLootDB.logAll = nil, nil, nil, nil
    ArimLootDB.ArimLootWindow, ArimLootDB.ArimLootPicker, ArimLootDB.ArimLootSettings = nil, nil, nil
    ArimLootDB.wishOpt, ArimLootDB.ArimLootToast = nil, nil
    -- the windows of the EP module and of the report; the sums, the alerts and the timer of the module
    ArimLootDB.ArimLootPoints, ArimLootDB.ArimLootEPToast, ArimLootDB.ArimLootReport = nil, nil, nil
    ArimLootDB.epPinned, ArimLootDB.ArimLootPointsButton = nil, nil
    if A.pointsPin then A.pointsPin() end
    local timerStopped = A.pointsResetOptions and A.pointsResetOptions()
    A.applyAppearance(); A.resetPosition()
    A.showSettings(current)
    A.print("Настройки сброшены" .. (A.pointsResetOptions and ", суммы и оповещения модуля EP тоже" or "") .. ". Журналы, роль, список желаний и очередь списаний не тронуты."
        .. (timerStopped and " Таймер EP остановлен." or ""))
end)
wipe:SetWidth(CW); wipe:SetHeight(22)
service:Row(wipe, 24)
ui.tip(wipe, "Сбросить все настройки", "Возвращает исходные вид и место окон, правила лота, оповещения, оформление списка желаний"
    .. (A.edition == "own" and ", суммы и оповещения модуля EP; таймер EP останавливается" or "")
    .. ". Не трогает журналы, вашу роль, сам список желаний и списания, которые ещё в очереди. Нужен второй щелчок.")
-- the question goes away when its four seconds are over or the page is left, not at the next redraw
do
    local function calm()
        if wipe.armed and GetTime() > wipe.armed then wipe.armed = nil; wipe:SetLabel("Сбросить все настройки") end
    end
    refreshers[#refreshers+1] = calm
    ticking[#ticking+1] = calm
    s.leaving[#s.leaving+1] = function() wipe.armed = nil; wipe:SetLabel("Сбросить все настройки") end
end

---------------------------------------------------------------- first steps
-- Shown by itself on the first run. The player says how he uses the addon; a raider is then
-- shown only what a raider needs (no «Розыгрыш» tab, the lot folded, what the buttons do).
local help, helpPage = newPage("Справка", nil, nil, {rank = 100, quiet = true})
A.helpPage = helpPage
-- A chapter is a column of rows. It is laid out anew every time it is shown: the height of a
-- text depends on the skin's font, which is not yet the player's when this file loads.
local function chapter()
    local c = CreateFrame("Frame", nil, help)
    c:SetPoint("TOPLEFT", help, "TOPLEFT", 0, 0)
    c:SetWidth(CW); c:SetHeight(10)
    c.y, c.rows = 0, {}
    -- lines: how many the text takes where the client cannot measure it
    function c:Text(text, font, tone, lines, width, x, dy)
        local n = ui.text(self, font or "text")
        n:SetWidth(width or CW); n:SetJustifyH("LEFT"); n:SetJustifyV("TOP")
        n:SetText(text)
        refreshers[#refreshers+1] = function(t) n:SetTextColor(A.rgb(t.c[tone or "ink"])) end
        return {text = n, lines = lines or 1, x = x or 0, dy = dy or 0}
    end
    function c:Item(widget, x, dy) return {widget = widget, x = x or 0, dy = dy or 0} end
    -- things that stand side by side; the row is as tall as its tallest text, at least `min`
    function c:Row(min, after, ...)
        local r = {min = min or 0, after = after or 0}
        for i = 1, select("#", ...) do r[i] = (select(i, ...)) end
        self.rows[#self.rows + 1] = r
        return r
    end
    function c:Para(text, font, tone, lines, after) return self:Row(0, after or 5, self:Text(text, font, tone, lines)) end
    function c:Add(widget, height, x) return self:Row(height, 0, self:Item(widget, x)) end
    function c:Gap(h) return self:Row(h, 0) end
    function c:Layout()
        local y = 0
        for _, r in ipairs(self.rows) do
            local h = r.min
            for _, it in ipairs(r) do
                if it.text then
                    it.text:SetHeight(400)          -- measured unclipped: the height of the last layout does not hold it
                    local th = it.text:GetStringHeight() or 0
                    if th < 8 then th = 13 * it.lines end
                    th = math.ceil(th) + 2
                    it.text:SetHeight(th)
                    place(it.text, self, it.x, y + it.dy)
                    h = math.max(h, th + it.dy)
                else
                    place(it.widget, self, it.x, y + it.dy)
                end
            end
            y = y + h + r.after
        end
        self.y = y
        self:SetHeight(math.max(y, 10))
    end
    return c
end
local function pickRole(role)
    ArimLootDB.role = role
    -- a raider's lot opens folded, unless he has already chosen otherwise
    if role == "member" and (type(ArimLootDB.display) ~= "table" or ArimLootDB.display.folded == nil) then A.setOpt("folded", true) end
    A.showSettings(helpPage)
end
local function changeRole(parent)
    local b = ui.button(parent, "Сменить роль", function() ArimLootDB.role = nil; A.showSettings(helpPage) end)
    b:SetWidth(104); b:SetHeight(20)
    return b
end

-- the greeting
local greet = chapter()
greet:Para("Добро пожаловать в Arim Loot", "title", "gold")
greet:Para("Аддон разыгрывает добычу в рейде: роллы и ставки EP в одном окне, выдача победителю и списание EP. Скажите, как вы им пользуетесь, и он покажет только нужное.", "text", "ink", 4, 9)
local RW, RHT = math.floor((CW - 6) / 2), 104
local roleTiles = {}
for i, o in ipairs({
    {role="member", icons={"dice", "coin"}, title="Я участник рейда", sub="Бросаю кости и делаю ставки EP на вещи."},
    {role="leader", icons={"crown"}, title="Я веду рейд", sub="РЛ, лутер или офицер: открываю лоты, выдаю вещи, слежу за EP."},
}) do
    local tile = ui.tile(greet, RW, RHT, function() pickRole(o.role) end)
    tile.icons = {}
    for k, name in ipairs(o.icons) do
        local glyph = ui.icon(tile, name, 22, "ARTWORK")
        glyph:SetPoint("LEFT", tile, "TOPLEFT", 10 + (k - 1) * 26, -21)
        glyph.kind = name
        tile.icons[k] = glyph
    end
    tile.title = ui.line(tile, "text", RW - 18)
    tile.title:SetPoint("TOPLEFT", tile, "TOPLEFT", 10, -38)
    tile.title:SetText(o.title)
    tile.sub = ui.text(tile, "small")
    tile.sub:SetWidth(RW - 18); tile.sub:SetJustifyH("LEFT"); tile.sub:SetJustifyV("TOP")
    tile.sub:SetPoint("TOPLEFT", tile, "TOPLEFT", 10, -56)
    tile.sub:SetText(o.sub)
    tile.dress = function(self, t, _, over)
        for _, glyph in ipairs(self.icons) do
            ui.tint(glyph, glyph.kind == "dice" and t.c.roll or glyph.kind == "coin" and t.c.ep or t.c.gold, over and 1 or .8)
        end
        self.title:SetTextColor(A.rgb(over and t.c.gold or t.c.ink))
        self.sub:SetTextColor(A.rgb(t.c.dim))
    end
    tile.repaint(tile)
    roleTiles[i] = tile
end
greet:Row(RHT, 8, greet:Item(roleTiles[1], 0), greet:Item(roleTiles[2], RW + 6))
greet:Para("Выбор меняет только набор вкладок и подсказок. Его можно сменить здесь же в любой момент: /arim help.", "small", "dim", 2)

-- for a raider
local member = chapter()
member:Row(26, 0, member:Text("Вы участник рейда", "title", "gold", 1, CW - 110), member:Item(changeRole(member), CW - 104))
member:Para("Когда ведущий объявит вещь, окно лота откроется само. Вот его кнопки:", "text", "ink", 2)
local SBW = 92          -- a sample button and the text beside it
local function sample(caption, primary, text, lines)
    local b = ui.button(member, caption, nil, primary)
    b:SetWidth(SBW); b:SetHeight(22)
    b:EnableMouse(false)
    member:Row(26, 4, member:Item(b, 0, 2), member:Text(text, "small", "ink", lines or 2, CW - SBW - 8, SBW + 8))
    return b
end
local sampleBid = sample("+2 500 EP", true, "Поднять свою ставку на один шаг. Размер шага задаёт ведущий.")
sample("Перебить", false, "Поставить на шаг больше лидера. Два щелчка: первый показывает сумму, второй ставит.", 3)
local helpBeat = ui.check(member, "Показывать кнопку «Перебить»", function(v) A.setOpt("beat", v) end)
member:Add(helpBeat, 22, SBW + 8)
sample("All in", false, "Поставить весь свой EP разом. Тоже в два щелчка, чтобы не нажать случайно.", 3)
local helpAllin = ui.check(member, "Показывать кнопку All in", function(v) A.setOpt("allin", v and "confirm" or "off") end)
member:Add(helpAllin, 22, SBW + 8)
sample("Roll 1-100", false, "Бросить кости, если вещь разыгрывают роллом.")
member:Gap(4)
local foldGlyph = ui.icon(member, "unfold", 16, "ARTWORK")
member:Row(26, 4, member:Item(foldGlyph, 38, 4),
    member:Text("Новый лот открывается свёрнутым: видна только плашка с вещью. Эта стрелка в углу окна разворачивает его.", "small", "ink", 3, CW - SBW - 8, SBW + 8))
local helpFold = ui.check(member, "Открывать новый лот свёрнутым", function(v) A.setOpt("folded", v) end)
member:Add(helpFold, 24, SBW + 8)
member:Para("EP снимают с победителя после выдачи. Shift на вещи сравнивает её с экипировкой. Крестик скрывает лот навсегда, стрелка сворачивает его временно.", "small", "dim", 3)
member:Para(A.edition == "epgp" and "Ваш баланс EP показан в шапке этого окна справа, рядом с ником. Что вы получили - во вкладке «Журнал», переключатель «Я». Балансы всей гильдии по убыванию - вкладка «EP гильдии»."
    or "Ваш баланс EP показан в шапке этого окна справа, рядом с ником. Когда вам начисляют или списывают EP, всплывает окно; всё это остаётся во вкладке «Журнал», переключатель «Я». Балансы всей гильдии по убыванию - вкладка «EP гильдии», список рейда - /arim ep.", "small", "dim", 6)
local memberDemo = ui.button(member, "Показать тестовый лот", function() if A.demo then A.demo() end end, true)
memberDemo:SetWidth(CW); memberDemo:SetHeight(24)
member:Add(memberDemo, 28)
ui.tip(memberDemo, "Тестовый лот", "Его видите только вы: можно нажимать все кнопки.")

-- for whoever runs the raid
local leader = chapter()
leader:Row(26, 0, leader:Text("Вы ведёте рейд", "title", "gold", 1, CW - 110), leader:Item(changeRole(leader), CW - 104))
local function topic(title, text, lines)
    leader:Para(title, "text", "accent", 1, 2)
    leader:Para(text, "small", "ink", lines or 3, 7)
end
topic("Как разыграть вещь", "Будьте ответственным за добычу и откройте труп босса: у каждой вещи появится кнопка «Объявить». Вещь из своей сумки: /arim и ссылка на неё через Shift-щелчок.", 4)
topic("Порядок лота", "Вкладка «Розыгрыш»: шаг ставки, что идёт первым (ролл или ставки EP) и таймер. Из коробки: 15 секунд ставок EP, потом ролл; первая же ставка закрывает ролл.", 4)
topic("Выдача и списание", "В окне лота выберите победителя. «Отдать за EP» сначала проверяет, что игра отдаст вещь, и только потом снимает ставку из офицерской заметки. Если снять не вышло, аддон скажет об этом громко и запишет в журнал.", 5)
if A.edition == "epgp" then
    topic("EPGP", "Если аддон EPGP включён, списание идёт через него и видно в его журнале. Альт с ником мейна в заметке тратит EP мейна.", 3)
else
    topic("Штрафы и награды", "Команда /arim ep открывает список рейда: мёртвые сверху, с причиной смерти, у каждого кнопки штрафа и награды. Там же EP всему рейду, таймер и отмена. Суммы, таймер и списание со всей гильдии настраиваются на вкладке «EP», там же кнопка «EP гильдии»: балансы всех по убыванию и кнопки «-» и «+» у каждого, чтобы снять или начислить EP игроку, даже если его нет в рейде. Всё с причиной попадает в «Журнал», а игрок видит всплывающее окно. Альт с ником мейна в заметке тратит и получает EP мейна.", 11)
end
topic("Кому верит журнал", "Чтобы записи журналов принимались только от ваших ведущих, добавьте в информацию гильдии строку вида «ArimLoot: Ник, Ник». Пример - во вкладке «Сервис».", 4)
topic("Если что-то пошло не так", "Команда /arim report собирает отчёт с ошибками и последними шагами. Его можно попросить у любого игрока гильдии.", 3)
local leaderRules = ui.button(leader, "Открыть «Розыгрыш»", function() A.showSettings(1) end, true)
local leaderDemo = ui.button(leader, "Тестовый лот", function() if A.demo then A.demo() end end)
local LBW = math.floor((CW - 6) / 2)
leaderRules:SetWidth(LBW); leaderRules:SetHeight(24); leaderDemo:SetWidth(LBW); leaderDemo:SetHeight(24)
leader:Row(28, 0, leader:Item(leaderRules, 0), leader:Item(leaderDemo, LBW + 6))
refreshers[#refreshers+1] = function()
    local role = A.role()
    local open = role == "member" and member or role == "leader" and leader or greet
    for _, c in ipairs({greet, member, leader}) do show(c, c == open) end
    open:Layout()
    help.y = open.y
    local o = A.opt()
    helpBeat:Set(o.beat); helpAllin:Set(o.allin ~= "off"); helpFold:Set(o.folded)
    sampleBid:SetLabel("+" .. A.money(A.settings().step) .. " EP")
end
-- the tabs depend on the role and on the EP module: lay them out again
A.settingsTabs = function() if s:IsShown() then A.showSettings(current) end end

---------------------------------------------------------------- open / close
function A.showSettings(page)
    local was = current
    current = pages[page] and page or current
    -- a page that is not for this player: the first one that is (a page opened from another
    -- tab stays, as long as that tab is there)
    local p = pages[current]
    local via = p.hidden and p.hidden() and p.via and p.via()
    if via and pages[via].hidden and pages[via].hidden() then via = nil end
    if p.hidden and p.hidden() and not via then
        for _, i in ipairs(order()) do
            local p = pages[i]
            if not (p.hidden and p.hidden()) then current = i; break end
        end
    end
    if was ~= current then leave() end
    for i, p in ipairs(pages) do show(p, i == current) end
    ui.closeDropdowns()
    if A.theme then placeLogo(A.theme) end
    for _, p in ipairs(pages) do p:SetHeight(math.max(p.y, 10)) end
    local r = A.settings()
    stepEdit:Set(r.step); timeEdit:Set(ArimLootDB.rollSeconds or A.defaults.seconds)
    if not s:IsShown() then
        if not A.restoreFrame(s) then A.anchorFrame(s, -math.min(410, UIParent:GetWidth()/2 - W/2 - 8), 200) end
    end
    s:Show()
    A.refreshGuild()
    refresh()
    fit()
end
function A.toggleSettings()
    if s:IsShown() then s:Hide() else A.showSettings() end
end
s:SetScript("OnHide", function()
    -- a preview lot opened by the settings leaves with them
    ui.closeDropdowns()
    leave()
    wishClosed()
    if A.s and A.s.localControls and A.s.localControls.preview then A.endRound() end
end)

-- Entry in the game's Interface > AddOns list.
if InterfaceOptions_AddCategory then
    local panel = CreateFrame("Frame", "ArimLootOptionsEntry", UIParent)
    panel.name = "Arim Loot"
    panel:Hide()
    local open = ui.button(panel, "Открыть настройки Arim Loot", function()
        if InterfaceOptionsFrame then InterfaceOptionsFrame:Hide() end
        if GameMenuFrame then GameMenuFrame:Hide() end
        A.showSettings()
    end, true)
    open:SetWidth(240); open:SetHeight(26)
    open:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    InterfaceOptions_AddCategory(panel)
end
