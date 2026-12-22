local addon, A = ...
local f=CreateFrame("Frame")
local events={"ADDON_LOADED","PLAYER_LOGIN","PLAYER_ENTERING_WORLD","RAID_ROSTER_UPDATE","PARTY_MEMBERS_CHANGED","PARTY_LEADER_CHANGED","PARTY_LOOT_METHOD_CHANGED",
    "LOOT_OPENED","LOOT_CLOSED","LOOT_SLOT_CLEARED","LOOT_SLOT_CHANGED","CHAT_MSG_RAID_WARNING","CHAT_MSG_ADDON",
    "CHAT_MSG_SYSTEM","CHAT_MSG_LOOT","GUILD_ROSTER_UPDATE","UI_ERROR_MESSAGE","UI_INFO_MESSAGE","UNIT_SPELLCAST_SENT","PLAYER_LOGOUT"}
for _,e in ipairs(events) do f:RegisterEvent(e) end
local lastMaster
local function roster()
    A.refreshGroup()
    if A.wantsChanged then A.wantsChanged() end
    local master=A.master()
    if A.s and not A.s.localControls and not A.authorizedOwner(A.s.owner,A.s.bag) then
        A.close("Состав группы или ответственный изменились. Если выдача уже началась, проверьте /arim last.")
    end
    if master~=lastMaster then lastMaster=master; A.sync() end
    -- the chosen player has left: his row is gone from the list, and the choice goes with it
    if A.s and A.selected and not A.s.localControls and not A.groupUnit(A.selected) then A.selected,A.confirm=nil,nil end
    if A.s then A.draw() end
    if A.lootOpen then A.updatePicker() end
