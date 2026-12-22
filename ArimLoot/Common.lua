local addon, A = ...
A.addon = addon
A.prefix = "ARIMLOOT4"
A.limit = 2000000000
A.version = GetAddOnMetadata and GetAddOnMetadata(addon, "Version") or "2.0.0"
-- Two editions are built from one source (tools/build.py): "own" carries the EP module
-- (Points.lua, PointsUI.lua), "epgp" carries the bridge to the EPGP addon (Epgp.lua) instead.
A.edition = GetAddOnMetadata and GetAddOnMetadata(addon, "X-Edition") or "own"

-- Log.lua is the first file of the .toc since 2.9.1, and the game finds new files only when it
-- starts. After an update over an older version followed by /reload that file is missing: the
-- addon then works without the log and says at login that the game has to be restarted.
if not A.trace then
    A.stale = true
    local nothing = function() end
    A.trace, A.logLoaded, A.logLogin, A.logClear, A.watchErrors, A.logSaved = nothing, nothing, nothing, nothing, nothing, nothing
    A.plainLink = function(link) return type(link) == "string" and (link:match("%[(.-)%]") or link) or tostring(link) end
    A.reportText = function() return "" end
    A.showReport = function() A.staleNotice() end
end
-- How the player uses the addon, chosen on the first run (Settings.lua, the page «Справка»):
-- "member" bids and rolls, "leader" opens lots and hands out. nil: not chosen yet.
function A.role()
    local r = type(ArimLootDB) == "table" and ArimLootDB.role
    return (r == "member" or r == "leader") and r or nil
end
function A.staleNotice()
    if not A.stale then return end
    A.print("|cffff5a46Обновление установлено не до конца.|r Закройте игру полностью и запустите заново: /reload новые файлы аддона не подхватывает. До перезапуска журнал для починки не ведётся.")
end

-- Personal options live in ArimLootDB.display. Everything is validated on read,
-- so a damaged or outdated SavedVariables file can never break the window.
local function whole(value,low,high,default)
    value=tonumber(value)
    if value and value>=low and value<=high and value%1==0 then return value end
    return default
end
local oldThemes={"blizzard","strict","ledger","strict","icecrown"}
-- Signals: game sound kits, files from the game archives, and whatever other addons
-- register in LibSharedMedia (DBM, BigWigs, SharedMedia packs and so on).
A.sounds={
    {key="RaidWarning", label="Оповещение рейда", kit="RaidWarning"},
    {key="ReadyCheck", label="Проверка готовности", kit="ReadyCheck"},
    {key="TellMessage", label="Шёпот", kit="TellMessage"},
    {key="AuctionWindowOpen", label="Аукцион", kit="AuctionWindowOpen"},
    {key="AlarmClock", label="Будильник", kit="AlarmClockWarning3"},
    {key="MapPing", label="Метка на карте", kit="MapPing"},
    {key="BellAlliance", label="Колокол Альянса", file="Sound\\Doodad\\BellTollAlliance.wav"},
    {key="BellHorde", label="Колокол Орды", file="Sound\\Doodad\\BellTollHorde.wav"},
    {key="BellNightElf", label="Колокол ночных эльфов", file="Sound\\Doodad\\BellTollNightElf.wav"},
    {key="FlagTaken", label="Флаг захвачен", file="Sound\\Spells\\PVPFlagTaken.wav"},
    {key="LevelUp", label="Новый уровень", file="Sound\\Interface\\LevelUp.wav"},
    {key="ShaysBell", label="Колокольчик Шая", file="Sound\\Spells\\ShaysBell.wav"},
    {key="PeonDone", label="Пеон: работа сделана", file="Sound\\Creature\\Peon\\PeonBuildingComplete1.wav"},
    {key="Illidan", label="Иллидан: вы не готовы", file="Sound\\Creature\\Illidan\\BLACK_Illidan_04.wav"},
}
local oldKits={"TellMessage","ReadyCheck","RaidWarning","AuctionWindowOpen"}
local function sharedMedia()
    return LibStub and LibStub("LibSharedMedia-3.0",true)
