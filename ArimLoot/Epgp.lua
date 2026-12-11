local _, A = ...
-- Bridge to the EPGP addon. This file is part of the «EPGP» edition only (see the .toc): the
-- edition with its own EP module does not talk to EPGP at all.
--
-- With EPGP loaded a charge goes through it, so EPGP's own log shows the item and the price.
-- Only when EPGP reads the player's note exactly as we do: the same EP, the same main for an alt.
-- Otherwise (EPGP is still reading the guild, its numbers differ, the price is beyond the
-- +-99999 EPGP accepts in one change) the note is written directly, as without EPGP.
function A.epgpReady()
    local e = EPGP
    return type(e) == "table" and e.IncEPBy ~= nil and e.CanIncEPBy ~= nil and e.GetEPGP ~= nil
end
-- job: who, price, link. ep/main/note: what A.guildEntry has just read for that player.
-- Returns true when the change was handed to EPGP.
function A.epgpCharge(job, ep, main, note)
    if ArimLootDB.useEPGP == false or not A.epgpReady() then return false end
    if not (type(note) == "string" and note:match("^%d+,%d+$")) then return false end
    local e = EPGP
    local okCan, can = pcall(e.CanIncEPBy, e, job.link, -job.price)
    local okGet, theirs, _, theirMain = pcall(e.GetEPGP, e, job.who)
    if not (okCan and can and okGet and theirs == ep and theirMain == main) then
        A.trace("  EPGP пропущен: " .. ((not okCan or not can) and "сейчас не принимает это изменение" or "читает баланс иначе")
            .. " (у EPGP " .. tostring(theirs) .. ", в заметке " .. tostring(ep) .. ")")
        return false
    end
    return (pcall(e.IncEPBy, e, job.who, job.link, -job.price)) and true or false
end
