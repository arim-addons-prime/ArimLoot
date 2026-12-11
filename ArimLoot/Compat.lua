local _, A = ...
-- RaidRoll opens its tracker whenever somebody rolls after an item was posted.
-- During an ArimLoot lot that window is noise, so its event handler is wrapped
-- at run time: RaidRoll's own files stay untouched and ordinary rolls outside
-- ArimLoot lots reach it exactly as before.
local wrapped, windowGuard
local quietUntil, rollSeen = 0, 0
local lastPost      -- the latest item somebody posted to group chat by hand

local function enabled() return ArimLootDB and ArimLootDB.muteRaidRoll ~= false end
local function lotRunning()
    local s = A.s
    return (s and not s.localControls) or GetTime() < quietUntil
end
-- Late rolls right after a lot closes still belong to that lot.
function A.raidRollGrace(seconds) quietUntil = math.max(quietUntil, GetTime() + seconds) end

local chatEvents = {CHAT_MSG_RAID_WARNING=true, CHAT_MSG_RAID=true, CHAT_MSG_RAID_LEADER=true,
    CHAT_MSG_PARTY=true, CHAT_MSG_PARTY_LEADER=true}
local function swallow(event, message)
    if not enabled() or type(message) ~= "string" then return false end
    if chatEvents[event] then
        -- the "[ArimLoot] [item]" line would start a RaidRoll roll of its own
        return message:sub(1, #A.publicPrefix) == A.publicPrefix
    end
    if event == "CHAT_MSG_SYSTEM" then
        return lotRunning() and A.matchFormat(RANDOM_ROLL_RESULT, message) ~= nil
    end
    return false
end

function A.hookRaidRoll()
    if not wrapped and type(RaidRoll_Event) == "function" then
        local original = RaidRoll_Event
        local function guarded(self, event, ...)
            local message = ...
            if swallow(event, message) then return end
            if chatEvents[event] and enabled() then
                -- A leader may post the item by hand and let ArimLoot pick it up:
                -- remember whether the tracker was already open before RaidRoll reacts.
                local link = A.itemLink(message)
                if link then
                    lastPost = {at=GetTime(), key=A.itemKey(link), open=RR_RollFrame and RR_RollFrame:IsShown() and true or false}
                end
            end
            return original(self, event, ...)
        end
        RaidRoll_Event = guarded
        -- builds that attach the handler by reference instead of by name
        local owner = MyAddOn_MainFrame
        if owner and owner.GetScript and owner:GetScript("OnEvent") == original then owner:SetScript("OnEvent", guarded) end
        wrapped = true
    end
    -- Fallback for forks with a private handler: close the tracker if a roll opened it mid-lot.
    if not windowGuard and RR_RollFrame and RR_RollFrame.HookScript then
        windowGuard = true
        RR_RollFrame:HookScript("OnShow", function(self)
            if wrapped or not enabled() or not lotRunning() then return end
            if GetTime() - rollSeen < 0.15 then self:Hide() else self.arimPending = GetTime() end
        end)
    end
end

-- Called for every roll line ArimLoot itself sees.
function A.raidRollSeen(message)
    if wrapped or not windowGuard or not enabled() or not lotRunning() then return end
    if not A.matchFormat(RANDOM_ROLL_RESULT, message) then return end
    rollSeen = GetTime()
    local frame = RR_RollFrame
    if frame and frame.arimPending and rollSeen - frame.arimPending < 0.15 then
        frame.arimPending = nil
        frame:Hide()
    end
end

-- A lot just opened for an item that was posted by hand a moment ago:
-- the tracker RaidRoll raised for that post is put away again.
function A.raidRollLotOpened(link)
    local post = lastPost
    lastPost = nil
    if not post or not enabled() or GetTime() - post.at > 6 or post.open then return end
    if post.key ~= A.itemKey(link) then return end
    if RR_RollFrame and RR_RollFrame:IsShown() then RR_RollFrame:Hide() end
end

function A.raidRollState()
    if wrapped then return "hooked" end
    if windowGuard then return "window" end
    return "missing"
end
