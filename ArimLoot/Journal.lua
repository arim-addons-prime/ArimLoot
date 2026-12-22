local _, A = ...
-- Award journal. Every hand-out made through ArimLoot is written down by the
-- client that gave the item and sent to its guild over the hidden GUILD addon
-- channel. Members who were offline ask for the missing part on login.
--
-- Protection against forged entries: an entry is accepted only from the player
-- named in it as the giver, never relayed by anyone else, so an edited local
-- journal can only ever speak for its owner. The guild can narrow the givers to
-- its loot leaders with a line in the guild information: ArimLoot: ник, ник.
-- Nothing depends on EPGP or any other addon.
local DAY = 86400
local KEEP = 46 * DAY      -- entries older than this are dropped
local WINDOW = 45 * DAY    -- how far back a sync reaches
local MAX = 4000           -- hard cap on stored entries
local SEND_CAP = 1500      -- entries one answer may carry
local known
local answers, served, asking, firstAsk = {}, {}, 0, nil
local burst = {}            -- live entries per giver in the last minute

-- Shared with the EP journal (Points.lua): what may be taken from an addon message.
-- A character's name as it may be shown: no colour codes, no blanks, no control bytes.
function A.plainName(x) return type(x) == "string" and x ~= "" and #x <= 40 and not x:find("[%z\1-\32|]") end
-- A line of text: no colour codes, no line breaks.
function A.plainLine(x) return type(x) == "string" and not x:find("[%z\1-\31|]") end
-- A whole number from low to high, or nil.
function A.wholeIn(x, low, high)
    x = tonumber(x)
    if x and x % 1 == 0 and x >= low and x <= high then return x end
end
-- The saved list keeps only entries that good(e) accepts; a damaged one would break every list.
function A.cleanLog(list, good)
    local total, n = #list, 0
    for i = 1, total do
        local e = list[i]
        if type(e) == "table" and type(e.id) == "string" and type(e.t) == "number" and type(e.by) == "string" and good(e) then
            n = n + 1
            list[n] = e
        end
    end
    for i = total, n + 1, -1 do list[i] = nil end
end
-- Over the cap the oldest entry of whoever has the most goes: a flood pushes out its own lines,
-- not other people's history.
function A.evictOldest(list, known, max)
    while #list > max do
        local count, most = {}, nil
        for _, x in ipairs(list) do
            local who = x.from or x.by
            count[who] = (count[who] or 0) + 1
            if not most or count[who] > count[most] then most = who end
        end
        for i, x in ipairs(list) do
            if (x.from or x.by) == most then known[table.remove(list, i).id] = nil; break end
        end
    end
end
-- Answers to sync requests. Whoever asks again and again must not keep an officer sending for
-- ever: the next answer to the same player goes a minute after the last one, and not before that
-- one has left the queue. Returns when to answer; nil while the last answer is still on its way
-- (who asks listens for 90 seconds, and longer while entries keep coming).
function A.answerDue(served, who, delay)
    local now, free = GetTime(), served[who] or 0
    if free - now > 75 then return end
    return math.max(now + delay, free)
end
function A.answerSent(served, who, n) served[who] = GetTime() + math.max(60, n * .3) end

