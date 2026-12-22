local _, A = ...
-- The EP module of the edition that does not use the EPGP addon (see tools/build.py).
--
-- EP live where the guild already keeps them: in officer notes, as "EP,GP". An alt's note is the
-- name of its main, and every change made by the alt's name lands on the main (Common.lua,
-- A.guildEntry). Nothing here talks to the EPGP addon; the format is the same, so a guild can
-- switch between the two without touching the notes.
--
-- A change is an «operation»: one player, the raid or the whole guild, by a number or a percent,
-- with a reason. It does not write at once. It joins the queue of Award.lua - the same queue the
-- charges for items stand in - so one thing at a time writes officer notes:
--   READ    wait for a roster fresh for this operation, work out whom it touches
--   WRITE   set the notes, BATCH per tick (a whole guild is not sent in one frame); a long change,
--           or one a loading screen got into, waits for a new roster before it goes on
--   VERIFY  wait until the roster shows every note as it was set
-- Then it is written to the EP journal and, if the guild wants, said in chat.
-- After /reload or a relog nothing is written again: what was not sent is reported as not done,
-- what was sent is checked against the first roster.
A.pointsLoaded = true

local DAY = 86400
local BATCH = 10               -- notes set per tick
local LIMIT = 9999999          -- one change
local MAX_EP = A.limit         -- the largest balance a note may hold (what A.parseNote still reads)
local SPAN = 6                 -- seconds one roster may serve the batches of a long change; then a new one is awaited
local NEWS = 600               -- a change finished later than this after it was asked for is not said in chat
local KEEP = 365 * DAY         -- journal entries older than this are dropped
local MAX = 8000               -- hard cap on stored entries
local WINDOW = 45 * DAY        -- how far back a sync reaches by itself
local SEND_CAP = 1200          -- entries one answer may carry
local REASON = 80              -- bytes of a reason: an entry must fit one addon message
local MARK = 600               -- a death stays marked this long after the player is up again

local function db()
    local d = ArimLootDB.points
    if type(d) ~= "table" then d = {}; ArimLootDB.points = d end
    return d
end
-- one: the sum of the «-» and «+» in the list of the guild (Settings.lua, «EP гильдии»)
local defaults = {give = 500, take = 500, one = 500, announce = true, timerAmount = 100, timerMinutes = 10, toast = true, toastSound = true}
function A.pointsOpt(key)
    local v, d = db()[key], defaults[key]
    if type(d) == "number" then
        v = tonumber(v)
        if not v or v < 1 or v > LIMIT or v % 1 ~= 0 then return d end
        return v
    elseif type(d) == "boolean" then
        if v == nil then return d end
        return v and true or false
    end
    return v
end
function A.pointsSetOpt(key, value) db()[key] = value end

local function changed()
    if A.pointsRefresh then A.pointsRefresh() end
end
function A.pointsOn() return type(ArimLootDB) == "table" and db().on ~= false end
function A.pointsCanView() return A.pointsOn() and IsInGuild() and CanViewOfficerNote() and true or false end
function A.pointsCanEdit() return A.pointsCanView() and CanEditOfficerNote() and true or false end

---------------------------------------------------------------- words
local function clip(s, bytes)
    if #s <= bytes then return s end
    local cut = bytes
    -- never leave half a UTF-8 letter
    while cut > 0 do
        local b = s:byte(cut + 1)
        if not b or b < 128 or b >= 192 then break end
        cut = cut - 1
    end
    return s:sub(1, cut)
end
-- Only bytes below 32 and the pipe are taken out, by their codes: the classes %c and %s depend on
-- the C library and may take halves of Cyrillic letters for control characters or spaces.
local function cleanReason(s)
    s = tostring(s or ""):gsub("[\1-\31|]", " "):gsub("  +", " "):match("^ *(.-) *$")
    return clip(s, REASON)
end
A.pointsReason = cleanReason
local function signed(n) return (n < 0 and "-" or "+") .. A.money(math.abs(n)) end
A.pointsSigned = signed
local function plural(n, one, few, many)
    local d, dd = n % 10, n % 100
    if d == 1 and dd ~= 11 then return one end
    if d >= 2 and d <= 4 and (dd < 12 or dd > 14) then return few end
    return many
end
local function players(n) return n .. " " .. plural(n, "игрока", "игроков", "игроков") end
-- "-500 EP", "+10%". For one player, once the change is written, the sum is what was really
-- written: a fine of 500 takes 120 from a balance of 120, and that is what the journal, the chat
-- and the player's toast must say. A job in the queue and a change of many players have no such
-- sum (sum there is the total), they show what was asked.
local function trimmed(e)
    return e.scope == "P" and e.state == "A" and e.amount and tonumber(e.sum) and e.sum ~= e.amount
end
local function amountText(e)
    if e.pct then return (e.pct < 0 and "-" or "+") .. math.abs(e.pct) .. "%" end
    if trimmed(e) then return signed(e.sum) .. " EP" end
    if e.amount then return signed(e.amount) .. " EP" end
    return "EP"
end
A.pointsAmountText = amountText
-- «назначено 500»: what was asked, when less was written; nil otherwise
function A.pointsAsked(e)
    if trimmed(e) then return "назначено " .. A.money(math.abs(e.amount)) end
end
local function targetText(e)
    if e.scope == "R" then return "рейду" end
    if e.scope == "G" then return "гильдии" end
    return tostring(e.who or e.name or "?")
