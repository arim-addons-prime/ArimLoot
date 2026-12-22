local _, A = ...
local ui = A.ui
local WHITE = A.white
local show, place = ui.show, ui.place
local maxRows = 8
local opt, theme, m            -- options, skin, skin metrics
local collapsed = false
local inner, col               -- content width, list column width

---------------------------------------------------------------- window position
local function anchor(f,x,top)
    f:ClearAllPoints()
    local scale=f:GetScale()
    f:SetPoint("TOP", UIParent, "CENTER", x/scale, top/scale)
end
local function dragged(f)
    f:StopMovingOrSizing()
    local scale=f:GetScale()
    local x = f:GetCenter()*scale - UIParent:GetWidth()/2
    local top = f:GetTop()*scale - UIParent:GetHeight()/2
    ArimLootDB[f:GetName()] = {x,top,anchor="TOP"}
    anchor(f,x,top)
end
local function drag(handle,f)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart",function()
        if f:GetName()=="ArimLootWindow" and ArimLootDB.locked then return end
        f.dragging=true
        f:StartMoving()
    end)
    handle:SetScript("OnDragStop",function()
        if f.dragging then f.dragging=nil; dragged(f) end
    end)
end
local function restore(f)
    local p=ArimLootDB[f:GetName()]
    if type(p)=="table" and tonumber(p[1]) and tonumber(p[2]) then
        -- Earlier releases saved the centre. Keep the compact window near that point.
        anchor(f,p[1],p[2]+(p.anchor=="TOP" and 0 or f:GetHeight()/2))
        return true
    end
end
A.dragHandle, A.restoreFrame, A.anchorFrame = drag, restore, anchor

-- Let the client choose the equipped slot(s), including both rings and trinkets.
-- Only touch shopping tooltips while our row still owns GameTooltip.
local tipOwner
local function hideComparison()
    if GameTooltip.shoppingTooltips then
        for _,tip in ipairs(GameTooltip.shoppingTooltips) do tip:Hide() end
    else
        if ShoppingTooltip1 then ShoppingTooltip1:Hide() end
        if ShoppingTooltip2 then ShoppingTooltip2:Hide() end
    end
end
-- The flag is for the 3.3.5 function; a client with a newer one takes a frame there and fails on a
-- number. What fails is tried without it, and what fails again is not called any more.
local compareFlag,compareOff=1,nil
local function showComparison()
    if compareOff then return end
    local ok,err=pcall(GameTooltip_ShowCompareItem,GameTooltip,compareFlag)
    if not ok and compareFlag then
        compareFlag=nil
        ok,err=pcall(GameTooltip_ShowCompareItem,GameTooltip)
    end
    if ok then return end
    compareOff=true
    hideComparison()
    A.trace("Сравнение с надетым в этом клиенте не работает: "..tostring(err))
end
local function syncComparison()
    if not tipOwner or GameTooltip:GetOwner()~=tipOwner or not GameTooltip:IsShown() then return end
    local _,link=GameTooltip:GetItem()
    if link and GameTooltip_ShowCompareItem and (IsShiftKeyDown()
        or (IsModifiedClick and IsModifiedClick("COMPAREITEMS"))
        or (GetCVarBool and GetCVarBool("alwaysCompareItems"))) then
        showComparison()
    else
        hideComparison()
    end
end
local function leaveTip(self)
    if self~=tipOwner then return end
    tipOwner=nil
    if GameTooltip:GetOwner()~=self then return end
    hideComparison()
    GameTooltip:Hide()
end
function ui.bindItemTip(button,render)
    button:SetScript("OnEnter",function(self)
        if tipOwner then leaveTip(tipOwner) end
        render(self)
        if GameTooltip:GetOwner()==self then tipOwner=self; syncComparison() end
    end)
    button:SetScript("OnLeave",leaveTip)
    button:HookScript("OnHide",leaveTip)
end
-- A scroll can replace the item under a stationary pointer without a new OnEnter.
function ui.refreshItemTip(button)
    if tipOwner==button and GameTooltip:GetOwner()==button and GameTooltip:IsShown() then
        button:GetScript("OnEnter")(button)
    end
end
local compareEvents=CreateFrame("Frame")
compareEvents:RegisterEvent("MODIFIER_STATE_CHANGED")
compareEvents:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
compareEvents:SetScript("OnEvent",syncComparison)
GameTooltip:HookScript("OnTooltipSetItem",syncComparison)
GameTooltip:HookScript("OnHide",function(self)
    if tipOwner and self:GetOwner()==tipOwner then hideComparison() end
    tipOwner=nil
end)

local function itemTip(self,link)
    if not link then return end
    GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(link)
end
local function linkColor(link)
    local hex=link and link:match("|c%x%x(%x%x%x%x%x%x)")
    if not hex then return 1,1,1 end
    return A.rgb(hex:lower())
end

---------------------------------------------------------------- frame and header
local f=ui.panel("ArimLootWindow",UIParent,true)
f:SetWidth(326); f:SetHeight(140)
anchor(f,0,70); drag(f,f)

local item=CreateFrame("Button",nil,f)
drag(item,f)
local icon=item:CreateTexture(nil,"ARTWORK")
local iconRim=item:CreateTexture(nil,"OVERLAY")
iconRim:SetTexture(A.media.."iconborder")
local title=ui.text(item,"title")
title:SetJustifyV("MIDDLE")
ui.bindItemTip(item,function(self)
    if not A.s or A.s.dismissed then return end
    itemTip(self,A.s.link)
    GameTooltip:AddLine("Ответственный: "..A.s.owner,.78,.84,.87)
    if A.s.bag then GameTooltip:AddLine("Предмет из сумки. Владелец передаёт его вручную.",.82,.86,.89,true) end
    GameTooltip:Show()
end)
item:SetScript("OnClick",function()
    if not A.s then return end
    if HandleModifiedItemClick then HandleModifiedItemClick(A.s.link) end
end)
-- star on the icon corner for an item from the wishlist
-- (own frame above the button: textures of one layer have no fixed order, the rim covered it)
local badgeFrame=CreateFrame("Frame",nil,item)
badgeFrame:SetWidth(20); badgeFrame:SetHeight(20)
badgeFrame:SetFrameLevel(item:GetFrameLevel()+4)
local badgeBack=badgeFrame:CreateTexture(nil,"ARTWORK")
ui.setIcon(badgeBack,"star"); badgeBack:SetAllPoints(badgeFrame); badgeBack:SetVertexColor(0,0,0,.9)
local badge=badgeFrame:CreateTexture(nil,"OVERLAY")
ui.setIcon(badge,"star"); badge:SetWidth(15); badge:SetHeight(15)
badge:SetPoint("CENTER",badgeFrame,"CENTER",0,0)
badgeFrame:Hide()

local closeBtn=ui.iconButton(f,"close",16,function(self)
    if GameTooltip:GetOwner()==self then GameTooltip:Hide() end
    A.dismissSession()
end)
ui.tip(closeBtn,"Закрыть этот лот","Больше не показывать этот розыгрыш, даже после перезахода. Ставка и ролл сохранятся. Чтобы временно свернуть окно, нажмите стрелку.")
local foldBtn=ui.iconButton(f,"fold",16,function() collapsed=not collapsed; A.draw() end)
ui.tip(foldBtn,"Свернуть или развернуть","В свёрнутом виде остаётся плашка предмета.")
local gearBtn=ui.iconButton(f,"gear",16,function() A.toggleSettings() end)
ui.tip(gearBtn,"Настройки Arim Loot")
local headerButtons={closeBtn,foldBtn,gearBtn}

