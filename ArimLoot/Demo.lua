local _, A = ...
-- A lot that exists only on this client: nothing is sent to the raid, no EP is touched.
-- It drives the real window through the same hooks a live lot uses.
local rivals = {{"Varnok","WARRIOR"},{"Эльсинор","PRIEST"},{"Nightfang","ROGUE"},{"Громовар","SHAMAN"},{"Morthal","DEATHKNIGHT"},{"Аэлита","DRUID"}}

function A.demo(preview, wish)
    if A.s and not A.s.localControls then
        if not preview then A.print("Сейчас идёт настоящий лот. Тестовый можно запустить после него.") end
        return
    end
    local me = A.me()
    local _, link = GetItemInfo(49623)
    link = link or "|cffa335ee|Hitem:49623:0:0:0:0:0:0:0:80|h[Темная Скорбь]|h|r"
    local rules = A.settings()
    local step = rules.step
    local classes = {}
    for _, r in ipairs(rivals) do classes[r[1]] = r[2] end
    local controls = {title="Тест", preview=preview and true or nil, classes=classes}
    if wish then
        -- as if the item were on your wishlist and on two rivals' lists too
        controls.wish = true
        controls.wanted = {[me]=true, ["Аэлита"]=true, ["Varnok"]=true}
    end

    local function bot(s, name, mode, amount)
        local row = s.rows[name]
        if row and (row.mode ~= mode or amount <= row.amount) then return end
        A.applyRow(name, mode, amount, mode == "E" and A.nextBidOrder(s) or nil)
    end
    controls.choose = function(s, who, mode)
        if mode == "R" then A.applyRow(who, "R", math.random(1, 100))
        else A.applyRow(who, "E", s.desired, A.nextBidOrder(s)) end
    end
    controls.award = function(who, price)
        A.print("Тест: "..who.." получил бы предмет "..(price > 0 and ("за "..A.money(price).." EP") or "без списания EP")..".")
        A.endRound("Тестовый лот закрыт.")
    end
    -- rivals act a little after each side of the lot opens, whatever the lot order is
    local plans = {
        R = {{1.5, "Nightfang", 93}, {3.0, "Громовар", 61}, {4.6, "Аэлита", 34}},
        E = {{1.2, "Varnok", step * 2}, {2.8, "Эльсинор", step * 3}},
    }
    local openedAt = {}
    controls.tick = function(s)
        if preview or s.phase ~= "OPEN" then return end
        local now = GetTime()
        for kind, plan in pairs(plans) do
            if A.gate(s, kind) == "open" then
                openedAt[kind] = openedAt[kind] or now
                while plan[1] and now - openedAt[kind] >= plan[1][1] do
                    local e = table.remove(plan, 1)
                    bot(s, e[2], kind, e[3])
                end
            end
        end
        -- a rival answers your lead a few times so the outbid alert can be heard
        controls.duel = controls.duel or 3
        if controls.duel > 0 and A.bidOpen(s) and not plans.E[1] then
            local leader, amount = A.leader()
            if leader == me then
                controls.answerAt = controls.answerAt or (now + 2.5)
                if now >= controls.answerAt then
                    controls.answerAt, controls.duel = nil, controls.duel - 1
                    bot(s, "Varnok", "E", amount + step)
                end
            else
                controls.answerAt = nil
            end
        end
    end

    A.openRound("test", link, me, nil, controls, nil, rules, preview and 0 or nil)
    local s = A.s
    s.balance = math.max(34900, step * 14 - 100)
    if preview then
        -- a settled picture for judging a skin
        bot(s, "Varnok", "E", step * 8); bot(s, "Эльсинор", "E", step * 7); bot(s, "Morthal", "E", step * 5)
        bot(s, "Nightfang", "R", 93); bot(s, "Громовар", "R", 61); bot(s, "Аэлита", "R", 34)
    end
    A.draw()
    if not preview then A.print(wish and "Тестовый лот с вещью из списка желаний открыт. В рейд ничего не отправляется."
        or "Тестовый лот открыт. В рейд ничего не отправляется.") end
end
