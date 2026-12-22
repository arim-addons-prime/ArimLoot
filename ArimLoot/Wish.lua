local _, A = ...
-- Wishlist: items a player is hunting. Since 2.8 the list is kept by Arim Armory
-- (ArimArmoryDB.wish, the star of an item in its item picker adds or removes it); this
-- addon shows it, tells when such an item drops or goes up for a lot, and marks what was
-- got. Without Arim Armory there is no list. Recognised when they drop, when anyone opens
-- the corpse, and when they go up for a lot through Arim Loot.
--   WD <id,id,...>  the sender opened loot holding these epic items
--   WW <id,id,...>  the sender has these items on the wishlist (answer to WD and to a lot)
local ui = A.ui

---------------------------------------------------------------- options
A.wishColors = {
    {"gold", "ffd100", "Золото"}, {"green", "3ee86a", "Изумруд"}, {"blue", "3aa8ff", "Лазурь"},
    {"violet", "b46bff", "Аметист"}, {"red", "ff4a3a", "Алый"}, {"orange", "ff8a1e", "Янтарь"},
}
A.wishAnims = {{"pulse", "Пульс"}, {"breath", "Медленное дыхание"}, {"run", "Бегущий свет"}, {"flicker", "Мерцание"}, {"none", "Ровное, без анимации"}}
local colorHex, animOK = {}, {}
for _, c in ipairs(A.wishColors) do colorHex[c[1]] = c[2] end
for _, c in ipairs(A.wishAnims) do animOK[c[1]] = true end
local function ranged(v, low, high, default)
    v = tonumber(v)
    if v and v >= low and v <= high and v % 1 == 0 then return v end
    return default
end
-- one table, refilled on every call: the window redraws often and must not litter
local wo, none = {}, {}
function A.wishOpt()
    local p = ArimLootDB and ArimLootDB.wishOpt
    if type(p) ~= "table" then p = none end
    local color = colorHex[p.color] and p.color or "gold"
    wo.sound = p.sound ~= false
    wo.soundKey = type(p.soundKey) == "string" and p.soundKey or "LevelUp"
    wo.color, wo.hex = color, colorHex[color]
    wo.bright = ranged(p.bright, 20, 100, 100)
    wo.size = ranged(p.size, 6, 26, 14)
    wo.anim = animOK[p.anim] and p.anim or "pulse"
    wo.share = p.share ~= false
    wo.tip = p.tip == true
    return wo
end
function A.setWishOpt(key, value)
    if type(ArimLootDB.wishOpt) ~= "table" then ArimLootDB.wishOpt = {} end
    ArimLootDB.wishOpt[key] = value
    if A.wantsChanged then A.wantsChanged() end
    if A.s and A.draw then A.draw() end
    if A.refreshSettings then A.refreshSettings() end
end