-- Loot leaders named by the guild: a line "ArimLoot: name, name" in the guild information.
local trusted, trustedText, trustedAt = nil, nil, 0
local function readTrusted()
    if GetTime() - trustedAt < 10 then return trusted end
    trustedAt = GetTime()
    trusted, trustedText = nil, nil
    local info = IsInGuild() and GetGuildInfoText and GetGuildInfoText() or ""
    for line in (info .. "\n"):gmatch("([^\n]*)\n") do
        -- explicit blanks, not %s: that class depends on the C library and may take a byte of a
        -- Cyrillic letter for a space
        local list = line:match("^[ \t\r]*[Aa][Rr][Ii][Mm][Ll][Oo][Oo][Tt][ \t\r]*:[ \t\r]*(.-)[ \t\r]*$")
        if list and list ~= "" then
            trusted = {}
            local names = {}
            for name in list:gmatch("[^,; \t\r]+") do
                trusted[A.lower(name)] = true
                names[#names + 1] = name
            end
            trustedText = table.concat(names, ", ")
            break
        end
    end
    return trusted
end
function A.trustedGivers() readTrusted(); return trustedText end
local function giverAllowed(name)
    local list = readTrusted()
    return not list or list[A.lower(name)] == true
end

A.giverAllowed = giverAllowed
-- the stored entries; the first call of a session drops the old and the damaged ones
local function log()
    if type(ArimLootDB.log) ~= "table" then ArimLootDB.log, known = {}, nil end
    local list = ArimLootDB.log
    if not known then
        known = {}
        local cut = time() - KEEP
        A.cleanLog(list, function(e)
            return e.t >= cut and type(e.who) == "string" and type(e.name) == "string" and type(e.color) == "string"
                and type(e.price) == "number" and type(e.item) == "number"
        end)
        for _, e in ipairs(list) do known[e.id] = true end
    end
    return list
end
local function index() log(); return known end
function A.myGuild()
    if not IsInGuild() then return end
    return (GetGuildInfo("player"))
end

local function insert(e)
    if index()[e.id] then return end
    if e.t < time() - KEEP or e.t > time() + 3600 then return end
    local list = log()
    local pos = #list + 1
    while pos > 1 and list[pos - 1].t > e.t do pos = pos - 1 end
    table.insert(list, pos, e)
    known[e.id] = true
    A.evictOldest(list, known, MAX)
    if A.journalChanged then A.journalChanged() end
    if A.journalNews then A.journalNews(e) end
    return true
end

function A.journalLink(e)
    return "|cff" .. e.color .. "|Hitem:" .. e.item .. ":0:0:0:0:0:0:0|h[" .. e.name .. "]|h|r"
end

---------------------------------------------------------------- item kind and class codes
-- Short codes keep one entry inside a single addon message.
local slotOf = {
    INVTYPE_HEAD="a", INVTYPE_NECK="b", INVTYPE_SHOULDER="c", INVTYPE_CLOAK="d", INVTYPE_CHEST="e", INVTYPE_ROBE="e",
    INVTYPE_WRIST="f", INVTYPE_HAND="g", INVTYPE_WAIST="h", INVTYPE_LEGS="i", INVTYPE_FEET="j", INVTYPE_FINGER="k",
    INVTYPE_TRINKET="l", INVTYPE_WEAPON="m", INVTYPE_2HWEAPON="m", INVTYPE_WEAPONMAINHAND="m", INVTYPE_WEAPONOFFHAND="m",
    INVTYPE_SHIELD="n", INVTYPE_HOLDABLE="n", INVTYPE_RANGED="o", INVTYPE_RANGEDRIGHT="o", INVTYPE_THROWN="o", INVTYPE_RELIC="o",
}
A.journalSlots = {
    {"*", "Все слоты"}, {"a", "Голова"}, {"b", "Шея"}, {"c", "Плечи"}, {"d", "Спина"}, {"e", "Грудь"}, {"f", "Запястья"},
    {"g", "Кисти рук"}, {"h", "Пояс"}, {"i", "Ноги"}, {"j", "Ступни"}, {"k", "Кольца"}, {"l", "Аксессуары"},
    {"m", "Оружие"}, {"n", "Щиты и левая рука"}, {"o", "Дальний бой, реликвии"}, {"z", "Прочее, жетоны"},
}
A.journalMats = {{"*", "Все типы"}, {"C", "Ткань"}, {"L", "Кожа"}, {"M", "Кольчуга"}, {"P", "Латы"}}
local matNames = {
    C={"Ткань", "Cloth"}, L={"Кожа", "Leather"}, M={"Кольчуга", "Mail"}, P={"Латы", "Plate"},
}
local function kindOf(itemType, subType, equipLoc)
    if not equipLoc then return end
    local slot = slotOf[equipLoc] or "z"
    local mat = "-"
    if subType then
        for code, names in pairs(matNames) do
            if subType == names[1] or subType == names[2] then mat = code end
        end
    end
    return slot, mat
end
-- slot and material of an entry; looked up from the item cache for entries written before 2.4
function A.journalKind(e)
    if not e.slot then
        local _, _, _, _, _, itemType, subType, _, equipLoc = GetItemInfo(e.item)
        local slot, mat = kindOf(itemType, subType, equipLoc)
        if slot then e.slot, e.mat = slot, mat end
    end
    return e.slot, e.mat
end

local classCode = {WARRIOR="W", PALADIN="P", HUNTER="H", ROGUE="R", PRIEST="I", DEATHKNIGHT="D", SHAMAN="S", MAGE="M", WARLOCK="L", DRUID="U"}
local classByCode = {}
for token, code in pairs(classCode) do classByCode[code] = token end

local guildClasses, guildScan = {}, 0
local localized
local function tokenFromLocalized(name)
    if not localized then
        localized = {}
        for _, list in ipairs({LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {}}) do
            for token, text in pairs(list) do localized[text] = token end
        end
    end
    return localized[name]
end
-- Class of any player we can see: raid first, then the guild roster.
function A.classByName(name)
    if not name then return end
    local token = A.classOf(name)
    if token then return token end
    if IsInGuild() and GetTime() - guildScan > 30 then
        guildScan = GetTime()
        for i = 1, GetNumGuildMembers(true) do
            local who, _, _, _, class, _, _, _, _, _, file = GetGuildRosterInfo(i)
            who = A.name(who)
            if who then guildClasses[who] = file or tokenFromLocalized(class) end
        end
    end
    return guildClasses[name]
end
function A.journalClass(e, field)
    local token = e[field]
    if not token then
        token = A.classByName(field == "whoClass" and e.who or e.by)
        e[field] = token
    end
    return token
end

---------------------------------------------------------------- wire format
-- JE id t who by price src ep auto item color name | roll kind classes
-- The fields after the name were added in 2.4; older clients stop reading at the name.
local function pack(e)
    local head = table.concat({"JE", e.id, e.t, e.who, e.by, e.price, e.src, e.ep or "?", e.auto, e.item, e.color}, "\t") .. "\t"
    local tail = "\t" .. (e.roll or "-") .. "\t" .. (e.slot or "-") .. (e.mat or "-") .. "\t" ..
        (classCode[e.whoClass or ""] or "-") .. (classCode[e.byClass or ""] or "-")
    local name = e.name
    while #head + #name + #tail > A.maxMessage and #name > 0 do
        name = name:sub(1, -2):gsub("[\192-\255]$", "")     -- never leave half a UTF-8 letter
    end
    return head .. name .. tail
end
-- R came with 3.2.3; a client that does not know a code reads it as U, as before
local autos = {A=true, N=true, F=true, U=true, R=true}
local function unpackEntry(v)
    local t, price, item = A.wholeIn(v[3], 1200000000, 4e9), A.wholeIn(v[6], 0, A.limit), A.wholeIn(v[10], 1, 1e7)
    if not (v[2] and t and price and item and v[11] and v[12]) then return end
    if #v[2] > 60 or not v[11]:match("^%x%x%x%x%x%x$") then return end
    if not A.plainName(v[4]) or not A.plainName(v[5]) or v[12] == "" or not A.plainLine(v[12]) then return end
    -- an entry's id starts with its author's name: nobody can take somebody else's id beforehand
    -- and so keep the real entry out
    if v[2]:sub(1, #v[5] + 1) ~= v[5] .. "-" or not A.plainLine(v[2]) then return end
    local e = {id=v[2], t=t, who=v[4], by=v[5], price=price, src=v[7] == "S" and "S" or "B", ep=A.wholeIn(v[8], 0, A.limit),
        auto=autos[v[9]] and v[9] or "U", item=item, color=v[11]:lower(), name=v[12], roll=A.wholeIn(v[13], 1, 100)}
    local kind = v[14] or ""
    local slot, mat = kind:sub(1, 1), kind:sub(2, 2)
    if slot:match("^[a-oz]$") then e.slot = slot; e.mat = mat:match("^[CLMP]$") or "-" end
    local classes = v[15] or ""
    e.whoClass, e.byClass = classByCode[classes:sub(1, 1)], classByCode[classes:sub(2, 2)]
    return e
end

-- code: A charged automatically, N not charged, F given for free, U charge sent but not confirmed,
--       R the item left the loot but who took it was not confirmed: no charge was asked for
function A.journalAdd(p, code, ep)
    local name = p.link:match("%[(.-)%]")
    local item = tonumber(p.link:match("|Hitem:(%d+)"))
    if not name or not item then return end
    local id = type(p.jid) == "string" and p.jid or nil
    if not id then
        ArimLootDB.serial = (ArimLootDB.serial or 0) + 1
        id = A.me() .. "-" .. time() .. "-" .. ArimLootDB.serial
    end
    local guild = A.myGuild()
    local _, _, _, _, _, itemType, subType, _, equipLoc = GetItemInfo(p.link)
    local slot, mat = kindOf(itemType, subType, equipLoc)
    local _, byClass = UnitClass("player")
    local e = {id=id, t=time(), who=p.who, by=A.me(), price=p.price or 0,
        src=p.bag and "S" or "B", ep=ep, auto=code, item=item, color=(p.link:match("|c%x%x(%x%x%x%x%x%x)") or "ffffff"):lower(),
        name=name, guild=guild or "", roll=p.roll, slot=slot, mat=mat, whoClass=A.classByName(p.who), byClass=byClass}
    if insert(e) and guild then A.sendRaw(pack(e), "GUILD") end
end

---------------------------------------------------------------- reading
-- Cyrillic-aware lower case (string.lower only knows ASCII); ё counts as е.
-- Cyrillic capitals to lower case, ё to е; a lookup table keeps it quick on long lists
local cyrLower = {["\208\129"]="\208\181", ["\209\145"]="\208\181"}
for b = 144, 159 do cyrLower["\208" .. string.char(b)] = "\208" .. string.char(b + 32) end
for b = 160, 175 do cyrLower["\208" .. string.char(b)] = "\209" .. string.char(b - 32) end
-- Latin capitals go through a table too: string.lower follows the locale of the C library, and
-- in some locales it also "lowers" the bytes D0 and D1 that every Cyrillic letter starts with
-- (seen on the test bench: «Воин» and «воин» stopped matching). Byte ranges do not depend on it.
local latLower = {}
for b = 65, 90 do latLower[string.char(b)] = string.char(b + 32) end
function A.lower(s)
    return (s:gsub("[A-Z]", latLower):gsub("[\208\209][\128-\191]", cyrLower))
end

-- f: {mine=bool (only my guild), days=n, slot=code or "*", mat=code or "*", text=string,
--     me=bool (only what I or my alts received), paid=bool (only what was paid for with EP)}
function A.journalList(f)
    if type(f) ~= "table" then f = {mine=f} end
    local guild, out = A.myGuild(), {}
    local list = log()
    local since = f.days and (time() - f.days * DAY) or 0
    local query = f.text and f.text ~= "" and A.lower(f.text) or nil
    -- «me» is the player and every character that shares the main with him
    local myMain, own = f.me and A.mainOf(A.me()) or nil, {}
    local function isMine(name)
        if own[name] == nil then own[name] = name == A.me() or name == myMain or A.mainOf(name) == myMain end
        return own[name]
    end
    for i = #list, 1, -1 do
        local e = list[i]
        if e.t < since then break end
        local ok = (not f.mine or (guild and e.guild == guild)) and (e.guild ~= guild or giverAllowed(e.by))
        if ok and f.paid then ok = e.price > 0 and (e.auto == "A" or e.auto == "U") end
        if ok and f.me then ok = isMine(e.who) end
        if ok and ((f.slot and f.slot ~= "*") or (f.mat and f.mat ~= "*")) then
            local slot, mat = A.journalKind(e)
            ok = (not f.slot or f.slot == "*" or slot == f.slot) and (not f.mat or f.mat == "*" or mat == f.mat)
        end
        if ok and query then
            e.search = e.search or A.lower(e.name .. "\n" .. e.who .. "\n" .. e.by)
            ok = e.search:find(query, 1, true) ~= nil
        end
        if ok then out[#out + 1] = e end
    end
    return out
end

---------------------------------------------------------------- guild sync
-- days: reach back that far; without it only what is newer than the newest known entry.
function A.journalRequest(days)
    local guild = A.myGuild()
    if not guild then return false end
    local since = time() - WINDOW
    if days then since = time() - days * DAY else
        local list = log()
        for i = #list, 1, -1 do
            if list[i].guild == guild then since = math.max(since, list[i].t); break end
        end
    end
    asking = GetTime() + 90
    A.sendRaw("JQ\t" .. since, "GUILD")
    return true
end

function A.journalMessage(msg, channel, sender)
    if sender == A.me() then return end
    local v = {strsplit("\t", msg)}
    local op, guild = v[1], A.myGuild()
    if not guild then return end
    if op == "JE" then
        local e = unpackEntry(v)
        -- only the giver himself may publish an entry, live or in a sync answer
        if not e or e.by ~= sender or not giverAllowed(sender) then return end
        if channel == "GUILD" then
            local b = burst[sender]
            if not b or GetTime() - b.at > 60 then b = {at=GetTime(), n=0}; burst[sender] = b end
            b.n = b.n + 1
            if b.n > 30 then return end          -- nobody hands out 30 items in a minute
        elseif GetTime() > asking or A.inGuild(sender) == false then return      -- an answer comes from the guild only
        else asking = math.max(asking, GetTime() + 30) end   -- a long answer keeps the door open
        e.guild = guild
        insert(e)
    elseif op == "JQ" and channel == "GUILD" then
        local since = tonumber(v[2])
        if not since then return end
        -- every giver answers with his own hand-outs only; a short random pause spreads the load
        local list, me = log(), A.me()
        for i = #list, 1, -1 do
            if list[i].t <= since then break end
            if list[i].guild == guild and list[i].by == me then
                -- asked again before the answer: one answer for both, at its time, for the longer period
                local a, at = answers[sender], nil
                if a then a.since = math.min(a.since, since); return end
                at = A.answerDue(served, sender, 1 + math.random() * 4)
                if at then answers[sender] = {at=at, since=since} end
                return
            end
        end
    end
end

function A.journalTick()
    if not firstAsk then firstAsk = GetTime() + 12 + math.random() * 6 end
    if firstAsk ~= true and GetTime() >= firstAsk and ArimLootDB then
        firstAsk = true
        A.journalRequest()
    end
    local now = GetTime()
    for who, a in pairs(answers) do
        if now >= a.at then
            answers[who] = nil
            local guild, list, sent, me = A.myGuild(), log(), 0, A.me()
            if guild then
                for i = #list, 1, -1 do
                    local e = list[i]
                    if e.t <= a.since or sent >= SEND_CAP then break end
                    if e.guild == guild and e.by == me then A.sendRaw(pack(e), "WHISPER", who); sent = sent + 1 end
                end
            end
            A.answerSent(served, who, sent)
        end
    end
end