local body=CreateFrame("Frame","ArimLootBody",f)
body:SetAllPoints(f)

---------------------------------------------------------------- wishlist highlight
-- Light around the window: one soft ring texture cut in nine, stretched along the edges.
local glow=CreateFrame("Frame",nil,f)
glow:SetAllPoints(f)
local G,C=14,20                       -- light outside the edge, corner piece on screen (set by the size option)
local function piece(u0,u1,v0,v1)
    local t=glow:CreateTexture(nil,"ARTWORK")
    t:SetTexture(A.media.."wish_glow"); t:SetTexCoord(u0,u1,v0,v1); t:SetBlendMode("ADD")
    return t
end
local a,b=28/64,36/64
local tl,tr,bl,br=piece(0,a,0,a),piece(b,1,0,a),piece(0,a,b,1),piece(b,1,b,1)
for _,t in ipairs({tl,tr,bl,br}) do t:SetWidth(C); t:SetHeight(C) end
tl:SetPoint("TOPLEFT",f,"TOPLEFT",-G,G); tr:SetPoint("TOPRIGHT",f,"TOPRIGHT",G,G)
bl:SetPoint("BOTTOMLEFT",f,"BOTTOMLEFT",-G,-G); br:SetPoint("BOTTOMRIGHT",f,"BOTTOMRIGHT",G,-G)
local top,bottom,left,right=piece(a,b,0,a),piece(a,b,b,1),piece(0,a,a,b),piece(b,1,a,b)
top:SetPoint("TOPLEFT",tl,"TOPRIGHT",0,0); top:SetPoint("BOTTOMRIGHT",tr,"BOTTOMLEFT",0,0)
bottom:SetPoint("TOPLEFT",bl,"TOPRIGHT",0,0); bottom:SetPoint("BOTTOMRIGHT",br,"BOTTOMLEFT",0,0)
left:SetPoint("TOPLEFT",tl,"BOTTOMLEFT",0,0); left:SetPoint("BOTTOMRIGHT",bl,"TOPRIGHT",0,0)
right:SetPoint("TOPLEFT",tr,"BOTTOMLEFT",0,0); right:SetPoint("BOTTOMRIGHT",br,"TOPRIGHT",0,0)
local glowParts={tl,top,tr,right,br,bottom,bl,left}      -- clockwise, for the running light
local function glowSize(size)
    if glow.size==size then return end
    glow.size=size
    local c=size*28/20
    for _,t in ipairs({tl,tr,bl,br}) do t:SetWidth(c); t:SetHeight(c) end
    tl:ClearAllPoints(); tl:SetPoint("TOPLEFT",f,"TOPLEFT",-size,size)
    tr:ClearAllPoints(); tr:SetPoint("TOPRIGHT",f,"TOPRIGHT",size,size)
    bl:ClearAllPoints(); bl:SetPoint("BOTTOMLEFT",f,"BOTTOMLEFT",-size,-size)
    br:ClearAllPoints(); br:SetPoint("BOTTOMRIGHT",f,"BOTTOMRIGHT",size,-size)
end
for _,t in ipairs(glowParts) do t.noAudit=true end      -- light is meant to spill past the edge
glow:Hide()
local sin=math.sin
glow:SetScript("OnUpdate",function(self)
    local anim,b,now=self.anim,self.bright or 1,GetTime()
    if anim=="run" then
        for i=1,8 do glowParts[i]:SetAlpha((.22+.78*(.5+.5*sin(now*5-i*.785)))*b) end
        return
    end
    local a=1
    if anim=="pulse" then a=.42+.58*(.5+.5*sin(now*4.5))
    elseif anim=="breath" then a=.25+.75*(.5+.5*sin(now*1.7))
    elseif anim=="flicker" then a=.35+.65*(.5+.5*sin(now*12)) end
    a=a*b
    for i=1,8 do glowParts[i]:SetAlpha(a) end
end)
-- strip under the header: «from your wishlist» and who else wants the item
local banner=CreateFrame("Frame",nil,body)
banner:SetHeight(20)
banner.plate=ui.solid(banner,"BACKGROUND"); banner.plate:SetAllPoints(banner)
banner.edge=ui.solid(banner,"BORDER"); banner.edge:SetWidth(2)
banner.edge:SetPoint("TOPLEFT",banner,"TOPLEFT",0,0); banner.edge:SetPoint("BOTTOMLEFT",banner,"BOTTOMLEFT",0,0)
banner.star=ui.icon(banner,"star",12)
banner.star:SetPoint("LEFT",banner,"LEFT",7,0)
banner.text=ui.line(banner,"text",180)
banner.text:SetPoint("LEFT",banner,"LEFT",24,0)
banner.more=ui.line(banner,"small",110)
banner.more:SetJustifyH("RIGHT")
banner.more:SetPoint("RIGHT",banner,"RIGHT",-6,0)
banner:EnableMouse(true)
banner:SetScript("OnEnter",function(self)
    local s=A.s
    if not s then return end
    GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
    GameTooltip:SetText("Вещь из вашего списка желаний")
    local who=A.wantedBy(s.itemId)
    if who[1] then GameTooltip:AddLine("Хотят в рейде: "..table.concat(who,", "),.82,.86,.89,true) end
    GameTooltip:AddLine("Звук, цвет и свечение: шестерёнка во вкладке «Список желаний».",.6,.6,.6,true)
    GameTooltip:Show()
end)
banner:SetScript("OnLeave",function() GameTooltip:Hide() end)
banner:Hide()

---------------------------------------------------------------- phase bar
local phase=CreateFrame("Frame",nil,body)
phase.bg=ui.solid(phase,"BACKGROUND"); phase.bg:SetAllPoints(phase)
phase.fill=phase:CreateTexture(nil,"BORDER")
phase.fill:SetPoint("TOPLEFT",phase,"TOPLEFT",1,-1); phase.fill:SetPoint("BOTTOMLEFT",phase,"BOTTOMLEFT",1,1)
phase.spark=phase:CreateTexture(nil,"ARTWORK")
phase.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
phase.spark:SetBlendMode("ADD"); phase.spark:SetWidth(18)
phase.text=ui.line(phase,"small",200)
phase.text:SetJustifyH("CENTER")
phase.text:SetPoint("CENTER",phase,"CENTER",0,0)
local function phaseFill()
    local s=A.s
    if not s or not inner then return end
    local w=inner-2
    local left=A.rollLeft(s)
    local running=s.phase=="OPEN" and s.seconds>0 and left>0 and not A.epLocked(s)
    local frac=running and math.min(1,left/s.seconds) or 1
    phase.fill:SetWidth(math.max(1,w*frac))
    show(phase.spark,running)
    if running then
        phase.spark:ClearAllPoints()
        phase.spark:SetPoint("CENTER",phase.fill,"RIGHT",0,0)
    end
end

---------------------------------------------------------------- figures and own status
local balLabel=ui.line(body,"small",100)
local balValue=ui.line(body,"big",100)
local topLabel=ui.line(body,"small",100)
local topValue=ui.line(body,"big",100)
local statRule=ui.solid(body,"ARTWORK")
local mineIcon=ui.icon(body,"dot",12)
local mine=ui.line(body,"text",200)