---------------------------------------------------------------- where an item drops
-- The 2.7 catalogue (the game's Adventure Guide read one raid at a time) is gone: the
-- items are picked in Arim Armory. What stays: the source line of an item.
local RAID_MODE = {"10", "25", "10 гер.", "25 гер."}
local function plainName(colored)
    if type(colored) ~= "string" then return end
    return (colored:gsub("^|c%x%x%x%x%x%x%x%x", ""):gsub("|r$", ""))
end
-- «boss, raid 25 гер.» for an item, straight from the guide
local SHORT_RAID = {["Цитадель Ледяной Короны"]="ЦЛК", ["Испытание крестоносца"]="ИК", ["Рубиновое святилище"]="РС", ["Обсидиановое святилище"]="ОС"}
function A.sourceText(id)
    local CE = type(C_EncounterJournal) == "table" and C_EncounterJournal
    if not (CE and CE.GetItemSourceDrops and id) then return end
    local ok, raid, boss, modes = pcall(CE.GetItemSourceDrops, id)
    if not ok or not raid or not boss then return end
    local mode = ""
    for _, text in ipairs(type(modes) == "table" and modes or {}) do
        local short
        for d = 1, 4 do
            if text == _G["RAID_DIFFICULTY" .. d] then short = RAID_MODE[d] end
            if not short and text == _G["PLAYER_DIFFICULTY" .. d] then short = d == 2 and "гер." or d == 3 and "эпох." or "" end
        end
        short = short or text
        if short ~= "" then mode = mode ~= "" and (mode .. "/" .. short) or short end
    end
    return boss .. ", " .. (SHORT_RAID[raid] or raid) .. (mode ~= "" and (" " .. mode) or "")
end

---------------------------------------------------------------- item facts
local QUALITY = {[0]="9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80"}
A.qualityHex = QUALITY
-- On Sirus GetItemInfo knows every item; elsewhere only the ones this client has seen,
-- so the name stored with the wish and the guide are asked next.
local function guideName(id)
    if type(EJ_GetLootInfo) ~= "function" then return end
    local ok, _, _, colored = pcall(EJ_GetLootInfo, id)
    return ok and plainName(colored) or nil
end
function A.itemFacts(id, fallback)
    local name, link, q = GetItemInfo(id)
    if not name then name = fallback or guideName(id) end
    return name, q or 4, link
end
function A.wishLink(id, name)
    local n, q, link = A.itemFacts(id, name)
    if link then return link end
    return "|cff" .. (QUALITY[q] or "a335ee") .. "|Hitem:" .. id .. ":0:0:0:0:0:0:0|h[" .. (n or ("предмет " .. id)) .. "]|h|r"
end
---------------------------------------------------------------- the list
-- entry: {id, name, added, got, seen, seenN, where="boss, raid mode", alt={IDs}} in Arim Armory's
-- ArimArmoryDB.wish.items; its `serial` grows with every change made there. This addon only
-- writes got/seen/where into the entries, and takes an entry off when its star is clicked
-- on the wishlist page (through Arim Armory). An item is matched by its id only (the heroic
-- and the normal version are two wishes); an old entry without an id matches by name.
local byId, byName, dirty, seenSerial = {}, {}, true, nil
local none = {}
local function source()
    local db = rawget(_G, "ArimArmoryDB")
    local w = type(db) == "table" and db.wish
    if type(w) == "table" and type(w.items) == "table" then return w end
end
-- true when Arim Armory keeps the list (it is loaded), false otherwise
function A.wishSource() return source() ~= nil end
local function store()
    local w = source()
    if not w then
        if seenSerial ~= false then seenSerial, dirty = false, true end
        return none
    end
    if w.serial ~= seenSerial then seenSerial, dirty = w.serial, true end
    return w.items
end
local function index()
    local list = store()
    if not dirty then return end
    byId, byName = {}, {}
    for _, e in ipairs(list) do
        if type(e) == "table" then
            if e.id then byId[e.id] = e end
            for _, a in ipairs(type(e.alt) == "table" and e.alt or none) do byId[a] = byId[a] or e end
            local n = not e.id and type(e.name) == "string" and A.lower(e.name)
            if n and n ~= "" and not byName[n] then byName[n] = e end
        end
    end
    dirty = false
end
function A.wishItems() return store() end
local function changed()
    dirty = true
    if A.wantsChanged then A.wantsChanged() end
    if A.wishListChanged then A.wishListChanged() end
    if A.s and A.draw then A.draw() end
    if A.lootOpen and A.updatePicker then A.updatePicker() end
end
A.wishChanged = changed
-- Arim Armory calls this after the star of an item changed the list
ArimLoot_WishChanged = changed

-- The entry a link, item ID or bare name belongs to: by the ID; by the name only for an old
-- entry kept without an ID.
function A.wishFind(x)
    index()
    local id, name
    if type(x) == "number" then
        id = x
        if byId[id] then return byId[id] end
        name = GetItemInfo(id) or guideName(id)
    elseif type(x) == "string" then
        id = tonumber(x:match("item:(%d+)"))
        name = x:match("%[(.-)%]")
    end
    return (id and byId[id]) or (name and byName[A.lower(name)]) or nil
end
function A.wished(x)
    local e = A.wishFind(x)
    return e and not e.got and e or nil
end
function A.wishHas(id) index(); return byId[id] ~= nil end
-- where an entry drops, asked once and kept with it
function A.wishWhere(e)
    if e.id and e.where == nil then e.where = A.sourceText(e.id) or "" end
    return e.where
end

---------------------------------------------------------------- who wants what
-- id -> {name -> GetTime()}; my own wishes count without a message
local wants = {}
A.wants = wants
local WANT_TTL = 1800
function A.wantedBy(id)
    local out = {}
    if not id then return out end
    local me = A.me()
    if A.wished(id) and A.wishOpt().share then out[1] = me end
    for name, t in pairs(wants[id] or {}) do
        if name ~= me and GetTime() - t < WANT_TTL and A.groupUnit(name) then out[#out + 1] = name end
    end
    table.sort(out, function(a, b) if a == me then return true elseif b == me then return false end return a < b end)
    return out
end
function A.wantCount(id)
    local t = id and wants[id]
    if not t then return 0 end
    local n = 0
    for name, at in pairs(t) do
        if GetTime() - at < WANT_TTL and A.groupUnit(name) then n = n + 1 end
    end
    return n
end
-- The lot window asks on every redraw: the answer is kept until something changes.
-- A wish runs out half an hour after it was told (WANT_TTL) without any event: the answer is
-- kept no longer than until the first of its wishes does, so the star and the count go together.
local setFor, setStamp, set, others, stamp, setUntil = nil, -1, {}, 0, 0, nil
local function bump() stamp = stamp + 1 end
A.wantsChanged = bump
function A.wantSet(id)
    local now = GetTime()
    if setFor ~= id or setStamp ~= stamp or (setUntil and now >= setUntil) then
        setFor, setStamp, set, others, setUntil = id, stamp, {}, 0, nil
        local me = A.me()
        for _, n in ipairs(A.wantedBy(id)) do
            set[n] = true
            if n ~= me then others = others + 1 end
        end
        for _, at in pairs(id and wants[id] or {}) do
            local till = at + WANT_TTL
            if till > now and (not setUntil or till < setUntil) then setUntil = till end
        end
    end
    return set, others
end

local function goodId(v)
    v = tonumber(v)
    return v and v >= 1 and v % 1 == 0 and v <= 2000000 and v or nil
end
local function idList(list)
    local out, seen = {}, {}
    for v in (list or ""):gmatch("%d+") do
        local id = goodId(v)
        if id and not seen[id] and #out < 16 then seen[id] = true; out[#out + 1] = id end
    end
    return out
end
local function send(op, ids)
    local channel = A.groupChannel()
    if not channel or not ids[1] then return end
    local parts = {}
    for i, id in ipairs(ids) do parts[i] = tostring(id) end
    A.sendRaw(op .. "\t" .. table.concat(parts, ","), channel)
end
local lastWant = {}
local function announceWants(ids)
    if not A.wishOpt().share then return end
    local fresh = {}
    for _, id in ipairs(ids) do
        if not lastWant[id] or GetTime() - lastWant[id] > 60 then lastWant[id] = GetTime(); fresh[#fresh + 1] = id end
    end
    send("WW", fresh)
end

---------------------------------------------------------------- centre-screen notice
-- One line per wished item: a raid warning about the same item is replaced, not doubled.
local notice
local function noticeSlots()
    local f = RaidWarningFrame
    if type(f) ~= "table" then return {} end
    return {f.slot1 or _G.RaidWarningFrameSlot1, f.slot2 or _G.RaidWarningFrameSlot2}
end
-- line i of the frame becomes the wish; the frame's own copy of the text is what survives when
-- the next notice pushes the lines up
local function asWish(i, slot)
    slot:SetText(notice.text); slot:SetTextColor(A.rgb(A.wishOpt().hex))
    RaidWarningFrame["slot" .. i .. "_text"] = notice.text
end
-- The game's function stays the game's (it is called by ElvUI, DBM and others, and up to 3.4 they
-- all went through a function of ours): what it has put up is looked at afterwards.
if type(RaidNotice_AddMessage) == "function" and type(hooksecurefunc) == "function" then
    hooksecurefunc("RaidNotice_AddMessage", function(frame, text)
        local n = notice
        if not n or frame ~= RaidWarningFrame or type(text) ~= "string" or text == n.text or GetTime() >= n.untilT
            or not text:find(n.name, 1, true) then return end
        local slots, wish, fresh = noticeSlots(), nil, nil
        for i = 1, 2 do
            local slot = slots[i]
            if slot and slot:IsShown() then
                local line = slot:GetText()
                if line == n.text then wish = true elseif line == text then fresh = i end
            end
        end
        if not fresh then return end
        -- the same item is on screen as a wish: the second line goes; pushed out: this line becomes it
        if not wish then asWish(fresh, slots[fresh])
        elseif RaidNotice_ClearSlot then RaidNotice_ClearSlot(slots[fresh])
        else slots[fresh]:Hide() end
    end)
end
function A.wishNotice(link)
    if not RaidNotice_AddMessage or not RaidWarningFrame then return end
    local name = link:match("%[(.-)%]") or link
    local r, g, b = A.rgb(A.wishOpt().hex)
    notice = {name="[" .. name .. "]", text="Из списка желаний: " .. link, untilT=GetTime() + 8}
    for i, slot in ipairs(noticeSlots()) do
        if slot and slot.IsShown and slot:IsShown() and (slot:GetText() or ""):find(notice.name, 1, true) then
            asWish(i, slot)
            return
        end
    end
    RaidNotice_AddMessage(RaidWarningFrame, notice.text, {r=r, g=g, b=b})
end

---------------------------------------------------------------- drop alerts
local alerted, lootSeen = {}, {}
local toastShow
local function dropped(ids, who)
    local o = A.wishOpt()
    local mine, names = {}, {}
    for _, id in ipairs(ids) do
        local e = A.wished(id)
        if e and (not alerted[id] or GetTime() - alerted[id] > 180) then
            alerted[id] = GetTime()
            e.seen, e.seenN = time(), (e.seenN or 0) + 1
            mine[#mine + 1] = id
            names[#names + 1] = e.name
        end
    end
    if not mine[1] then return end
    announceWants(mine)
    if A.wishListChanged then A.wishListChanged() end
    if o.sound then A.playSound(o.soundKey) end
    for i, id in ipairs(mine) do
        A.print("|cff" .. o.hex .. "Выпало из вашего списка желаний:|r " .. A.wishLink(id, names[i]) .. (who and who ~= A.me() and (" (добычу открыл " .. who .. ")") or "") .. ".")
    end
    toastShow(mine, names)
end
-- the corpse this client opened: tell the group what epics are inside, once per corpse
function A.wishLootOpened()
    local ids = {}
    for slot = 1, GetNumLootItems() do
        local link = GetLootSlotLink(slot)
        local _, _, _, quality = GetLootSlotInfo(slot)
        local id = link and tonumber(link:match("item:(%d+)"))
        if id and (quality or 0) >= 4 then ids[#ids + 1] = id end
    end
    if not ids[1] then return end
    local sorted = {}
    for i, id in ipairs(ids) do sorted[i] = id end
    table.sort(sorted)
    local sig = table.concat(sorted, ",")
    if not lootSeen[sig] or GetTime() - lootSeen[sig] > 120 then
        lootSeen[sig] = GetTime()
        send("WD", ids)
    end
    dropped(ids, A.me())
end
function A.wishMessage(msg, channel, sender)
    if channel ~= A.groupChannel() or sender == A.me() or not A.groupUnit(sender) then return end
    local op, list = strsplit("\t", msg)
    local ids = idList(list)
    if not ids[1] then return end
    if op == "WD" then
        local sorted = {}
        for i, id in ipairs(ids) do sorted[i] = id end
        table.sort(sorted)
        lootSeen[table.concat(sorted, ",")] = GetTime()
        dropped(ids, sender)
    elseif op == "WW" then
        for _, id in ipairs(ids) do
            local t = wants[id]
            if not t then t = {}; wants[id] = t end
            t[sender] = GetTime()
        end
        bump()
        if A.s and A.draw then A.draw() end
        if A.lootOpen and A.updatePicker then A.updatePicker() end
    end
end
-- a lot opened: remember whether it is on the list, and tell the host
function A.wishLotOpened(s)
    s.itemId = tonumber((s.link or ""):match("item:(%d+)"))
    if s.localControls then
        s.wish = s.localControls.wish and {demo=true} or nil
        return
    end
    s.wish = A.wished(s.link)
    if s.wish and s.itemId then
        s.wish.seen = time()
        announceWants({s.itemId})
        if A.wishListChanged then A.wishListChanged() end
    end
end

---------------------------------------------------------------- received items
local selfFormats = {"LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_CREATED_SELF"}
function A.wishLoot(msg)
    if type(msg) ~= "string" then return end
    for _, key in ipairs(selfFormats) do
        local args = A.matchFormat(_G[key], msg)
        local link = args and A.itemLink(args[1] or "")
        if link then
            local e = A.wished(link)
            if e then
                e.got = time()
                A.print("Получено: " .. link .. ". Вещь из списка желаний отмечена как полученная.")
                changed()
            end
            return
        end
    end
end

---------------------------------------------------------------- item tooltips
local function onTip(tip)
    if not tip.GetItem then return end
    local _, link = tip:GetItem()
    local id = link and tonumber(link:match("item:(%d+)"))
    if not id then return end
    local o = A.wishOpt()
    local r, g, b = A.rgb(o.hex)
    local e = A.wishFind(link)
    local shown
    if e then tip:AddLine(e.got and "Arim Loot: было в списке желаний, получено" or "Arim Loot: в вашем списке желаний", r, g, b); shown = true end
    local where = o.tip and A.sourceText(id)
    if where then tip:AddLine("Добыча: " .. where, .62, .72, .86); shown = true end
    local who = A.wantedBy(id)
    if who[1] then tip:AddLine("Хотят в рейде: " .. table.concat(who, ", "), r, g, b, true); shown = true end
    if shown then tip:Show() end
end
function A.hookTooltips()
    for _, tip in ipairs({GameTooltip, ItemRefTooltip}) do
        if tip and tip.HookScript and not tip.arimWish then
            tip.arimWish = true
            tip:HookScript("OnTooltipSetItem", onTip)
        end
    end
end

---------------------------------------------------------------- drop toast
local toast
local function makeToast()
toast = ui.panel("ArimLootToast", UIParent)
toast:SetWidth(286); toast:SetHeight(52)
toast:SetFrameStrata("HIGH")
A.anchorFrame(toast, 0, 250)
A.dragHandle(toast, toast)
toast.icon = toast:CreateTexture(nil, "ARTWORK")
toast.icon:SetWidth(32); toast.icon:SetHeight(32)
toast.icon:SetPoint("LEFT", toast, "LEFT", 11, 0)
toast.icon:SetTexCoord(.07, .93, .07, .93)
toast.rim = toast:CreateTexture(nil, "OVERLAY")
toast.rim:SetTexture(A.media .. "iconborder")
toast.rim:SetWidth(35); toast.rim:SetHeight(35)
toast.rim:SetPoint("CENTER", toast.icon, "CENTER", 0, 0)
toast.star = ui.icon(toast, "star", 14)
toast.star:SetPoint("TOPLEFT", toast, "TOPLEFT", 52, -8)
toast.head = ui.line(toast, "small", 200)
toast.head:SetPoint("TOPLEFT", toast, "TOPLEFT", 69, -8)
toast.name = ui.line(toast, "text", 206)
toast.name:SetPoint("TOPLEFT", toast, "TOPLEFT", 52, -24)
toast.close = ui.iconButton(toast, "close", 14, function() toast:Hide() end)
toast.close:SetPoint("TOPRIGHT", toast, "TOPRIGHT", -6, -6)
toast.edge = {}
for i = 1, 4 do toast.edge[i] = ui.solid(toast, "OVERLAY") end
toast.edge[1]:SetPoint("TOPLEFT", toast, "TOPLEFT", 0, 0); toast.edge[1]:SetPoint("TOPRIGHT", toast, "TOPRIGHT", 0, 0); toast.edge[1]:SetHeight(2)
toast.edge[2]:SetPoint("BOTTOMLEFT", toast, "BOTTOMLEFT", 0, 0); toast.edge[2]:SetPoint("BOTTOMRIGHT", toast, "BOTTOMRIGHT", 0, 0); toast.edge[2]:SetHeight(2)
toast.edge[3]:SetPoint("TOPLEFT", toast, "TOPLEFT", 0, 0); toast.edge[3]:SetPoint("BOTTOMLEFT", toast, "BOTTOMLEFT", 0, 0); toast.edge[3]:SetWidth(2)
toast.edge[4]:SetPoint("TOPRIGHT", toast, "TOPRIGHT", 0, 0); toast.edge[4]:SetPoint("BOTTOMRIGHT", toast, "BOTTOMRIGHT", 0, 0); toast.edge[4]:SetWidth(2)
ui.bindItemTip(toast, function(self)
    if not self.link then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetHyperlink(self.link)
    GameTooltip:AddLine("Щелчок открывает список желаний. Shift - ссылка в чат.", .82, .86, .89, true)
    GameTooltip:Show()
    self.hold = true
end)
toast:HookScript("OnLeave", function(self) self.hold = nil end)
toast:SetScript("OnMouseDown", function(self) self.pressX, self.pressY = GetCursorPosition() end)
toast:SetScript("OnMouseUp", function(self, button)
    local x, y = GetCursorPosition()
    if self.pressX and (math.abs(x - self.pressX) > 4 or math.abs(y - self.pressY) > 4) then return end  -- a drag
    if button == "RightButton" then return self:Hide() end
    if IsShiftKeyDown() and self.link and HandleModifiedItemClick then return HandleModifiedItemClick(self.link) end
    if A.showSettings and A.wishPage then A.showSettings(A.wishPage) end
end)
toast:SetScript("OnUpdate", function(self)
    if self.hold then self.untilT = math.max(self.untilT or 0, GetTime() + 3) end
    local left = (self.untilT or 0) - GetTime()
    if left <= 0 then self:Hide(); return end
    self:SetAlpha(math.min(1, left / 1.2))
end)
end
toastShow = function(ids, names)
    if not toast then makeToast() end
    local o = A.wishOpt()
    local id = ids[1]
    local name, q = A.itemFacts(id, names and names[1])
    toast.link = A.wishLink(id, name)
    toast.icon:SetTexture(GetItemIcon(id) or "Interface\\Icons\\INV_Misc_QuestionMark")
    local qr, qg, qb = A.rgb(QUALITY[q] or "a335ee")
    toast.rim:SetVertexColor(qr, qg, qb, 1)
    toast.head:SetText(#ids > 1 and ("Выпало из вашего списка: " .. #ids) or "Выпало из вашего списка желаний")
    toast.name:SetText((name or ("предмет " .. id)) .. (#ids > 1 and ("  |cff" .. A.theme.c.dim .. "и ещё " .. (#ids - 1) .. "|r") or ""))
    toast.name:SetTextColor(qr, qg, qb)
    toast.head:SetTextColor(A.rgb(o.hex))
    ui.tint(toast.star, o.hex, 1)
    for _, e in ipairs(toast.edge) do ui.tint(e, o.hex, .9) end
    toast.opacity = A.opt().opacity / 100
    toast:paint(A.theme)
    toast.untilT = GetTime() + 12
    toast:SetAlpha(1)
    if not A.restoreFrame(toast) then A.anchorFrame(toast, 0, 250) end
    toast:Show()
    ui.refreshItemTip(toast)
end
A.wishToast = function(ids, names) toastShow(ids, names) end