end
local function warning(msg,sender)
    if msg:sub(1,#A.publicPrefix)==A.publicPrefix then return end
    sender=A.name(sender)
    if sender~=A.me() or not A.canHostBag(sender) then return end
    local link=A.itemLink(msg)
    local _,count=msg:gsub("|Hitem:","")
    if link and count==1 then A.startLinked(link) end
end
f:SetScript("OnEvent",function(_,event,...)
    if event=="ADDON_LOADED" then
        if (...)~=addon then A.hookRaidRoll(); return end
        ArimLootDB=ArimLootDB or {}
        A.logLoaded()
        local d=ArimLootDB.display
        if type(d)=="table" and not d.v then
            -- 2.0.0 wrote every default into the file; let the new default signal through
            if d.style and d.soundKit==1 then d.soundKit=nil end
            d.v=2
        end
        if type(d)=="table" and d.v==2 then
            -- a full 2.0 dump still holds the old All in default
            if d.scale and d.opacity and d.rows and d.folded~=nil then
                if d.allin=="confirm" then d.allin=nil end
            end
            d.v=3
        end
        if type(d)=="table" and d.v==3 then
            -- 2.5: the old 100% was a 60% background; dumps from 2.0 kept 97
            if d.opacity==97 or d.opacity==100 then d.opacity=nil end
            d.v=4
        end
        if type(d)=="table" and d.v==4 then
            -- 3.2: the background is 85% out of the box. A saved number that is exactly the old
            -- default of the skin (60 classic, 80 strict) was not a choice: let the new one through
            local was=({blizzard=60,strict=80})[A.themeByKey and A.opt().style or d.style or "blizzard"]
            if was and d.opacity==was then d.opacity=nil end
            d.v=5
        end
        for _,k in ipairs({"announce","announceWinner","chatRolls","winnerOnly"}) do ArimLootDB[k]=nil end
        A.hookTooltips()
        A.epoch=0
        A.restore()
        A.hookRaidRoll()
        if RegisterAddonMessagePrefix then RegisterAddonMessagePrefix(A.prefix) end
    elseif event=="PLAYER_LOGIN" then
        A.chargesLoaded(); A.dismissedLoaded(); A.hookRaidRoll(); A.logLogin()
        -- 3.0 added files (the EP module or the bridge to EPGP): after an update followed by
        -- /reload the game has not seen them yet
        if not A.pointsLoaded and not A.epgpCharge then A.stale=true end
        A.staleNotice()
        if A.pointsPin then A.pointsPin() end
    elseif event=="PLAYER_LOGOUT" then A.chargesSaved(); A.logSaved()
    elseif event=="PLAYER_ENTERING_WORLD" then
        A.refreshGroup()
        A.refreshGuild()
        A.syncAt=GetTime()+2
        if not A.warned and ArimLootDB.last and ArimLootDB.last.pending then
            A.print("Последняя операция: /arim last.")
        end
        -- the first run: the settings open on the greeting, where the player says how he uses the addon
        if not A.warned and not A.role() and A.helpPage then A.welcomeAt=GetTime()+6 end
        A.warned=true
    elseif event=="RAID_ROSTER_UPDATE" or event=="PARTY_MEMBERS_CHANGED" or event=="PARTY_LEADER_CHANGED" or event=="PARTY_LOOT_METHOD_CHANGED" then roster()
    elseif event=="LOOT_OPENED" then
        if not A.lootOpen then A.epoch=(A.epoch or 0)+1 end
        A.lootOpen=true
        A.traceLoot()
        A.lootReopened()
        A.wishLootOpened()
        A.updatePicker()
        A.lootLayoutDirty=true
        local w=A.waitingItem
        if w and A.master()==A.me() and A.canStart(w.author) and GetTime()-w.since<60 then
            for i=1,GetNumLootItems() do
                if A.itemKey(A.rollableLoot(i))==A.itemKey(w.link) then
                    A.waitingItem=nil
                    A.start(w.link,i,w.announce,w.rules,w.author)
                    break
                end
            end
        end
    elseif event=="LOOT_CLOSED" then A.lootClosed()
    elseif event=="LOOT_SLOT_CHANGED" then A.updatePicker(); A.lootLayoutDirty=true
    elseif event=="LOOT_SLOT_CLEARED" then A.lootSlotCleared(...); A.updatePicker(); A.lootLayoutDirty=true
    elseif event=="CHAT_MSG_ADDON" then A.message(...)
    elseif event=="CHAT_MSG_SYSTEM" then A.raidRollSeen(...); A.systemRoll(...); A.traceGame("система", (...))
    elseif event=="UI_INFO_MESSAGE" then A.traceGame("жёлтый текст", (...))
    elseif event=="UNIT_SPELLCAST_SENT" then A.castSent(...)
    elseif event=="CHAT_MSG_LOOT" then A.lootMessage(...); A.wishLoot(...)
    elseif event=="CHAT_MSG_RAID_WARNING" then warning(...)
    elseif event=="GUILD_ROSTER_UPDATE" then
        A.guildUpdated(...)
        if A.guildListChanged then A.guildListChanged() end
    elseif event=="UI_ERROR_MESSAGE" then A.lootError(...) end
end)
local t=0
f:SetScript("OnUpdate",function(_,elapsed)
    A.frame=(A.frame or 0)+1
    A.flush(elapsed)
    if A.lootLayoutDirty then A.lootLayoutDirty=nil; A.updatePicker() end
    t=t+elapsed
    if t<0.15 then return end
    t=0
    if A.syncAt and GetTime()>=A.syncAt then
        A.syncAt=nil
        if A.master()==lastMaster then A.sync() else roster() end
    end
    if A.welcomeAt and GetTime()>=A.welcomeAt then
        -- not in the middle of a fight or a lot
        if not (InCombatLockdown and InCombatLockdown()) and not A.s and not A.lootOpen then
            A.welcomeAt=nil
            if not A.role() then A.showSettings(A.helpPage) end
        end
    end
    A.sessionTick()
    A.awardTick()
    A.journalTick()
    if A.pointsTick then A.pointsTick() end
end)
SLASH_ARIMLOOT1="/arim"
SLASH_ARIMLOOT2="/rim"
SLASH_ARIMLOOT3="/арим"
SLASH_ARIMLOOT4="/Арим"
SlashCmdList.ARIMLOOT=function(cmd)
    cmd=(cmd or ""):match("^%s*(.-)%s*$")
    local word=cmd:lower()
    if word=="config" or word=="settings" or word=="options" or cmd=="настройки" then return A.showSettings() end
    if word=="test" or word=="demo" or cmd=="тест" then return A.demo() end
    if word=="cancel" then
        if A.host() and A.s.dismissed and A.s.phase=="OPEN" then return A.endRound("Розыгрыш отменён.") end
        return A.print("Так можно отменить только свой скрытый лот до начала выдачи.")
    end
    if word=="log" or word=="journal" or cmd=="журнал" then return A.showSettings(A.journalPage) end
    if word=="help" or A.lower(cmd)=="справка" or A.lower(cmd)=="помощь" then return A.showSettings(A.helpPage) end
    if word=="ep" or A.lower(cmd)=="еп" then
        if A.pointsShow then return A.pointsShow() end
        if A.edition~="epgp" then A.stale=true; return A.staleNotice() end   -- the module's files are not loaded yet
        return A.print("В этой сборке EP ведёт аддон EPGP: окна EP здесь нет.")
    end
    local wishWord,rest=cmd:match("^(%S+)%s*(.-)$")
    if wishWord and (wishWord:lower()=="wish" or wishWord=="хочу" or A.lower(wishWord)=="список") then
        if rest=="" then return A.showSettings(A.wishPage) end
        -- 2.8: the list is kept by Arim Armory, items are added there
        A.print(A.wishSource() and "Вещи добавляются в Arim Armory: звездочка у вещи в окне выбора предмета." or "Список желаний ведется в аддоне Arim Armory: установите его, вещи добавляются звездочкой в окне выбора предмета.")
        return A.showSettings(A.wishPage)
    end
    if word=="report" or word=="bug" or cmd=="отчёт" or cmd=="отчет" or cmd=="ошибка" then return A.showReport() end
    if word=="debug" or word=="debug clear" then
        if word=="debug clear" then A.logClear(); return A.print("Журнал шагов и ошибок очищен.") end
        local t=ArimLootDB.trace or {}
        if #t==0 then return A.print("Журнал шагов пуст: он заполняется во время лотов и выдачи.") end
        A.print("Последние шаги (всё вместе с ошибками: /arim report):")
        for i=math.max(1,#t-24),#t do DEFAULT_CHAT_FRAME:AddMessage("  "..t[i]) end
        return
    end
    if word=="last" then
        local p=ArimLootDB.last
        if not p then return A.print("Записей о выдаче пока нет.") end
        return A.print(date("%d.%m %H:%M",p.at).."  "..p.who.."  "..p.link.."  "..A.money(p.price).." EP. "..p.status)
    end
    local link=A.itemLink(cmd)
    if link then return A.startLinked(link,true) end
    if A.s and not A.s.dismissed then A.reopen(); if not A.s.localControls then A.sync() end; return end
    if A.s and A.s.dismissed and cmd=="" then return A.toggleSettings() end
    if A.lootOpen and A.canStart(A.me()) then A.updatePicker(); return end
    A.sync()
    -- nothing is being rolled for: the command opens the settings (2.9.1; before it only printed a hint)
    if cmd=="" then return A.toggleSettings() end
    A.print("Не понял команду. Настройки: /arim, разыграть вещь из сумки: /arim со ссылкой на неё, тестовый лот: /arim test, журнал выдач: /arim log, отчёт об ошибке: /arim report.")
end

-- the Arim minimap button (ArimMinimap.lua, shared with Arim Armory and Arim Slack Counter)
if ArimMinimap and ArimMinimap.register then
    ArimMinimap.register({key = "loot", name = "Arim Loot", order = 2, icon = "Interface\\Icons\\INV_Misc_Coin_02",
        hint = "Щелчок - идущий лот или настройки, правый щелчок - список желаний.",
        click = function()
            if A.s and not A.s.dismissed then A.reopen() elseif A.toggleSettings then A.toggleSettings() end
        end,
        rightClick = function() if A.showSettings then A.showSettings(A.wishPage) end end,
        shown = function() return not (ArimLootDB and ArimLootDB.minimap == false) end,
        angle = function() return ArimLootDB and tonumber(ArimLootDB.minimapAngle) end,
        setAngle = function(v) if ArimLootDB then ArimLootDB.minimapAngle = math.floor(v + .5) % 360 end end})
end
