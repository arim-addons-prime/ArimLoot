local _, A = ...
local phrases = {"%s забирает %s", "Грац, %s! Твой лут - %s", "%s получает %s"}

-- Every step of a hand-out goes to the log of Log.lua (ArimLootDB.trace): /arim debug shows the
-- end of it, /arim report the whole of it together with the Lua errors, ready to be copied.
local plain = A.plainLink
-- The black box: everything needed to tell afterwards why the game did not hand an item over.
-- Written only on the master looter's side, so nobody else pays for it.
local function has(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    return ok and value
end
local lastCast = {at = 0}
function A.castSent(unit, spell, _, target)
    if unit ~= "player" then return end
    lastCast.name, lastCast.target, lastCast.at = spell, target, GetTime()
end
local lastLoot
function A.traceLoot()
    if A.master() ~= A.me() then return end
    local n = GetNumLootItems()
    local parts = {}
    for i = 1, math.min(n, 18) do
        local _, name, _, quality, locked = GetLootSlotInfo(i)
        local link = GetLootSlotLink(i)
        parts[#parts + 1] = i..": "..(link and plain(link) or (name ~= "" and name) or "монеты")..(quality and (" q"..quality) or "")
            ..((locked == true or locked == 1) and " ЗАБЛОКИРОВАН" or "")
    end
    local list = table.concat(parts, "; ")
    local fromChest = GetTime() - lastCast.at < 3 and lastCast.name
    local target = has(UnitExists, "target") and (tostring(UnitName("target"))..(has(UnitIsDead, "target") and ", мёртв" or ", жив")) or "нет"
    local head = fromChest and ("из объекта «"..tostring(lastCast.target or "?").."» (заклинание «"..lastCast.name.."»)") or ("цель: "..target)
    if list == lastLoot then return A.trace("Добыча открыта снова, состав тот же ("..head..")") end
    lastLoot = list
    A.trace("Добыча открыта "..head..", слотов "..n..", порог q"..tostring(has(GetLootThreshold)))
    A.trace("  "..list)
end
local function unitState(who)
    local unit = A.groupUnit(who)
    if not unit then return "нет в группе" end
    local zone
    if GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            local name, _, _, _, _, _, z = GetRaidRosterInfo(i)
            if A.name(name) == who then zone = z; break end
        end
    end
    return (has(UnitIsConnected, unit) and "в сети" or "НЕ В СЕТИ")..", "..(has(UnitIsDeadOrGhost, unit) and "МЁРТВ" or "жив")
        ..", "..(has(UnitIsVisible, unit) and "виден" or "НЕ ВИДЕН")..", "..(has(UnitInRange, unit) and "в 40 м" or "дальше 40 м или неизвестно")
        ..(zone and (", зона: "..zone) or "")
end

-- Can the game hand loot to this player right now? Asked before anything is sent to it.
--   nothing      looks fine
--   "no", text   it certainly cannot: not in the group or offline
--   "far", text  it most likely cannot: the player is out of sight and the raid list shows
--                another zone (hearthstone, summon, left the instance)
-- A player we can see is never doubted: the zone in the raid list may lag, the eyes do not.
function A.reach(who)
    local unit = A.groupUnit(who)
    if not unit then return "no", who.." уже не в группе" end
    if not has(UnitIsConnected, unit) then return "no", who.." не в сети" end
    if has(UnitIsVisible, unit) then return end
    if GetNumRaidMembers() == 0 then return "far", who.." сейчас далеко от вас" end
    local mine, theirs
    local me = A.me()
    for i = 1, GetNumRaidMembers() do
        local name, _, _, _, _, _, zone = GetRaidRosterInfo(i)
        name = A.name(name)
        if name == who then theirs = zone end
        if name == me then mine = zone end
    end
    if type(theirs) ~= "string" or theirs == "" then return end
    if theirs == mine or theirs == has(GetRealZoneText) or theirs == has(GetZoneText) then return end
    return "far", who.." сейчас в другой зоне («"..theirs.."»)"
end

-- red and yellow screen text and system chat while a give is waiting for its answer
function A.traceGame(kind, msg)
    local s = A.s
    local p = s and s.pending
    if not p or s.phase ~= "GIVE" or type(msg) ~= "string" or not A.host() then return end
    p.heard = (p.heard or 0) + 1
    if p.heard <= 8 then A.trace("  "..kind..": "..msg) end
end

local GIVE_WAIT = 10        -- seconds to wait for the game's answer to a give
local GIVE_ERRORS = 4       -- seconds after a give in which a loot error is taken as its answer
local LATE = 8              -- a refused give that still arrives this late is counted after all
local FORCE = 8             -- seconds in which a second click gives in spite of the «far away» warning

-- /arim last. jid: the hand-out the record is about, when it has a charge in the queue.
local function record(p, status, pending)
    ArimLootDB.last = {who=p.who, link=p.link, price=p.price, status=status, at=time(),pending=pending,jid=p.jid}
end
-- the line for the guild or the raid: who gets what, for how much
local function announce(p, suffix)
    local index = (ArimLootDB.phrase or 0) % #phrases + 1
    ArimLootDB.phrase = index
    local msg = p.bag and (p.who.." выигрывает "..p.link) or phrases[index]:format(p.who,p.link)
    if p.price > 0 then msg = msg.." за "..A.money(p.price).." EP" end
    if p.roll then msg = msg.." (ролл "..p.roll..")" end
    if suffix then msg = msg.." ("..suffix..")" end
    if #msg > 255 then
        msg = p.who.." - "..p.link..(p.price > 0 and (" за "..p.price.." EP") or "")..(suffix and (" ("..suffix..")") or "")
    end
    if #msg > 255 then
        local itemID = p.link:match("|Hitem:(%d+)")
        msg = msg:gsub("|c%x%x%x%x%x%x%x%x|Hitem:[^|]+|h%[[^|]+%]|h|r", "предмет #"..(itemID or "?"), 1)
    end
    local channel=A.lootChannel()
    if channel then SendChatMessage(msg,channel) end
end
-- EP was not taken, or it is not known whether it was: the master looter must not miss it.
local function alarm(p, status, headline)
    A.print("|cffff5a46Внимание:|r "..p.who..", "..p.link..", "..A.money(p.price).." EP. "..status)
    if UIErrorsFrame and UIErrorsFrame.AddMessage then
        UIErrorsFrame:AddMessage("Arim Loot: "..(headline or ("EP с "..p.who.." не списано")), 1, .35, .27)
    end
    PlaySound("igQuestFailed")
end
-- A hand-out that needs no EP change (free) or cannot have one (no rights, no EP record).
local function finish(p, suffix, status, code)
    record(p, status)
    local s = A.s
    code = code or (p.price>0 and "N" or "F")
    A.journalAdd(p, code, A.estimate(p.who))
    if code == "N" then alarm(p, status) end
    announce(p, suffix)
    s.pending = nil
    A.trace("Итог: "..plain(p.link).." -> "..p.who..". "..status)
    A.endRound((p.bag and "Победитель: " or "Выдано: ")..p.who..". "..status)
end

function A.validChoice(c)
    local s = A.s
    if not s or s.id ~= c.id or s.phase ~= "OPEN" then return end
    if not A.manager() then return end
    local r = s.rows[c.who]
    if not r or r.mode ~= c.mode or r.amount ~= c.amount or r.amount <= 0 then return end
    if c.paid and c.mode ~= "E" then return end
    -- who has left the group is not in the list any more (A.rows) and cannot be the choice: a lot
    -- from the bags does not ask the game whether the winner is there, so nothing else would stop it
    if not s.localControls and not A.groupUnit(c.who) then return end
    -- the leader of the lot may hand the item to any participant with a result
    return true
end

function A.askAward(paid)
    local s = A.s
    local who = A.selected
    if s and s.phase == "GIVE" then return A.note("Выдача уже отправлена игре, ждём ответ. Нажимать ещё раз не нужно.") end
    if not s or not who or not s.rows[who] then return end
    local r = s.rows[who]
    local c = {id=s.id, who=who, mode=r.mode, amount=r.amount, paid=paid}
    if not A.validChoice(c) then
        return A.note("Этому игроку сейчас нельзя выдать предмет. Проверьте его строку.")
    end
    A.commit(c)
end

local function knownSlot(s)
    return A.lootOpen and s.epoch == A.epoch and s.slot and GetLootSlotLink(s.slot) == s.link
end
A.knownSlot = knownSlot

---------------------------------------------------------------- EP charge
-- The lot no longer waits for the guild roster. As soon as the game has handed the item over,
-- the winner is announced, the lot closes and the next one can start; the price goes into a
-- queue (ArimLootDB.charges) that is worked off in the background:
--   READ    wait for a roster that the server sent after the hand-out began, read the balance
--   VERIFY  the note is written, wait for a roster that shows it
-- The client lets one roster request through every 10 seconds, whoever asks; that wait is what
-- used to hold the lot for 5-8 seconds. The balance is still read fresh, right before the write,
-- so an EP change another officer made a moment ago is not overwritten.
-- Amounts in the queue are held back from the player's balance (A.reserved), so in the next lot
-- nobody can bid EP that is already spent.
local READ_FALLBACK = 6     -- after this many seconds any roster event counts as fresh data
local CHARGE_WAIT = 30      -- seconds one step may wait for the roster: three of the client's 10-second request slots
local RESUME = 180          -- a charge left by /reload or a relog may be carried out if it is younger, in seconds
local STALE = 1.5           -- the roster a charge reads from may be this old when the charge starts, no older
local QUICK = 20            -- ... and only if the saved variables were written this recently: a /reload, a very quick
                            -- relog. No crash of the game and new start fits into it.
local READ_AGE = STALE + .2 -- the roster a charge reads from may be this old at the moment of reading
local OLD_NEWS = 600        -- after this many seconds a charge that failed is no longer told to the raid
local rosterData, rosterAny = 0, 0     -- GetTime() of the last roster from the server / of any roster event
local rosterBefore = 0                 -- rosterData before its last change
local dataFrame = -10                  -- the drawn frame of that change
-- telling a roster from the server from the client's own re-announcement of the one it has (see resorted)
local evFrame, evCount, syncCalls = -1, 0, 0   -- this frame: plain roster events taken, guild-window calls they explain
local owed, owedFrame = 0, -10                 -- re-announcements still to come from such calls, and since which frame
local taken, skipped = 0, 0                    -- for the trace: plain events taken as rosters / set aside
A.frame = 0                            -- drawn frames, counted in Events.lua
local stepDue, lastTick                -- a roster event waits for the next tick / GetTime() of the previous tick
local ready                            -- the saved queue has been sorted out (A.chargesLoaded, at PLAYER_LOGIN)

local none = {}
local function charges()
    if type(ArimLootDB) ~= "table" then return none end       -- before the saved variables are loaded
    if type(ArimLootDB.charges) ~= "table" then ArimLootDB.charges = {} end
    return ArimLootDB.charges
end
function A.reserved(n)
    local list = type(ArimLootDB) == "table" and ArimLootDB.charges
    if type(list) ~= "table" then return 0 end
    local sum, main = 0, nil
    for _, j in ipairs(list) do
        if type(j) == "table" and type(j.who) == "string" then
            -- an alt and its main spend the same EP
            if j.who ~= n and main == nil then main = A.mainOf(n) end
            if j.who == n or A.mainOf(j.who) == main then sum = sum + (tonumber(j.price) or 0) end
        end
    end
    return sum
end
-- Asked often on purpose: while the client's pause lasts the call does nothing at all (it sends
-- no packet), and the first call after the pause goes through at once.
local function nudge()
    if not IsInGuild() then return end
    if not A.lastRefresh or GetTime() - A.lastRefresh >= .3 then
        A.lastRefresh = GetTime()
        GuildRoster()
    end
end
local function took(job) return string.format("%.1f с", GetTime() - (job.began or GetTime())) end
-- /arim last: a hand-out of the next lot that is waiting for the game's answer keeps its own record
-- A charge that ends in the background changes the record of its own hand-out only: when a
-- newer hand-out has become «the last one» meanwhile, the record stays about that one (the
-- charge is told in the chat and stands in the journal).
local function recordCharge(job, status, pending)
    if A.s and A.s.pending then return end
    local last = ArimLootDB.last
    if type(last) == "table" and last.jid ~= job.jid
        and not (last.jid == nil and last.who == job.who and last.link == job.link) then return end
    record(job, status, pending)
end

local chargeStep
-- The job at the head of the queue is over. unsure: a write of its may or may not have landed.
local function leaveQueue(job, unsure)
    local list = charges()
    for i, j in ipairs(list) do
        if j == job then table.remove(list, i); break end
    end
    -- a write that may or may not have landed: the next charge needs a roster newer than this moment
    if unsure then
        for _, j in ipairs(list) do
            if type(j) == "table" and j.phase == "READ" then j.fresh = GetTime() end
        end
    end
    -- the next charge has waited behind this one: its own waiting time starts now, and the roster
    -- it reads must be as fresh as for a charge that starts now
    local nextJob = list[1]
    if type(nextJob) == "table" then
        nextJob.since = GetTime()
        if nextJob.phase == "READ" then nextJob.fresh = math.max(tonumber(nextJob.fresh) or 0, GetTime() - STALE) end
    end
end
local function chargeDone(job, code, status, reason)
    local list = charges()
    leaveQueue(job, code == "U")
    -- charges of the same player that were read from the saved file expect the balance of the exit:
    -- this one has just lowered it
    if code == "A" then
        for _, j in ipairs(list) do
            if type(j) == "table" and j.resumed and tonumber(j.epSeen) and type(j.who) == "string"
                and (j.who == job.who or A.mainOf(j.who) == A.mainOf(job.who)) then
                j.epSeen = tonumber(j.epSeen) - job.price
            end
        end
    end
    recordCharge(job, status)
    local left = A.guildEntry(job.who)
    A.journalAdd(job, code, code == "A" and job.epAfter or left)
    A.trace("Списание: "..plain(job.link).." -> "..job.who..", "..A.money(job.price).." EP. "..status.." ("..took(job)..")")
    if code == "A" then
        A.print("Списано "..A.money(job.price).." EP с игрока "..job.who..(job.main and (" (альт, EP мейна "..job.main..")") or "")
            .." за "..job.link..". Осталось "..A.money(job.epAfter).." EP.")
    else
        alarm(job, status, code == "U" and ("списание EP с "..job.who.." не подтверждено") or nil)
        -- the price was told a moment ago: say in the same chat that it was not taken
        -- (no reason given: the hand-out is old news or nothing certain can be said)
        local channel = code == "N" and reason and A.lootChannel()
        if channel then
            local msg = A.publicPrefix.."EP с "..job.who.." за "..job.link.." не списано: "..reason
            if #msg > 255 then msg = A.publicPrefix.."EP с "..job.who.." за "..plain(job.link).." не списано: "..reason end
            if #msg <= 255 then SendChatMessage(msg, channel) end
        end
    end
    return chargeStep()
end

-- A charge the game's exit caught before the note was written, found in the saved variables.
-- The file may be an old one: saved variables are written only on a clean exit, so after a crash
-- the game starts with the file of the exit before it, and a charge listed there as waiting may
-- have gone through since. So it is carried out only if the file was written a moment ago (no
-- crash and restart fits into QUICK), the hand-out is recent and the player's balance is exactly
-- what it was when the file was written (job.epSeen). Otherwise nothing is written: the numbers
-- are shown and the master looter decides. An unchanged balance says «not charged» unless the
-- game crashed after the charge and the player was then given exactly the price back - hence the
-- last sentence of the text.
local function reportLeft(job, ep)
    local when = date("%d.%m %H:%M", tonumber(job.at) or 0)
    local seen = tonumber(job.epSeen)
    if ep and seen and ep == seen then
        local recent = time() - (tonumber(job.at) or 0) <= OLD_NEWS
        return chargeDone(job, "N", "EP, судя по балансу, не сняты: игра была закрыта до списания (выдача "..when.."), а баланс игрока тот же, что был при выходе: "
            ..A.money(ep).." EP. Спишите "..A.money(job.price).." EP вручную. (Если после этой выдачи игра вылетала с ошибкой, а игроку потом начисляли EP,"
            .." сначала сверьте его заметку: списание могло пройти.)", recent and "игра была закрыта до списания" or nil)
    end
    return chargeDone(job, "U", "Списание "..A.money(job.price).." EP не было завершено до выхода из игры (выдача "..when.."). Баланс игрока: ожидался "
        ..(seen and A.money(seen) or "неизвестно какой")..", сейчас "..(ep and A.money(ep) or "неизвестен")
        ..". Если сейчас меньше ожидаемого ровно на цену, EP уже списаны; иначе спишите вручную.")
end

-- Is the roster the client holds good for reading a balance for this job: fresh for it, and not
-- grown old since it came (a loading screen or a long hitch between the roster and this step).
local function freshFor(job, now)
    return (rosterData >= job.fresh and now - rosterData <= READ_AGE)
        -- for a client that marks every roster event as a local change; one that has ever sent
        -- a plain event (remembered in the saved variables: the counters above start anew
        -- with every /reload) does tell them apart, and a marked event carries no data
        or (rosterData == 0 and not ArimLootDB.plainRoster and now - job.since >= READ_FALLBACK
            and rosterAny >= job.fresh and GetNumGuildMembers(true) > 0)
end
-- One step of the charge at the head of the queue. Called on every tick that follows a roster event.
chargeStep = function()
    if not ready then return end
    local job = charges()[1]
    if not job then return end
    local now = GetTime()
    if not job.since then job.since, job.began = now, job.began or now end
    if not job.taken0 then job.taken0, job.skipped0 = taken, skipped end
    -- An EP operation of Points.lua (the edition with its own EP module). It waits in this queue
    -- so that only one thing writes officer notes at a time, and reads balances by the same rule.
    if job.kind == "P" then
        local over, unsure = true, false
        if A.pointsStep then
            -- job.hold: in the middle of its writes it waits for a new roster, as at its start
            over, unsure = A.pointsStep(job, (job.phase == "READ" or job.hold) and freshFor(job, now), rosterData >= (tonumber(job.fresh) or 0))
        end
        if not over then return end
        leaveQueue(job, unsure)
        if A.pointsRefresh then A.pointsRefresh() end
        return chargeStep()
    end
    if job.phase == "READ" then
        if not freshFor(job, now) then return end
        if job.resumed then
            local ep = CanViewOfficerNote() and A.guildEntry(job.who) or nil
            if not job.run or not ep or ep ~= tonumber(job.epSeen) then return reportLeft(job, ep) end
        end
        -- asked only now: right after a login the client learns its guild rights with the first roster
        if not CanEditOfficerNote() or not CanViewOfficerNote() then
            return chargeDone(job, "N", "EP не снято: нет прав на офицерские заметки.", "нет прав на офицерские заметки")
        end
        local ep, i, prefix, suffix, note, main = A.guildEntry(job.who)
        if not i then
            return chargeDone(job, "N", "EP не снято: игрока нет в списке гильдии.", "игрока нет в списке гильдии")
        end
        job.main = main
        local owner = main or job.who
        if type(job.owner) == "string" and job.owner ~= owner then
            return chargeDone(job, "N", "EP не снято: когда вещь выдавали, EP игрока были на балансе "..job.owner
                ..", а теперь его заметка ведёт к "..owner..". Сверьте заметки и спишите вручную.", "владелец EP сменился")
        end
        if not ep then
            return chargeDone(job, "N", "EP не снято: в офицерской заметке игрока нет EP ("..A.noteShape(note)..").", "в офицерской заметке нет EP")
        end
        if ep < job.price then
            return chargeDone(job, "N", "EP не снято: на балансе игрока только "..A.money(ep).." EP.", "на балансе только "..A.money(ep).." EP")
        end
        job.target = prefix..tostring(ep-job.price)..suffix
        job.epBefore, job.epAfter = ep, ep-job.price
        job.phase, job.since = "VERIFY", now
        recordCharge(job, "Запрошено списание "..A.money(job.price).." EP. Сверьте заметку перед ручной правкой.", true)
        -- The «EPGP» edition (Epgp.lua): the change goes through EPGP, so its own log shows it too.
        local ok
        if A.epgpCharge and A.epgpCharge(job, ep, main, note) then ok, job.via = true, "EPGP" end
        if not job.via then ok = pcall(GuildRosterSetOfficerNote, i, job.target) end
        -- the trace ends up in the report that is copied to whoever maintains the addon: the
        -- balances and the shape of the note go there, never its words
        A.trace("  заметка "..(main and (main.." (мейн игрока "..job.who..")") or job.who)..": EP "..ep.." -> "..(ep-job.price)..", "..A.noteShape(note)..(job.via and ", через EPGP" or "")
            ..", баланс прочитан через "..took(job))
        if not ok then
            return chargeDone(job, "N", "EP не снято: клиент отклонил изменение заметки.", "клиент отклонил изменение заметки")
        end
    elseif job.phase == "VERIFY" then
        local _, _, _, _, note = A.guildEntry(job.who)
        if note and note == job.target then
            return chargeDone(job, "A", "Списано "..A.money(job.price).." EP"..(job.via and " через EPGP." or "."))
        end
        if job.resumed and rosterData >= job.fresh then
            local ep = A.guildEntry(job.who)
            local function n(v) return tonumber(v) and A.money(tonumber(v)) or "неизвестно" end
            return chargeDone(job, "U", "Списание было отправлено перед выходом из игры, но в заметке его нет: было "..n(job.epBefore)
                ..", должно было стать "..n(job.epAfter)..", сейчас "..n(ep)..". Сверьте офицерскую заметку игрока.")
        end
    else
        return chargeDone(job, "N", "EP не снято: запись о списании повреждена.", "сбой записи")
    end
end

local function chargeTick()
    local now = GetTime()
    local gap = lastTick and now - lastTick or 0
    lastTick = now
    if not ready then return end
    local job = charges()[1]
    if not job then stepDue = nil; return end
    if not job.since then stepDue = nil; return chargeStep() end
    -- the game stood still (a loading screen): no request could go out, that time does not count
    if gap > 2 then job.since = job.since + gap end
    if stepDue then
        stepDue = nil
        chargeStep()
        -- the time limit and the roster request below do not depend on events: a steady stream of
        -- them must not hold either back
        job = charges()[1]
        if not job or not job.since then return end
    end
    -- an EP operation writes its notes a few per tick; one left by an exit in the middle of that
    -- writes nothing more: it waits for a roster like any other, and no longer than any other
    if job.kind == "P" and job.phase == "WRITE" and not job.resumed and not job.hold then return chargeStep() end
    local age = now - job.since
    if age > CHARGE_WAIT and job.kind == "P" then
        A.trace("  за ожидание событий списка гильдии: принято "..(taken - (job.taken0 or 0))..", отложено как щелчки в окне гильдии "..(skipped - (job.skipped0 or 0))
            ..", последний список "..(rosterData > 0 and string.format("%.1f с назад", now - rosterData) or "не приходил"))
        local unsure = job.phase ~= "READ"
        if A.pointsTimeout then A.pointsTimeout(job) end
        leaveQueue(job, unsure)
        if A.pointsRefresh then A.pointsRefresh() end
        return chargeStep()
    end
    if age > CHARGE_WAIT then
        if job.phase == "VERIFY" then
            return chargeDone(job, "U", "Списание "..A.money(job.price).." EP отправлено, но не подтверждено. Сверьте офицерскую заметку игрока. Повторной попытки не было.")
        end
        A.trace("  за ожидание событий списка гильдии: принято "..(taken - (job.taken0 or 0))..", отложено как щелчки в окне гильдии "..(skipped - (job.skipped0 or 0))
            ..", последний список "..(rosterData > 0 and string.format("%.1f с назад", now - rosterData) or "не приходил"))
        return chargeDone(job, "N", "EP не снято: гильдия не прислала список за "..CHARGE_WAIT.." с.", "гильдия не прислала список")
    end
    -- keep asking: the first request after the client's 10-second pause goes through
    if age > .5 then nudge() end
    if (job.phase == "READ" or job.hold) and age >= READ_FALLBACK then chargeStep() end
end

-- Sorting the guild list, the «show offline» box and a click on a member make the client
-- announce the roster once more with nothing new from the server. Such an event is not a fresh
-- roster. It may come from inside the call (so before this hook, which runs after it) or later:
--   * an event that came in this frame and is not yet matched to a call is this call's own:
--     if no other event of the frame is left unmatched, the frame brought no roster after all;
--   * otherwise the call's event is still to come: the next plain event is set aside. If the
--     client sends none for this call, the wait ends after two frames.
-- An event of the frame that no call explains is a roster from the server - also when an addon
-- calls one of these functions from its own roster handler, in whatever order the handlers run.
-- Counted in frames, not seconds: a frame can last as long as a loading screen.
local function thisFrame()
    if evFrame ~= A.frame then evFrame, evCount, syncCalls = A.frame, 0, 0 end
end
local function resorted()
    thisFrame()
    if evCount > syncCalls then
        syncCalls = syncCalls + 1
        if evCount == syncCalls and dataFrame == A.frame then
            rosterData = rosterBefore
            taken, skipped = taken - 1, skipped + 1
        end
    else
        owed, owedFrame = owed + 1, A.frame
    end
end
if type(hooksecurefunc) == "function" then
    for _, name in ipairs({"SortGuildRoster", "SetGuildRosterShowOffline", "SetGuildRosterSelection"}) do
        if type(_G[name]) == "function" then hooksecurefunc(name, resorted) end
    end
end
function A.guildUpdated(localChange)
    local now = GetTime()
    rosterAny = now
    if not localChange then
        if type(ArimLootDB) == "table" then ArimLootDB.plainRoster = true end
        if owed > 0 and A.frame - owedFrame > 2 then owed = 0 end
        if owed > 0 then
            owed, skipped = owed - 1, skipped + 1
        else
            thisFrame()
            evCount, taken = evCount + 1, taken + 1
            if dataFrame ~= A.frame then rosterBefore = rosterData end
            rosterData, dataFrame = now, A.frame
        end
    end
    -- the charge looks at it on the next tick: by then it is known whether the event was a local one
    stepDue = true
end

-- PLAYER_LOGIN (the character's name is known for certain): charges left by /reload or a relog
-- wait for the first roster. Until this has run, the queue is not touched.
-- The saved variables belong to the account: a charge waits for the character that made it.
function A.chargesLoaded()
    ready = true
    local me, realm = A.me(), GetRealmName and GetRealmName() or nil
    local saved = tonumber(ArimLootDB.savedAt)
    ArimLootDB.savedAt = nil
    local sinceSave = saved and time() - saved
    local quick = sinceSave and sinceSave >= 0 and sinceSave <= QUICK
    local mine, away = {}, {}
    local dropped = 0
    local function sound(j)
        return type(j) == "table" and type(j.who) == "string" and type(j.price) == "number" and j.price > 0 and j.price % 1 == 0
            and type(j.link) == "string" and j.link:match("%[(.-)%]") and j.link:match("|Hitem:%d+")
            and (j.phase == "READ" or (j.phase == "VERIFY" and type(j.target) == "string"))
            and time() - (tonumber(j.at) or 0) < 30 * 86400
    end
    -- an EP operation (Points.lua). In the «EPGP» edition there is nothing to finish it: dropped.
    local function soundOp(j)
        return type(j) == "table" and j.kind == "P" and A.pointsStep ~= nil and type(j.id) == "string"
            and (j.phase == "READ" or j.phase == "WRITE" or j.phase == "VERIFY")
            and time() - (tonumber(j.at) or 0) < 30 * 86400
    end
    local function sort(list)
        if type(list) ~= "table" then return end
        for _, j in ipairs(list) do
            if soundOp(j) then
                local own = (j.by == nil or j.by == me) and (j.realm == nil or j.realm == realm)
                if own then mine[#mine + 1] = j else away[#away + 1] = j end
            elseif sound(j) then
                if type(j.roll) ~= "number" and type(j.roll) ~= "string" then j.roll = nil end
                j.epSeen, j.epBefore, j.epAfter = tonumber(j.epSeen), tonumber(j.epBefore), tonumber(j.epAfter)
                local own = (j.by == nil or j.by == me) and (j.realm == nil or j.realm == realm)
                if own then mine[#mine + 1] = j else away[#away + 1] = j end
            else
                dropped = dropped + 1
            end
        end
    end
    sort(ArimLootDB.chargesAway); sort(ArimLootDB.charges)
    ArimLootDB.charges, ArimLootDB.chargesAway = mine, away[1] and away or nil
    local now = GetTime()
    for _, j in ipairs(mine) do
        j.resumed, j.fresh, j.since, j.began, j.taken0, j.skipped0 = true, now, nil, nil, nil, nil
        -- Read from a file that was not written a moment ago: it stays «not to be carried out»
        -- for good, whatever exits and logins follow before it is looked at.
        -- So does one dated in the future: its age cannot be told.
        if j.kind ~= "P" then
            if j.phase == "READ" and (not quick or time() - (tonumber(j.at) or 0) < -300) then j.held = true end
            -- may be carried out, if the balance is still the one seen at the exit (see reportLeft)
            j.run = (j.phase == "READ" and not j.held and time() - (tonumber(j.at) or 0) <= RESUME) or nil
        end
    end
    if mine[1] or dropped > 0 then
        A.trace("После входа в очереди списаний: "..#mine..(sinceSave and (", файл записан "..sinceSave.." с назад") or ", время записи файла неизвестно")
            ..(dropped > 0 and (", выброшено повреждённых или старше 30 дней: "..dropped) or ""))
    end
    if dropped > 0 then A.print("В сохранённой очереди списаний были повреждённые или очень старые записи ("..dropped.."), они убраны. Подробности: /arim report.") end
end
-- PLAYER_LOGOUT: the saved variables are about to be written.
function A.chargesSaved()
    if type(ArimLootDB) ~= "table" then return end
    ArimLootDB.savedAt = time()
    for _, j in ipairs(charges()) do
        -- Not written yet: the balance the client sees now is the balance before the charge.
        -- Stamped once, by the session that made the hand-out: a charge that was itself read from
        -- the file may be an old one that went through since, and the balance of today proves nothing.
        if type(j) == "table" and j.kind ~= "P" and j.phase == "READ" and not j.resumed then
            local ok, ep = pcall(A.guildEntry, j.who)
            if ok and tonumber(ep) then j.epSeen = tonumber(ep) end
        end
    end
end

-- Points.lua: an EP operation joins the queue of note writes.
function A.queueOp(job)
    local now = GetTime()
    job.kind, job.phase, job.at = "P", "READ", time()
    job.fresh, job.since, job.began = now - STALE, now, now
    job.by, job.realm = A.me(), GetRealmName and GetRealmName() or nil
    local list = charges()
    list[#list + 1] = job
    A.refreshGuild()
    nudge()
    chargeStep()
    return #list
end
function A.queueLength() return #charges() end

local function settle(s,p)
    if p.price == 0 then return finish(p,nil,"Бесплатно.","F") end
    if not CanEditOfficerNote() or not CanViewOfficerNote() then
        return finish(p,"EP не снято","EP не снято: нет прав на офицерские заметки.")
    end
    if GetNumGuildMembers(true) > 0 then
        local _, index = A.guildEntry(p.who)
        if not index then return finish(p,"EP не снято","EP не снято: игрока нет в списке вашей гильдии.") end
    end
    local now = GetTime()
    -- The roster asked for together with the give is good only if the game answered quickly: after a
    -- slow answer it may have missed an EP change another officer made meanwhile.
    local job = {who=p.who, price=p.price, link=p.link, bag=p.bag, roll=p.roll, at=time(), phase="READ",
        fresh=math.max(p.asked or now, now - STALE), since=now, began=now,
        by=A.me(), realm=GetRealmName and GetRealmName() or nil}
    -- whose balance the price comes from (the main of an alt), as the roster says at this moment:
    -- the charge may wait for the guild, and it must not follow a note that is rewritten meanwhile
    do
        local _, index, _, _, _, main = A.guildEntry(p.who)
        if index then job.owner = main or p.who end
    end
    -- the journal line gets its name now: a charge replayed from an old file cannot make a second line
    ArimLootDB.serial = (ArimLootDB.serial or 0) + 1
    job.jid = A.me().."-"..time().."-"..ArimLootDB.serial
    local list = charges()
    list[#list+1] = job
    p.jid = job.jid
    record(p, "Предмет выдан. Идёт списание "..A.money(p.price).." EP.", true)
    announce(p)
    s.pending = nil
    A.trace("Итог: "..plain(p.link).." -> "..p.who..". Выдано, "..A.money(p.price).." EP в очереди на списание (в очереди: "..#list..")")
    A.endRound((p.bag and "Победитель: " or "Выдано: ")..p.who..". Списываем "..A.money(p.price).." EP.")
    nudge()
    chargeStep()
end

-- The owner of the lot tells the leader who asked for a hand-out why it was not carried out.
-- Addon messages are short: a text that does not fit goes without its details.
local function answer(from, text, short, forceWho)
    if not from or from == A.me() then return end
    local s = A.s
    local room = A.maxMessage - #s.id - #(forceWho or "") - 8
    if #text > room then text = short end
    if #text > room then text = "Ответственный не смог выдать предмет." end
    A.emit(from, "SAY", s.id, text, forceWho or "")
end

-- from:  the leader of the lot who asked for this hand-out from his window (nil: our own click)
-- force: he has seen the «far away» warning and asks all the same
function A.commit(c, from, force)
    local s = A.s
    A.confirm = nil
    if not c or not A.validChoice(c) then return A.note("Ставка или лидер изменились. Проверьте результат ещё раз.") end
    local price = c.paid and c.amount or 0
    if s.localControls then return s.localControls.award(c.who,price) end
    if not A.host() then
        -- the owner of the lot checks the recipient from where he stands and answers
        local f = s.force
        local again = f and f.who == c.who and GetTime() < f.untilT
        s.force = nil
        A.emit(s.owner,"PROPOSE",s.id,c.who,c.mode,c.amount,c.paid and "1" or "0",again and "1" or "0")
        return A.note("Запрос на выдачу отправлен игроку "..s.owner..".")
    end
    -- an item from the leader's bags changes hands by trade: where the winner stands does not matter
    local level, why
    if not s.bag then level, why = A.reach(c.who) end
    if level == "no" then
        A.trace("Отказ до выдачи: "..why.." ("..plain(s.link)..")")
        answer(from, why..". Выдать ему предмет сейчас нельзя.", c.who.." недоступен: выдать предмет нельзя.")
        return A.note(why..". Выдать ему предмет сейчас нельзя. Игре ничего не отправлено, EP не снято.")
    end
    if level == "far" then
        local f = s.force
        local again = force or (not from and f and f.who == c.who and GetTime() < f.untilT)
        if not again then
            if not from then s.force = {who=c.who, untilT=GetTime()+FORCE} end
            A.trace("Предупреждение до выдачи: "..why.." ("..plain(s.link)..")"..(from and (", запрос от "..from) or ""))
            answer(from, why..". Нажмите выдачу ещё раз, чтобы всё равно попробовать.",
                c.who.." далеко. Нажмите выдачу ещё раз, чтобы всё равно попробовать.", c.who)
            if from then return A.note(why..": игра, скорее всего, не отдаст ему предмет. Запрос игрока "..from.." не выполнен, EP не снято.") end
            return A.note(why..": игра, скорее всего, не отдаст ему предмет. Ничего не отправлено, EP не снято. Чтобы всё равно попробовать, нажмите выдачу ещё раз.")
        end
    end
    s.force = nil
    local balance = A.estimate(c.who)
    if c.paid and balance and price > balance then
        answer(from, "Баланс победителя уже ниже ставки.", "Баланс победителя уже ниже ставки.")
        return A.note("Баланс победителя уже ниже ставки. Проверьте EP или выдайте бесплатно.")
    end
    if s.bag then
        local p = {who=c.who,price=price,link=s.link,bag=true,roll=c.mode=="R" and c.amount or nil}
        s.pending = p
        return settle(s,p)
    end
    if not knownSlot(s) then
        if not A.lootOpen then
            answer(from, "У ответственного закрыто окно добычи: выдать предмет нельзя.", "У ответственного закрыто окно добычи.")
            return A.note("Окно добычи закрыто. Откройте тело босса или сундук снова и нажмите выдачу ещё раз.")
        end
        answer(from, "Предмета лота нет в открытой добыче ответственного.", "Предмета лота нет в добыче.")
        return A.note("Предмета лота нет в открытой добыче. Откройте ту добычу, где он лежит.")
    end
    if not A.rollableLoot(s.slot) then
        answer(from, "Этот предмет сейчас недоступен для распределения.", "Предмет недоступен.")
        return A.note("Этот предмет сейчас недоступен для распределения.")
    end
    local candidate
    -- The 3.3.5 API takes just the candidate index, unlike later clients.
    local limit=GetNumRaidMembers()>0 and (MAX_RAID_MEMBERS or 40) or (MAX_PARTY_MEMBERS or 4)+1
    for i=1,limit do
        if A.name(GetMasterLootCandidate(i)) == c.who then candidate=i; break end
    end
    if not candidate then
        A.trace("Отказ: "..c.who.." нет в списке получателей игры для "..plain(s.link).."; получатель: "..unitState(c.who))
        answer(from, "Игра не предлагает игрока "..c.who.." как получателя этой добычи.", "Игра не предлагает этого получателя.")
        return A.note("Игра не предлагает игрока "..c.who.." как получателя этой добычи"..(why and (" ("..why..")") or "")
            ..": он далеко, мёртв или не был рядом, когда открыли добычу. Если он уже рядом, закройте и снова откройте добычу. EP не снято.")
    end
    local p = {who=c.who, price=price, link=s.link, slot=s.slot, since=GetTime(), roll=c.mode=="R" and c.amount or nil}
    s.pending, s.phase = p, "GIVE"
    s.taker, s.gone = nil, nil
    -- An earlier give that the game did not answer may still come true for a few seconds (LATE).
    -- It stays remembered next to the new one: the game's line «... получает добычу» names the
    -- player, and that tells which of the two it has carried out.
    if s.late and GetTime() >= s.late.untilT then s.late = nil end
    record(p, "Запрошена выдача. Получение пока не подтверждено.",true)
    A.emit(nil, "PHASE", s.id, s.phase)
    local _, _, _, quality, locked = GetLootSlotInfo(s.slot)
    local listed = 0
    for i=1,limit do if GetMasterLootCandidate(i) then listed = listed + 1 end end
    A.trace("Выдача: "..plain(s.link).." -> "..c.who.." (слот "..s.slot.." из "..GetNumLootItems()..", q"..tostring(quality)
        ..((locked == true or locked == 1) and ", ЗАБЛОКИРОВАН" or "")..", кандидат "..candidate.." из "..listed..", цена "..price..")")
    A.trace("  получатель: "..unitState(c.who)..(GetTime() - lastCast.at < 600 and lastCast.target and ("; последний объект: "..tostring(lastCast.target)) or ""))
    A.note("Отправили выдачу игре, ждём ответ (до "..GIVE_WAIT.." с)...")
    -- ask for the roster now: with luck it is here by the time the game confirms the hand-out
    if price > 0 and CanEditOfficerNote() and CanViewOfficerNote() then
        p.asked = GetTime()
        A.lastRefresh = p.asked
        GuildRoster()
    end
    local ok = pcall(GiveMasterLoot, s.slot, candidate)
    if not ok then
        A.trace("Клиент отклонил GiveMasterLoot")
        s.pending, s.phase = nil, "OPEN"
        record(p,"Клиент отклонил команду выдачи. EP не снято.")
        A.emit(nil,"PHASE",s.id,s.phase)
        A.note("Клиент отклонил команду выдачи. EP не снято.")
    end
end

local function checkDelivery()
    local s = A.s
    local p = s and s.pending
    if not p or s.phase ~= "GIVE" or not p.receipt or not (p.cleared or p.closed) then return end
    A.trace("  игра ответила через "..string.format("%.1f с", GetTime() - p.since))
    settle(s,p)
end

-- The lot's item left the loot without our give, or the game answered late: who took it
-- comes in the loot chat message, which may arrive just before or after the slot clears.
local function settleLate(s, p)
    s.pending, s.phase, s.late, s.taker, s.gone = p, "GIVE", nil, nil, nil
    p.receipt, p.cleared = true, true
    A.emit(nil, "PHASE", s.id, s.phase)
    A.trace("Игра всё-таки выдала "..plain(p.link).." -> "..p.who)
    checkDelivery()
end
local function takenBy(s, who)
    if s.late and s.late.who == who and GetTime() < s.late.untilT then return settleLate(s, s.late) end
    record({who=who, link=s.link, price=0}, "Предмет лота выдан не через аддон. EP не снято.")
    A.trace("Предмет лота забрал "..who.." не через аддон: "..plain(s.link))
    A.endRound("Предмет лота "..s.link.." получил "..who.." не через аддон. Розыгрыш закрыт, EP не снято.")
end
function A.lootSlotCleared(slot)
    local s = A.s
    if not A.host() or s.bag or s.slot ~= tonumber(slot) or s.epoch ~= A.epoch then return end
    if s.pending then A.trace("  слот лота очищен"); s.pending.cleared=true; checkDelivery(); return end
    local t = s.taker
    if t and GetTime() - t.at < 3 then return takenBy(s, t.who) end
    s.gone = GetTime()          -- wait a moment for the loot message that names the taker
    A.trace("Слот лота очищен: "..plain(s.link))
end
-- Closing the loot window (a step aside, a buff) no longer cancels the lot: the round goes on
-- and the item is found again when the loot is opened again.
function A.lootClosed()
    A.lootOpen = false
    local s = A.s
    if A.host() and not s.bag then
        A.trace("Окно добычи закрылось во время лота")
        if s.pending then s.pending.closed=true; checkDelivery()
        elseif s.gone then
            s.gone = nil
            A.endRound("Предмет убран из добычи. Розыгрыш закрыт.")
        else A.note("Окно добычи закрылось, лот продолжается. Чтобы выдать предмет, откройте добычу снова.") end
    end
    A.updatePicker()
end
function A.lootReopened()
    local s = A.s
    if not A.host() or s.bag or s.pending or s.epoch == A.epoch then return end
    for i = 1, GetNumLootItems() do
        if GetLootSlotLink(i) == s.link then
            s.slot, s.epoch = i, A.epoch
            A.trace("Добыча открыта снова, предмет лота в слоте "..i)
            if A.hint and (A.hint:find("^Окно добычи") or A.hint:find("^В открытой добыче")) then A.note(nil) end
            return
        end
    end
    A.trace("Добыча открыта, но предмета лота в ней нет")
    A.note("В открытой добыче предмета лота нет. Если его уже забрали, отмените лот; если он в другой добыче, откройте её.")
end

local receiptFormats = {
    {"LOOT_ITEM_MULTIPLE",false}, {"LOOT_ITEM",false},
    {"LOOT_ITEM_SELF_MULTIPLE",true}, {"LOOT_ITEM_SELF",true},
}
function A.lootMessage(msg)
    local s = A.s
    if not A.host() or s.bag then return end
    for _, spec in ipairs(receiptFormats) do
        local args = A.matchFormat(_G[spec[1]],msg)
        if args then
            local rawName = args[1]
            local playerLink = rawName:match("|Hplayer:([^:|]+)")
            local who = spec[2] and A.me() or A.name(playerLink or rawName)
            local item = args[spec[2] and 1 or 2]
            if A.itemKey(item) ~= A.itemKey(s.link) then return end
            local p = s.pending
            if p and s.phase == "GIVE" then
                local q = s.late
                if q and GetTime() >= q.untilT then q = nil; s.late = nil end
                if who == p.who then
                    -- the same player was asked twice on different terms: the game gave the item
                    -- once, the terms asked last stand, and the leader is told so
                    if q and q.who == who and q.price ~= p.price then
                        local function terms(x) return x.price > 0 and ("за "..A.money(x.price).." EP") or "бесплатно" end
                        local text = who.." получил предмет. Игре отправлялись две выдачи ему: "..terms(q).." и "..terms(p)
                            ..". Действует последняя: "..terms(p).."."
                        A.trace(text); A.print(text)
                    end
                    s.late = nil
                    p.receipt = true; A.trace("Игра подтвердила: "..who.." получает "..plain(item)); checkDelivery()
                elseif q and q.who == who then
                    -- The game has carried out the earlier give after all. The item is with that
                    -- player, on the terms of that give; the new give has nothing left to hand out.
                    local text = "Игра выполнила прошлую выдачу: "..plain(item).." получил "..who
                        ..". Новая выдача игроку "..p.who.." отменена, EP с него не снимаются."
                    A.trace(text); A.print(text)
                    q.receipt, q.cleared, q.closed, q.since = true, p.cleared, p.closed, GetTime()
                    s.pending, s.late = q, nil
                    checkDelivery()
                end
                return
            end
            if s.gone and GetTime() - s.gone < 3 then return takenBy(s, who) end
            if s.late and s.late.who == who and GetTime() < s.late.untilT then
                -- the game gave it after all: wait for the slot to clear as usual
                local q = s.late
                s.pending, s.phase, s.late = q, "GIVE", nil
                q.receipt, q.since = true, GetTime()
                A.emit(nil, "PHASE", s.id, s.phase)
                A.trace("Игра всё-таки выдаёт "..plain(item).." -> "..who)
                return checkDelivery()
            end
            s.taker = {who=who, at=GetTime()}
            return
        end
    end
end

-- The game's red error text right after a give is its answer: the give is called off at once
-- and the reason is shown instead of a silent wait.
local REFUSALS = {
    "ERR_LOOT_MASTER_INV_FULL", "ERR_LOOT_MASTER_OTHER", "ERR_LOOT_MASTER_UNIQUE_ITEM", "ERR_LOOT_PLAYER_NOT_FOUND",
    "ERR_LOOT_DIDNT_KILL", "ERR_LOOT_TOO_FAR", "ERR_LOOT_GONE", "ERR_LOOT_CANT_LOOT_THAT_NOW", "ERR_LOOT_NOTSTANDING",
    "ERR_LOOT_STUNNED", "ERR_LOOT_WHILE_INVULNERABLE", "ERR_LOOT_LOCKED", "ERR_LOOT_ROLL_PENDING",
    "ERR_INV_FULL", "ERR_BAG_FULL", "ERR_ITEM_MAX_COUNT", "ERR_ITEM_UNIQUE_EQUIPPABLE", "ERR_ITEM_MAX_LIMIT_CATEGORY_COUNT_EXCEEDED_IS",
    "ERR_CANT_EQUIP_EVER", "ERR_ITEM_LOCKED", "ERR_NOT_IN_RAID", "ERR_NOT_IN_GROUP",
}
local function refusal(msg)
    for _, key in ipairs(REFUSALS) do
        local text = _G[key]
        if type(text) == "string" and text ~= "" and (text == msg or (text:find("%%") and A.matchFormat(text, msg))) then return key end
    end
end
function A.lootError(msg)
    local s = A.s
    local p = s and s.pending
    if not A.host() or not p or s.phase ~= "GIVE" or type(msg) ~= "string" then return end
    A.traceGame("красный текст", msg)
    if GetTime() > p.since + GIVE_ERRORS then return end
    local said = msg:gsub("[%.%s]+$", "")
    if not refusal(msg) then p.lastError = said; return end
    p.untilT = GetTime() + LATE
    s.pending, s.phase, s.late = nil, "OPEN", p
    record(p, "Игра отказала в выдаче: "..said..". EP не снято.")
    A.trace("Игра отказала в выдаче: "..said.."; получатель: "..unitState(p.who))
    A.emit(nil, "PHASE", s.id, s.phase)
    A.note("Игра не выдала предмет игроку "..p.who..": «"..said.."». EP не снято. Предмет в добыче, можно выдать другому.")
end

function A.awardTick()
    chargeTick()
    local s = A.s
    if s and s.gone and not s.pending and GetTime() - s.gone >= 3 and A.host() then
        s.gone = nil
        A.trace("Предмет лота убран из добычи, кто взял - неизвестно")
        return A.endRound("Предмет убран из добычи. Розыгрыш закрыт.")
    end
    local p = s and s.pending
    if not p or s.phase ~= "GIVE" then return end
    if GetTime() - p.since < GIVE_WAIT then return end
    if not p.cleared and not p.receipt then
        -- Not a word from the game: the item is where it was. The lot stays open even if the loot
        -- window was closed meanwhile (2.9.0 closed the lot in that case).
        s.phase, s.pending = "OPEN", nil
        -- the loot was closed and opened again while we waited: find the item in it anew
        if A.lootOpen and not knownSlot(s) then A.lootReopened() end
        local open = knownSlot(s)
        record(p,"Игра не ответила на выдачу. EP не снято.")
        A.trace("Нет ответа игры за "..GIVE_WAIT.." с: "..plain(p.link).." -> "..p.who..(p.lastError and (", игра писала: "..p.lastError) or ", игра не написала ничего")
            ..(open and "" or "; окно добычи закрыто").."; сейчас получатель: "..unitState(p.who))
        p.untilT = GetTime() + LATE
        s.late = p
        A.emit(nil,"PHASE",s.id,s.phase)
        local level, why = A.reach(p.who)
        A.note("Игра не ответила на выдачу за "..GIVE_WAIT.." с"..(p.lastError and (" (писала: «"..p.lastError.."»)") or "")..". EP не снято. "
            ..(level and (why..". ") or ("Проверьте, что "..p.who.." рядом и у него есть место в сумках. "))
            ..(open and "Предмет в добыче, можно выдать снова или другому." or "Откройте добычу снова: предмет должен быть на месте."))
    else
        A.trace("Получатель не подтверждён: "..plain(p.link).." -> "..p.who..(p.cleared and ", слот очищен" or "")..(p.receipt and ", сообщение о получении было" or ""))
        local status = "Не удалось подтвердить получателя. EP не снято. Сверьте чат добычи"
            ..(p.price > 0 and (": если предмет у игрока, спишите "..A.money(p.price).." EP вручную.") or ".")
        record(p, status)
        -- a paid item that has left the loot and may well be with the player: on the books with
        -- its price, as «recipient not confirmed» (R). No charge was asked for, so it is not U.
        if p.price > 0 and p.cleared then
            A.journalAdd(p, "R", A.estimate(p.who))
            alarm(p, status, "получатель не подтверждён, EP с "..p.who.." не списано")
        end
        A.endRound("Получатель не подтверждён. EP не снято. Сверьте чат добычи и /arim last.")
    end
end
