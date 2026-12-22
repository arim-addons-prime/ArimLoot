local _, A = ...
-- Windows of the EP module (Points.lua):
--   the raid list for quick fines and awards, /arim ep;
--   the page «EP» of the settings window, built when Settings.lua asks for it through
--   A.pointsPages (the journal of EP changes is shown on Settings.lua's page «Журнал»);
--   the toasts «вам начислено / с вас списано».
-- Who may not change EP sees no buttons that would do nothing: with the right to read officer
-- notes the list shows balances only, without it only names and deaths.
if not A.pointsLoaded then return end
local ui = A.ui
local show, place = ui.show, ui.place
local SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"

---------------------------------------------------------------- the raid window
-- The window is as large as what the player may do in it:
--   may change EP   - the fields and the buttons above the list, two buttons in every row;
--   may only look   - the list with balances, narrower, right under the header;
--   sees no notes   - names and deaths only, narrower still.
-- And as tall as the group: no empty rows under a party of five.
local W, PAD, RH, ROWS = 396, 12, 20, 15
local LIST_TOP = 112
local INNER = W - 2 * PAD
local WIDTH = {edit = W, view = 280, names = 236}
local f = ui.panel("ArimLootPoints", UIParent, true)
f:SetWidth(W); f:SetHeight(LIST_TOP + ROWS * RH + 28)
f:SetFrameStrata("HIGH")
f.bandHeight = 30
A.anchorFrame(f, 300, 240)
A.dragHandle(f, f)

local draw
local list, offset, armed, shownOrder = {}, 0, nil, nil
local title = ui.line(f, "title", 220)
place(title, f, PAD, 7); title:SetText("EP рейда")
local close = ui.iconButton(f, "close", 16, function() f:Hide() end)
close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(PAD - 2), -8)
local pinDown                -- folds the window into its button, see «the window's button» below
local fold = ui.iconButton(f, "fold", 16, function() pinDown() end)
fold:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(PAD + 20), -8)
ui.tip(fold, "Свернуть в кнопку", "Вместо окна останется круглая кнопка. Сначала она появляется под курсором: перетащите её, куда удобно, например к миникарте. Щелчок по ней снова открывает окно.")
local gear = ui.iconButton(f, "gear", 16, function() A.showSettings(A.pointsPage) end)
gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(PAD + 42), -8)
ui.tip(gear, "Настройки модуля EP", "Суммы по умолчанию, таймер, списание со всей гильдии, перенос журнала EPGP.")