end
-- built once and rebuilt only when another addon registers more sounds
local soundList,soundCount
function A.soundOptions()
    local lsm=sharedMedia()
    local names=lsm and lsm:List("sound") or nil
    local count=names and #names or 0
    if soundList and soundCount==count then return soundList end
    local list={}
    for _,e in ipairs(A.sounds) do list[#list+1]=e end
    for _,name in ipairs(names or {}) do
        if name~="None" then list[#list+1]={key="lsm:"..name,label=name,lsm=name} end
    end
    soundList,soundCount=list,count
    return list
end
function A.playSound(key)
    for _,e in ipairs(A.sounds) do
        if e.key==key then
            if e.kit then return PlaySound(e.kit) end
            return PlaySoundFile(e.file)
        end
    end
    local name=key and key:match("^lsm:(.+)$")
    local lsm=name and sharedMedia()
    local file=lsm and lsm:Fetch("sound",name,true)
    if file then return PlaySoundFile(file) end
    PlaySound("RaidWarning")
end
function A.opt()
    local p=ArimLootDB and ArimLootDB.display
    if type(p)~="table" then p={} end
    local style=p.style
    if not (style and A.themeByKey and A.themeByKey[style]) then
        style=oldThemes[tonumber(p.theme) or 0] or "blizzard"   -- releases before 2.0 stored an index
    end
    if not A.themeByKey[style] then style="blizzard" end      -- skins removed in 2.5
    -- both bid extras always ask for a second click; «Перебить» is on out of the box (2.9.1), All in is off
    local allin=(p.allin=="confirm" or p.allin=="instant") and "confirm" or "off"
    -- 100% is a solid background; out of the box it is 85% in every skin (3.2)
    local opacity=whole(p.opacity,30,100,A.themeByKey[style].opacity or 85)
    return {style=style,scale=whole(p.scale,70,140,100),opacity=opacity,rows=whole(p.rows,2,8,5),
        sound=p.sound~=false,soundKey=type(p.soundKey)=="string" and p.soundKey or oldKits[tonumber(p.soundKit) or 0] or "RaidWarning",
        folded=p.folded==true,allin=allin,beat=p.beat~=false,logo="nav",classColors=true,outbid=p.outbid~=false,
        epMark=type(p.epMark)=="string" and p.epMark or "gold"}
end
function A.setOpt(key,value)
    -- a new table is born with the current version of the saved settings: the steps in
    -- Events.lua that drop defaults of old releases must not touch what is chosen from now on
    if type(ArimLootDB.display)~="table" then ArimLootDB.display={v=5} end
    -- only explicit choices are stored, so later changes of defaults reach everyone else
    ArimLootDB.display[key]=value
    if A.applyAppearance then A.applyAppearance() end
end

-- Lot order while the timer runs and after it:
--   RE  roll first, then EP bids        ER  EP bids first, then roll
--   BR  both open, the timer closes roll    BE  both open, the timer closes EP bids
-- seconds=-1 means no timer: both stay open. Clients older than 2.1 only know RE.
A.modes={RE=true,ER=true,BR=true,BE=true}
-- epLock: the first accepted EP bid closes rolling for everyone and keeps bids open for good.
function A.rules(step,seconds,mode,epLock)
    step,seconds=tonumber(step),tonumber(seconds)
    if step and step>=1 and step<=A.limit and step%1==0 and
        seconds and seconds>=-1 and seconds<=3600 and seconds%1==0 then
        return {step=step,seconds=seconds,mode=A.modes[mode] and mode or "RE",epLock=(epLock==true or epLock=="L") or nil}
    end
end

-- Each rule falls back on its own, so switching the timer off works on a fresh install too.
-- Out of the box (2.9.1): EP bids first, then roll; 15 seconds; the first EP bid closes rolling.
-- A.rules keeps "RE" for a mode it does not know: that is what a lot from an old client means.
A.defaults={step=2500,seconds=15,mode="ER",epLock=true}
function A.settings()
    local d=A.defaults
    local seconds=ArimLootDB.timerOff and -1 or (ArimLootDB.rollSeconds or d.seconds)
    local mode=ArimLootDB.lotMode or d.mode
    local lock=ArimLootDB.epLock~=false
    return A.rules(ArimLootDB.step or d.step,seconds,mode,lock) or A.rules(d.step,seconds,mode,lock)
        or {step=d.step,seconds=d.seconds,mode=d.mode,epLock=true}
end

-- State of one way to take part: "open", "later" (opens when the timer ends) or "closed".
function A.epLocked(s) return s.epLock and s.epSeen and true or false end
function A.gate(s,kind)
    if A.epLocked(s) then return kind=="E" and "open" or "closed" end
    if s.seconds<0 then return "open" end
    local running=A.rollLeft(s)>0
    local mode=s.mode or "RE"
    local timed=mode=="RE" and "R" or mode=="ER" and "E" or mode:sub(2,2)   -- the side the timer closes
    if kind==timed then return running and "open" or "closed" end
    if mode:sub(1,1)=="B" then return "open" end
    return running and "later" or "open"
end
function A.rollOpen(s) return A.gate(s,"R")=="open" end
function A.bidOpen(s) return A.gate(s,"E")=="open" end

-- Seconds left on the lot timer (the name predates the other lot orders).

function A.rollLeft(s)
    return math.max(0,s.rollUntil-GetTime())
end

function A.print(s)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd36bArim Loot|r  " .. s)
end

-- Keep names from other realms distinct. WoW sometimes appends the local realm.
function A.name(n)
    if not n then return end
    local short, realm = n:match("^([^%-]+)%-(.+)$")
    if realm and realm:gsub("%s", "") == (GetRealmName() or ""):gsub("%s", "") then return short end
    return n
end

function A.me() return A.name(UnitName("player")) end

local function partyName(unit)
    local name,realm=UnitName(unit)
    if name and realm and realm~="" then return A.name(name.."-"..realm) end
    return A.name(name)
end

function A.groupChannel()
    if GetNumRaidMembers()>0 then return "RAID" end
    if GetNumPartyMembers()>0 then return "PARTY" end
end
-- Where the outcome of a lot is told: the guild's chat, unless the looter chose the raid's or is
-- in no guild. The call to bid is not asked about: it always goes to the raid.
function A.lootChannel()
    if ArimLootDB.lootChat~="RAID" and IsInGuild() then return "GUILD" end
    return A.groupChannel()
end

local members,raidCount,partyCount={},-1,-1
function A.refreshGroup()
    members,raidCount,partyCount={},GetNumRaidMembers(),GetNumPartyMembers()
    if raidCount>0 then
        for i=1,raidCount do
            local who,rank=GetRaidRosterInfo(i)
            if who then members[A.name(who)]={unit="raid"..i,rank=rank} end
        end
    elseif partyCount>0 then
        members[A.me()]={unit="player",rank=IsPartyLeader() and 2 or 0}
        local leader=GetPartyLeaderIndex()
        for i=1,partyCount do
            local unit="party"..i
            local who=partyName(unit)
            if who then members[who]={unit=unit,rank=i==leader and 2 or 0} end
        end
    end
end
function A.groupUnit(n)
    if not n then return end
    if GetNumRaidMembers()~=raidCount or GetNumPartyMembers()~=partyCount then A.refreshGroup() end
    local r=members[n]
    if r then return r.unit,r.rank end
end

function A.master()
    local method, party, raid = GetLootMethod()
    if method ~= "master" or not A.groupChannel() then return end
    if party == 0 then return A.me() end
    if raid and raid > 0 then return A.name((GetRaidRosterInfo(raid))) end
    if party and party > 0 then return partyName("party"..party) end
end

function A.canStart(n)
    local master=A.master()
    local unit,rank=A.groupUnit(n)
    return master and unit and (rank==2 or n==master)
end

function A.canHostBag(n)
    local unit, rank = A.groupUnit(n)
    return unit and (rank == 2 or n == A.master())
end

function A.rollableLoot(slot)
    if not A.lootOpen or not slot or not LootSlotIsItem(slot) then return end
    local _,_,_,quality,locked=GetLootSlotInfo(slot)
    if locked==true or locked==1 or not quality or quality<GetLootThreshold() then return end
    return GetLootSlotLink(slot)
end

function A.authorizedOwner(n, bag)
    if bag then return A.canHostBag(n) end
    return n == A.master() and A.canStart(n)
end

function A.money(n)
    if not n then return "?" end
    return tostring(n):reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "")
end

function A.manager()
    if A.s and (A.s.localControls or A.s.bag) then return A.s.owner == A.me() end
    return A.s and A.canStart(A.me())
end

-- Capture the boundaries of the EP digits. Everything else, including GP,
-- labels and spacing, is retained byte for byte when writing the note.
local formats = {
    "^%s*()(%d+)()%s*$",
    "^%s*()(%d+)()%s*[,/]%s*%-?%d+%s*$",
}
local function digits(note, left, value, right)
    if not left then return end
    local n = tonumber(value)
    if n and n <= A.limit then return n, note:sub(1, left-1), note:sub(right) end
end
-- What a note looks like, without its words: for the trace and the report, which are copied to
-- whoever maintains the addon. An officer note may hold anything besides the EP.
function A.noteShape(note)
    if type(note) ~= "string" then return "заметки нет" end
    local ep, before, after = A.parseNote(note)
    if not ep then return "вид заметки: без EP, "..#note.." байт" end
    if before == "" and after:match("^,%-?%d+$") then return "вид заметки: EP,GP" end
    return "вид заметки: "..(before ~= "" and ("текст "..#before.." б. + ") or "").."EP"..(after ~= "" and (" + текст "..#after.." б.") or "")
end
function A.parseNote(note)
    if type(note) ~= "string" then return end
    -- an empty note is «0 EP, 0 GP», as EPGP reads it; the first write makes it "EP,0"
    if note:match("^%s*$") then return 0, "", ",0" end
    for i = 1, #formats do
        local l, v, r = note:match(formats[i])
        if l then return digits(note, l, v, r) end
    end
    local l, v, r = note:match("^%s*{%s*()(%d+)()%s*,%s*%-?%d+%s*}%s*$")
    if l then return digits(note, l, v, r) end
    -- A labelled field may coexist with a GP field or other guild text.
    -- Reject duplicate EP fields, decimal amounts, and ambiguous spaced digits.
    local tag = "%f[%a][Ee][Pp]%f[%A]%s*[:=]?%s*"
    local first, last = note:find(tag)
    if not first or note:find(tag, last+1) then return end
    l, v, r = note:match("()(%d+)()", last+1)
    if l ~= last+1 then return end
    local tail = note:sub(r)
    if tail:match("^[.,]%d") or tail:match("^%s+%d") or tail:match("^%a") then return end
    return digits(note, l, v, r)
end

local guildIndices = {}
local function rowAt(n,i)
    local who, _, _, _, _, _, _, note = GetGuildRosterInfo(i)
    if A.name(who)~=n then return end
    guildIndices[n]=i
    return i, note
end
local function guildRow(n)
    local known=guildIndices[n]
    -- (true): the whole guild, not only the rows the guild window shows, or a player who has gone
    -- offline would be «not in the guild» for whoever keeps «show offline» unticked
    if known and known<=GetNumGuildMembers(true) then
        local i,note=rowAt(n,known)
        if i then return i,note end
    end
    for i = 1, GetNumGuildMembers(true) do
        local found,note=rowAt(n,i)
        if found then return found,note end
    end
end
-- Is this character in my guild, as far as the client's roster says? nil while no roster is
-- loaded. For lists and for trust in whispers, not for writing notes: a «no» is remembered for
-- a few seconds, so a raid full of guests does not walk the whole roster on every redraw.
local outside = {}
function A.inGuild(n)
    if not n or not IsInGuild() or GetNumGuildMembers(true) == 0 then return nil end
    local t = GetTime()
    if outside[n] and t - outside[n] < 15 and t >= outside[n] then return false end
    if guildRow(n) then outside[n] = nil; return true end
    outside[n] = t
    return false
end
-- Returns EP, the roster row to write to, the text around the EP digits, the note and - for an
-- alt - the name of the main. An alt is marked the way EPGP marks one: its officer note is the
-- name of the main (exactly, one step only), and the main's own note holds the EP. Everything an
-- alt bids or pays is the main's: the row and the note returned are the main's.
function A.guildEntry(n)
    if not n or not IsInGuild() or not CanViewOfficerNote() then return end
    local i,note=guildRow(n)
    if not i then return end
    local ep,before,after=A.parseNote(note)
    if not ep and type(note)=="string" then
        local main=note:match("^[ \t]*(.-)[ \t]*$")
        if main~="" and main~=n then
            local mi,mnote=guildRow(main)
            if mi then
                local mep,mbefore,mafter=A.parseNote(mnote)
                if mep then return mep,mi,mbefore,mafter,mnote,main end
            end
        end
    end
    return ep,i,before,after,note
end
-- The character whose EP are meant: the main of an alt, otherwise the name itself.
function A.mainOf(n)
    local _,_,_,_,_,main=A.guildEntry(n)
    return main or n
end

function A.refreshGuild()
    if IsInGuild() and (not A.lastRefresh or GetTime()-A.lastRefresh >= 3) then
        A.lastRefresh = GetTime()
        GuildRoster()
    end
end

function A.itemLink(msg)
    if type(msg) ~= "string" then return end
    return msg:match("(|c%x%x%x%x%x%x%x%x|Hitem:[^|]+|h%[[^|]+%]|h|r)")
        or msg:match("(|Hitem:[^|]+|h%[[^|]+%]|h)")
end

-- Loot chat can carry a different viewer level or unique ID than the corpse.
function A.itemKey(link)
    local data = link and link:match("|Hitem:([^|]+)|h")
    if not data then return end
    local fields = {}
    for v in (data..":"):gmatch("([^:]*):") do fields[#fields+1] = v end
    local key = {}
    for i = 1, 7 do key[i] = tostring(tonumber(fields[i]) or 0) end
    return table.concat(key, ":")
end

function A.inBags(link)
    local wanted = A.itemKey(link)
    if not wanted then return end
    local variant
    for bag=0,NUM_BAG_SLOTS or 4 do
        for slot=1,GetContainerNumSlots(bag) do
            local candidate = GetContainerItemLink(bag,slot)
            if candidate == link then return candidate end
            if candidate and A.itemKey(candidate) == wanted then variant = candidate end
        end
    end
    return variant
end

-- Compile Blizzard's localized printf templates, including reordered %2$s.
local matchers = {}
function A.matchFormat(fmt, message)
    if not fmt then return end
    local m = matchers[fmt]
    if not m then
        local p, order, i = {"^"}, {}, 1
        while i <= #fmt do
            local rest = fmt:sub(i)
            local pos, kind = rest:match("^%%(%d+)%$([sd])")
            local len = pos and (#pos+3)
            if not kind then kind = rest:match("^%%([sd])"); len = 2 end
            if kind then
                order[#order+1] = tonumber(pos) or (#order+1)
                p[#p+1] = kind == "d" and "(%d+)" or "(.-)"
                i = i + len
            else
                local char = rest:sub(1,1)
                if rest:sub(1,2) == "%%" then i = i+1 end
                p[#p+1] = char:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])","%%%1")
                i = i+1
            end
        end
        m = {pattern=table.concat(p).."$", order=order}
        matchers[fmt] = m
    end
    local values = {message:match(m.pattern)}
    if #values == 0 then return end
    local args = {}
    for i, v in ipairs(values) do args[m.order[i]] = v end
    return args
end

function A.rows(mode)
    local list = {}
    for name, row in pairs(A.s and A.s.rows or {}) do
        if row.mode == mode and (A.s.localControls or A.groupUnit(name)) then
            list[#list+1] = {name=name, amount=row.amount, mode=mode, order=row.order}
        end
    end
    table.sort(list, function(a,b)
        if a.amount ~= b.amount then return a.amount > b.amount end
        if mode == "E" then return a.order < b.order end
        return a.name < b.name
    end)
    return list
end

function A.nextBidOrder(s)
    s.bidSerial=s.bidSerial+1
    return s.bidSerial
end

function A.note(s)
    A.hint = s
    -- the window is hidden with the cross: what the game answered to a give must not be lost with it
    if s and A.s and A.s.dismissed and A.host() then A.print(s) end
    if A.draw then A.draw() end
end

function A.leader()
    local first=A.rows("E")[1]
    return first and first.name, first and first.amount or 0
end

-- The whole balance. Hosts before 2.4 take whole steps only, so there it is rounded down.
function A.allInAmount(s)
    s=s or A.s
    if not s or not s.balance or s.balance<=0 then return end
    if (s.proto or 0)>=4 then return s.balance end
    if s.balance<s.step then return end
    return math.floor(s.balance/s.step)*s.step
end

-- One step over the current leader, unless that leader is you.
function A.beatTarget(s)
    s=s or A.s
    if not s then return end
    local leader,amount=A.leader()
    if not leader or leader==A.me() or amount<=0 then return end
    local target=amount+s.step
    if (s.proto or 0)<4 and target%s.step~=0 then return end
    if target<=s.desired or not s.balance or target>s.balance then return end
    return target
end

function A.classOf(name)
    local s=A.s
    if s and s.localControls and s.localControls.classes then
        local c=s.localControls.classes[name]
        if c then return c end
    end
    local unit=A.groupUnit(name)
    if unit then local _,token=UnitClass(unit); return token end
end
