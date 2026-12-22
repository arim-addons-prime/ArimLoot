local _, A = ...
local out, live, bulk, inbound = {}, {}, {}, nil
-- the client limit covers prefix, separator and text together
A.maxMessage = 254 - #A.prefix - 1
local function emit(to, ...)
    local msg = table.concat({...}, "\t")
    if #msg > A.maxMessage then return end
    if to == A.me() then inbound(msg, to); return end
    local channel = to and "WHISPER" or A.groupChannel()
    if not channel then return end
    if ChatThrottleLib then
        ChatThrottleLib:SendAddonMessage("NORMAL", A.prefix, msg, channel, to)
    else
        out[#out+1] = {msg, channel, to}
    end
end
A.emit = emit
-- journal traffic: any channel, same throttle, the lowest priority: a long sync never delays a
-- live lot. A line for the whole guild or raid (something has just happened) goes before the
-- whispers, which are answers to a sync: there may be a thousand of those. ChatThrottleLib takes
-- the receivers of one priority in turn by itself.
function A.sendRaw(msg, channel, to)
    if #msg > A.maxMessage then return end
    if ChatThrottleLib then
        ChatThrottleLib:SendAddonMessage("BULK", A.prefix, msg, channel, to)
    else
        local q = channel == "WHISPER" and bulk or live
        q[#q+1] = {msg, channel, to}
    end
end
local credit = 0
function A.flush(dt)
    credit = math.min(700, credit+dt*650)
    while true do
        local q = out[1] and out or live[1] and live or bulk
        if not q[1] or credit < #q[1][1]+40 then break end
        local p = table.remove(q, 1)
        credit = credit-#p[1]-40
        SendAddonMessage(A.prefix, p[1], p[2], p[3])
    end
end

function A.host()
    local s = A.s
    return s and not s.localControls and s.owner == A.me() and A.authorizedOwner(s.owner,s.bag)
end
function A.canCloseLot()
    return A.s and ((A.s.localControls and A.manager()) or A.host())
end
local closed,history={},{}
-- X is a personal decision, independent of END and of the short replay history.
-- SavedVariables are shared across characters. A new draw of the same item has a new id.
-- The mark is the time it was made (3.3.0 kept a plain «true»): no lot lives for days, so the
-- old marks go at login.
local DISMISS_KEEP = 3 * 86400
function A.dismissedLoaded()
    local keys, now = ArimLootDB.dismissedLots, time()
    if type(keys) ~= "table" then ArimLootDB.dismissedLots = nil; return end
    for key, at in pairs(keys) do
        if type(at) ~= "number" then keys[key] = now
        elseif now - at > DISMISS_KEEP then keys[key] = nil end
    end
end
local function dismissedKey(owner,id)
    return table.concat({GetRealmName() or "",A.me(),owner,id},"\t")
end
local function dismissed(owner,id)
    local keys=ArimLootDB.dismissedLots
    return type(keys)=="table" and keys[dismissedKey(owner,id)] or nil
end
function A.dismissSession()
    local s=A.s
    if not s then return end
    if s.localControls then return A.close() end
    if type(ArimLootDB.dismissedLots)~="table" then ArimLootDB.dismissedLots={} end
    ArimLootDB.dismissedLots[dismissedKey(s.owner,s.id)]=time()
    s.dismissed=true
    A.confirm,A.selected=nil,nil
    A.hideSession()
    if A.host() then
        A.print(s.phase=="OPEN" and "Лот скрыт только у вас. Чтобы отменить его для рейда, введите /arim cancel."
            or "Лот скрыт только у вас, выдача продолжается. Если игра не отдаст предмет, отменить лот для рейда можно командой /arim cancel.")
    end
end
local function retire(s)
    if not s or s.localControls then return end
    local key=s.owner.."\t"..s.id
    if closed[key] then return end
    closed[key]=true
    history[#history+1]=key
    if #history>64 then closed[table.remove(history,1)]=nil end
end
function A.openRound(id, link, owner, slot, localControls, bag, rules, remaining)
    retire(A.s)
    rules=rules or A.settings()
    A.waitingItem = nil
    A.s = {id=id, link=link, owner=owner, slot=slot, epoch=A.epoch, localControls=localControls, bag=bag,
        dismissed=not localControls and dismissed(owner,id) or nil,
        step=rules.step,seconds=rules.seconds,mode=rules.mode or "RE",epLock=rules.epLock,proto=owner==A.me() and 4 or rules.proto,seen={},rollUntil=GetTime()+(remaining or rules.seconds),
        rows={}, bidSerial=0, phase="OPEN", desired=0, estimates={}, queries={}, synced={}, beat=GetTime()}
    A.hint, A.selected, A.confirm = nil, nil, nil
    if not (localControls and localControls.preview) then
        A.trace("Лот открыт: "..A.plainLink(link)..(localControls and " (тестовый)" or (", ведёт "..tostring(owner)..(bag and ", из сумок" or "")))
            ..", порядок "..tostring(A.s.mode)..", таймер "..tostring(A.s.seconds)..", шаг "..tostring(A.s.step)..(A.s.epLock and ", ставка закрывает ролл" or ""))
    end
    if not localControls and A.raidRollLotOpened then A.raidRollLotOpened(link) end
    -- Keep processing the round (including picks and awards) without replaying any UI or alerts.
    if A.s.dismissed then return A.hideSession() end
    if A.wishLotOpened then A.wishLotOpened(A.s) end
    A.showSession()
end
-- one line for the log: who bid and rolled what
local function rowsLine(s)
    local ep, rolls = {}, {}
    for name, r in pairs(s.rows) do
        local list = r.mode == "E" and ep or rolls
        if #list < 12 then list[#list+1] = name.." "..tostring(r.amount) end
    end
    table.sort(ep); table.sort(rolls)
    return "EP: "..(ep[1] and table.concat(ep, ", ") or "нет").."; роллы: "..(rolls[1] and table.concat(rolls, ", ") or "нет")
end
local function close(text)
    if A.s and not (A.s.localControls and A.s.localControls.preview) then
        A.trace("Лот закрыт: "..A.plainLink(A.s.link)..". "..rowsLine(A.s)..(text and (". "..tostring(text)) or ""))
    end
    if A.s and not A.s.localControls and A.raidRollGrace then A.raidRollGrace(4) end
    retire(A.s)
    A.s, A.confirm, A.selected = nil, nil, nil
    A.hideSession()
    if text then A.print(text) end
    A.updatePicker()
end
A.close = close

function A.endRound(message)
    local s = A.s
    if not s then return end
    if not s.localControls and s.owner == A.me() then
        -- a text that does not fit into an addon message would not be sent at all, and the raid's
        -- windows would stay open: the item link goes as its plain name, then the text is dropped
        local text = message
        local room = A.maxMessage - #s.id - 5
        if text and #text > room then text = text:gsub("|c%x%x%x%x%x%x%x%x|Hitem:[^|]*|h(%[[^|]*%])|h|r", "%1") end
        if text and #text > room then text = "Лот закрыт." end
        emit(nil, "END", s.id, text)
    end
    close(message)
end

A.publicPrefix = "[ArimLoot] "
local function screenNotice(link)
    if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo and ChatTypeInfo.RAID_WARNING then
        RaidNotice_AddMessage(RaidWarningFrame, A.publicPrefix..link, ChatTypeInfo.RAID_WARNING)
    end
end

local function sendRules(to,s)
    emit(to,"RULES",s.id,s.step,s.seconds,math.ceil(A.rollLeft(s)*10),s.mode,s.epLock and "L" or "-","P4")
end
local function publishRound(link,slot,announce,bag,rules)
    local me = A.me()
    ArimLootDB.serial = (ArimLootDB.serial or 0)+1
    local id = time().."-"..ArimLootDB.serial..(bag and "-B" or "")
    A.openRound(id,link,me,slot,nil,bag,rules)
    local channel
    if announce then
        channel=A.groupChannel()
        local _,rank=A.groupUnit(me)
        if channel=="RAID" and (rank==1 or rank==2) then channel="RAID_WARNING" end
    end
    local showNotice=channel and channel~="RAID_WARNING"
    sendRules(nil,A.s)
    emit(nil,bag and "BAGOPEN" or "OPEN",id,link,"OPEN",showNotice and "NOTICE" or nil)
    if channel then
        SendChatMessage(A.publicPrefix..link,channel)
        if showNotice and not A.s.dismissed then screenNotice(link) end
    end
    A.refreshGuild()
    A.requestBalance()
    A.updatePicker()
end

local nextLot
local function launch(link,slot,announce,bag,rules,author)
    local s=A.s
    if s and not s.localControls then
        if not A.host() or s.phase~="OPEN" then
            nextLot={link=link,slot=slot,epoch=A.epoch,announce=announce,bag=bag,rules=rules,
                author=author,owner=s.owner,id=s.id,retry=GetTime()+3}
            if not A.host() then emit(s.owner,"NEXT",s.id) end
            return A.print("Следующий лот - "..link..".")
        end
        A.endRound("Предыдущий розыгрыш завершён новым объявлением.")
    end
    nextLot=nil
    publishRound(link,slot,announce,bag,rules)
end

local function advanceNext()
    local q,s=nextLot,A.s
    if not q then return end
    if not A.canHostBag(q.author) or not A.authorizedOwner(A.me(),q.bag) then nextLot=nil; return end
    if s and (s.owner~=q.owner or s.id~=q.id) then nextLot=nil; return end
    if s and not A.host() then
        if GetTime()>=q.retry then emit(s.owner,"NEXT",s.id); q.retry=GetTime()+3 end
        return
    end
    if s and s.phase~="OPEN" then return end
    nextLot=nil
    if q.bag then
        if A.inBags(q.link) then launch(q.link,nil,q.announce,true,q.rules,q.author)
        else A.print("Предмет для следующего лота уже убран из сумок.") end
    elseif A.lootOpen and A.epoch==q.epoch and GetLootSlotLink(q.slot)==q.link then
        A.start(q.link,q.slot,q.announce,q.rules,q.author)
    else A.print("Добыча изменилась. Выберите следующий предмет заново.") end
end

function A.start(link, slot, announce, rules, author)
    local me = A.me()
    rules,author=rules or A.settings(),author or me
    local master = A.master()
    if not master then return A.print("Выберите способ распределения «Ответственный за добычу».") end
    if not A.canStart(me) then return A.print("Открыть лот может лидер группы или ответственный за добычу.") end
    if not link then return end
    if master ~= me then
        emit(master, "ASK", link,rules.step,rules.seconds,announce and "NOTICE" or "-",rules.mode,rules.epLock and "L" or "-")
        return A.print("Запрос отправлен игроку "..master..". У него должно быть открыто окно добычи.")
    end
    if not A.lootOpen then
        A.waitingItem = {link=link, since=GetTime(),rules=rules,author=author,announce=announce}
        return A.print("Запрошен розыгрыш "..link..". Откройте окно добычи в течение минуты.")
    end
    if not slot then
        for i=1,GetNumLootItems() do
            if A.itemKey(A.rollableLoot(i)) == A.itemKey(link) then slot = i; break end
        end
    end
    local exact = slot and GetLootSlotLink(slot)
    if not exact or A.itemKey(exact) ~= A.itemKey(link) then return A.print("Такого предмета в открытой добыче нет.") end
    if not A.rollableLoot(slot) then
        return A.print("Слот заблокирован или качество предмета ниже порога распределения.")
    end
    launch(exact,slot,announce,nil,rules,author)
end

-- Only the announcer can inspect their bags. A link to boss loot is
-- routed to the master looter through the usual corpse-slot request.
function A.startLinked(link,announce)
    if not A.canHostBag(A.me()) then return A.print("Начать розыгрыш может лидер группы или ответственный за добычу.") end
    local carried = A.inBags(link)
    if carried then return launch(carried,nil,announce,true,A.settings(),A.me()) end
    if A.canStart(A.me()) then return A.start(link,nil,announce) end
    A.print("В ваших сумках такой вещи нет. Вставьте ссылку Shift-кликом по предмету в сумке.")
end

function A.announce(slot, link, epoch)
    if A.master()~=A.me() or not A.lootOpen or epoch~=A.epoch or not slot or not link then return end
    if GetLootSlotLink(slot)~=link then return A.print("Добыча изменилась. Выберите предмет заново.") end
    local last=A.lastClick
    if A.s and last and last.epoch==epoch and last.slot==slot and last.link==link and GetTime()-last.at<0.45 then return end
    A.lastClick={slot=slot,link=link,epoch=epoch,at=GetTime()}
    A.start(link,slot,true)
end


function A.sync()
    if not A.groupChannel() then return end
    local s=A.s
    if not s or s.localControls then emit(nil,"SYNC")
    elseif s.owner~=A.me() then emit(s.owner,"SYNC",s.id) end
end

local function estimate(n)
    local ep = A.guildEntry(n)
    if not ep then
        local e = A.s and A.s.estimates[n]
        if e and GetTime()-e.at <= 18 then ep = e.ep end
    end
    if not ep then return end
    -- EP owed for an item handed out a moment ago (Award.lua, the charge queue) is not there to bid with
    return math.max(0, ep - A.reserved(n))
end
A.estimate = estimate

local function sendBalance(n)
    local s = A.s
    local ep = estimate(n)
    emit(n, "BAL", s.id, ep or "?")
    if ep then return end
    if not s.queries[n] or GetTime()-s.queries[n] >= 6 then
        s.queries[n] = GetTime()
        emit(nil, "LOOK", s.id, n)
    end
end
function A.requestBalance()
    local s = A.s
    if not s or s.localControls then return end
    s.lastBal = GetTime()
    emit(s.owner, "FUNDS", s.id)
end

local function applyRow(name, mode, amount, order)
    local s = A.s
    local old = s.rows[name]
    if old and (old.mode ~= mode or amount < old.amount) then return end
    if mode=="E" then
        if not order or order<1 or order>A.limit or order%1~=0 then return end
        if old and (amount==old.amount or order<=old.order) then
            -- The owner of the lot answers a raise that came after the bids were closed with the
            -- row that stands (an owner on 3.2.3 also says «NO ... L»). The raise is given up:
            -- otherwise it would be asked again every three seconds and shown as «отправляется».
            if name==A.me() and amount==old.amount and s.choice=="E" and (s.desired or 0)>amount and not A.bidOpen(s) then
                s.desired,s.sendAt=amount,nil
                A.trace("Повышение опоздало: ставки закрыты, принято "..tostring(amount).." EP")
                A.note("Повышение опоздало: ставки уже закрыты. Принята ставка "..A.money(amount).." EP.")
                A.draw()
            end
            return
        end
    end
    local me=A.me()
    local led=mode=="E" and name~=me and s.rows[me] and s.rows[me].mode=="E" and A.leader()==me
    s.rows[name] = {mode=mode, amount=amount, order=order}
    if mode=="E" and amount>0 then s.epSeen=true; s.seen[amount]=true end
    if led and A.leader()~=me and A.outbid then A.outbid(name,amount) end
    if name == A.me() then
        s.choice = mode
        if mode == "E" then s.desired = math.max(s.desired, amount) end
        if mode == "R" and amount == 0 and not s.rolled and s.phase == "OPEN" and A.rollOpen(s) then
            s.rolled = GetTime()
            RandomRoll(1,100)
        end
    end
    A.draw()
end
A.applyRow = applyRow
local function publish(n, mode, amount)
    -- Arm the authoritative row before the client issues the native /roll.
    local order=mode=="E" and A.nextBidOrder(A.s) or nil
    emit(nil, "ROW", A.s.id, n, mode, amount, order)
    applyRow(n, mode, amount, order)
end
function A.systemRoll(msg)
    if not A.host() or A.s.phase ~= "OPEN" or not A.rollOpen(A.s) then return end
    local a = A.matchFormat(RANDOM_ROLL_RESULT, msg)
    if not a or tonumber(a[3]) ~= 1 or tonumber(a[4]) ~= 100 then return end
    local n, value = A.name(a[1]), tonumber(a[2])
    if not value or value < 1 or value > 100 then return end
    local r = A.s.rows[n]
    if r and r.mode == "R" and r.amount == 0 then
        publish(n, "R", value)
    elseif not r and A.groupUnit(n) then
        -- a plain /roll counts too, also from players without the addon; only the first one
        publish(n, "R", value)
    end
end

local function submit(n, mode, wanted)
    local s = A.s
    local r = s.rows[n]
    if s.phase ~= "OPEN" then return end
    if r and r.mode ~= mode then return end
    local left=A.rollLeft(s)
    if (mode=="R" and not A.rollOpen(s)) or (mode=="E" and not A.bidOpen(s)) then
        if r then
            -- a raise that came after the bids were closed is refused by name («L», late), with the
            -- sum that stands: the client stops asking for it
            local late=mode=="E" and tonumber(wanted)
            if late and late>r.amount then emit(n,"NO",s.id,late,r.amount,estimate(n) or "?","L") end
            return emit(n,"ROW",s.id,n,r.mode,r.amount,r.order)
        end
        return emit(n,"GATE",s.id,mode,math.ceil(left*10))
    end
    if mode == "R" then
        if not r then publish(n, "R", 0) else emit(n, "ROW", s.id, n, "R", r.amount) end
    elseif mode == "E" then
        local amount, ep = tonumber(wanted), estimate(n)
        if not amount or amount <= 0 or amount > A.limit or amount % 1 ~= 0 then return end
        -- a bid is a whole step, the whole balance (All in), or one step over a bid already made
        if amount % s.step ~= 0 and amount ~= ep and not s.seen[amount - s.step] then
            return emit(n, "NO", s.id, amount, r and r.amount or 0, ep or "?")
        end
        if r and amount <= r.amount then return emit(n, "ROW", s.id, n, "E", r.amount, r.order) end
        if not ep or amount > ep then
            emit(n, "NO", s.id, amount, r and r.amount or 0, ep or "?")
            return
        end
        publish(n, "E", amount)
    end
end

-- target: absolute EP amount for «All in»; without it the bid grows by one step.
function A.choose(mode,target)
    local s, me = A.s, A.me()
    if not s or s.phase ~= "OPEN" or (s.choice and s.choice ~= mode) then return end
    if (mode=="R" and not A.rollOpen(s)) or (mode=="E" and not A.bidOpen(s)) then return end
    if mode == "R" and s.choice == "R" then
        local r=s.rows[me]
        if r and r.amount==0 and s.rolled and GetTime()-s.rolled>=8 then
            s.rolled=GetTime()
            s.retryShown=nil
            RandomRoll(1,100)
            A.draw()
        end
        return
    end
    if mode == "E" then
        local nextBid = s.desired+s.step
        if target then
            target=tonumber(target)
            if not target or target%1~=0 or target<=s.desired then return end
            -- hosts before 2.4 take whole steps only
            if (s.proto or 0)<4 and target%s.step~=0 then return end
            nextBid=target
        end
        if not s.balance or nextBid > s.balance then return end
        s.desired = nextBid
    end
    s.choice = mode
    A.hint = nil
    if not s.localControls then A.trace(mode == "E" and ("Моя ставка: "..tostring(s.desired).." EP (баланс "..tostring(s.balance)..")") or "Мой выбор: ролл") end
    if s.localControls then
        s.localControls.choose(s,me,mode)
    elseif mode == "R" then
        s.sentAt = GetTime()
        emit(s.owner, "PICK", s.id, mode, 0)
    else
        -- Coalesce fast clicks. An absolute personal amount is safe to retransmit.
        s.sendAt = s.sendAt or (GetTime()+0.12)
    end
    A.draw()
    return true
end

function A.allIn(amount)
    local s=A.s
    amount=amount or A.allInAmount(s)
    if not amount or amount<=s.desired then return end
    return A.choose("E",amount)
end

local function snapshot(n)
    local s = A.s
    sendRules(n,s)
    emit(n, s.bag and "BAGOPEN" or "OPEN", s.id, s.link, s.phase)
    for who,r in pairs(s.rows) do emit(n, "ROW", s.id, who, r.mode, r.amount, r.order) end
end

local incomingRules={}
inbound = function(msg, sender)
    local v = {strsplit("\t", msg)}
    local op, id, s = v[1], v[2], A.s
    local master = A.master()
    if not A.groupUnit(sender) then return end
    if op == "ASK" then
        local rules=A.rules(v[3],v[4],v[6],v[7])
        if master == A.me() and A.canStart(sender) and rules then A.start(A.itemLink(id),nil,v[5]=="NOTICE",rules,sender) end
        return
    end
    if op=="RULES" then
        local rules=A.rules(v[3],v[4],v[6],v[7])
        local ticks=tonumber(v[5])
        if id and A.canHostBag(sender) and rules and ticks and ticks>=0 and ticks<=math.max(0,rules.seconds)*10 then
            rules.id,rules.untilTime=id,GetTime()+ticks/10
            rules.proto=tonumber((v[8] or ""):match("^P(%d+)$"))
            incomingRules[sender]=rules
        end
        return
    end
    if op == "SYNC" then
        if A.host() then
            -- one snapshot in three seconds for a player: a stream of requests must not fill the queue
            -- that carries the bids (a client that has missed something asks again with the next BEAT)
            local now=GetTime()
            if now-(s.synced[sender] or -10)>=3 then s.synced[sender]=now; snapshot(sender) end
        elseif id and A.canHostBag(A.me()) then emit(sender,"IDLE",id) end
        return
    end
    if op == "IDLE" then
        if s and not s.localControls and s.owner == sender and s.id == id then close("У ответственного нет активного лота.") end
        return
    end
    if (op=="OPEN" or op=="BAGOPEN") and A.authorizedOwner(sender,op=="BAGOPEN") and id and A.itemLink(v[3]) then
        if closed[sender.."\t"..id] then return end
        -- A late snapshot of a dismissed round must not replace a newer one.
        if s and (s.id~=id or s.owner~=sender) and dismissed(sender,id) then return end
        local rules=incomingRules[sender]
        if not rules or rules.id~=id then emit(sender,"SYNC"); return end
        if s and not s.localControls and s.owner~=sender then
            -- Simultaneous announcements converge on the raid leader's lot.
            local _,rank=A.groupUnit(sender)
            if s.phase~="OPEN" or rank~=2 then return end
        end
        if not s or s.id ~= id or s.owner ~= sender then
            A.openRound(id,v[3],sender,nil,nil,op=="BAGOPEN",rules,math.max(0,rules.untilTime-GetTime()))
            A.s.phase = v[4] == "OPEN" and "OPEN" or "BUSY"
            if v[5]=="NOTICE" and A.s.phase=="OPEN" and not A.s.dismissed then screenNotice(v[3]) end
            A.requestBalance()
        else
            s.rollUntil=math.min(s.rollUntil,rules.untilTime)
        end
        A.s.beat = GetTime()
        return
    end
    if op=="BEAT" and (not s or s.localControls or s.id~=id or s.owner~=sender)
        and id and not closed[sender.."\t"..id] and A.canHostBag(sender) then
        emit(sender,"SYNC")
        return
    end
    if not s or s.localControls or id ~= s.id or not A.authorizedOwner(s.owner,s.bag) then return end
    if sender == s.owner then
        s.beat = GetTime()
        if op == "END" then return close(v[3] or "Лот закрыт.") end
        if op == "PHASE" or op == "BEAT" then
            if not A.host() then s.phase = v[3] == "OPEN" and "OPEN" or "BUSY" end
            if op=="BEAT" and tonumber(v[4]) then s.rollUntil=math.min(s.rollUntil,GetTime()+tonumber(v[4])/10) end
            return A.draw()
        elseif op=="GATE" then
            if s.choice==v[3] and not s.rows[A.me()] then
                s.choice,s.desired,s.sendAt,s.sentAt=nil,0,nil,nil
                s.rollUntil=GetTime()+math.max(0,math.min(s.seconds,(tonumber(v[4]) or 0)/10))
                A.draw()
            end
            return
        elseif op == "ROW" then
            local n, mode, val = v[3], v[4], tonumber(v[5])
            if n and (mode == "R" or mode == "E") and val then applyRow(n,mode,val,tonumber(v[6])) end
            return
        elseif op == "SAY" then
            if type(v[3]) == "string" and v[3] ~= "" then
                -- v[4]: the player a repeated request would be carried out for in spite of the warning
                s.force = v[4] and v[4] ~= "" and {who=v[4], untilT=GetTime()+8} or nil
                A.note(v[3])
            end
            return
        elseif op == "BAL" then
            s.balance = tonumber(v[3])
            return A.draw()
        elseif op == "NO" then
            local rejected, accepted = tonumber(v[3]), tonumber(v[4]) or 0
            if s.choice == "E" and rejected and s.desired >= rejected and (not s.rows[A.me()] or s.rows[A.me()].amount <= accepted) then
                if v[6] == "L" then
                    -- the raise came after the bids were closed: the balance has nothing to do with it
                    s.desired, s.sendAt = accepted, nil
                    if tonumber(v[5]) then s.balance = tonumber(v[5]) end
                    A.trace("Повышение до "..tostring(rejected).." EP опоздало: ставки закрыты, принято "..tostring(accepted))
                    A.note("Повышение опоздало: ставки уже закрыты. Принята ставка "..A.money(accepted).." EP.")
                else
                    s.desired, s.balance, s.sendAt = accepted, tonumber(v[5]), nil
                    A.trace("Ставка "..tostring(rejected).." EP отклонена, принято "..tostring(accepted)..", баланс по данным ответственного: "..tostring(v[5]))
                    A.note("Ставка отклонена. Проверьте доступный баланс EP.")
                end
                if accepted == 0 then s.choice = nil end
                A.draw()
            end
            return
        elseif op == "LOOK" and v[3] and A.groupUnit(v[3]) then
            local ep = A.guildEntry(v[3])
            if ep then emit(s.owner, "FOUND", id, v[3], ep) end
            return
        end
    end
    if not A.host() then return end
    if op=="NEXT" and sender~=A.me() and A.canHostBag(sender) then
        if s.phase=="OPEN" then A.endRound("Предыдущий розыгрыш завершён новым объявлением.")
        else s.replaceRequested=true end
    elseif op == "PROPOSE" and not s.bag and A.canStart(sender) and sender~=A.me() then
        local c = {id=id, who=v[3], mode=v[4], amount=tonumber(v[5]), paid=v[6]=="1"}
        -- a 2.9.0 client sends no seventh field and could not answer a warning: it is not warned
        if A.validChoice(c) then A.commit(c, sender, v[7]~="0") end
    elseif op == "PICK" then submit(sender,v[3],v[4])
    elseif op == "FUNDS" then sendBalance(sender)
    elseif op == "FOUND" then
        local n, ep = v[3], tonumber(v[4])
        if not n or not ep or ep < 0 or ep > A.limit or ep%1 ~= 0 or not s.queries[n] then return end
        local from, dest = A.groupUnit(sender), A.groupUnit(n)
        local guild = from and GetGuildInfo(from)
        if dest and guild and guild == GetGuildInfo(dest) then
            s.queries[n] = nil
            s.estimates[n] = {ep=ep,at=GetTime()}
            sendBalance(n)
        end
    end
end

function A.message(prefix,msg,channel,sender)
    if prefix ~= A.prefix then return end
    if msg:sub(1,1)=="J" and (channel=="GUILD" or channel=="WHISPER") then return A.journalMessage(msg,channel,A.name(sender)) end
    if msg:sub(1,1)=="W" then return A.wishMessage(msg,channel,A.name(sender)) end
    -- the EP journal (Points.lua, the edition with its own EP module)
    if msg:sub(1,1)=="X" then
        if A.pointsMessage and (channel=="GUILD" or channel=="WHISPER") then A.pointsMessage(msg,channel,A.name(sender)) end
        return
    end
    if channel ~= "WHISPER" and channel ~= A.groupChannel() then return end
    sender = A.name(sender)
    if sender ~= A.me() then inbound(msg,sender) end
end
function A.sessionTick()
    advanceNext()
    local s = A.s
    if not s then return end
    local left=math.ceil(A.rollLeft(s))
    local expired=s.displayLeft and s.displayLeft>0 and left==0
    if left==0 and s.localControls and s.localControls.openBids then
        s.localControls.openBids(s)
        s.localControls.openBids=nil
    end
    if s.displayLeft~=left then s.displayLeft=left; A.draw() end
    if s.localControls then
        if s.localControls.tick then s.localControls.tick(s) end
        return
    end
    local now = GetTime()
    if A.host() then
        if s.replaceRequested and s.phase=="OPEN" then return A.endRound("Предыдущий розыгрыш завершён новым объявлением.") end
        if expired or now-s.beat > 8 then emit(nil,"BEAT",s.id,s.phase,math.ceil(A.rollLeft(s)*10)); s.beat=now end
    elseif now-s.beat > 20 and (not s.lastSync or now-s.lastSync > 12) then
        if now-s.beat>65 then return close("Ответственный за добычу не отвечает. Текущий лот можно запросить снова через /arim.") end
        s.lastSync = now
        A.sync()
    end
    if s.phase ~= "OPEN" then return end
    local myRow=s.rows[A.me()]
    if myRow and myRow.mode=="R" and myRow.amount==0 and s.rolled and now-s.rolled>=8 and not s.retryShown then
        s.retryShown=true
        A.draw()
    end
    if not s.lastBal or now-s.lastBal >= 12 then A.refreshGuild(); A.requestBalance() end
    local r = s.rows[A.me()]
    local unacked = s.choice and (not r or (s.choice == "E" and r.amount < s.desired))
    if unacked and ((s.sendAt and now >= s.sendAt) or (not s.sendAt and now-(s.sentAt or 0) > 3)) then
        s.sendAt, s.sentAt = nil, now
        emit(s.owner, "PICK", s.id, s.choice, s.desired)
    end
end