local function whole(v) return v and v >= 1 and v % 1 == 0 end
-- a sum for a narrow button: 2 500, 25к, 1.5м (the exact number is in the button's hint)
local function short(v)
    if v < 10000 then return A.money(v) end
    local unit, part = "к", v / 1000
    if v >= 1000000 then unit, part = "м", v / 1000000 end
    local text = string.format("%.1f", math.floor(part * 10) / 10)
    return (text:gsub("[.,]0$", "")) .. unit
end
local takeLabel = ui.line(f, "small", 46)
place(takeLabel, f, PAD, 42); takeLabel:SetText("Штраф")
local takeEdit = ui.edit(f, 70, 7, function(v) if whole(v) then A.pointsSetOpt("take", v); draw(); return v end end)
takeEdit.range = "целое число от 1"
place(takeEdit, f, PAD + 46, 38)
local giveLabel = ui.line(f, "small", 54)
place(giveLabel, f, PAD + 132, 42); giveLabel:SetText("Награда")
local giveEdit = ui.edit(f, 70, 7, function(v) if whole(v) then A.pointsSetOpt("give", v); draw(); return v end end)
giveEdit.range = "целое число от 1"
place(giveEdit, f, PAD + 186, 38)
local reasonEdit = ui.input(f, INNER, "Причина штрафа или награды (необязательно)", 40)
place(reasonEdit, f, PAD, 62)
local function reasonText() return reasonEdit:GetText() or "" end
local function act(op)
    local ok, err = A.pointsChange(op)
    if not ok then A.print(err) end
end
-- A change for the whole raid asks for a second click. The first click remembers what was asked:
-- the sum, the reason and who is in the raid. The second one does exactly that, and only if all
-- three are still the same; after an edit of the sum or of the reason, after someone joined or
-- left, or after a field refused what was typed, it is a first click again and writes nothing.
local function rosterKey(rows)
    local names = {}
    for i, r in ipairs(rows) do names[i] = r.name end
    table.sort(names)
    return table.concat(names, ",")
end
local function isArmed(b)
    return armed and armed.b == b and GetTime() < armed.till and armed.refusals == ui.refusals
end
local function twice(b, op)
    local key = rosterKey(A.pointsRoster())
    local a = isArmed(b) and armed
    if a and a.key == key and a.op.amount == op.amount and a.op.reason == op.reason then
        armed = nil
        act(a.op)
    else
        armed = {b = b, till = GetTime() + 4, op = op, key = key, refusals = ui.refusals}
    end
    draw()
end
local BW = math.floor((INNER - 12) / 4)
local raidGive = ui.button(f, "", function(self)
    twice(self, {scope = "R", amount = A.pointsOpt("give"), reason = reasonText()})
end)
local raidTake = ui.button(f, "", function(self)
    twice(self, {scope = "R", amount = -A.pointsOpt("take"), reason = reasonText()})
end)
local undo = ui.button(f, "Отменить", function()
    local ok, err = A.pointsUndo()
    if not ok then A.print(err) end
end)
local timerBtn = ui.button(f, "Таймер", function()
    if A.pointsTimer() then A.pointsTimerStop() else
        local ok, err = A.pointsTimerStart(A.pointsOpt("timerAmount"), A.pointsOpt("timerMinutes"), "Таймер")
        if not ok then A.print(err) end
    end
    draw()
end)
for i, b in ipairs({raidGive, raidTake, undo, timerBtn}) do
    b:SetWidth(BW); b:SetHeight(22)
    place(b, f, PAD + (i - 1) * (BW + 4), 86)
end
local empty = ui.text(f, "small")
empty:SetWidth(INNER - 20); empty:SetJustifyH("LEFT"); empty:SetJustifyV("TOP")
place(empty, f, PAD + 4, LIST_TOP + 8)
local status = ui.line(f, "small", INNER)
place(status, f, PAD, LIST_TOP + ROWS * RH + 6)

local function scroll(_, delta)
    local n = math.max(0, math.min(#list - ROWS, offset - delta))
    if n ~= offset then offset = n; GameTooltip:Hide(); draw() end
end
local function ago(seconds)
    if seconds < 90 then return math.floor(seconds) .. " с" end
    return math.floor(seconds / 60) .. " мин"
end
local function rowTip(self)
    local r = self.row
    if not r then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(r.name)
    if r.main then GameTooltip:AddLine("Альт. EP начисляются и списываются у мейна: " .. r.main .. ".", .82, .86, .89, true) end
    if r.inGuild == false then GameTooltip:AddLine("Не в вашей гильдии: EP у него нет.", .82, .86, .89, true)
    elseif r.inGuild and not r.ep then GameTooltip:AddLine("В офицерской заметке нет EP.", .82, .86, .89, true) end
    if not r.online then GameTooltip:AddLine("Не в сети.", .82, .86, .89) end
    if r.dead or r.deathText then
        local head = r.dead and "Мёртв" or ("Умер " .. ago(r.deathAgo or 0) .. " назад, сейчас жив")
        if r.deathNo then head = head .. ". В этом бою умер " .. r.deathNo .. "-м" end
        GameTooltip:AddLine(head .. ".", 1, .82, .3, true)
        GameTooltip:AddLine("От чего: " .. (r.deathText or "неизвестно, смерть не попала в журнал боя") .. ".", 1, 1, 1, true)
    end
    GameTooltip:Show()
end
-- A row is reused for whoever stands at its place, and the list is put in order again when
-- someone dies. A press and its release are two moments: the fine goes to the player the button
-- showed when it was pressed, and if another one stands there by the release, to nobody.
local function pressed(self)
    local row = self:GetParent().row
    self.pressedFor = row and row.name
end
local function samePlayer(self)
    local row, was = self:GetParent().row, self.pressedFor
    self.pressedFor = nil
    if row and was and was ~= row.name then
        A.print("Список сдвинулся под курсором: кнопка была нажата у " .. was .. ", а отпущена у " .. row.name .. ". EP не тронуты, нажмите ещё раз.")
        return nil
    end
    return row
end
-- whom and how much exactly: the caption of a narrow button shortens the sum
local function buttonTip(self)
    local row = self:GetParent().row
    if not row or not self.on then return end
    local amount = A.pointsOpt(self.minus and "take" or "give")
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText((self.minus and "Штраф: " or "Награда: ") .. row.name)
    GameTooltip:AddLine((self.minus and "-" or "+") .. A.money(amount) .. " EP" .. (row.main and (", с баланса мейна " .. row.main) or ""), 1, 1, 1, true)
    GameTooltip:Show()
end
local rows = {}
for i = 1, ROWS do
    local r = CreateFrame("Button", nil, f)
    r:SetWidth(INNER - 6); r:SetHeight(RH - 1)
    place(r, f, PAD, LIST_TOP + (i - 1) * RH)
    r.plate = ui.solid(r, "BACKGROUND"); r.plate:SetAllPoints(r)
    r.over = ui.solid(r, "HIGHLIGHT"); r.over:SetAllPoints(r)
    r.skull = r:CreateTexture(nil, "ARTWORK")
    r.skull:SetTexture(SKULL)
    r.skull:SetWidth(14); r.skull:SetHeight(14)
    r.skull:SetPoint("LEFT", r, "LEFT", 3, 0)
    r.no = ui.line(r, "small", 16)
    r.no:SetPoint("LEFT", r, "LEFT", 19, 0)
    r.name = ui.line(r, "text", 126)
    r.name:SetPoint("LEFT", r, "LEFT", 36, 0)
    r.ep = ui.line(r, "num", 74)
    r.ep:SetJustifyH("RIGHT")
    r.ep:SetPoint("RIGHT", r, "RIGHT", -130, 0)
    r.take = ui.button(r, "", function(self)
        local row = samePlayer(self)
        if row then act({scope = "P", who = row.name, amount = -A.pointsOpt("take"), reason = reasonText()}) end
    end)
    r.give = ui.button(r, "", function(self)
        local row = samePlayer(self)
        if row then act({scope = "P", who = row.name, amount = A.pointsOpt("give"), reason = reasonText()}) end
    end)
    r.take.minus = true
    for _, b in ipairs({r.take, r.give}) do
        b:HookScript("OnMouseDown", pressed)
        b:HookScript("OnEnter", buttonTip)
        b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end
    r.take:SetWidth(61); r.take:SetHeight(RH - 3); r.take:SetPoint("RIGHT", r, "RIGHT", -64, 0)
    r.give:SetWidth(61); r.give:SetHeight(RH - 3); r.give:SetPoint("RIGHT", r, "RIGHT", -1, 0)
    r:EnableMouseWheel(true); r:SetScript("OnMouseWheel", scroll)
    r:SetScript("OnEnter", rowTip)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = r
end
local track = ui.solid(f, "ARTWORK"); track:SetWidth(2)
local thumb = ui.solid(f, "OVERLAY"); thumb:SetWidth(2)
f:EnableMouseWheel(true); f:SetScript("OnMouseWheel", scroll)

-- puts the window into the shape of the mode and of the number of rows; does nothing when
-- neither has changed
local shape, shapeRows, listTop = nil, nil, LIST_TOP
local function arrange(mode, count)
    local n = count == 0 and 3 or math.min(count, ROWS)
    if mode == shape and n == shapeRows then return end
    shape, shapeRows = mode, n
    local w = WIDTH[mode]
    local inner = w - 2 * PAD
    listTop = mode == "edit" and LIST_TOP or 36
    f:SetWidth(w); f:SetHeight(listTop + n * RH + 28)
    title:SetWidth(inner - 66)
    for i, r in ipairs(rows) do
        r:SetWidth(inner - 6)
        place(r, f, PAD, listTop + (i - 1) * RH)
        r.ep:ClearAllPoints()
        r.ep:SetPoint("RIGHT", r, "RIGHT", mode == "edit" and -130 or -4, 0)
        r.name:SetWidth(mode == "names" and inner - 46 or 126)
    end
    empty:SetWidth(inner - 12)
    place(empty, f, PAD + 4, listTop + 6)
    status:SetWidth(inner)
    place(status, f, PAD, listTop + n * RH + 6)
end

draw = function()
    if not f:IsShown() or not A.theme then return end
    local t = A.theme
    local canEdit, canView = A.pointsCanEdit(), A.pointsCanView()
    list = A.pointsRoster()
    if armed and (GetTime() >= armed.till or armed.refusals ~= ui.refusals or armed.key ~= rosterKey(list)) then armed = nil end
    -- under the cursor the rows keep their places: a death marks its row at once, but the row
    -- moves up only when the cursor has left the window (newcomers go to the end meanwhile)
    if shownOrder and f.IsMouseOver and f:IsMouseOver() then
        local byName, kept = {}, {}
        for _, row in ipairs(list) do byName[row.name] = row end
        for _, name in ipairs(shownOrder) do
            local row = byName[name]
            if row then kept[#kept + 1] = row; byName[name] = nil end
        end
        for _, row in ipairs(list) do
            if byName[row.name] then kept[#kept + 1] = row end
        end
        list = kept
    end
    shownOrder = {}
    for i, row in ipairs(list) do shownOrder[i] = row.name end
    offset = math.max(0, math.min(offset, #list - ROWS))
    arrange(canEdit and "edit" or (canView and "view" or "names"), #list)
    local give, take = A.pointsOpt("give"), A.pointsOpt("take")
    title:SetText(canView and "EP рейда" or "Рейд: кто мёртв")
    title:SetTextColor(A.rgb(t.c.gold))
    takeLabel:SetTextColor(A.rgb(t.c.dim)); giveLabel:SetTextColor(A.rgb(t.c.dim))
    for _, w in ipairs({takeLabel, takeEdit, giveLabel, giveEdit, reasonEdit, raidGive, raidTake, undo, timerBtn}) do show(w, canEdit) end
    -- the settings of the module are on the tab «EP», which only the raid's leader has
    show(gear, A.role() == "leader")
    if canEdit then
        if not takeEdit.focus then takeEdit:Set(take) end
        if not giveEdit.focus then giveEdit:Set(give) end
        local inGroup = #list > 0
        -- the question names the sum the second click will write
        raidGive:SetLabel(isArmed(raidGive) and ("Всем +" .. short(armed.op.amount) .. "?") or ("Рейду +" .. short(give)))
        raidTake:SetLabel(isArmed(raidTake) and ("Всем -" .. short(-armed.op.amount) .. "?") or ("Рейду -" .. short(take)))
        raidGive:SetOn(inGroup); raidTake:SetOn(inGroup)
        raidGive:SetPrimary(isArmed(raidGive)); raidTake:SetPrimary(isArmed(raidTake))
        ui.tip(raidGive, "Начислить всему рейду по " .. A.money(give) .. " EP", "Каждому игроку рейда из вашей гильдии, один раз на мейна. Нужен второй щелчок.")
        ui.tip(raidTake, "Снять со всего рейда по " .. A.money(take) .. " EP", "С каждого игрока рейда из вашей гильдии, один раз с мейна. Нужен второй щелчок.")
        local last = A.pointsUndoLine()
        undo:SetOn(last ~= nil and not A.pointsBusy())
        ui.tip(undo, "Отменить последнее изменение", last and ("Вернёт обратно: " .. last)
            or "Отменять нечего: в этом сеансе вы ещё ничего не меняли или последнее изменение не подтверждено.")
        local tm = A.pointsTimer()
        if tm then
            local left = math.max(0, (tonumber(tm.next) or 0) - time())
            timerBtn:SetLabel(string.format("Таймер %d:%02d", math.floor(left / 60), left % 60))
            ui.tip(timerBtn, "Таймер включён", "+" .. A.money(tm.amount) .. " EP рейду каждые " .. tm.minutes .. " мин. Щелчок останавливает.")
        else
            timerBtn:SetLabel("Таймер")
            ui.tip(timerBtn, "Начислять EP по таймеру", "Щелчок включает: +" .. A.money(A.pointsOpt("timerAmount")) .. " EP рейду каждые "
                .. A.pointsOpt("timerMinutes") .. " мин. Сумма и интервал меняются в настройках (шестерёнка).")
        end
        timerBtn:SetPrimary(tm ~= nil)
    end
    empty:SetText(canView and "Вы не в группе. Здесь появится список рейда: мёртвые сверху, рядом с каждым его EP."
        or "Вы не в группе. Здесь появится список рейда: мёртвые сверху. Офицерские заметки вам не видны, поэтому балансов не будет.")
    empty:SetTextColor(A.rgb(t.c.dim))
    show(empty, #list == 0)
    for i, r in ipairs(rows) do
        local row = list[i + offset]
        r.row = row
        show(r, row)
        if row then
            ui.tint(r.plate, t.c.row, (i % 2 == 0) and (t.light and .07 or t.a.row) or 0)
            ui.tint(r.over, t.light and "3a2a1a" or "ffffff", .08)
            show(r.skull, row.dead or row.deathText)
            r.skull:SetVertexColor(1, 1, 1, row.dead and 1 or .35)
            r.no:SetText(row.deathNo and tostring(row.deathNo) or "")
            r.no:SetTextColor(A.rgb(row.dead and t.c.warn or t.c.dim))
            local hex = row.online and ui.classHex(row.class, t) or t.c.btnOff
            r.name:SetText("|cff" .. hex .. row.name .. "|r" .. (row.main and (" |cff" .. t.c.dim .. "> " .. row.main .. "|r") or ""))
            r.ep:SetText(canView and (row.ep and A.money(row.ep) or "-") or "")
            r.ep:SetTextColor(A.rgb(row.ep and t.c.ep or t.c.dim))
            show(r.take, canEdit); show(r.give, canEdit)
            if canEdit then
                r.take:SetLabel("-" .. short(take)); r.give:SetLabel("+" .. short(give))
                r.take:SetOn(row.ep ~= nil and row.ep > 0); r.give:SetOn(row.ep ~= nil)
                r.take:SetTone(t.c.warn); r.give:SetTone(t.c.good)
            end
        end
    end
    local overflow = #list > ROWS
    show(track, overflow); show(thumb, overflow)
    if overflow then
        local hgt = ROWS * RH - 1
        local part = math.max(10, hgt * ROWS / #list)
        track:ClearAllPoints(); track:SetPoint("TOPRIGHT", rows[1], "TOPRIGHT", 5, 0); track:SetHeight(hgt)
        thumb:ClearAllPoints(); thumb:SetPoint("TOPRIGHT", rows[1], "TOPRIGHT", 5, -(hgt - part) * offset / (#list - ROWS)); thumb:SetHeight(part)
        ui.tint(track, t.light and "3a2a1a" or "000000", .35); ui.tint(thumb, t.c.accent, .95)
    end
    local dead = 0
    for _, row in ipairs(list) do if row.dead then dead = dead + 1 end end
    local waiting = A.queueLength()
    -- who may not change EP is told so in one short line, where the buttons would have been explained
    local why = canEdit and "" or (canView and "Только просмотр. " or "EP не видны. ")
    if not canEdit then waiting = 0 end
    status:SetText(why .. (#list > 0 and ("В рейде: " .. #list .. (dead > 0 and (", мёртвых: " .. dead) or "") .. ". ") or "")
        .. (waiting > 0 and ("Записей в очереди: " .. waiting .. ".") or ""))
    status:SetTextColor(A.rgb(waiting > 0 and t.c.accent or t.c.dim))
end
local since = 0
f:SetScript("OnUpdate", function(_, elapsed)
    since = since + elapsed
    if since < .5 then return end
    since = 0
    draw()
end)
-- Deaths are written down while the window is in use: open, or folded into its button.
local function inUse()
    A.pointsWindowShown = (f:IsShown() or ArimLootDB.epPinned == true) and true or nil
    A.pointsWatch()
end
f:SetScript("OnHide", function()
    armed, shownOrder = nil, nil
    inUse()
end)
-- the button has been dragged somewhere by the player (until then it is only the folded window)
local function pinPlaced()
    local at = ArimLootDB.ArimLootPointsButton
    return type(at) == "table" and not at.fresh
end
local function pinRemove()
    ArimLootDB.epPinned, ArimLootDB.ArimLootPointsButton = nil, nil
end
function A.pointsShow()
    if not A.pointsOn() then
        return A.print(A.role() == "leader" and "Модуль EP выключен: настройки (/arim), вкладка «EP»."
            or "Модуль EP выключен. Он включается на вкладке «EP», а она видна в роли «Я веду рейд»: настройки (/arim), «Справка», «Сменить роль».")
    end
    if not f:IsShown() then
        if not A.restoreFrame(f) then A.anchorFrame(f, 300, 240) end
    end
    f:Show()
    if not pinPlaced() then pinRemove() end
    A.pointsPin()
    A.refreshGuild()
    draw()
end
function A.pointsToggle()
    if f:IsShown() then f:Hide() else A.pointsShow() end
end
A.pointsRefresh = function()
    if f:IsShown() then draw() end
    if A.refreshSettings then A.refreshSettings() end
end

---------------------------------------------------------------- the window's button
-- «Свернуть» leaves a round button in place of the window, the size and the look of the buttons
-- at the minimap. It appears right under the cursor and glows for a second, ready to be dragged.
-- Dragged once, it is a button of its own: it stays where it was put, also between sessions and
-- while the window is open, and the cross closes the window only. Until then it is just the folded
-- window: opening the window takes it away, and the next «Свернуть» puts it under the cursor again.
-- A click opens the window and folds it, a right click takes the button away.
-- It is a child of UIParent and not of the minimap: ElvUI and its plugins collect everything
-- that sits on the minimap into a panel of theirs and take the dragging away from it.
local GLOW = 1                 -- seconds
local pin
-- 3.5.0 put the button beside the minimap and kept no place for it until it was dragged: it is
-- still found there, at the lower left corner or on the other side when there is no room
local function pinHome()
    local x, top = 0, 0
    local l, r, b = Minimap and Minimap:GetLeft(), Minimap and Minimap:GetRight(), Minimap and Minimap:GetBottom()
    if l and r and b then
        local k = Minimap:GetEffectiveScale() / UIParent:GetEffectiveScale()
        l, r, b = l * k, r * k, b * k
        x = (l > 40 and l - 20 or r + 20) - UIParent:GetWidth() / 2
        top = b + 31 - UIParent:GetHeight() / 2
    end
    A.anchorFrame(pin, x, top)
end
local function makePin()
    pin = CreateFrame("Button", "ArimLootPointsButton", UIParent)
    pin:Hide()
    pin:SetWidth(31); pin:SetHeight(31)
    pin:SetFrameLevel(8)
    pin:SetMovable(true); pin:SetClampedToScreen(true); pin:EnableMouse(true)
    pin:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local back = pin:CreateTexture(nil, "BACKGROUND")
    back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    back:SetWidth(25); back:SetHeight(25); back:SetPoint("CENTER", pin, "CENTER", 0, 1)
    pin.mark = ui.mark(pin, 20, "ARTWORK")
    pin.mark:SetPoint("CENTER", pin, "CENTER", 0, 1)
    local border = pin:CreateTexture(nil, "OVERLAY")
    border:SetWidth(53); border:SetHeight(53); border:SetPoint("TOPLEFT", pin, "TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    pin.glow = pin:CreateTexture(nil, "BORDER")
    pin.glow:SetTexture("Interface\\Cooldown\\starburst"); pin.glow:SetBlendMode("ADD")
    pin.glow:SetVertexColor(1, .82, .35)
    pin.glow:SetWidth(78); pin.glow:SetHeight(78); pin.glow:SetPoint("CENTER", pin, "CENTER", 0, 1)
    pin.glow:Hide()
    pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    A.dragHandle(pin, pin)
    pin:HookScript("OnDragStart", function() GameTooltip:Hide() end)
    -- the place is kept in the addon's own settings, not in the client's list of moved frames
    pin:HookScript("OnDragStop", function(self) self:SetUserPlaced(false); A.pointsPin() end)
    pin:SetScript("OnClick", function(_, button)
        -- the second half of a double click on «Свернуть» lands here
        if GetTime() - (pin.foldedAt or 0) < .3 then return end
        ui.settle()
        GameTooltip:Hide()
        PlaySound("igMainMenuOptionCheckBoxOn")
        if button ~= "RightButton" then return A.pointsToggle() end
        pinRemove()
        A.pointsPin()
        A.print("Кнопка окна EP убрана. Вернуть её: значок «Свернуть» в окне EP рейда (/arim ep).")
    end)
    ui.tip(pin, "EP рейда", "Щелчок - открыть или свернуть окно. Перетащите кнопку, чтобы переставить. Правый щелчок - убрать кнопку.")
end
-- bright for the first half of the time, then fades out
local function glowStep(self)
    local left = 1 - (GetTime() - self.foldedAt) / GLOW
    if left > 0 then return self.glow:SetAlpha(math.min(1, left * 2)) end
    self.glow:Hide()
    self:SetScript("OnUpdate", nil)
end
-- shows the button when the window is pinned and the module is on; called at login, after a reset
-- of the settings and whenever either of the two changes
function A.pointsPin()
    local on = ArimLootDB.epPinned == true and A.pointsOn()
    if on and not pin then makePin() end
    if on and not pin:IsShown() and not A.restoreFrame(pin) then pinHome() end
    if pin then
        -- a button without a place of its own may have appeared over an open window (the settings)
        pin:SetFrameStrata(pinPlaced() and "MEDIUM" or "FULLSCREEN")
        show(pin, on)
    end
    inUse()
end
local told
pinDown = function()
    if not pinPlaced() then
        -- the middle of the coin comes under the tip of the cursor
        local x, y = GetCursorPosition()
        local k = UIParent:GetEffectiveScale()
        ArimLootDB.ArimLootPointsButton = {x / k - UIParent:GetWidth() / 2,
            y / k + 14.5 - UIParent:GetHeight() / 2, anchor = "TOP", fresh = true}
        if not told then
            told = true
            A.print("Окно EP свёрнуто в кнопку под курсором. Перетащите её, куда удобно: там она и останется. Щелчок открывает окно, правый щелчок убирает кнопку.")
        end
    end
    ArimLootDB.epPinned = true
    f:Hide()
    GameTooltip:Hide()
    A.pointsPin()
    pin.foldedAt = GetTime()
    pin.glow:SetAlpha(1); pin.glow:Show()
    pin:SetScript("OnUpdate", glowStep)
end
A.pointsModuleChanged = function()
    if not A.pointsOn() then f:Hide() end
    A.pointsPin()
    if A.settingsTabs then A.settingsTabs() end
end

---------------------------------------------------------------- toasts: «вам начислено», «с вас списано»
-- A card that appears when the player's own EP change: the mark of EP in a rim of the sign's
-- colour (or the item bought), the sum in large digits, the reason and who did it. Up to three stand one under
-- another; the stack is dragged as one and remembers its place. A click opens the journal on «Я».
local TW, TH, TGAP, TMAX, TLIFE = 286, 58, 4, 3, 9
local holder, cards, active = nil, {}, {}
local function restack()
    for i, c in ipairs(active) do
        c:ClearAllPoints()
        c:SetPoint("TOP", holder, "TOP", 0, -(i - 1) * (TH + TGAP))
    end
    show(holder, active[1] ~= nil)
end
local function dismiss(card)
    for i, c in ipairs(active) do
        if c == card then table.remove(active, i); break end
    end
    card.busy = nil
    card:Hide()
    restack()
end
local function makeCard()
    local c = ui.panel(nil, holder)
    c:SetWidth(TW); c:SetHeight(TH)
    c:SetFrameStrata("HIGH")
    A.dragHandle(c, holder)
    -- a wash of the sign's colour from the left edge: bright for a moment, then barely there
    c.glow = ui.solid(c, "BORDER")
    c.glow:SetPoint("TOPLEFT", c, "TOPLEFT", 2, -2); c.glow:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -2, 2)
    c.bar = ui.solid(c, "ARTWORK")
    c.bar:SetWidth(3)
    c.bar:SetPoint("TOPLEFT", c, "TOPLEFT", 2, -2); c.bar:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 2, 2)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetWidth(34); c.icon:SetHeight(34)
    c.icon:SetPoint("LEFT", c, "LEFT", 11, 0)
    c.rim = c:CreateTexture(nil, "OVERLAY")
    c.rim:SetTexture(A.media .. "iconborder")
    c.rim:SetWidth(38); c.rim:SetHeight(38)
    c.rim:SetPoint("CENTER", c.icon, "CENTER", 0, 0)
    c.head = ui.line(c, "small", TW - 80)
    c.head:SetPoint("TOPLEFT", c, "TOPLEFT", 52, -7)
    c.amount = ui.text(c, "big")
    c.amount:SetPoint("TOPLEFT", c, "TOPLEFT", 52, -21)
    c.after = ui.text(c, "small")
    c.after:SetPoint("BOTTOMLEFT", c.amount, "BOTTOMRIGHT", 8, 1)
    c.line = ui.line(c, "small", TW - 62)
    c.line:SetPoint("TOPLEFT", c, "TOPLEFT", 52, -40)
    c.close = ui.iconButton(c, "close", 14, function() dismiss(c) end)
    c.close:SetPoint("TOPRIGHT", c, "TOPRIGHT", -6, -6)
    ui.bindItemTip(c, function(self)
        self.hold = true
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        if self.link then GameTooltip:SetHyperlink(self.link) else GameTooltip:SetText(self.tipHead or "EP") end
        GameTooltip:AddLine("Щелчок открывает журнал, правая кнопка закрывает. Окно можно перетащить.", .82, .86, .89, true)
        GameTooltip:Show()
    end)
    c:HookScript("OnLeave", function(self) self.hold = nil end)
    c:SetScript("OnMouseDown", function(self) self.pressX, self.pressY = GetCursorPosition() end)
    c:SetScript("OnMouseUp", function(self, button)
        local x, y = GetCursorPosition()
        if self.pressX and (math.abs(x - self.pressX) > 4 or math.abs(y - self.pressY) > 4) then return end     -- a drag
        if button == "RightButton" then return dismiss(self) end
        if IsShiftKeyDown() and self.link and HandleModifiedItemClick then return HandleModifiedItemClick(self.link) end
        dismiss(self)
        if A.journalShowMine then A.journalShowMine() end
    end)
    c:SetScript("OnUpdate", function(self)
        local now = GetTime()
        if self.hold then self.untilT = math.max(self.untilT, now + 2.5) end
        local left, age = self.untilT - now, now - self.bornT
        if left <= 0 then return dismiss(self) end
        self:SetAlpha(math.max(0, math.min(1, age / .18, left / 1.1)))
        if not self.settled then
            local a = .10 + .5 * math.max(0, 1 - age / .9)
            self.glow:SetGradientAlpha("HORIZONTAL", self.r, self.g, self.b, a, self.r, self.g, self.b, 0)
            self.settled = age >= .9
        end
        -- a change of the whole raid or guild does not say what is left: the roster will
        if self.watch and now >= self.watch then
            self.watch = now + .5
            local ep = A.guildEntry(A.me())
            if ep and ep ~= self.epWas then
                self.watch = nil
                self.after:SetText("стало " .. A.money(ep))
            end
        end
    end)
    return c
end
-- d: plus, head, amount, after, line, item, color, link, watch, quiet
local function push(d)
    local t = A.theme
    if not t then return end
    if not holder then
        holder = CreateFrame("Frame", "ArimLootEPToast", UIParent)
        holder:SetWidth(TW); holder:SetHeight(TH)
        holder:SetFrameStrata("HIGH")
        holder:SetMovable(true); holder:SetClampedToScreen(true)
        if not A.restoreFrame(holder) then A.anchorFrame(holder, 0, 190) end
    end
    local c
    if #active >= TMAX then c = table.remove(active, 1) end
    if not c then
        for _, x in ipairs(cards) do
            if not x.busy then c = x; break end
        end
    end
    if not c then c = makeCard(); cards[#cards + 1] = c end
    local tone = d.plus and t.c.good or t.c.warn
    c.r, c.g, c.b = A.rgb(tone)
    c.busy, c.settled, c.hold, c.sample = true, nil, nil, nil
    c.bornT, c.untilT = GetTime(), GetTime() + TLIFE
    c.link, c.tipHead = d.link, d.head
    ui.tint(c.bar, tone, 1)
    if d.item then
        c.icon:SetTexture(GetItemIcon(d.item) or "Interface\\Icons\\INV_Misc_QuestionMark")
        c.icon:SetTexCoord(.07, .93, .07, .93)
        c.rim:SetVertexColor(A.rgb(d.color or "a335ee"))
    else
        ui.setMark(c.icon)
        ui.tint(c.rim, tone, 1)
    end
    c.head:SetText(d.head); c.head:SetTextColor(A.rgb(t.c.dim))
    c.amount:SetText(d.amount); c.amount:SetTextColor(A.rgb(tone))
    c.after:SetText(d.after or ""); c.after:SetTextColor(A.rgb(t.c.dim))
    c.line:SetText(d.line or ""); c.line:SetTextColor(A.rgb(t.c.ink))
    c.watch, c.epWas = d.watch and (GetTime() + 1) or nil, d.watch and A.guildEntry(A.me()) or nil
    c.opacity = A.opt().opacity / 100
    c:paint(t)
    c.glow:SetGradientAlpha("HORIZONTAL", c.r, c.g, c.b, .6, c.r, c.g, c.b, 0)
    c:SetAlpha(0)
    active[#active + 1] = c
    restack()
    c:Show()
    ui.refreshItemTip(c)
    if A.pointsOpt("toastSound") and not d.quiet then PlaySound(d.plus and "LOOTWINDOWCOINSOUND" or "igBackPackCoinCancel") end
    return c
end
local function fromWhom(name)
    return "|cff" .. A.theme.c.dim .. "от " .. name .. "|r"
end
local told, NEWS_AGE = {}, 600
-- a change of EP that has just been written: is it about me?
A.pointsNews = function(e)
    if told[e.id] or not A.theme or not A.pointsOn() or not A.pointsOpt("toast") then return end
    -- old news, a transfer from EPGP, an unconfirmed change or a guild change that was cut short
    -- (whom it reached is not known) are for the journal only
    if e.imp or e.state ~= "A" or (e.cut and e.scope == "G") or time() - e.t > NEWS_AGE then return end
    if not A.pointsTouchesMe(e) then return end
    told[e.id] = true
    local plus
    if e.pct then plus = e.pct > 0 elseif e.amount then plus = e.amount > 0 else plus = (e.sum or 0) > 0 end
    local head
    if e.undo then head = plus and "ОТМЕНА СПИСАНИЯ" or "ОТМЕНА НАЧИСЛЕНИЯ"
    elseif e.scope == "R" then head = plus and "НАГРАДА ВСЕМУ РЕЙДУ" or "ШТРАФ ВСЕМУ РЕЙДУ"
    elseif e.scope == "G" then head = plus and "НАГРАДА ВСЕЙ ГИЛЬДИИ" or "СПИСАНИЕ СО ВСЕЙ ГИЛЬДИИ"
    else head = plus and "ВАМ НАЧИСЛЕНО" or "С ВАС СПИСАНО" end
    -- on an alt the EP are the main's
    local me, main = A.me(), A.mainOf(A.me())
    if main ~= me then head = head .. ", мейн " .. main end
    local amount = A.pointsAmountText(e)
    if e.pct and e.scope == "P" and e.sum then amount = amount .. " (" .. A.pointsSigned(e.sum) .. " EP)" end
    local reason = (e.reason and e.reason ~= "") and e.reason or "без причины"
    push({plus = plus, head = head, amount = amount, after = e.scope == "P" and e.ep and ("стало " .. A.money(e.ep)) or nil,
        line = reason .. "  " .. fromWhom(e.by), watch = e.scope ~= "P"})
end
-- an item handed to me and paid for with EP
A.journalNews = function(e)
    if not A.theme or not A.pointsOn() or not A.pointsOpt("toast") then return end
    if e.who ~= A.me() or e.price <= 0 or e.auto ~= "A" or time() - e.t > NEWS_AGE then return end
    push({plus = false, head = "ПРЕДМЕТ ЗА EP", amount = "-" .. A.money(e.price) .. " EP", after = e.ep and ("стало " .. A.money(e.ep)) or nil,
        line = "|cff" .. e.color .. e.name .. "|r  " .. fromWhom(e.by), item = e.item, color = e.color, link = A.journalLink(e)})
end
-- how it looks: the button on the page «Оповещения» and a pick of the mark on «Окно и вид»
-- (quiet: without the sound; a sample already on screen is replaced, not stacked)
function A.pointsToastDemo(minus, quiet)
    local me = A.me()
    if quiet then
        for i = #active, 1, -1 do
            if active[i].sample then dismiss(active[i]) end
        end
    end
    local c
    if minus then
        c = push({plus = false, head = "С ВАС СПИСАНО", amount = "-500 EP", after = "стало 29 500", line = "пример: стоял в огне  " .. fromWhom(me), quiet = quiet})
    else
        c = push({plus = true, head = "ВАМ НАЧИСЛЕНО", amount = "+500 EP", after = "стало 30 500", line = "пример: убийство босса  " .. fromWhom(me), quiet = quiet})
    end
    if c then c.sample = quiet end
    return c
end

---------------------------------------------------------------- pages of the settings window
-- api: newPage(caption, width, hidden) -> page, index; refreshers; refresh(); CW; isCurrent(index)
function A.pointsPages(api)
    local newPage, refreshers, refresh, CW = api.newPage, api.refreshers, api.refresh, api.CW

    ------------------------------------------------ «EP»
    -- for whoever runs the raid; a raider sees his EP in the header and its changes in «Журнал»
    local p, pIndex = newPage("EP", nil, function() return A.role() ~= "leader" end, {rank = 20})
    A.pointsPage = pIndex
    local onCheck = ui.check(p, "Модуль EP включён", function(v) A.pointsSetOn(v); refresh() end)
    p:Row(onCheck, 22)
    p:Note("EP хранятся в офицерских заметках в виде «EP,GP», как у аддона EPGP, но сам EPGP не нужен. Альт с ником мейна в заметке тратит и получает EP мейна.", 3)
    local rightsNote = p:Note("", 2)
    local half = math.floor(CW / 2)
    local openBtn = ui.button(p, "Окно EP рейда", function() A.pointsShow() end, true)
    openBtn:SetWidth(half - 3); openBtn:SetHeight(24)
    ui.tip(openBtn, "Список рейда с балансами", "Мёртвые сверху, у каждого кнопки штрафа и награды. Окно сворачивается в кнопку, её можно поставить у миникарты. Команда: /arim ep.")
    -- the same list a raider has as a tab: everyone in the guild with EP, the richest first
    local guildBtn = ui.button(p, "EP гильдии", function() A.showSettings(A.guildPage) end, true)
    guildBtn:SetWidth(CW - half - 3); guildBtn:SetHeight(24)
    ui.tip(guildBtn, "EP всей гильдии", "Все, у кого есть EP, по убыванию, и поиск по нику. У каждого кнопки «-» и «+»: снять или начислить EP одному игроку, в рейде он или нет.")
    place(openBtn, p, 0, p.y); place(guildBtn, p, half + 3, p.y)
    p:Gap(30)
    p:Rule()
    local takeLabel2, giveLabel2 = p:Label("Штраф"), p:Label("Награда")
    takeLabel2:SetWidth(50); giveLabel2:SetWidth(56)
    place(takeLabel2, p, 0, p.y + 3); place(giveLabel2, p, half + 4, p.y + 3)
    local takeEdit2 = ui.edit(p, 84, 7, function(v) if whole(v) then A.pointsSetOpt("take", v); return v end end)
    local giveEdit2 = ui.edit(p, 84, 7, function(v) if whole(v) then A.pointsSetOpt("give", v); return v end end)
    takeEdit2.range, giveEdit2.range = "целое число от 1", "целое число от 1"
    place(takeEdit2, p, half - 84 - 4, p.y); place(giveEdit2, p, CW - 84, p.y)
    p:Gap(26)
    p:Note("Суммы на кнопках в окне EP рейда.")
    local announce = ui.check(p, "Сообщать об изменениях EP в чат", function(v) A.pointsSetOpt("announce", v) end)
    p:Row(announce, 22)
    p:Note("Рейду и игроку из рейда - в чат рейда, всей гильдии - в чат гильдии. Об игроке не из рейда в чат не пишется.", 2)
    p:Rule()
    p:Row(p:Label("Таймер: EP рейду, пока идёт рейд"), 20)
    local amountLabel, everyLabel = p:Label("Сумма"), p:Label("каждые, мин")
    amountLabel:SetWidth(44); everyLabel:SetWidth(76)
    place(amountLabel, p, 0, p.y + 3); place(everyLabel, p, 118, p.y + 3)
    local timerAmount = ui.edit(p, 68, 7, function(v) if whole(v) then A.pointsSetOpt("timerAmount", v); return v end end)
    local timerMinutes = ui.edit(p, 40, 3, function(v) if whole(v) and v <= 240 then A.pointsSetOpt("timerMinutes", v); return v end end)
    timerAmount.range, timerMinutes.range = "целое число от 1", "целое число от 1 до 240"
    place(timerAmount, p, 44, p.y); place(timerMinutes, p, 196, p.y)
    local timerBtn2 = ui.button(p, "Старт", function()
        if A.pointsTimer() then A.pointsTimerStop() else
            local ok, err = A.pointsTimerStart(A.pointsOpt("timerAmount"), A.pointsOpt("timerMinutes"), "Таймер")
            if not ok then A.print(err) end
        end
        refresh()
    end)
    timerBtn2:SetWidth(CW - 244); timerBtn2:SetHeight(22)
    place(timerBtn2, p, 244, p.y - 1)
    p:Gap(26)
    local timerNote = p:Note("", 2)
    p:Rule()
    p:Row(p:Label("Списать со всей гильдии"), 20)
    local guildAmount, guildUnit = 10, "pct"
    local guildArmed            -- the first click: {till, amount, unit, reason, refusals}
    local function guildLive()
        return guildArmed and GetTime() < guildArmed.till and guildArmed.refusals == ui.refusals
    end
    local guildEdit = ui.edit(p, 68, 7, function(v) if whole(v) then guildAmount = v; guildArmed = nil; return v end end)
    guildEdit.range = "целое число от 1"
    local unitPick = ui.dropdown(p, 62, {{"pct", "%"}, {"ep", "EP"}}, function(v) guildUnit = v; guildArmed = nil; refresh() end)
    place(guildEdit, p, 0, p.y); place(unitPick, p, 72, p.y)
    -- The second click writes what the first one showed on the button, and only while the number,
    -- the unit and the reason are still those: otherwise it is a first click again.
    local guildBtn = ui.button(p, "Списать", function()
        if guildUnit == "pct" and guildAmount > 100 then guildArmed = nil; refresh(); return A.print("Процент не может быть больше 100.") end
        local reason = p.guildReason:GetText() or ""
        local a = guildLive() and guildArmed
        if a and a.amount == guildAmount and a.unit == guildUnit and a.reason == reason then
            guildArmed = nil
            local op = {scope = "G", reason = a.reason}
            if a.unit == "pct" then op.pct = -a.amount else op.amount = -a.amount end
            local ok, err = A.pointsChange(op)
            if not ok then A.print(err) end
        else
            guildArmed = {till = GetTime() + 5, amount = guildAmount, unit = guildUnit, reason = reason, refusals = ui.refusals}
        end
        refresh()
    end)
    -- the question does not wait for the page to be opened again
    api.leaving[#api.leaving + 1] = function() guildArmed = nil end
    guildBtn:SetWidth(CW - 150); guildBtn:SetHeight(22)
    place(guildBtn, p, 150, p.y - 1)
    p:Gap(26)
    p.guildReason = ui.input(p, CW, "Причина (например: еженедельное списание)", 40)
    p:Row(p.guildReason, 26)
    p:Note("Со всех, у кого есть EP, в сети они или нет. Процент округляется вверх, баланс не уходит ниже нуля. Нужен второй щелчок.", 3)
    p:Rule()
    local importBtn = ui.button(p, "Перенести журнал EPGP", function()
        local added, err, seen = A.pointsImport()
        if not added then A.print(err); return end
        A.print("Журнал EPGP перенесён: новых строк " .. added .. " (записей в EPGP: " .. seen.records .. ", не про EP: " .. seen.other
            .. ", старше года: " .. seen.old .. "). Смотрите вкладку «Журнал».")
        refresh()
    end)
    importBtn:SetWidth(190); importBtn:SetHeight(24)
    p:Row(importBtn, 30)
    local importNote = p:Note("", 3)
    refreshers[#refreshers + 1] = function(t)
        local on, canEdit, canView = A.pointsOn(), A.pointsCanEdit(), A.pointsCanView()
        onCheck:Set(on)
        rightsNote:SetText(not on and "Модуль выключен: окно EP, таймер и журнал EP не работают. Ставки и списание за вещи работают как прежде."
            or (canEdit and "У вас есть право править офицерские заметки: вам доступны штрафы, награды и таймер."
                or (canView and "Вы видите балансы, но менять EP может только тот, кому гильдия разрешила править офицерские заметки."
                    or "Офицерские заметки вам не видны: доступны журнал EP и список рейда без балансов.")))
        rightsNote:SetTextColor(A.rgb(canEdit and on and t.c.good or t.c.dim))
        openBtn:SetOn(on)
        if not takeEdit2.focus then takeEdit2:Set(A.pointsOpt("take")) end
        if not giveEdit2.focus then giveEdit2:Set(A.pointsOpt("give")) end
        if not timerAmount.focus then timerAmount:Set(A.pointsOpt("timerAmount")) end
        if not timerMinutes.focus then timerMinutes:Set(A.pointsOpt("timerMinutes")) end
        if not guildEdit.focus then guildEdit:Set(guildAmount) end
        unitPick:Set(guildUnit)
        announce:Set(A.pointsOpt("announce"))
        local tm = A.pointsTimer()
        timerBtn2:SetLabel(tm and "Стоп" or "Старт"); timerBtn2:SetPrimary(tm ~= nil); timerBtn2:SetOn(canEdit)
        if tm then
            local left = math.max(0, (tonumber(tm.next) or 0) - time())
            timerNote:SetText(string.format("Идёт: +%s EP рейду каждые %d мин, следующее через %d:%02d. Остановится само, если выйти из группы.",
                A.money(tm.amount), tm.minutes, math.floor(left / 60), left % 60))
        else
            timerNote:SetText("Каждому игроку рейда из гильдии, один раз на мейна. Работает, пока вы в группе; после /reload продолжает.")
        end
        if not guildLive() then guildArmed = nil end
        -- the question names what the second click will write
        guildBtn:SetLabel(guildArmed and ("Точно " .. A.money(guildArmed.amount) .. (guildArmed.unit == "pct" and "%" or " EP") .. "?")
            or "Списать со всех")
        guildBtn:SetPrimary(guildArmed ~= nil); guildBtn:SetOn(canEdit)
        importBtn:SetOn(on)
        local source, sourceGuild, others = A.pointsImportSource()
        importNote:SetText(source and ("Найден журнал EPGP гильдии " .. sourceGuild .. ": записей " .. #source .. ". Перенос ничего не меняет в заметках и в самом EPGP; повторный не создаёт дублей.")
            or (others and others[1] and ("В EPGP нет журнала вашей гильдии. Найдены журналы других: " .. table.concat(others, ", ", 1, math.min(#others, 3)) .. ". Чужая история не переносится."))
            or "Журнал EPGP читается, только пока аддон EPGP включён. Включите его на один заход, нажмите кнопку, потом EPGP можно выключить.")
    end

    -- the countdown of the timer and the «are you sure» of the guild button run by themselves
    local pSince = 0
    p:SetScript("OnUpdate", function(_, elapsed)
        pSince = pSince + elapsed
        if pSince < 1 then return end
        pSince = 0
        if api.isShown() and api.isCurrent(pIndex) and (A.pointsTimer() or guildArmed) then refresh() end
        if not api.isShown() then guildArmed = nil end
    end)

end