end
local function listed(names, max)
    local shown = {}
    for i = 1, math.min(#names, max) do shown[i] = names[i] end
    return table.concat(shown, ", ") .. (#names > max and (" и ещё " .. (#names - max)) or "")
end

---------------------------------------------------------------- the EP journal
-- An entry: id, t, by, scope ("P" one player, "R" raid, "G" guild), who (P: the name the change
-- was made by), main (P: the main, when who is an alt), amount or pct, reason, n (notes
-- changed), sum (EP added or taken in all), ep (P: the balance after), state ("A" done, "U" sent
-- but not confirmed), names (R: who was touched), undo, imp (brought in from EPGP's log).
local known
-- the stored entries; the first call of a session drops the old and the damaged ones
local function log()
    local d = db()
    if type(d.log) ~= "table" then d.log, known = {}, nil end
    if not known then
        known = {}
        local cut = time() - KEEP
        A.cleanLog(d.log, function(e) return e.t >= cut and (e.scope == "R" or e.scope == "G" or (e.scope == "P" and type(e.who) == "string")) end)
        for _, e in ipairs(d.log) do known[e.id] = e end
    end
    return d.log
end
local function index() log(); return known end
local function insert(e)
    if index()[e.id] then return end
    if e.t < time() - KEEP or e.t > time() + 3600 then return end
    local list = log()
    local pos = #list + 1
    while pos > 1 and list[pos - 1].t > e.t do pos = pos - 1 end
    table.insert(list, pos, e)
    known[e.id] = e
    A.evictOldest(list, known, MAX)
    if A.pointsLogChanged then A.pointsLogChanged() end
    if A.pointsNews then A.pointsNews(e) end
    return true
end
-- Whether a change of EP is about the player himself: his own balance or his main's.
function A.pointsTouchesMe(e)
    local me = A.me()
    local myMain = A.mainOf(me)
    if e.scope == "P" then return e.who == me or e.who == myMain or e.main == me or e.main == myMain end
    if e.scope == "R" then
        local names = " " .. (e.names or "") .. " "
        return names:find(" " .. me .. " ", 1, true) ~= nil or names:find(" " .. myMain .. " ", 1, true) ~= nil
    end
    -- the whole guild: everyone who has EP (who cannot see the notes cannot tell, so he is told)
    return e.scope == "G" and (not CanViewOfficerNote() or A.guildEntry(me) ~= nil)
end
function A.pointsLogWipe()
    db().log = {}
    known = nil
    if A.pointsLogChanged then A.pointsLogChanged() end
end

-- XE id scope who main amount pct n sum state flags by ep reason     flags: u undo, i imported, c cut short
-- t and the author are read from the id («author-time-serial»); an entry brought in from EPGP
-- («epgp-time-sum») names its author in the field «by».
-- XN id k names : whom a raid change touched, in pieces that fit a message
local function pack(e)
    return table.concat({"XE", e.id, e.scope, e.who or "", e.main or "", e.amount or "", e.pct or "", e.n or 0, e.sum or 0, e.state or "A",
        (e.undo and "u" or "") .. (e.imp and "i" or "") .. (e.cut and "c" or ""), e.imp and e.by or "", e.ep or "", e.reason or ""}, "\t")
end
local function nameChunks(e)
    local out = {}
    if type(e.names) ~= "string" or e.names == "" then return out end
    local room = A.maxMessage - #e.id - 8
    local piece = ""
    for name in e.names:gmatch("[^ ]+") do
        if #piece + #name + 1 > room and piece ~= "" then out[#out + 1] = piece; piece = "" end
        piece = piece == "" and name or (piece .. " " .. name)
    end
    if piece ~= "" then out[#out + 1] = piece end
    return out
end
local function send(e, channel, to)
    A.sendRaw(pack(e), channel, to)
    for k, piece in ipairs(nameChunks(e)) do A.sendRaw("XN\t" .. e.id .. "\t" .. k .. "\t" .. piece, channel, to) end
end
local states = {A = true, U = true}
local plainName, count = A.plainName, A.wholeIn        -- Journal.lua
local function unpackEntry(v)
    local id, scope = v[2], v[3]
    if not id or #id > 60 or not (scope == "P" or scope == "R" or scope == "G") then return end
    local author, t = id:match("^(.+)%-(%d+)%-%d+$")
    t = tonumber(t)
    if not author or not t or t < 1200000000 then return end
    local amount, pct = tonumber(v[6]), tonumber(v[7])
    if amount and (amount % 1 ~= 0 or math.abs(amount) > LIMIT) then return end
    if pct and (pct % 1 ~= 0 or math.abs(pct) > 100) then return end
    local reason = v[14] or ""
    if not A.plainLine(reason) or #reason > REASON + 8 then return end
    local flags = v[11] or ""
    local n, sum = count(v[8], 0, 100000), count(v[9], -4e12, 4e12)
    if not n or not sum then return end
    local e = {id = id, t = t, by = author, scope = scope, amount = amount, pct = pct, n = n, sum = sum,
        state = states[v[10]] and v[10] or "U", ep = count(v[13], 0, A.limit), reason = reason}
    if scope == "P" then
        if not plainName(v[4]) then return end
        e.who = v[4]
        if v[5] and v[5] ~= "" then
            if not plainName(v[5]) then return end
            e.main = v[5]
        end
    end
    if flags:find("u", 1, true) then e.undo = true end
    if flags:find("c", 1, true) then e.cut = true end
    if flags:find("i", 1, true) then
        if author ~= "epgp" or not plainName(v[12]) then return end
        e.imp, e.by = true, v[12]
    elseif author == "epgp" or not plainName(author) then return end
    return e, author
end

local function guildRank(name)
    for i = 1, GetNumGuildMembers(true) do
        local who, _, rank = GetGuildRosterInfo(i)
        if who and A.name(who) == name then return rank end
    end
end
-- History brought in from EPGP speaks for other officers, so it is taken only from the guild
-- master or from a player the guild named in its «ArimLoot:» line.
local function importerAllowed(name)
    if A.trustedGivers() then return A.giverAllowed(name) end
    return guildRank(name) == 0
end

local answers, served, asking, firstAsk = {}, {}, 0, nil
local burst = {}
-- XQ since imported name=count name=count ... : the request says how many entries of each author
-- (and how many imported ones) the asker already holds since that time. An author answers only
-- when he has more: a gap is found whenever the two are online together, wherever it lies, and
-- nobody is sent what he has.
function A.pointsRequest(days)
    local guild = A.myGuild()
    if not guild or not A.pointsOn() then return false end
    local since = time() - (days and days * DAY or WINDOW)
    local counts, imp, list = {}, 0, log()
    for i = #list, 1, -1 do
        local e = list[i]
        if e.t <= since then break end
        if e.guild == guild then
            if e.imp then imp = imp + 1 else counts[e.by] = (counts[e.by] or 0) + 1 end
        end
    end
    local msg = "XQ\t" .. since .. "\t" .. imp
    -- Not every author may fit into the message, and one who is not named sends all he has. So
    -- those with the most entries are named first.
    local authors = {}
    for name in pairs(counts) do authors[#authors + 1] = name end
    table.sort(authors, function(a, b)
        if counts[a] ~= counts[b] then return counts[a] > counts[b] end
        return a < b
    end)
    for _, name in ipairs(authors) do
        local piece = "\t" .. name .. "=" .. counts[name]
        if #msg + #piece <= A.maxMessage then msg = msg .. piece end
    end
    asking = GetTime() + 90
    A.sendRaw(msg, "GUILD")
    return true
end
function A.pointsMessage(msg, channel, sender)
    if sender == A.me() or not A.pointsOn() then return end
    local v = {strsplit("\t", msg)}
    local op, guild = v[1], A.myGuild()
    if not guild then return end
    if op == "XE" then
        local e, author = unpackEntry(v)
        if not e then return end
        -- an entry is taken only from the player who made the change, never relayed
        if e.imp then
            if not importerAllowed(sender) then return end
        elseif author ~= sender or not A.giverAllowed(sender) then return end
        if channel == "GUILD" then
            local b = burst[sender]
            if not b or GetTime() - b.at > 60 then b = {at = GetTime(), n = 0}; burst[sender] = b end
            b.n = b.n + 1
            if b.n > 60 then return end
        elseif GetTime() > asking or A.inGuild(sender) == false then return     -- an answer comes from the guild only
        else asking = math.max(asking, GetTime() + 30) end
        e.guild, e.from = guild, sender
        insert(e)
    elseif op == "XN" then
        local e = v[2] and index()[v[2]]
        local k = tonumber(v[3])
        if not e or e.from ~= sender or e.scope ~= "R" or not k or k < 1 or k > 12 or k % 1 ~= 0 or not A.plainLine(v[4]) then return end
        if type(e.parts) ~= "table" then e.parts = {} end
        if e.parts[k] then return end
        e.parts[k] = v[4]
        local all = {}
        for i = 1, 12 do if e.parts[i] then all[#all + 1] = e.parts[i] end end
        e.names, e.search = table.concat(all, " "), nil
        if A.pointsLogChanged then A.pointsLogChanged() end
        -- whom a raid change touched is known only now
        if A.pointsNews then A.pointsNews(e) end
    elseif op == "XQ" and channel == "GUILD" then
        local since = tonumber(v[2])
        if not since then return end
        local list, me = log(), A.me()
        local theirs, theirImp = 0, tonumber(v[3]) or 0
        for i = 4, #v do
            local name, n = v[i]:match("^(.+)=(%d+)$")
            if name == me then theirs = tonumber(n) or 0 end
        end
        local own, imp = 0, 0
        for i = #list, 1, -1 do
            local e = list[i]
            if e.t <= since then break end
            if e.guild == guild then
                if e.mine then imp = imp + 1 elseif e.by == me and not e.imp then own = own + 1 end
            end
        end
        if own > theirs or imp > theirImp then
            -- asked again before the answer: one answer for both, at its time (Journal.lua, answerDue)
            local a = answers[sender]
            if a then
                a.since, a.own, a.imp = math.min(a.since, since), a.own or own > theirs, a.imp or imp > theirImp
            else
                local at = A.answerDue(served, sender, 2 + math.random() * 5)
                if at then answers[sender] = {at = at, since = since, own = own > theirs, imp = imp > theirImp} end
            end
        end
    end
end
local function syncTick()
    if not firstAsk then firstAsk = GetTime() + 21 + math.random() * 6 end
    if firstAsk ~= true and GetTime() >= firstAsk then
        firstAsk = true
        A.pointsRequest()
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
                    if e.guild == guild and ((a.own and e.by == me and not e.imp) or (a.imp and e.mine)) then
                        send(e, "WHISPER", who); sent = sent + 1
                    end
                end
            end
            A.answerSent(served, who, sent)
        end
    end
end

-- f: {days=n, text=string, mine=bool (only what touched me), kind="*"/"plus"/"minus"}
function A.pointsLogList(f)
    f = f or {}
    local guild, out = A.myGuild(), {}
    local list = log()
    local since = f.days and (time() - f.days * DAY) or 0
    local query = f.text and f.text ~= "" and A.lower(f.text) or nil
    local me = A.me()
    local myMain = f.mine and A.mainOf(me) or nil
    -- an entry that came from someone the guild does not (or no longer) trust stays out of sight
    local trust = {}
    local function trusted(e)
        if e.by == me and not e.imp or e.mine then return true end
        local who = e.imp and (e.from or "") or e.by
        local key = (e.imp and "i:" or "a:") .. who
        if trust[key] == nil then
            if e.imp then trust[key] = who ~= "" and importerAllowed(who) or false else trust[key] = A.giverAllowed(who) end
        end
        return trust[key]
    end
    for i = #list, 1, -1 do
        local e = list[i]
        if e.t < since then break end
        local ok = e.guild == guild and trusted(e)
        if ok and f.kind == "plus" then ok = (e.sum or 0) > 0 end
        if ok and f.kind == "minus" then ok = (e.sum or 0) < 0 end
        if ok and f.mine then
            if e.scope == "G" then ok = true
            elseif e.scope == "P" then ok = e.who == me or e.who == myMain or e.main == me or e.main == myMain
            else
                local names = " " .. (e.names or "") .. " "
                ok = names:find(" " .. me .. " ", 1, true) ~= nil or names:find(" " .. myMain .. " ", 1, true) ~= nil
            end
        end
        if ok and query then
            e.search = e.search or A.lower((e.who or "") .. "\n" .. (e.main or "") .. "\n" .. e.by .. "\n" .. (e.reason or "") .. "\n" .. (e.names or ""))
            ok = e.search:find(query, 1, true) ~= nil
        end
        if ok then out[#out + 1] = e end
    end
    return out
end
-- one line for a list or a chat message: "-500 EP Воин: стоял в огне"
function A.pointsLine(e)
    local who = targetText(e)
    if e.scope == "P" and e.main then who = who .. " (мейн " .. e.main .. ")" end
    local text = amountText(e) .. " " .. who
    if e.reason and e.reason ~= "" then text = text .. ": " .. e.reason end
    return text
end

---------------------------------------------------------------- operations
local lineWarned    -- the officer has been told he is not on the guild's «ArimLoot:» line
local lastOp        -- the last change of this session that is known to have been written: «Отменить» takes it back
local undoing       -- ... and the one an undo in the queue is taking back
local function groupNames()
    local out = {}
    local n = GetNumRaidMembers()
    if n > 0 then
        for i = 1, n do
            local who = GetRaidRosterInfo(i)
            if who then out[#out + 1] = A.name(who) end
        end
    elseif GetNumPartyMembers() > 0 then
        out[1] = A.me()
        for i = 1, GetNumPartyMembers() do
            local who = UnitName("party" .. i)
            if who and who ~= UNKNOWN then out[#out + 1] = A.name(who) end
        end
    end
    return out
end
A.pointsGroup = groupNames
-- is this main in my group, on whichever of the characters
local function inMyGroup(main)
    for _, name in ipairs(groupNames()) do
        if name == main or A.mainOf(name) == main then return true end
    end
    return false
end

-- op: scope "P" (who), "R" (the raid or the party), "G" (the whole guild);
--     amount (a whole number with a sign) or pct (a whole percent of every balance, with a sign);
--     reason. Returns true, or false and why not.
function A.pointsChange(op)
    if not A.pointsOn() then return false, "Модуль EP выключен (настройки, вкладка «EP»)." end
    if not IsInGuild() then return false, "Вы не в гильдии." end
    if not (CanEditOfficerNote() and CanViewOfficerNote()) then
        return false, "Менять EP может только тот, кому гильдия разрешила править офицерские заметки."
    end
    local scope = op.scope
    local amount, pct = tonumber(op.amount), tonumber(op.pct)
    local job = {scope = scope, reason = cleanReason(op.reason), undo = op.undo and true or nil}
    if type(op.list) == "table" then
        job.list, job.amount, job.pct = op.list, amount, pct
    elseif pct then
        if pct % 1 ~= 0 or pct == 0 or pct < -100 or pct > 100 then return false, "Процент должен быть целым числом от 1 до 100." end
        job.pct = pct
    else
        if not amount or amount % 1 ~= 0 or amount == 0 or math.abs(amount) > LIMIT then
            return false, "Сумма должна быть целым числом от 1 до " .. A.money(LIMIT) .. "."
        end
        job.amount = amount
    end
    if scope == "P" then
        local who = op.who and A.name(op.who)
        if not who or who == "" then return false, "Не указан игрок." end
        job.name = who
        if GetNumGuildMembers(true) > 0 then
            local ep, row, _, _, note = A.guildEntry(who)
            if not row then return false, "Игрока " .. who .. " нет в списке вашей гильдии." end
            if not ep then return false, "В офицерской заметке игрока " .. who .. " нет EP (заметка: «" .. tostring(note) .. "»)." end
        end
    elseif scope == "R" then
        if not job.list then
            job.names = groupNames()
            if #job.names == 0 then return false, "Вы не в группе и не в рейде." end
        end
    elseif scope ~= "G" then
        return false, "Неизвестная операция."
    end
    ArimLootDB.serial = (ArimLootDB.serial or 0) + 1
    job.id = A.me() .. "-" .. time() .. "-" .. ArimLootDB.serial
    job.auto = op.auto and true or nil
    -- the guild narrowed whose journal entries it takes, and this officer is not on that line
    if not lineWarned and A.trustedGivers() and not A.giverAllowed(A.me()) then
        lineWarned = true
        A.print("|cffff5a46Внимание:|r вас нет в строке «ArimLoot:» информации гильдии (сейчас в ней: " .. A.trustedGivers()
            .. "). EP вы менять можете, но ваши изменения не попадут в журнал EP у других игроков, пока вас туда не впишут.")
    end
    local ahead = A.queueOp(job)
    A.trace("EP: " .. amountText(job) .. " " .. targetText(job) .. (job.reason ~= "" and (" (" .. job.reason .. ")") or "") .. " - в очереди записей: " .. ahead)
    changed()
    return true
end

-- Whom the operation touches: every main once, whoever of its characters was named.
-- An undo (own) gives back to the very character the change was written to. If that character's
-- note now names a main, its EP have become another player's: nothing is written there.
local function build(job)
    local items, seen, skipped = {}, {}, {}
    local function add(name, delta, own)
        local ep, row, _, _, _, main = A.guildEntry(name)
        if own and main then
            skipped[#skipped + 1] = name .. " (теперь альт игрока " .. main .. ": EP не возвращены, сверьте заметки вручную)"
            return
        end
        local who = main or name
        if not row then skipped[#skipped + 1] = name .. " (не в гильдии)"; return end
        if not ep then skipped[#skipped + 1] = name .. " (в заметке нет EP)"; return end
        if seen[who] then return end
        seen[who] = true
        items[#items + 1] = {who = who, via = main and name or nil, d = delta}
    end
    if job.list then
        for _, it in ipairs(job.list) do
            if type(it) == "table" and type(it.who) == "string" and tonumber(it.d) then add(it.who, tonumber(it.d), true) end
        end
    elseif job.scope == "G" then
        for i = 1, GetNumGuildMembers(true) do
            local name, _, _, _, _, _, _, note = GetGuildRosterInfo(i)
            -- mains with a balance; an alt's note is a name, a member with nothing to take is left alone
            local ep = name and A.parseNote(note)
            if ep and (ep > 0 or (job.amount or job.pct or 0) > 0) then add(A.name(name)) end
        end
    else
        for _, name in ipairs(job.names or {job.name}) do add(name) end
    end
    job.items, job.skipped, job.pos = items, skipped, 1
end
local function deltaFor(job, it, ep)
    if it.d then return it.d end
    if job.pct then
        if job.pct < 0 then return -math.ceil(ep * -job.pct / 100) end
        return math.floor(ep * job.pct / 100)
    end
    return job.amount or 0
end
local function writeBatch(job)
    local sent = 0
    while job.pos <= #job.items and sent < BATCH do
        local it = job.items[job.pos]
        job.pos = job.pos + 1
        -- read again at the moment of writing: the row and the balance are those of the newest roster.
        -- it.who was the owner of the EP when the operation was read; a note that has since been
        -- turned into the name of a main would lead the write to that main's balance
        local ep, row, before, after, _, main = A.guildEntry(it.who)
        if not ep or main then
            it.lost = true
        else
            local new = math.max(0, math.min(MAX_EP, ep + deltaFor(job, it, ep)))
            it.b, it.a = ep, new
            if new ~= ep then
                local target = before .. string.format("%d", new) .. after
                if #target > 31 then
                    it.lost, it.a, it.why = true, ep, "заметка стала бы длиннее 31 символа"
                elseif not pcall(GuildRosterSetOfficerNote, row, target) then
                    it.lost, it.a, it.why = true, ep, "игра отклонила запись"
                else
                    it.t = target
                    sent = sent + 1
                end
            end
        end
    end
end
local function unconfirmed(job)
    local n = 0
    for _, it in ipairs(job.items or {}) do
        if it.t and not it.ok then
            local _, _, _, _, note = A.guildEntry(it.who)
            if note == it.t then it.ok = true else n = n + 1 end
        end
    end
    return n
end

-- The operation is over. code: "A" every note is confirmed, "U" some were sent and not confirmed,
-- "N" nothing was written (why says the reason).
-- cut: the change was cut short (the text says by what): only a part of its players was written.
local function finish(job, code, why, cut)
    local items = job.items or {}
    local changedN, sum, same, lost = 0, 0, 0, 0
    local pending, names, missed = {}, {}, {}
    for _, it in ipairs(items) do
        if it.t then
            changedN = changedN + 1
            sum = sum + (it.a - it.b)
            names[#names + 1] = it.who
            if not it.ok then pending[#pending + 1] = it.who end
        elseif it.lost then
            lost = lost + 1
            missed[#missed + 1] = it.who .. " (" .. (it.why or "заметка изменилась или игрок вышел из гильдии") .. ")"
        elseif it.a then same = same + 1 end
    end
    local head = "EP: " .. amountText(job) .. " " .. targetText(job) .. (job.reason ~= "" and (" (" .. job.reason .. ")") or "")
    local first = items[1]
    if changedN == 0 then
        local text
        if why then text = "|cffff5a46EP не изменены:|r " .. head .. ". Причина: " .. why .. "."
        elseif lost > 0 then text = "|cffff5a46EP не изменены:|r " .. head .. ". Не записано: " .. listed(missed, 5) .. "."
        elseif job.scope == "P" and first and first.a then text = head .. ". Ничего не изменено: на балансе " .. A.money(first.b) .. " EP."
        elseif job.scope == "P" then text = head .. ". Ничего не изменено: " .. ((job.skipped and job.skipped[1]) or "игрок не найден") .. "."
        elseif job.skipped and job.skipped[1] then text = head .. ". Ничего не изменено. Пропущены: " .. listed(job.skipped, 8) .. "."
        else text = head .. ". Ничего не изменено: менять не у кого." end
        A.print(text)
        A.trace(text)
        if why and UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage("Arim Loot: EP не изменены", 1, .35, .27) end
        -- an undo that could not be written at all can be asked for again
        if job.undo then lastOp, undoing = why and undoing or nil, nil end
        changed()
        return true, false
    end
    local text = head .. "."
    if job.scope == "P" then
        text = text .. (first.via and (" " .. first.via .. " - альт, EP мейна " .. first.who .. ".") or "")
            .. " Было " .. A.money(first.b) .. ", стало " .. A.money(first.a) .. "."
    else
        text = text .. " Изменено у " .. players(changedN) .. ", всего " .. signed(sum) .. " EP."
        if same > 0 then text = text .. " Без изменений: " .. same .. "." end
    end
    if job.skipped and job.skipped[1] and job.scope ~= "P" then text = text .. " Пропущены: " .. listed(job.skipped, 8) .. "." end
    -- some of the players did not get the change: said by name, loudly, and never as «the whole raid»
    if lost > 0 then text = text .. " Не записано у " .. lost .. " из " .. (changedN + lost) .. ": " .. listed(missed, 5) .. "." end
    if why then text = text .. " " .. why .. "." end
    if cut then
        text = text .. " " .. cut .. ": записано у " .. changedN .. " из " .. #items .. "."
        if code == "A" and not job.undo then
            text = text .. " Чтобы никто не получил изменение дважды: «Отменить» в окне EP вернёт записанное, после этого повторите операцию целиком."
        end
    end
    if code == "U" then
        text = "|cffff5a46Внимание:|r " .. text .. " Запись отправлена, но не подтверждена у: " .. listed(pending, 10) .. ". Сверьте офицерские заметки."
    elseif cut or lost > 0 then
        text = "|cffff5a46Внимание:|r " .. text
    end
    if code == "U" or cut or lost > 0 then
        if UIErrorsFrame and UIErrorsFrame.AddMessage then
            UIErrorsFrame:AddMessage(code == "U" and "Arim Loot: изменение EP не подтверждено" or "Arim Loot: изменение EP записано не всем", 1, .35, .27)
        end
        PlaySound("igQuestFailed")
    end
    A.print(text)
    A.trace(text)
    local guild = A.myGuild()
    -- the time of the entry is the time the change was asked for: the same that its id carries
    local e = {id = job.id, t = tonumber(job.at) or time(), by = A.me(), scope = job.scope, amount = job.amount, pct = job.pct, reason = job.reason,
        n = changedN, sum = sum, state = code, undo = job.undo, guild = guild or "",
        -- «a part only» is also a raid or a guild where somebody's note did not take the change
        cut = (cut or (lost > 0 and job.scope ~= "P")) and true or nil}
    if job.scope == "P" then
        e.who = job.name or first.via or first.who
        e.main, e.ep = first.who ~= e.who and first.who or nil, first.a
    elseif job.scope == "R" then
        e.names = table.concat(names, " ")
    end
    if insert(e) and guild then send(e, "GUILD") end
    if code == "A" then
        -- chat hears of a whole change only, and not of one finished long after it was asked for
        if A.pointsOpt("announce") and not cut and time() - (tonumber(job.at) or time()) <= NEWS then
            -- a change of one player is said to the raid only if that player, on this or another
            -- character, is in it: the raid does not need to hear of anyone else's EP
            local channel = job.scope == "G" and "GUILD" or A.groupChannel()
            if job.scope == "P" and not inMyGroup(first.who) then channel = nil end
            -- for one player: what was written (e), not what was asked (job); for many: «всему»
            -- only when nobody was left out
            local whom = job.scope == "R" and (lost > 0 and "рейду" or "всему рейду") or job.scope == "G" and (lost > 0 and "гильдии" or "всей гильдии") or e.who
            local asked = A.pointsAsked(e)
            local line = A.publicPrefix .. "EP: " .. whom .. " " .. amountText(job.scope == "P" and e or job)
                .. (asked and (" (" .. asked .. ", на балансе было меньше)") or "")
                .. (lost > 0 and (", записано у " .. changedN .. " из " .. (changedN + lost)) or "")
                .. (job.reason ~= "" and (" - " .. job.reason) or "")
            if channel and #line <= 255 then SendChatMessage(line, channel) end
        end
        if job.undo then lastOp, undoing = nil, nil
        -- the timer's awards do not take the place of the officer's own last change; a change
        -- that was finished after a /reload is offered for undo only if it was cut short
        elseif not job.auto and (cut or not job.resumed) then
            local back = {}
            for _, it in ipairs(items) do
                if it.t then back[#back + 1] = {who = it.who, d = it.b - it.a} end
            end
            -- the undo of one player's change is named by what was written, like the change itself
            local amount = job.amount and -job.amount
            if job.scope == "P" and job.amount and sum ~= 0 then amount = -sum end
            lastOp = {scope = job.scope, who = e.who, amount = amount, pct = job.pct and -job.pct, list = back,
                reason = job.reason, line = A.pointsLine(e)}
        end
    elseif not job.auto or job.undo then
        -- what exactly was written is not known: nothing to take back by a click
        lastOp, undoing = nil, nil
    end
    changed()
    return true, code == "U"
end

-- An exit from the game in the middle of the writes: the rest is not written afterwards (the
-- balances it was based on are gone), the operation is reported as cut short.
local function unwritten(job)
    if job.phase == "WRITE" and type(job.items) == "table" and (tonumber(job.pos) or 1) <= #job.items then
        return job.resumed and "Операцию прервал выход из игры" or "Гильдия перестала присылать список, операция остановлена"
    end
end
-- One step of the operation at the head of the queue (Award.lua). freshRead: the roster is good
-- for reading balances; rosterNewer: a roster came after the operation's last write.
-- Returns: is it over, and is it unsure whether its writes landed.
function A.pointsStep(job, freshRead, rosterNewer)
    if job.resumed then
        if job.phase == "READ" then
            return finish(job, "N", "игра была закрыта или перезагружена раньше, чем изменение было записано. Повторите его")
        end
        -- notes were being sent when the game closed: the first roster shows which of them landed
        if not rosterNewer then return false end
        return finish(job, unconfirmed(job) == 0 and "A" or "U", nil, unwritten(job))
    end
    if job.phase == "READ" then
        if not freshRead then return false end
        if not (CanEditOfficerNote() and CanViewOfficerNote()) then return finish(job, "N", "нет прав на офицерские заметки") end
        build(job)
        if #job.items == 0 then return finish(job) end
        job.phase, job.readAt = "WRITE", GetTime()
    end
    if job.phase == "WRITE" then
        -- one batch per tick, however many times the queue is stepped in it
        local now = GetTime()
        if job.wroteAt and now - job.wroteAt < .1 and now >= job.wroteAt then return false end
        -- Every batch takes its balances from the roster the client holds at that moment. A long
        -- change, or one that a loading screen or a hitch got into, does not go on from an old
        -- roster: it waits for a new one, as it did at its start (Award.lua keeps asking).
        if not job.hold and ((job.wroteAt and now - job.wroteAt > 1) or now - (job.readAt or now) > SPAN) then
            job.hold, job.fresh, job.since = true, now, now
        end
        if job.hold then
            if not freshRead then return false end
            job.hold, job.readAt = nil, now
        end
        job.wroteAt = now
        writeBatch(job)
        job.since = now
        if job.pos > #job.items then
            job.phase, job.fresh = "VERIFY", now
            local any
            for _, it in ipairs(job.items) do if it.t then any = true; break end end
            if not any then return finish(job) end
        end
        return false
    end
    if job.phase == "VERIFY" then
        if unconfirmed(job) == 0 then return finish(job, "A") end
        return false
    end
    return finish(job, "N", "запись об операции повреждена")
end
-- The queue waited too long for the guild's roster.
function A.pointsTimeout(job)
    if job.phase == "READ" then return finish(job, "N", "гильдия не прислала список за 30 с") end
    return finish(job, unconfirmed(job) == 0 and "A" or "U", nil, unwritten(job))
end

-- A line for the report (Log.lua): an operation that is still in the queue.
function A.pointsJobLine(job)
    local done, all = (tonumber(job.pos) or 1) - 1, type(job.items) == "table" and #job.items or nil
    return (job.undo and "отмена: " or "изменение EP: ") .. amountText(job) .. " " .. targetText(job)
        .. (all and (", обработано игроков " .. math.min(done, all) .. " из " .. all) or ", ждёт список гильдии")
end
-- The last change made in this session, to take it back.
function A.pointsUndoLine() return lastOp and lastOp.line end
-- an EP operation of ours is still waiting or being written
function A.pointsBusy()
    local list = type(ArimLootDB) == "table" and ArimLootDB.charges
    if type(list) ~= "table" then return false end
    for _, j in ipairs(list) do
        if type(j) == "table" and j.kind == "P" then return true end
    end
    return false
end
-- What is asked for and not yet in the notes: {[main] = sum}. For the changes of one player.
function A.pointsPending()
    local list, out = type(ArimLootDB) == "table" and ArimLootDB.charges, {}
    if type(list) ~= "table" then return out end
    local function add(name, d)
        if type(name) ~= "string" or type(d) ~= "number" then return end
        name = A.mainOf(name)
        out[name] = (out[name] or 0) + d
    end
    for _, j in ipairs(list) do
        if type(j) == "table" and j.kind == "P" and j.scope == "P" then
            if type(j.list) == "table" then
                for _, it in ipairs(j.list) do if type(it) == "table" then add(it.who, it.d) end end
            else add(j.name, j.amount) end
        end
    end
    return out
end
function A.pointsUndo()
    local op = lastOp
    if not op then return false, "Отменять нечего: в этом сеансе вы ещё ничего не меняли, последнее изменение уже отменено или не было подтверждено." end
    -- «the last change» must mean one thing: not while a newer one is on its way
    if A.pointsBusy() then return false, "Предыдущее изменение EP ещё записывается. Отменить можно будет через несколько секунд." end
    local ok, err = A.pointsChange({scope = op.scope, who = op.who, amount = op.amount, pct = op.pct, list = op.list,
        reason = "Отмена: " .. (op.reason ~= "" and op.reason or op.line), undo = true})
    if ok then undoing, lastOp = op, nil end
    return ok, err
end

---------------------------------------------------------------- EP by the clock
-- The raid gets «amount» EP every «minutes» while the one who switched it on stays in the group
-- it was switched on in. The timer stops by itself, without waiting for the next award:
--   * five seconds after the player is left without a group;
--   * when nobody of the group it was running for is in the group any more (the player left
--     one raid and joined another before those five seconds were over).
-- The record lives in the saved variables and comes back after /reload, so it is checked every
-- time it is read: a record with no time of the next award, no sum or no interval is switched off
-- with one line in the chat instead of a Lua error at every tick.
local ALONE = 5
local function timerRecord()
    local t = db().timer
    if type(t) ~= "table" or not t.on or t.by ~= A.me() then return end
    local minutes, amount, nextAt = tonumber(t.minutes), tonumber(t.amount), tonumber(t.next)
    if not (minutes and amount and nextAt) or minutes < 1 or minutes > 240 or minutes % 1 ~= 0
        or amount < 1 or amount > LIMIT or amount % 1 ~= 0 then
        t.on = false
        A.print("Таймер EP выключен: его запись в сохранённых настройках повреждена. Если он нужен, включите его заново.")
        return
    end
    t.minutes, t.amount, t.next = minutes, amount, nextAt
    return t
end
function A.pointsTimer() return timerRecord() end
function A.pointsTimerStop(why)
    local t = db().timer
    if type(t) ~= "table" or not t.on then return end
    t.on = false
    A.print("Начисление EP по таймеру остановлено" .. (why and (": " .. why) or "") .. ".")
    changed()
end
function A.pointsTimerStart(amount, minutes, reason)
    amount, minutes = tonumber(amount), tonumber(minutes)
    if not A.pointsCanEdit() then return false, "Нет прав на офицерские заметки." end
    if not amount or amount < 1 or amount > LIMIT or amount % 1 ~= 0 then return false, "Сумма должна быть целым числом больше нуля." end
    if not minutes or minutes < 1 or minutes > 240 or minutes % 1 ~= 0 then return false, "Интервал: от 1 до 240 минут." end
    if #groupNames() == 0 then return false, "Таймер начисляет EP рейду: сначала соберите группу или рейд." end
    reason = cleanReason(reason)
    db().timer = {on = true, by = A.me(), amount = amount, minutes = minutes, reason = reason, next = time() + minutes * 60,
        roster = groupNames()}
    A.print("Начисление EP по таймеру включено: +" .. A.money(amount) .. " EP рейду каждые " .. minutes .. " мин. Первое начисление через " .. minutes .. " мин.")
    changed()
    return true
end
local loadedAt = GetTime()
local aloneSince, groupAt = nil, 0
-- is the group the one the timer was running for? Looked at twice a second.
local function timerGroup(t)
    local clock = GetTime()
    if clock < groupAt then return true end
    groupAt = clock + .5
    local names = groupNames()
    if #names == 0 then
        aloneSince = aloneSince or clock
        if clock - aloneSince >= ALONE then A.pointsTimerStop("вы не в группе"); return false end
        return true
    end
    aloneSince = nil
    local me, was = A.me(), type(t.roster) == "table" and t.roster or nil
    if was then
        local now, others, kept = {}, 0, 0
        for _, name in ipairs(names) do now[name] = true end
        for _, name in ipairs(was) do
            if name ~= me then
                others = others + 1
                if now[name] then kept = kept + 1 end
            end
        end
        if others > 0 and kept == 0 then
            A.pointsTimerStop("состав группы полностью сменился: это уже другой рейд")
            return false
        end
    end
    t.roster = names
    return true
end
local function timerTick()
    local t = timerRecord()
    if not t then aloneSince = nil; return end
    local now = time()
    -- the game was closed for longer than one interval: the raid it was started for is over
    if now - t.next > t.minutes * 60 then return A.pointsTimerStop("игра была закрыта дольше одного интервала") end
    -- right after a login or /reload the client does not yet know the group and the guild rights:
    -- «not in a group» and «no rights» mean nothing until it does
    local up = GetTime() - loadedAt
    if up < 20 or (up < 90 and GetNumGuildMembers(true) == 0) then return end
    if not timerGroup(t) then return end
    if now < t.next or aloneSince then return end
    t.next = now + t.minutes * 60
    local ok, err = A.pointsChange({scope = "R", amount = t.amount, reason = (t.reason and t.reason ~= "") and t.reason or "Таймер", auto = true})
    if not ok then A.pointsTimerStop(err) end
end

---------------------------------------------------------------- deaths
-- Who of the group is dead, in what order they died and from what. The combat log is listened
-- to only while it is needed (the module is on, the player is in a group and may change EP or
-- has the EP window open); every event costs one table lookup unless it is damage to a member
-- of the group.
local watcher = CreateFrame("Frame")
local watching = false
local lastHit, deaths, order = {}, {}, 0
local band = bit.band
local kinds = {SWING_DAMAGE = 1, RANGE_DAMAGE = 2, SPELL_DAMAGE = 2, SPELL_PERIODIC_DAMAGE = 2, DAMAGE_SHIELD = 2, DAMAGE_SPLIT = 2,
    ENVIRONMENTAL_DAMAGE = 3, SPELL_INSTAKILL = 4}
local env = {FALLING = "падение", DROWNING = "утонул", FATIGUE = "усталость", FIRE = "огонь", LAVA = "лава", SLIME = "слизь"}
local function cause(h, stamp)
    if not h or not h.at or stamp - h.at > 8 then return "причина неизвестна: перед смертью урона в журнале боя нет" end
    local text
    if h.kind == 3 then
        text = env[tostring(h.spell):upper()] or "окружение"
    else
        text = (h.src or "?") .. ": " .. (h.kind == 1 and "удар" or tostring(h.spell or "?"))
    end
    if h.kind == 4 then return text .. " (мгновенная смерть)" end
    if h.amount then text = text .. ", " .. A.money(h.amount) end
    if h.over and h.over > 0 then text = text .. " (лишний урон " .. A.money(h.over) .. ")" end
    return text
end
watcher:SetScript("OnEvent", function(_, event, stamp, ev, _, srcName, _, _, dstName, dstFlags, a1, a2, _, a4, a5)
    if event ~= "COMBAT_LOG_EVENT_UNFILTERED" then
        -- PLAYER_REGEN_DISABLED, a new fight: the marks of those who are up again have served
        local anyDead
        for name in pairs(deaths) do
            local unit = A.groupUnit(name)
            if unit and UnitIsDeadOrGhost(unit) then anyDead = true else deaths[name] = nil end
        end
        if not anyDead then order = 0 end
        return
    end
    local kind = kinds[ev]
    if kind then
        -- a player of my group: the player bit and one of «mine, party, raid»
        if not dstName or band(dstFlags or 0, 0x407) <= 0x400 then return end
        local h = lastHit[dstName]
        if not h then h = {}; lastHit[dstName] = h end
        h.at, h.kind, h.src = stamp, kind, srcName
        if kind == 1 then h.spell, h.amount, h.over = nil, a1, a2
        elseif kind == 3 then h.spell, h.amount, h.over = a1, a2, nil
        elseif kind == 4 then h.spell, h.amount, h.over = a2, nil, nil
        else h.spell, h.amount, h.over = a2, a4, a5 end
    elseif ev == "UNIT_DIED" then
        if not dstName or band(dstFlags or 0, 0x407) <= 0x400 then return end
        if UnitIsFeignDeath and UnitIsFeignDeath(dstName) then return end
        order = order + 1
        deaths[dstName] = {at = GetTime(), n = order, text = cause(lastHit[dstName], stamp)}
        changed()
    end
end)
local function watch()
    local want = A.pointsOn() and (GetNumRaidMembers() > 0 or GetNumPartyMembers() > 0)
        and (A.pointsWindowShown or (IsInGuild() and CanEditOfficerNote())) and true or false
    if want == watching then return end
    watching = want
    if want then
        watcher:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
        watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
    else
        watcher:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
        watcher:UnregisterEvent("PLAYER_REGEN_DISABLED")
    end
end
A.pointsWatch = watch
function A.pointsWatching() return watching end

-- The group for the EP window: the dead first, in the order they died, then those who died
-- a little while ago and are up again, then everyone else by name.
function A.pointsRoster()
    local out = {}
    local canView = IsInGuild() and CanViewOfficerNote()
    local now = GetTime()
    for _, name in ipairs(groupNames()) do
        local unit = A.groupUnit(name)
        local r = {name = name, unit = unit, class = A.classOf(name), online = not unit or UnitIsConnected(unit) and true or false}
        if canView then
            if A.inGuild(name) == false then r.inGuild = false else
                local ep, row, _, _, _, main = A.guildEntry(name)
                r.ep, r.main, r.inGuild = ep, main, row ~= nil
            end
        end
        local d = deaths[name]
        if d and now - d.at > MARK and not (unit and UnitIsDeadOrGhost(unit)) then deaths[name] = nil; d = nil end
        r.dead = unit and UnitIsDeadOrGhost(unit) and not (UnitIsFeignDeath and UnitIsFeignDeath(unit)) and true or false
        if d then r.deathText, r.deathNo, r.deathAgo = d.text, d.n, now - d.at end
        r.rank = r.dead and 1 or (d and 2 or 3)
        r.sort = A.lower(name)
        out[#out + 1] = r
    end
    table.sort(out, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.rank < 3 and (a.deathNo or 9999) ~= (b.deathNo or 9999) then return (a.deathNo or 9999) < (b.deathNo or 9999) end
        return a.sort < b.sort
    end)
    return out
end

---------------------------------------------------------------- bringing in EPGP's log
-- EPGP keeps what it did in its saved variables: EPGP_DB.namespaces.log.profiles[<guild>].log,
-- records {time, "EP"/"GP"/"BI", name, reason, amount, officer}. They can be read only while the
-- EPGP addon is switched on (the game loads an addon's saved variables with the addon). Nothing
-- of EPGP is called. A mass award is one record per member there; here it becomes one entry.
--
-- Only the log EPGP kept for the player's present guild is taken. A log of another guild (the
-- character was in it before, another character of the account is) is that guild's history:
-- carried over, it would get this guild's name and travel to its members with the journal.
-- Returns the log and the guild's name; or nil, nil and the other logs found («name (records)»).
function A.pointsImportSource()
    local root = type(EPGP_DB) == "table" and type(EPGP_DB.namespaces) == "table" and EPGP_DB.namespaces.log
    local profiles = type(root) == "table" and root.profiles
    if type(profiles) ~= "table" then return end
    local guild = A.myGuild()
    local own = guild and profiles[guild]
    if type(own) == "table" and type(own.log) == "table" then return own.log, guild end
    local others = {}
    for name, p in pairs(profiles) do
        if type(p) == "table" and type(p.log) == "table" and #p.log > 0 then others[#others + 1] = tostring(name) .. " (" .. #p.log .. ")" end
    end
    table.sort(others)
    return nil, nil, others
end
local function checksum(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return h
end
-- Returns the number of entries added, or nil and why not; and the counts of what was seen.
function A.pointsImport()
    if not A.pointsOn() then return nil, "Модуль EP выключен." end
    local guild = A.myGuild()
    if not guild then return nil, "Вы не в гильдии." end
    local source, _, others = A.pointsImportSource()
    if not source and others and others[1] then
        return nil, "В EPGP нет журнала гильдии " .. guild .. ". Есть журналы других гильдий: " .. listed(others, 5)
            .. ". Чужая история не переносится: она попала бы в журнал вашей гильдии под её именем."
    end
    if not source then
        return nil, "Журнал EPGP не найден. Включите аддон EPGP (он нужен только на время переноса), зайдите в игру персонажем, у которого этот журнал есть, и повторите."
    end
    local groups, orderOf = {}, {}
    local seen = {records = 0, other = 0, old = 0, bad = 0}
    local cut = time() - KEEP
    for _, r in ipairs(source) do
        seen.records = seen.records + 1
        if type(r) ~= "table" then r = {nil, "EP"} end        -- not a record: counted as damaged
        local t, kind, name, reason, amount, officer = tonumber(r[1]), r[2], r[3], r[4], tonumber(r[5]), r[6]
        name = type(name) == "string" and A.name(name) or nil
        officer = type(officer) == "string" and officer ~= "" and A.name(officer) or "?"
        if kind ~= "EP" then seen.other = seen.other + 1
        elseif not t or t % 1 ~= 0 or not plainName(name) or not plainName(officer) or not amount or amount % 1 ~= 0 or amount == 0
            or math.abs(amount) > LIMIT then seen.bad = seen.bad + 1
        elseif t < cut then seen.old = seen.old + 1
        else
            -- an item link in the reason (a charge for loot): its name in brackets is enough
            reason = tostring(reason or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|[hr]", "")
            reason = cleanReason(reason)
            local key = t .. "\t" .. amount .. "\t" .. officer .. "\t" .. reason
            local g = groups[key]
            if not g then
                g = {t = t, amount = amount, by = officer, reason = reason, names = {}, has = {}}
                groups[key] = g
                orderOf[#orderOf + 1] = key
            end
            if not g.has[name] then g.has[name] = true; g.names[#g.names + 1] = name end
        end
    end
    local added = 0
    for _, key in ipairs(orderOf) do
        local g = groups[key]
        table.sort(g.names)
        local e = {t = g.t, by = g.by, amount = g.amount, reason = g.reason, n = #g.names, sum = g.amount * #g.names, state = "A",
            imp = true, mine = true, guild = guild}
        if #g.names == 1 then e.scope, e.who = "P", g.names[1] else e.scope, e.names = "R", table.concat(g.names, " ") end
        -- The name of the entry does not depend on who is in the group: a mass award whose late
        -- record reached EPGP's log after the first import stays one entry (it grows), never two.
        e.id = "epgp-" .. g.t .. "-" .. checksum(key)
        local old = index()[e.id]
        if old and old.mine and (old.n or 0) < e.n then
            old.scope, old.who, old.names, old.n, old.sum, old.search = e.scope, e.who, e.names, e.n, e.sum, nil
            added = added + 1
        elseif insert(e) then added = added + 1 end
    end
    A.trace("Перенос журнала EPGP: записей " .. seen.records .. ", добавлено строк " .. added .. ", не про EP " .. seen.other .. ", старше года " .. seen.old
        .. ", повреждённых " .. seen.bad)
    return added, nil, seen
end

---------------------------------------------------------------- switches and the clock
-- «Сбросить все настройки»: the sums, the alerts and the switch of the module go back to what a
-- new install has, and a running timer is stopped (it would go on awarding with sums the player
-- has just asked to forget). The journal, the queue and the notes are not settings.
-- Returns true when a timer was stopped.
function A.pointsResetOptions()
    local d = db()
    for key in pairs(defaults) do d[key] = nil end
    local running = A.pointsTimer() ~= nil
    if running then A.pointsTimerStop("настройки сброшены") end
    if not A.pointsOn() then A.pointsSetOn(true) end
    changed()
    return running
end
function A.pointsSetOn(v)
    v = v and true or false
    if A.pointsOn() == v then return end
    if not v then A.pointsTimerStop("модуль EP выключен") end
    db().on = v
    watch()
    changed()
    if A.pointsModuleChanged then A.pointsModuleChanged() end
end
-- every tick of Events.lua
local watchAt = 0
function A.pointsTick()
    if type(ArimLootDB) ~= "table" or not A.pointsOn() then return end
    timerTick()
    syncTick()
    local now = GetTime()
    if now >= watchAt then watchAt = now + 2; watch() end
end
