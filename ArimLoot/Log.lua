local addon, A = ...
-- Diagnostics that outlive the session. Everything here ends up in the saved variables
-- (WTF\Account\<account>\SavedVariables\ArimLoot.lua), so a guild member who hit a problem
-- can send that one file, or copy the same text from the window of /arim report.
--   ArimLootDB.trace   what the addon did, step by step, with the time (every client)
--   ArimLootDB.errors  Lua errors raised inside Arim Loot, with the call stack
-- This file is first in the .toc: an error in any later file is caught too.
local TRACE_MAX = 400       -- lines kept
local ERR_MAX = 40          -- different errors kept
local version = GetAddOnMetadata and GetAddOnMetadata(addon, "Version") or "?"

local function db() return type(ArimLootDB) == "table" and ArimLootDB or nil end

local function plain(link)
    return type(link) == "string" and (link:match("%[(.-)%]") or link) or tostring(link)
end
A.plainLink = plain

local early = {}            -- lines written before the saved variables were there
function A.trace(text)
    local line = date("%d.%m %H:%M:%S") .. "  " .. tostring(text)
    local d = db()
    if not d then
        if #early < 60 then early[#early + 1] = line end
        return
    end
    local t = d.trace
    if type(t) ~= "table" then t = {}; d.trace = t end
    t[#t + 1] = line
    while #t > TRACE_MAX do table.remove(t, 1) end
end

---------------------------------------------------------------- Lua errors
local pendingErrors = {}    -- caught before the saved variables were there
local traced = {}           -- an error is put into the trace once a session, however often it repeats
local function store(msg, stack)
    local d = db()
    local list = pendingErrors
    if d then
        if type(d.errors) ~= "table" then d.errors = {} end
        list = d.errors
    end
    local now = time()
    for _, e in ipairs(list) do
        if type(e) == "table" and e.msg == msg then
            e.n, e.last, e.ver = (tonumber(e.n) or 1) + 1, now, version
            return
        end
    end
    list[#list + 1] = {msg=msg, stack=stack, t=now, last=now, n=1, ver=version}
    while #list > ERR_MAX do table.remove(list, 1) end
end

local function seen(msg, stack)
    msg = tostring(msg)
    if not msg:find("ArimLoot", 1, true) then return end
    msg = msg:sub(1, 500)
    store(msg, type(stack) == "string" and stack:sub(1, 1500) or "")
    if not traced[msg] then
        traced[msg] = true
        A.trace("ОШИБКА LUA: " .. msg)
    end
end

-- Our link sits on top of whatever handler is installed (the game's own, BugGrabber, ...)
-- and always passes the error on, so the player sees it exactly as before.
-- It passes it on with a tail call: that way the link is gone from the stack by the time the next
-- handler looks at it. Up to 3.4 it stayed there, and the game's error window named
-- ArimLoot\Log.lua first in every error of any addon: the window shows the stack from the fourth
-- level up, and with ElvUI's hook on the window the fourth level was our link.
-- If another addon puts its handler on top of ours and we go on top of it again, one error
-- passes through two of our links: only the one put there last records it.
local links, active = {}, nil
local hooked                -- is our link really in the chain? (BugGrabber lets nobody else in)
local function watch()
    if type(geterrorhandler) ~= "function" or type(seterrorhandler) ~= "function" then return end
    local previous = geterrorhandler()
    if previous and links[previous] then active, hooked = previous, true; return end
    local link
    link = function(msg, ...)
        if link == active then
            pcall(seen, msg, type(debugstack) == "function" and debugstack(2, 14, 0) or nil)
        end
        if previous then return previous(msg, ...) end
    end
    links[link] = true
    seterrorhandler(link)
    hooked = geterrorhandler() == link
    if hooked then active = link end
end
watch()

-- BugGrabber keeps the error handler to itself, so with it our link may never be called.
-- Its own list is read instead: on exit (to get into the saved variables) and for the report.
local function absorb()
    local theirs = type(BugGrabberDB) == "table" and BugGrabberDB.errors
    local d = db()
    if type(theirs) ~= "table" or not d then return end
    if type(d.errors) ~= "table" then d.errors = {} end
    local known = {}
    for _, e in ipairs(d.errors) do if type(e) == "table" and e.msg then known[e.msg] = true end end
    for _, b in ipairs(theirs) do
        local text = type(b) == "table" and b.message
        if type(text) == "table" then
            local parts = {}
            for i, part in ipairs(text) do parts[i] = tostring(part) end
            text = table.concat(parts)
        end
        if type(text) == "string" and text:find("ArimLoot", 1, true) then
            local msg = (text:match("^[^\n]*") or text):sub(1, 500)
            if not known[msg] then
                known[msg] = true
                local stack = type(b.stack) == "string" and b.stack or text:sub(#msg + 2)
                d.errors[#d.errors + 1] = {msg=msg, stack=stack:sub(1, 1500), t=time(), last=time(), n=tonumber(b.counter) or 1,
                    ver=version, from="BugGrabber"}
            end
        end
    end
    while #d.errors > ERR_MAX do table.remove(d.errors, 1) end
end
function A.logSaved() pcall(absorb) end
A.watchErrors = watch       -- once more after login: an addon loaded later may have put its handler on top

---------------------------------------------------------------- session header
local function yes(v) return v and "да" or "нет" end
local function addonVersion(name)
    if not IsAddOnLoaded or not IsAddOnLoaded(name) then return end
    return GetAddOnMetadata and GetAddOnMetadata(name, "Version") or "есть"
end
local function who()
    local name = UnitName and UnitName("player") or "?"
    local realm = GetRealmName and GetRealmName() or "?"
    local guild = IsInGuild and IsInGuild() and GetGuildInfo and GetGuildInfo("player") or nil
    return tostring(name) .. " - " .. tostring(realm) .. ", гильдия: " .. (guild or "нет")
end
local function rights()
    return "смотреть " .. yes(CanViewOfficerNote and CanViewOfficerNote()) .. ", править " .. yes(CanEditOfficerNote and CanEditOfficerNote())
end
local function others()
    local list = {}
    for _, name in ipairs({"ElvUI", "EPGP", "EPGP_Lootmaster", "RaidRoll", "ArimArmory", "ArimSlackCounter", "!BugGrabber", "!ErrLog"}) do
        local v = addonVersion(name)
        if v then list[#list + 1] = name .. " " .. tostring(v) end
    end
    return list[1] and table.concat(list, ", ") or "нет"
end

-- The saved variables are loaded: move over what was caught before that.
function A.logLoaded()
    local d = db()
    if not d then return end
    if type(d.trace) ~= "table" then d.trace = {} end
    if type(d.errors) ~= "table" then d.errors = {} end
    for _, line in ipairs(early) do
        d.trace[#d.trace + 1] = line
    end
    early = {}
    local held = pendingErrors
    pendingErrors = {}
    for _, e in ipairs(held) do
        for i = 1, e.n do store(e.msg, e.stack) end
    end
    while #d.trace > TRACE_MAX do table.remove(d.trace, 1) end
end
function A.logLogin()
    watch()
    A.trace("Вход: Arim Loot " .. version .. ", " .. who() .. ", заметки офицеров: " .. rights() .. ", аддоны: " .. others())
end

---------------------------------------------------------------- report
-- One text with everything needed to see what went wrong: /arim report shows it for copying.
-- Lines written by versions before 3.2.3 quote officer notes in full («...» -> «...»). The report
-- is made to be copied to somebody else: what stands between such quotes is cut out of it.
local OPEN, CLOSE = "\194\171", "\194\187"
local function hideNotes(text)
    text = text:gsub("(заметка [^\n]-: )" .. OPEN .. "[^\n]-" .. CLOSE .. " %-> " .. OPEN .. "[^\n]-" .. CLOSE, "%1(текст заметки скрыт)")
    text = text:gsub("%(заметка: " .. OPEN .. "[^\n]-" .. CLOSE .. "%)", "(текст заметки скрыт)")
    return text
end
function A.reportText()
    local d = db() or {}
    local out = {}
    local function add(s) out[#out + 1] = s end
    add("Arim Loot " .. version .. ", отчёт от " .. date("%d.%m.%Y %H:%M:%S"))
    add("Игрок: " .. who())
    add("Клиент: " .. tostring(GetBuildInfo and (GetBuildInfo()) or "?") .. ", " .. tostring(GetLocale and GetLocale() or "?")
        .. ". Заметки офицеров: " .. rights())
    add("Аддоны: " .. others())
    pcall(absorb)
    watch()
    add("Перехват ошибок Lua: " .. (hooked and "работает" or "обработчик занят другим аддоном")
        .. (type(BugGrabberDB) == "table" and "; ошибки Arim Loot берутся и из BugGrabber" or ""))
    local r = A.settings and db() and A.settings() or {}
    add("Правила лота: шаг " .. tostring(r.step) .. ", порядок " .. tostring(d.timerOff and "без таймера" or r.mode)
        .. ", таймер " .. tostring(r.seconds) .. ", ролл закрывается первой ставкой: " .. yes(r.epLock)
        .. (A.edition == "epgp" and (", сборка с EPGP, через EPGP: " .. yes(d.useEPGP ~= false))
            or (", сборка со своим модулем EP, модуль: " .. yes(type(d.points) ~= "table" or d.points.on ~= false))))
    local last = d.last
    if type(last) == "table" then
        add("Последняя выдача: " .. date("%d.%m %H:%M", tonumber(last.at) or 0) .. "  " .. tostring(last.who) .. "  " .. plain(last.link)
            .. "  " .. tostring(last.price) .. " EP. " .. tostring(last.status))
    end
    local charges = type(d.charges) == "table" and d.charges or {}
    if charges[1] then
        add("Списаний в очереди: " .. #charges)
        for _, j in ipairs(charges) do
            if type(j) == "table" and j.kind == "P" then
                -- a change of EP (Points.lua) has no item and no price
                add("  " .. (A.pointsJobLine and A.pointsJobLine(j) or "изменение EP") .. ", шаг " .. tostring(j.phase))
            elseif type(j) == "table" then
                add("  " .. tostring(j.who) .. ", " .. tostring(j.price) .. " EP, " .. plain(j.link) .. ", шаг " .. tostring(j.phase))
            end
        end
    end
    add("")
    local errors = type(d.errors) == "table" and d.errors or {}
    add("ОШИБКИ LUA: " .. #errors)
    for i = #errors, 1, -1 do
        local e = errors[i]
        if type(e) == "table" then
            add("[" .. (e.from and (tostring(e.from) .. ", ") or "") .. tostring(e.n or 1) .. " раз, впервые " .. date("%d.%m %H:%M:%S", tonumber(e.t) or 0) .. ", последний раз "
                .. date("%d.%m %H:%M:%S", tonumber(e.last) or 0) .. ", версия " .. tostring(e.ver or "?") .. "]")
            add("  " .. tostring(e.msg))
            for line in (tostring(e.stack or "") .. "\n"):gmatch("([^\n]*)\n") do
                if line ~= "" then add("    " .. line) end
            end
        end
    end
    add("")
    local trace = type(d.trace) == "table" and d.trace or {}
    local from = math.max(1, #trace - 199)
    add("ЖУРНАЛ ШАГОВ: строки " .. from .. "-" .. #trace .. " из " .. #trace)
    for i = from, #trace do add(tostring(trace[i])) end
    return hideNotes(table.concat(out, "\n"))
end
function A.logClear()
    local d = db()
    if d then d.trace, d.errors = {}, {} end
end

---------------------------------------------------------------- report window
-- Built on the first call: the widget kit (Styles.lua) is loaded after this file.
local frame
function A.showReport()
    local ui = A.ui
    if not frame then
        local W, H, PAD = 560, 430, 14
        frame = ui.panel("ArimLootReport", UIParent, true)
        frame:SetWidth(W); frame:SetHeight(H)
        frame:SetFrameStrata("FULLSCREEN_DIALOG")
        frame.bandHeight = 30
        -- the panel was painted on creation, before its header height was known
        if A.theme and frame.paint then frame:paint(A.theme) end
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
        tinsert(UISpecialFrames, "ArimLootReport")
        local title = ui.line(frame, "title", W - 60)
        title:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -8)
        title:SetText("Arim Loot: отчёт об ошибках")
        local close = ui.iconButton(frame, "close", 16, function() frame:Hide() end)
        close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD + 2, -8)
        local hint = ui.text(frame, "small")
        hint:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -38)
        hint:SetWidth(W - PAD * 2); hint:SetJustifyV("TOP")
        hint:SetText("Нажмите «Выделить всё», затем Ctrl+C, и вставьте текст (Ctrl+V) тому, кто чинит аддон. "
            .. "То же самое и весь журнал лежат в файле WTF\\Account\\<ваш аккаунт>\\SavedVariables\\ArimLoot.lua: "
            .. "он обновляется при выходе из игры или после /reload.")
        local scroll = CreateFrame("ScrollFrame", "ArimLootReportScroll", frame, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -84)
        scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD - 22, 44)
        local edit = CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true); edit:SetAutoFocus(false)
        edit:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
        edit:SetWidth(W - PAD * 2 - 28)
        edit:SetMaxLetters(0)
        scroll:SetScrollChild(edit)
        -- the text is for copying only: whatever is typed is put back
        edit:SetScript("OnTextChanged", function(self, user)
            if user and frame.text then self:SetText(frame.text); self:HighlightText() end
        end)
        edit:SetScript("OnEscapePressed", function() frame:Hide() end)
        frame.edit = edit
        local back = ui.solid(frame, "BORDER")
        back:SetPoint("TOPLEFT", scroll, "TOPLEFT", -4, 4)
        back:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 24, -4)
        back:SetVertexColor(0, 0, 0, .45)
        local all = ui.button(frame, "Выделить всё", function()
            edit:SetFocus(); edit:HighlightText()
        end, true)
        all:SetWidth(150); all:SetHeight(24)
        all:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD, 12)
        local wipe = ui.button(frame, "Очистить журнал", function(self)
            if not self.armed or GetTime() > self.armed then
                self.armed = GetTime() + 4
                self:SetLabel("Точно очистить?")
                return
            end
            self.armed = nil
            self:SetLabel("Очистить журнал")
            A.logClear()
            A.showReport()
        end)
        wipe:SetWidth(150); wipe:SetHeight(24)
        wipe:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, 12)
        frame.wipe = wipe
        -- the question goes away by itself when its four seconds are over, and with the window
        local function calm(self)
            if wipe.armed and (self ~= frame or GetTime() > wipe.armed) then wipe.armed = nil; wipe:SetLabel("Очистить журнал") end
        end
        local since = 0
        frame:SetScript("OnUpdate", function(self, elapsed)
            since = since + elapsed
            if since < .5 then return end
            since = 0
            calm(self)
        end)
        frame:HookScript("OnHide", function() calm() end)
        frame.paintText = function()
            local t = A.theme
            if not t then return end
            title:SetTextColor(A.rgb(t.c.gold)); hint:SetTextColor(A.rgb(t.c.dim))
        end
    end
    frame.wipe.armed = nil; frame.wipe:SetLabel("Очистить журнал")
    frame.text = A.reportText()
    frame.edit:SetText(frame.text)
    frame.edit:SetCursorPosition(0)
    frame.paintText()
    frame:Show()
end