---------------------------------------------------------------- actions
-- «All in» and «Перебить» arm on the first click and fix the amount right then;
-- the second click places exactly that amount, whatever happened meanwhile.
local armed
local function disarm() armed=nil end
local function isArmed(kind) return armed and armed.kind==kind and GetTime()<armed.untilT end
local bid=ui.button(body,"",function() disarm(); A.choose("E") end,true)
local beat=ui.button(body,"Перебить",function()
    local s=A.s
    if not s then return end
    if isArmed("beat") then local amount=armed.amount; disarm(); A.choose("E",amount); return end
    local target=A.beatTarget(s)
    if not target then return end
    armed={kind="beat",amount=target,untilT=GetTime()+5}
    A.draw()
end)
local allin=ui.button(body,"All in",function()
    local s=A.s
    if not s then return end
    if isArmed("allin") then local amount=armed.amount; disarm(); A.allIn(amount); return end
    local amount=A.allInAmount(s)
    if not amount or amount<=s.desired then return end
    if opt.allin=="confirm" then
        armed={kind="allin",amount=amount,untilT=GetTime()+4}
        A.draw()
        return
    end
    disarm()
    A.allIn(amount)
end)
local roll=ui.button(body,"",function() disarm(); A.choose("R") end)
local measure=ui.text(body,"btn"); measure:Hide()
local function natural(text,glyph)
    measure:SetText(text)
    return measure:GetStringWidth()+18+(glyph and 15 or 0)
end
local listRule=ui.divider(body)

---------------------------------------------------------------- lists
local columns={}
local function column(mode,caption,emptyText)
    local c={offset=0,count=0,rows={},caption=caption,mode=mode}
    columns[mode]=c
    local header=CreateFrame("Frame",nil,body)
    c.header=header
    header:SetHeight(14); header:EnableMouse(true)
    c.title=ui.line(header,"small",100)
    c.title:SetPoint("LEFT",header,"LEFT",0,0)
    c.counter=ui.line(header,"small",70)
    c.counter:SetJustifyH("RIGHT")
    c.counter:SetPoint("RIGHT",header,"RIGHT",0,0)
    c.track=ui.solid(body,"ARTWORK"); c.track:SetWidth(2)
    c.thumb=ui.solid(body,"OVERLAY"); c.thumb:SetWidth(2)
    c.empty=ui.line(body,"small",100)
    c.empty:SetText(emptyText)
    local function scroll(_,delta)
        local nextOffset=math.max(0,math.min(c.count-opt.rows,c.offset-delta))
        if nextOffset~=c.offset then
            c.offset=nextOffset; GameTooltip:Hide(); A.draw()
        end
    end
    header:EnableMouseWheel(true); header:SetScript("OnMouseWheel",scroll)
    header:SetScript("OnEnter",function(self)
        if c.count<=opt.rows then return end
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        GameTooltip:SetText("Прокрутка колёсиком мыши"); GameTooltip:Show()
    end)
    header:SetScript("OnLeave",function() GameTooltip:Hide() end)
    for i=1,maxRows do
        local b=CreateFrame("Button",nil,body)
        b.plate=ui.solid(b,"BACKGROUND"); b.plate:SetAllPoints(b)
        b.bar=b:CreateTexture(nil,"BORDER")
        b.bar:SetPoint("TOPLEFT",b,"TOPLEFT",0,0); b.bar:SetPoint("BOTTOMLEFT",b,"BOTTOMLEFT",0,0)
        b.pick=ui.solid(b,"ARTWORK"); b.pick:SetAllPoints(b)
        b.rule=ui.solid(b,"ARTWORK")
        b.rule:SetPoint("BOTTOMLEFT",b,"BOTTOMLEFT",0,0); b.rule:SetPoint("BOTTOMRIGHT",b,"BOTTOMRIGHT",0,0); b.rule:SetHeight(1)
        b.own=ui.solid(b,"ARTWORK")
        b.own:SetPoint("TOPLEFT",b,"TOPLEFT",0,0); b.own:SetPoint("BOTTOMLEFT",b,"BOTTOMLEFT",0,0); b.own:SetWidth(2)
        b.glyph=ui.icon(b,"crown",12)
        b.glyph:SetPoint("LEFT",b,"LEFT",4,0)
        b.over=ui.solid(b,"HIGHLIGHT"); b.over:SetAllPoints(b)
        b.val=ui.text(b,"num")
        b.val:SetJustifyH("RIGHT")
        b.val:SetPoint("RIGHT",b,"RIGHT",-5,0)
        b.who=ui.line(b,"small",80)
        b.who:SetPoint("LEFT",b,"LEFT",19,0)
        b.star=ui.icon(b,"star",10)
        b.star:SetPoint("RIGHT",b.val,"LEFT",-4,0)
        b:EnableMouseWheel(true); b:SetScript("OnMouseWheel",scroll)
        b:SetScript("OnEnter",function(self)
            if not self.row then return end
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            GameTooltip:SetText(self.row.name.."   "..(self.val:GetText() or ""))
            if mode=="E" and self.leader then
                GameTooltip:AddLine("Лидер EP. При равенстве эта ставка была принята первой.",.97,.80,.38,true)
            end
            if self.wants then GameTooltip:AddLine("Эта вещь у игрока в списке желаний.",A.rgb(A.wishOpt().hex)) end
            if A.manager() then
                GameTooltip:AddLine("Щёлкните, чтобы выдать предмет этому игроку.",.82,.86,.89)
            end
            if c.count>opt.rows then GameTooltip:AddLine("Прокрутка колёсиком мыши.",.82,.86,.89) end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave",function() GameTooltip:Hide() end)
        b:SetScript("OnClick",function(self)
            if not self.row or not A.s or A.s.phase~="OPEN" or not A.manager() then return end
            PlaySound("igMainMenuOptionCheckBoxOn")
            A.confirm=nil; A.hint=nil; A.selected=self.row.name; A.draw()
        end)
        c.rows[i]=b
    end
end
column("E","СТАВКИ EP","ставок пока нет")
column("R","РОЛЛЫ","роллов пока нет")

local function nameColor(name,me)
    if opt.classColors then
        local token=A.classOf(name)
        local c=token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
        if c then
            if theme.light then
                -- class colours are tuned for dark panels; on paper keep the hue, drop the glare
                local k=.62-.34*math.max(c.r,c.g,c.b)*((c.r+c.g+c.b)/3)
                return c.r*k,c.g*k,c.b*k
            end
            return c.r,c.g,c.b
        end
    end
    if name==me then return A.rgb(theme.c.gold) end
    return A.rgb(theme.c.ink)
end

local function drawColumn(c,rows,me,x,y,wanted)
    local t=theme
    c.count=#rows
    c.offset=math.max(0,math.min(c.offset,#rows-opt.rows))
    place(c.header,f,x,y); c.header:SetWidth(col)
    c.title:SetText(c.caption); c.title:SetTextColor(A.rgb(t.c.accent))
    local count=#rows>0 and tostring(#rows) or ""
    if #rows>opt.rows then count=(c.offset+1).."-"..(c.offset+opt.rows).." из "..#rows end
    c.counter:SetText(count); c.counter:SetTextColor(A.rgb(t.c.dim))
    show(c.empty,#rows==0)
    if #rows==0 then
        place(c.empty,f,x+2,y+17); c.empty:SetWidth(col-2); c.empty:SetTextColor(A.rgb(t.c.dim))
    end
    -- thin position mark when the list is longer than the window shows
    local over=#rows>opt.rows
    show(c.track,over); show(c.thumb,over)
    if over then
        local hgt=opt.rows*m.row-1
        c.track:ClearAllPoints(); c.track:SetPoint("TOPLEFT",f,"TOPLEFT",x+col-2,-(y+16)); c.track:SetHeight(hgt)
        local part=math.max(8,hgt*opt.rows/#rows)
        c.thumb:ClearAllPoints()
        c.thumb:SetPoint("TOPLEFT",f,"TOPLEFT",x+col-2,-(y+16+(hgt-part)*c.offset/(#rows-opt.rows))); c.thumb:SetHeight(part)
        ui.tint(c.track,t.light and "3a2a1a" or "000000",.35); ui.tint(c.thumb,t.c.accent,.95)
    end
    local best=rows[1] and rows[1].amount or 0
    local limit=c.mode=="E" and math.max(best,1) or 100
    for i,b in ipairs(c.rows) do
        local row=i<=opt.rows and rows[i+c.offset]
        b.row=row; show(b,row)
        if row then
            place(b,f,x,y+16+(i-1)*m.row)
            b:SetWidth(col); b:SetHeight(m.row-1)
            local first=c.offset+i==1
            b.leader=row.amount>0 and ((c.mode=="E" and first) or (c.mode=="R" and row.amount==best))
            local picked=row.name==A.selected
            local own=row.name==me
            ui.tint(b.plate,t.c.row,t.a.row)
            ui.tint(b.over,t.light and "3a2a1a" or "ffffff",.10)
            show(b.rule,t.light); ui.tint(b.rule,t.c.line,.30)
            show(b.pick,picked); ui.tint(b.pick,t.c.accent,t.a.sel)
            show(b.own,own); ui.tint(b.own,t.c.gold,1)
            show(b.bar,row.amount>0)
            if row.amount>0 then
                b.bar:SetTexture(t.bar)
                b.bar:SetWidth(math.max(2,col*math.min(1,row.amount/limit)))
                ui.tint(b.bar,c.mode=="E" and t.c.ep or t.c.roll,t.a.bar*(b.leader and 1 or .55))
            end
            show(b.glyph,picked or b.leader)
            if picked then ui.setIcon(b.glyph,"check"); ui.tint(b.glyph,t.c.accent,1)
            elseif b.leader then ui.setIcon(b.glyph,"crown"); ui.tint(b.glyph,t.c.gold,1) end
            b.who:SetText(row.name)
            b.who:SetTextColor(nameColor(row.name,me))
            b.val:SetText(row.amount==0 and (A.rollOpen(A.s) and "..." or "-") or A.money(row.amount))
            b.val:SetTextColor(A.rgb(t.c.ink))
            b.wants=wanted[row.name]
            show(b.star,b.wants); if b.wants then ui.tint(b.star,A.wishOpt().hex,1) end
            b.who:SetWidth(math.max(20,col-19-10-b.val:GetStringWidth()-(b.wants and 14 or 0)))
        end
    end
    return math.max(1,math.min(opt.rows,#rows))
end

---------------------------------------------------------------- footer
local hint=ui.text(body,"text")
local free=ui.button(body,"Отдать",function() A.askAward(false) end)
local paid=ui.button(body,"Отдать за EP",function() A.askAward(true) end,true)
ui.tip(free,"Подтвердить победителя без списания EP")
ui.tip(paid,"Подтвердить победителя и списать его ставку")
local cancel=ui.button(body,"Отменить лот",function()
    if A.s and A.s.phase=="OPEN" and A.canCloseLot() then
        A.confirm={cancel=true,id=A.s.id}; A.draw()
    end
end)
ui.tip(cancel,"Отменить розыгрыш","Запрашивает подтверждение и закрывает лот для всего рейда.")
local yes=ui.button(body,"Да, отменить",function()
    if A.confirm and A.confirm.cancel then
        if A.s and A.s.phase=="OPEN" and A.canCloseLot() then A.endRound("Розыгрыш отменён.") end
    end
end,true)
local back=ui.button(body,"Назад",function() A.confirm=nil; A.draw() end)
local footButtons={free,paid,cancel,yes,back}

local function footer(s,manager,y,ep,rolls)
    local t=theme
    local c,r=A.confirm,s.rows[A.selected]
    local active=s.phase=="OPEN"
    local valid=r and A.validChoice({id=s.id,who=A.selected,mode=r.mode,amount=r.amount})
    local message,tone=A.hint,t.c.ink
    if c then
        message,tone="Отменить розыгрыш для всего рейда?",t.c.warn
    elseif not message then
        if not active then message=s.bag and "Подводятся итоги розыгрыша." or "Идёт выдача предмета."
        -- whom the buttons below will give the item to comes before everything else: the leader's
        -- own unknown balance (it is in the header) must not stand in place of «not the leader»
        elseif manager and r then
            if valid then
                local first=A.rows(r.mode)[1]
                local leads=first and first.amount==r.amount and (r.mode=="R" or first.name==A.selected)
                local function result(x) return r.mode=="E" and (A.money(x).." EP") or tostring(x) end
                message=leads and ("Победитель: "..A.selected) or ("Получит не лидер: "..A.selected.." ("..result(r.amount)..")"
                    ..(first and (". Лидер: "..first.name.." ("..result(first.amount)..")") or ""))
                tone=leads and t.c.good or t.c.gold
                -- said before the click: the game will not hand loot to a player who is offline or far away
                local level,why
                if not s.bag and not s.localControls then level,why=A.reach(A.selected) end
                if level=="no" then message,tone=why..": выдать ему предмет сейчас нельзя.",t.c.warn
                elseif level=="far" and A.host() then message,tone=why..": игра может не отдать ему предмет.",t.c.warn end
            else
                message="Этому игроку пока нечего выдавать: нет результата."
                tone=t.c.warn
            end
        elseif not s.balance then message=A.rollOpen(s) and "Баланс EP пока неизвестен. Можно бросить Roll." or "Баланс EP пока неизвестен."
        elseif ep[2] and ep[1].amount==ep[2].amount then
            message="Первым поставил "..A.money(ep[1].amount).." EP: "..ep[1].name
        elseif manager and #ep+#rolls>0 then
            message,tone="Щёлкните по игроку, чтобы выдать предмет.",t.c.dim
        end
    end
    show(hint,message)
    if message then
        place(hint,f,m.pad,y+5); hint:SetWidth(inner); hint:SetText(message)
        hint:SetTextColor(A.rgb(tone))
        y=y+5+math.ceil(hint:GetStringHeight())
    end
    local award=manager and active and r and not c
    local visible={}
    if manager and c then visible={yes,back}
    else
        if award then
            if r.mode=="E" then visible[#visible+1]=paid end
            visible[#visible+1]=free
        end
        if A.canCloseLot() and active then visible[#visible+1]=cancel end
    end
    free:SetLabel(s.bag and "Без EP" or "Отдать")
    paid:SetLabel(s.bag and "За ставку EP" or "Отдать за EP")
    for _,b in ipairs(footButtons) do b:Hide() end
    if #visible==0 then return y end
    local slots=math.max(#visible,2)
    local w=(inner-(slots-1)*m.gap)/slots
    local x=m.pad+(slots-#visible)*(w+m.gap)   -- a lone button keeps to the right
    for i,b in ipairs(visible) do
        place(b,f,x+(i-1)*(w+m.gap),y+7); b:SetWidth(w); b:SetHeight(m.button); b:Show()
    end
    free:SetOn(valid); paid:SetOn(valid)
    yes:SetOn(active); back:SetOn(true); cancel:SetOn(active)
    return y+7+m.button
end

---------------------------------------------------------------- static layout for a skin
local function layout()
    local t=theme
    m=t.m
    inner=m.width-2*m.pad
    col=(inner-m.gap)/2
    f:SetWidth(m.width)
    f.bandHeight=m.head
    -- header
    place(item,f,m.pad,m.top); item:SetWidth(inner-3*19-2); item:SetHeight(m.icon)
    icon:ClearAllPoints(); icon:SetPoint("TOPLEFT",item,"TOPLEFT",1.5,-1.5); icon:SetPoint("BOTTOMRIGHT",item,"TOPLEFT",m.icon-1.5,-m.icon+1.5)
    icon:SetTexCoord(.07,.93,.07,.93)
    iconRim:ClearAllPoints(); iconRim:SetPoint("TOPLEFT",item,"TOPLEFT",-1,1); iconRim:SetPoint("BOTTOMRIGHT",item,"TOPLEFT",m.icon+1,-m.icon-1)
    -- the name alone, centred on the icon; long names wrap onto a second line
    local textX,textW=m.icon+9,inner-3*19-2-m.icon-9
    f.titleW=textW
    place(title,item,textX,0); title:SetWidth(textW); title:SetHeight(m.icon)
    local size=t.flat and 14 or 16
    for i,b in ipairs(headerButtons) do
        b:SetWidth(size); b:SetHeight(size)
        b.glyph:SetWidth(size-2); b.glyph:SetHeight(size-2)
        place(b,f,m.width-m.pad-size+2-(i-1)*19,m.top)
    end
    place(banner,f,m.pad,m.head+5); banner:SetWidth(inner)
    banner.text:SetWidth(inner-24-60)
    -- phase bar
    local y=m.head+5+(f.bannerOn and 24 or 0)
    place(phase,f,m.pad,y); phase:SetWidth(inner); phase:SetHeight(t.flat and 12 or 14)
    phase.text:SetWidth(inner-8)
    phase.fill:SetTexture(t.bar)
    phase.spark:SetHeight((t.flat and 12 or 14)*2.2)
    y=y+(t.flat and 12 or 14)+7
    -- figures
    local labelH,valueH=t.fonts.small[2]+3,t.fonts.big[2]+4
    place(balLabel,f,m.pad,y); balLabel:SetWidth(col); balLabel:SetHeight(labelH)
    place(topLabel,f,m.pad+col+m.gap,y); topLabel:SetWidth(col); topLabel:SetHeight(labelH)
    place(balValue,f,m.pad,y+labelH); balValue:SetWidth(col); balValue:SetHeight(valueH)
    place(topValue,f,m.pad+col+m.gap,y+labelH); topValue:SetWidth(col); topValue:SetHeight(valueH)
    statRule:ClearAllPoints()
    statRule:SetPoint("TOPLEFT",f,"TOPLEFT",m.pad+col+m.gap/2-1,-(y+1)); statRule:SetWidth(1); statRule:SetHeight(labelH+valueH-2)
    ui.tint(statRule,t.c.line,t.a.line*.6)
    y=y+labelH+valueH+5
    place(mineIcon,f,m.pad,y+1)
    place(mine,f,m.pad+16,y); mine:SetWidth(inner-16); mine:SetHeight(t.fonts.text[2]+4)
    y=y+t.fonts.text[2]+4+7
    f.actionY=y
    for _,b in ipairs({bid,beat,allin,roll}) do b:SetHeight(m.button) end
    listRule:SetWidth(inner)
    for _,c in pairs(columns) do
        for _,b in ipairs(c.rows) do b.bar:SetTexture(t.bar) end
    end
    hint:SetWidth(inner)
    ui.tint(phase.bg,t.light and "3a2a1a" or "000000",t.light and .16 or .42)
end

---------------------------------------------------------------- appearance
function A.applyAppearance()
    opt=A.opt()
    -- the opacity is the real alpha of the background, for every window of the addon
    f.opacity=opt.opacity/100
    ArimLootPicker.opacity=f.opacity
    if ArimLootSettings then ArimLootSettings.opacity=f.opacity end
    if ArimLootPoints then ArimLootPoints.opacity=f.opacity end
    theme=A.setTheme(opt.style)
    f:SetScale(opt.scale/100)
    layout()
    f:paint(theme)                      -- header band depends on the metrics set in layout()
    if not restore(f) then anchor(f,0,70) end
    if A.s then A.draw() end
    if A.refreshSettings then A.refreshSettings() end
end
function A.restore()
    A.applyAppearance()
    restore(ArimLootPicker)
    if ArimLootSettings then restore(ArimLootSettings) end
end
function A.resetPosition()
    ArimLootDB.ArimLootWindow=nil
    anchor(f,0,f:GetHeight()*f:GetScale()/2)
end

---------------------------------------------------------------- drawing
local function phaseText(s)
    local left=math.ceil(A.rollLeft(s))
    local live=theme.light and theme.c.ink or theme.c.accent
    if s.phase~="OPEN" then return s.bag and "Подводятся итоги" or "Идёт выдача предмета",theme.c.dim end
    if A.epLocked(s) then return "Есть ставка EP: ролл закрыт",live end
    if s.seconds<0 then return "Ролл и ставки EP открыты",live end
    local mode=s.mode or "RE"
    if left>0 then
        if mode=="RE" then return "Ролл: "..left.." с, затем ставки EP",theme.c.ink end
        if mode=="ER" then return "Ставки EP: "..left.." с, затем ролл",theme.c.ink end
        if mode=="BR" then return "Ролл закроется через "..left.." с",theme.c.ink end
        return "Ставки EP закроются через "..left.." с",theme.c.ink
    end
    if mode=="RE" then return "Ролл закрыт. Идут ставки EP",live end
    if mode=="ER" then return "Ставки закрыты. Идёт ролл",live end
    if mode=="BR" then return "Ролл закрыт. Ставки EP открыты",live end
    return "Ставки закрыты. Ролл открыт",live
end

function A.draw()
    local s=A.s
    if not s or s.dismissed or not theme then return end
    local t=theme
    local me,manager=A.me(),A.manager()
    local ep,rolls=A.rows("E"),A.rows("R")
    local my=s.rows[me]
    -- header
    local name=s.link:match("%[(.-)%]") or s.link
    local r,g,b=linkColor(s.link)
    if t.light then r,g,b=r*.55,g*.55,b*.55 end
    if s.localControls then name="["..s.localControls.title.."] "..name end
    title:SetFontObject(A.fonts.title)
    title:SetText(name)
    -- two lines are available; longer names step down a size before the client cuts them
    if title:GetStringWidth()>f.titleW*1.85 then title:SetFontObject(A.fonts.text) end
    title:SetTextColor(r,g,b)
    icon:SetTexture(GetItemIcon(s.link) or "Interface\\Icons\\INV_Misc_QuestionMark")
    local qr,qg,qb=linkColor(s.link)
    iconRim:SetVertexColor(qr,qg,qb,1)
    -- wishlist: star on the icon, light round the window, strip under the header
    local wish=(s.localControls and s.wish or (not s.localControls and A.wished(s.link))) and true or false
    local wo=A.wishOpt()
    show(badgeFrame,wish)
    if wish then
        badgeFrame:ClearAllPoints(); badgeFrame:SetPoint("CENTER",item,"TOPLEFT",m.icon-3,-m.icon+4)
        ui.tint(badge,wo.hex,1)
    end
    show(glow,wish)
    if wish then
        glow.anim,glow.bright=wo.anim,wo.bright/100
        glowSize(wo.size)
        for _,t in ipairs(glowParts) do ui.tint(t,wo.hex,1) end
    end
    local bannerOn=wish
    if f.bannerOn~=bannerOn then f.bannerOn=bannerOn; layout() end
    show(banner,bannerOn)
    if bannerOn then
        ui.tint(banner.plate,wo.hex,t.light and .14 or .16); ui.tint(banner.edge,wo.hex,1); ui.tint(banner.star,wo.hex,1)
        banner.text:SetText("Из вашего списка желаний"); banner.text:SetTextColor(A.rgb(wo.hex))
        local _,others=A.wantSet(s.itemId)
        banner.more:SetText(others>0 and ("хотят ещё "..others) or ""); banner.more:SetTextColor(A.rgb(t.c.dim))
    end
    foldBtn:SetIcon(collapsed and "unfold" or "fold")
    show(body,not collapsed)
    if collapsed then f:SetHeight(m.head+2); return end
    -- phase bar
    local text,tone=phaseText(s)
    phase.text:SetText(text); phase.text:SetTextColor(A.rgb(tone))
    local left=math.ceil(A.rollLeft(s))
    local rolling=s.phase=="OPEN" and s.seconds>0 and left>0 and not A.epLocked(s)
    ui.tint(phase.fill,t.c.ep,s.phase=="OPEN" and (rolling and .92 or .50) or .22)
    phaseFill()
    -- figures
    balLabel:SetText("БАЛАНС"); balLabel:SetTextColor(A.rgb(t.c.dim))
    balValue:SetText(s.balance and (A.money(s.balance).." EP") or "неизвестен")
    balValue:SetTextColor(A.rgb(s.balance and t.c.ink or t.c.dim))
    local lead=ep[1]
    topLabel:SetText(lead and ("ЛИДЕР: "..lead.name) or "ЛИДЕР ТОРГОВ"); topLabel:SetTextColor(A.rgb(t.c.dim))
    topValue:SetText(lead and (A.money(lead.amount).." EP") or "ставок нет")
    topValue:SetTextColor(A.rgb(lead and (lead.name==me and t.c.gold or t.c.ink) or t.c.dim))
    -- own status
    local status,glyph,color="Вы пока не участвуете","dot",t.c.dim
    if s.choice=="R" then
        local value=my and my.amount>0 and my.amount
        status="Ваш ролл: "..(value or (A.rollOpen(s) and "..." or "-"))
        glyph,color="dice",t.c.ink
    elseif s.choice=="E" then
        glyph,color="coin",t.c.ink
        if not my or my.amount<s.desired then
            status="Ставка "..A.money(s.desired).." EP отправляется..."
            color=t.c.dim
        elseif lead and lead.name==me then
            status="Ваша ставка "..A.money(my.amount).." EP. Вы лидируете"
            glyph,color="crown",t.c.good
        elseif lead and lead.amount==my.amount then
            status="Ставка "..A.money(my.amount).." EP равна лидеру. Нужно "..A.money(my.amount+s.step)
            glyph,color="warn",t.c.warn
        else
            status="Ваша ставка "..A.money(my.amount).." EP перебита"
            glyph,color="warn",t.c.warn
        end
    end
    mine:SetText(status); mine:SetTextColor(A.rgb(color))
    ui.setIcon(mineIcon,glyph); ui.tint(mineIcon,color,1)
    -- actions
    local open=s.phase=="OPEN"
    local bidGate,rollGate=A.gate(s,"E"),A.gate(s,"R")
    local canBid=open and bidGate=="open" and s.choice~="R"
    local total=A.allInAmount(s)
    local target=A.beatTarget(s)
    local useAllIn,useBeat=opt.allin~="off",opt.beat
    if armed and (GetTime()>=armed.untilT or armed.amount<=s.desired or not canBid) then armed=nil end
    -- captions
    bid:SetLabel(bidGate=="closed" and "Ставки закрыты" or ("+"..A.money(s.step).." EP"))
    bid:SetGlyph(open and bidGate=="later" and "lock" or nil,11)
    ui.tip(bid,"Поднять свою ставку",bidGate=="later" and "Ставки EP откроются, когда закончится таймер."
        or bidGate=="closed" and "Время ставок EP на этом лоте вышло."
        or "Каждый щелчок прибавляет к вашей ставке шаг этого лота.")
    bid:SetOn(canBid and s.balance and s.desired+s.step<=s.balance)
    local beatArmed=isArmed("beat")
    beat:SetLabel(beatArmed and (A.money(armed.amount).."?") or "Перебить")
    beat:SetPrimary(beatArmed); beat:SetLit(beatArmed); beat:SetGlyph(beatArmed and "check" or nil,11)
    beat:SetOn(canBid and (beatArmed or target~=nil))
    local leader,leadAmount=A.leader()
    if beatArmed then
        ui.tip(beat,"Нажмите ещё раз: "..A.money(armed.amount).." EP","Сумма зафиксирована. Даже если лидер успеет поднять ставку, поставится именно она.")
    elseif target then
        ui.tip(beat,"Перебить лидера на один шаг","Лидер "..leader..": "..A.money(leadAmount).." EP. Первый щелчок покажет "..A.money(target).." EP, второй поставит.")
    else
        ui.tip(beat,"Перебить лидера на один шаг",leader==me and "Вы и так лидируете." or (not leader and "Перебивать пока некого.")
            or "Баланса не хватает на ставку на шаг выше лидера.")
    end
    local allArmed=isArmed("allin")
    allin:SetLabel(allArmed and (A.money(armed.amount).."?") or "All in")
    allin:SetPrimary(allArmed); allin:SetLit(allArmed); allin:SetGlyph(allArmed and "check" or nil,11)
    allin:SetOn(canBid and (allArmed or (total and total>s.desired)))
    if total then
        local whole=(s.proto or 0)>=4
        ui.tip(allin,allArmed and ("Нажмите ещё раз: "..A.money(armed.amount).." EP") or ("Поставить весь баланс: "..A.money(total).." EP"),
            (whole and "Ставится весь баланс без округления." or "Ведущий лота на старой версии: баланс округлён вниз до шага.")
            ..(opt.allin=="confirm" and " Первый щелчок показывает сумму, второй ставит." or ""))
    else
        ui.tip(allin,"All in","Баланс EP пока неизвестен.")
    end
    local retry=my and my.mode=="R" and my.amount==0 and s.rolled and GetTime()-s.rolled>=8
    roll:SetLabel(rollGate=="closed" and "Ролл закрыт" or (retry and "Ещё /roll" or "Roll 1-100"))
    roll:SetGlyph(rollGate=="open" and "dice" or rollGate=="later" and "lock" or nil,rollGate=="later" and 11 or 12)
    roll:SetOn(open and rollGate=="open" and (not s.choice or retry))
    ui.tip(roll,"Бросить кости",rollGate=="later" and "Ролл откроется, когда закончится таймер."
        or rollGate=="closed" and (A.epLocked(s) and "На этом лоте уже есть ставка EP, ролл закрыт." or "Время ролла на этом лоте вышло.")
        or "Один результат от 1 до 100. Выбор действует до конца лота. Обычный /roll в чат тоже засчитывается.")
    -- layout: one row when everything fits, otherwise EP and Roll on top, the extras below
    show(beat,useBeat); show(allin,useAllIn)
    -- A caption that a click or the gate swaps in is measured too («50 000?» with its tick is
    -- wider than «All in»): the row has its final shape before the first click, and the question
    -- of the second one fits the button it appears on.
    local w={bid=natural(bidGate=="closed" and "Ставки закрыты" or ("+"..A.money(s.step).." EP"),open and bidGate=="later"),
        beat=math.max(natural("Перебить"),natural(A.money(beatArmed and armed.amount or target or 0).."?",true)),
        allin=math.max(natural("All in"),natural(A.money(allArmed and armed.amount or total or 0).."?",true)),
        roll=math.max(natural("Roll 1-100",true),natural("Ещё /roll",true),rollGate=="closed" and natural("Ролл закрыт") or 0)}
    local first={bid}
    if useBeat then first[#first+1]=beat end
    if useAllIn then first[#first+1]=allin end
    first[#first+1]=roll
    local function lay(list,y)
        local need,sum=0,0
        for _,b in ipairs(list) do sum=sum+w[b==bid and "bid" or b==beat and "beat" or b==allin and "allin" or "roll"] end
        local x=m.pad
        local spare=inner-(#list-1)*m.gap
        for i,b in ipairs(list) do
            local key=b==bid and "bid" or b==beat and "beat" or b==allin and "allin" or "roll"
            local width=i==#list and (m.pad+inner-x) or math.floor(spare*w[key]/sum)
            place(b,f,x,y); b:SetWidth(width)
            x=x+width+m.gap
        end
        return sum+(#list-1)*m.gap
    end
    local need=0
    for _,b in ipairs(first) do need=need+w[b==bid and "bid" or b==beat and "beat" or b==allin and "allin" or "roll"] end
    need=need+(#first-1)*m.gap
    local y=f.actionY
    if need<=inner then
        lay(first,y)
        y=y+m.button+7
    else
        lay({bid,roll},y)
        local extras={}
        if useBeat then extras[#extras+1]=beat end
        if useAllIn then extras[#extras+1]=allin end
        lay(extras,y+m.button+5)
        y=y+2*m.button+5+7
    end
    place(listRule,f,m.pad,y)
    f.listY=y+ui.divHeight()+4
    -- lists
    local x2=m.pad+col+m.gap
    local wanted=s.localControls and (s.localControls.wanted or {}) or A.wantSet(s.itemId)
    local n1=drawColumn(columns.E,ep,me,m.pad,f.listY,wanted)
    local n2=drawColumn(columns.R,rolls,me,x2,f.listY,wanted)
    local bottom=f.listY+16+math.max(n1,n2)*m.row
    f:SetHeight(footer(s,manager,bottom,ep,rolls)+m.pad-3)
end

-- smooth countdown and the «All in» safety catch
phase:SetScript("OnUpdate",function()
    if not A.s then return end
    phaseFill()
    if armed and GetTime()>=armed.untilT then armed=nil; A.draw() end
end)

function A.showSession()
    if not A.s or A.s.dismissed then return end
    collapsed=opt.folded
    armed=nil
    local s=A.s
    local wo=A.wishOpt()
    if s and s.wish then collapsed=false end
    local wish=s and s.wish and not (s.localControls and s.localControls.preview)
    if wish then
        if wo.sound then A.playSound(wo.soundKey)
        elseif opt.sound then A.playSound(opt.soundKey) end
        A.wishNotice(s.link)
        if not s.localControls then A.print("|cff"..wo.hex.."Разыгрывается вещь из вашего списка желаний:|r "..s.link..".") end
    elseif opt.sound and s and not s.localControls then A.playSound(opt.soundKey) end
    for _,c in pairs(columns) do c.offset=0 end
    ArimLootPicker:Hide(); f:Show(); A.draw()
    ui.refreshItemTip(item)
end
function A.hideSession()
    leaveTip(item)
    for _,c in pairs(columns) do c.offset=0 end
    f:Hide()
end
function A.reopen()
    if not A.s or A.s.dismissed then return end
    if not f:IsShown() then for _,c in pairs(columns) do c.offset=0 end end
    f:Show(); A.draw()
end
function A.outbid(by,amount)
    if not A.s or A.s.dismissed or not opt.outbid then return end
    PlaySound("igQuestFailed")
    if collapsed then collapsed=false end
    f:Show()
end

---------------------------------------------------------------- loot picker
local pickRowsShown=5
local picker=ui.panel("ArimLootPicker",UIParent)
picker:SetWidth(256); picker:SetHeight(76)
anchor(picker,-306,70); drag(picker,picker)
local pickerHead=ui.line(picker,"title",190)
place(pickerHead,picker,14,12)
local pickerClose=ui.iconButton(picker,"close",16,function() picker:Hide() end)
place(pickerClose,picker,256-14-14,12)
local pickRows,pickOffset,pickCount={},0,0
local function scrollLoot(_,delta)
    pickOffset=math.max(0,math.min(pickCount-pickRowsShown,pickOffset-delta))
    A.updatePicker()
end
picker:EnableMouseWheel(true); picker:SetScript("OnMouseWheel",scrollLoot)
local function announceButton(parent,checkRow)
    local b=ui.button(parent,"Объявить",function(self)
        if checkRow and checkRow()~=self.slot then return end
        A.announce(self.slot,self.link,self.epoch)
    end,true)
    b:SetWidth(78); b:SetHeight(20)
    ui.tip(b,"Объявить розыгрыш","Отправляет ссылку в чат группы или рейда и открывает розыгрыш.")
    -- square companion: take the item yourself, no lot
    local t=ui.button(b,"",function() A.takeLoot(b.slot,b.link,b.epoch) end)
    t:SetWidth(20); t:SetHeight(20)
    t:SetPoint("LEFT",b,"RIGHT",3,0)
    t:SetTone("40e040"); t:SetGlyph("unfold",13)
    ui.tip(t,"Забрать себе","Предмет сразу уходит в ваши сумки, без розыгрыша.")
    b.take=t
    return b
end
function A.takeLoot(slot,link,epoch)
    if not A.lootOpen or epoch~=A.epoch or not slot or GetLootSlotLink(slot)~=link then
        return A.print("Добыча изменилась. Откройте её заново.")
    end
    local s=A.s
    if s and not s.localControls and not s.bag and s.owner==A.me() and s.slot==slot then
        return A.print("Этот предмет сейчас разыгрывается. Сначала отмените лот.")
    end
    if A.master()==A.me() and A.rollableLoot(slot) then
        local limit=GetNumRaidMembers()>0 and (MAX_RAID_MEMBERS or 40) or (MAX_PARTY_MEMBERS or 4)+1
        for i=1,limit do
            if A.name(GetMasterLootCandidate(i))==A.me() then return GiveMasterLoot(slot,i) end
        end
        return A.print("Игра не предлагает вас как получателя этого предмета.")
    end
    LootSlot(slot)
end
local function bindAnnouncement(b,slot,link)
    b.slot,b.link,b.epoch=slot,link,A.epoch
    b:SetOn(true)
    b:Show()
end
local attached={}
local function nativeButton(row,label,elv)
    if not row or not row:IsVisible() then return end
    local function slotID()
        if elv then return row:GetID() end
        return row.slot
    end
    local slot=slotID()
    local link=A.rollableLoot(slot)
    if not link then return end
    local b=attached[row]
    if not b then
        b=announceButton(row,slotID)
        attached[row]=b
    end
    -- The game's window has the item's name to the right of the icon, the row of ElvUI's former own
    -- window includes both, and ElvUI since 9.09.33 puts the name to the left of the icon, which
    -- stands at the right edge of the window (5 px of border).
    local first,last,border=row,row,0
    if label then
        local name,icon=label:GetLeft(),row:GetLeft()
        if name and icon and name<icon then first,border=label,5 else last=label end
    end
    b:ClearAllPoints()
    local right=last:GetRight()
    if right and (right+border+110)*last:GetEffectiveScale()>UIParent:GetWidth()*UIParent:GetEffectiveScale() then
        b:SetPoint("RIGHT",first,"LEFT",-29-border,0)
    else
        b:SetPoint("LEFT",last,"RIGHT",6+border,0)
    end
    bindAnnouncement(b,slot,link)
end
local stars={}
local function starFor(row,anchor)
    local s=stars[row]
    if not s then
        s=CreateFrame("Frame",nil,row)
        s:SetWidth(18); s:SetHeight(18)
        s:SetFrameLevel(row:GetFrameLevel()+3)
        s.back=ui.icon(s,"star",18,"ARTWORK"); s.back:SetPoint("CENTER",s,"CENTER",0,0); s.back:SetVertexColor(0,0,0,.85)
        s.star=ui.icon(s,"star",14,"OVERLAY"); s.star:SetPoint("CENTER",s,"CENTER",0,0)
        stars[row]=s
    end
    s:ClearAllPoints(); s:SetPoint("CENTER",anchor or row,"TOPLEFT",2,-2)
    return s
end
local function decorate(row,slot,anchor)
    if not row or not row:IsVisible() then return end
    local link=slot and GetLootSlotLink(slot)
    local id=link and tonumber(link:match("item:(%d+)"))
    local who=id and A.wantedBy(id) or {}
    local mine=id and A.wished(id)
    if not (who[1] or mine) then if stars[row] then stars[row]:Hide() end; return end
    local s=starFor(row,anchor)
    ui.tint(s.star,A.wishOpt().hex,mine and 1 or .75)
    s:Show()
end
-- calls fn(row,label,elv) for every row of the loot window in use; false: there is no such window
local function lootRows(fn)
    if ElvLootFrame and ElvLootFrame:IsVisible() and ElvLootFrame.slots then
        for _,row in pairs(ElvLootFrame.slots) do fn(row,nil,true) end
        return true
    elseif LootFrame and LootFrame:IsVisible() then
        for i=1,LOOTFRAME_NUMBUTTONS or 4 do
            local name="LootButton"..i
            if _G[name] then fn(_G[name],_G[name.."Text"],false) end
        end
        -- ElvUI since 9.09.33: what the window's own buttons have no room for
        for slot=1,GetNumLootItems() do
            local name="ElvLootButton"..slot
            if _G[name] then fn(_G[name],_G[name.."Text"],false) end
        end
        return true
    end
    return false
end
function A.decorateLoot()
    for _,s in pairs(stars) do s:Hide() end
    if not A.lootOpen then return end
    lootRows(function(row,_,elv) decorate(row,elv and row:GetID() or row.slot) end)
end
local function updateNative(master)
    for _,b in pairs(attached) do b:Hide() end
    if not master then return false end
    return lootRows(nativeButton)
end
-- once more in the next frame: ElvUI lays its rows out after us, and on entering and leaving a
-- fight without the game's function
if LootFrame_Update and hooksecurefunc then
    hooksecurefunc("LootFrame_Update",function()
        if A.lootOpen then A.updatePicker(); A.lootLayoutDirty=true end
    end)
end
do
    local fight=CreateFrame("Frame")
    fight:RegisterEvent("PLAYER_REGEN_DISABLED"); fight:RegisterEvent("PLAYER_REGEN_ENABLED")
    fight:SetScript("OnEvent",function() if A.lootOpen then A.lootLayoutDirty=true end end)
end
for i=1,pickRowsShown do
    local b=CreateFrame("Button",nil,picker)
    place(b,picker,12,36+(i-1)*23); b:SetWidth(232); b:SetHeight(22)
    b.plate=ui.solid(b,"BACKGROUND"); b.plate:SetAllPoints(b)
    b.over=ui.solid(b,"HIGHLIGHT"); b.over:SetAllPoints(b)
    b.txt=ui.line(b,"text",223)
    b.txt:SetPoint("LEFT",b,"LEFT",5,0)
    b.star=ui.icon(b,"star",11)
    b.count=ui.line(b,"small",18)
    b.announce=announceButton(b)
    b.announce:SetPoint("RIGHT",b,"RIGHT",-24,0)
    b.announce:EnableMouseWheel(true); b.announce:SetScript("OnMouseWheel",scrollLoot)
    b:EnableMouseWheel(true); b:SetScript("OnMouseWheel",scrollLoot)
    b:SetScript("OnClick",function(self)
        if A.master()==A.me() then return A.announce(self.slot,self.link,self.epoch) end
        if A.lootOpen and self.epoch==A.epoch and GetLootSlotLink(self.slot)==self.link then
            A.start(self.link,self.slot,true)
        end
    end)
    ui.bindItemTip(b,function(self)
        itemTip(self,self.link)
        GameTooltip:AddLine("Щёлкните, чтобы разыграть.",.82,.86,.89)
        if pickCount>pickRowsShown then GameTooltip:AddLine("Прокрутка колёсиком мыши.",.82,.86,.89) end
        GameTooltip:Show()
    end)
    pickRows[i]=b
end
function A.updatePicker()
    A.decorateLoot()
    local allowed=A.lootOpen and A.canStart(A.me())
    local master=allowed and A.master()==A.me()
    local native=updateNative(master)
    if not allowed or native then picker:Hide(); return end
    local entries={}
    for slot=1,GetNumLootItems() do
        local link
        if master then link=A.rollableLoot(slot) else link=GetLootSlotLink(slot) end
        if link then entries[#entries+1]={slot,link} end
    end
    pickCount=#entries
    if pickCount==0 then picker:Hide(); return end
    pickOffset=math.max(0,math.min(pickOffset,pickCount-pickRowsShown))
    local suffix=pickCount>pickRowsShown and ("  "..(pickOffset+1).."-"..(pickOffset+pickRowsShown).." из "..pickCount) or ""
    pickerHead:SetText("Добыча"..suffix)
    if theme then pickerHead:SetTextColor(A.rgb(theme.c.accent)) end
    for i,b in ipairs(pickRows) do
        local v=entries[i+pickOffset]
        show(b,v)
        if v then
            local oldLink=b.link
            b.slot,b.link,b.epoch=v[1],v[2],A.epoch
            if oldLink~=b.link then ui.refreshItemTip(b) end
            local name=b.link:match("%[(.-)%]") or b.link
            local r,g,bl=linkColor(b.link)
            if theme and theme.light then r,g,bl=r*.55,g*.55,bl*.55 end
            b.txt:SetText(name); b.txt:SetTextColor(r,g,bl)
            local who=A.wantedBy(tonumber(b.link:match("item:(%d+)")))
            local room=master and 121 or 222
            show(b.star,who[1]); show(b.count,who[1] and #who>1)
            if who[1] then
                room=room-(#who>1 and 26 or 15)
                b.star:ClearAllPoints(); b.star:SetPoint("LEFT",b,"LEFT",5+room+3,0)
                b.count:ClearAllPoints(); b.count:SetPoint("LEFT",b.star,"RIGHT",1,0); b.count:SetText(#who)
                ui.tint(b.star,A.wishOpt().hex,1)
                if theme then b.count:SetTextColor(A.rgb(A.wishOpt().hex)) end
            end
            b.txt:SetWidth(room)
            if theme then
                ui.tint(b.plate,theme.c.row,theme.light and .06 or theme.a.row)
                ui.tint(b.over,theme.light and "3a2a1a" or "ffffff",.10)
            end
            if master then bindAnnouncement(b.announce,b.slot,b.link) else b.announce:Hide() end
        end
    end
    picker:SetHeight(36+math.min(pickCount,pickRowsShown)*23+11); picker:Show()
end
