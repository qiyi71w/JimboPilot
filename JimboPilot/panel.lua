local speed,guide,environment,service,modes,scoreboard = ...
local step,auto,series = JimboPilot.step,JimboPilot.auto,JimboPilot.series
local layout = assert(SMODS.load_file('layout.lua'))()
local autopage = assert(SMODS.load_file('autopage.lua'))(modes,scoreboard)
local g,utf8 = love.graphics,require('utf8')
local base,rim,slate = {0.065,0.09,0.10},{0.39,0.48,0.49},{0.18,0.25,0.28}
local well,key,hot = {0.10,0.14,0.16},{0.25,0.35,0.38},{0.10,0.38,0.50}
local paper,gold,mint = {1,1,0.97},{1,0.81,0.28},{0.37,1,0.77}
local red,grey,blue = {1,0.48,0.44},{0.77,0.86,0.86},{0.025,0.38,0.65}
local panel = {base=base,gold=gold,mint=mint,red=red,grey=grey,blue=blue,unit=layout.unit,cancelDrag=layout.finish}
local full,hidden,page,fieldView = false,false,'controls',1
-- The pages of the full panel, from the left.
local tabs = {{'controls','控制'},{'auto','自动'},{'details','详情'},{'results','战绩'},{'fields','字段'}}
-- By their place in the saved settings.
local fields = {'进度','计时','耗时','战绩','速度'}
-- The compact panel has a choice of its own for each way of full auto.
local views = {'手动精简','完整字段','自动精简','持续精简'}
-- Where those stand that are not with the layout.
local owners = {[3]='auto',[4]='series'}
local starts=setmetatable({},{__mode='k'})
local areas,used,hover,down = {},0
local detailPage = 1
local displayed,left,top,scale

local function height() return full and 328 or 204 end
local function shown(view,index) return (owners[view] and modes[owners[view]].fields or layout.fields[view]):sub(index,index)=='1' end
local function position()
    if not guide.enabled or hidden then
        local w,h=g.getDimensions()
        local u=layout.unit()
        return w-118*u,h/2-18*u,u
    end
    return layout.position(height())
end

-- Hit rectangles are the rendered controls in local units, reused each frame.
local function area(id,x,y,w,h)
    used=used+1
    local a=areas[used] or {}
    a.id,a.x,a.y,a.w,a.h=id,x,y,w,h
    areas[used]=a
end

function panel.hit(x,y)
    -- Several inputs can precede the next draw. Coordinates belong to the
    -- controls the player saw, even after moving or collapsing the panel.
    if not scale or not (speed.visible() or auto.between()) then return end
    x,y=(x-left)/scale,(y-top)/scale
    for i=used,1,-1 do
        local a=areas[i]
        if x>=a.x and x<a.x+a.w and y>=a.y and y<a.y+a.h then return a.id end
    end
end

local function zoom(delta)
    if layout.locked or layout.dragging() then return end
    local value=math.max(8,math.min(15,layout.zoom+delta))
    if layout.zoom~=value then layout.zoom=value; layout.save() end
end
function panel.wheel(y)
    if not hidden and guide.enabled and y~=0 then zoom(y>0 and 1 or -1) end
end
function panel.release(x,y) layout.finish(x,y,height()) end
function panel.press(id,x,y,held)
    -- A panel on the move takes nothing but what keeps full auto from going on.
    if layout.dragging() and not (id=='mode' and auto.on() or id=='hold' and auto.running()) then return end
    if id=='drag' and held and not layout.locked then layout.start(x,y,height())
    elseif id=='expand' then
        full,hidden=hidden or not full,false
        page='controls'
    elseif id=='compact' then hidden,full=not full and not hidden,false
    elseif id=='hide' then hidden=true
    elseif id=='restore' then hidden=false
    elseif (id=='close' and guide.enabled) or (id=='open' and not guide.enabled) then guide.toggle()
    elseif id=='guide' then guide.toggleMarkers()
    elseif id=='analyze' and environment.supported and not step.pending then service.retry(); guide.analyze()
    elseif id=='start' and full and not hidden and page=='controls' and displayed and displayed==guide.plan() then step.start()
    elseif id=='stop' then step.stop()
    elseif id=='lock' then layout.locked=not layout.locked; layout.save()
    elseif id=='minus' then zoom(-1)
    elseif id=='plus' then zoom(1)
    elseif id=='reset' then layout.reset()
    elseif id=='mode' then if not auto.stop('自动已停止') then auto.start() end
    elseif id=='hold' then if auto.running() then auto.pause() else auto.resume() end
    elseif id=='prev' then detailPage=detailPage-1
    elseif id=='next' then detailPage=detailPage+1
    elseif id=='view' then fieldView=fieldView%#views+1
    elseif type(id)=='number' then
        local owner=owners[fieldView]
        if owner then modes.set(owner,'fields',layout.flip(modes[owner].fields,id)) else layout.toggle(fieldView,id) end
    elseif id=='1' or id=='4' or id=='native' then auto.pace(tonumber(id) or id)
    elseif not scoreboard.press(id) and not autopage.press(id) then
        for _,tab in ipairs(tabs) do if id==tab[1] then page,detailPage=id,1; scoreboard.open(); autopage.open() end end
    end
end

local function text(str,x,y,width,size,color,left)
    local font=G.LANG.font.FONT
    local w=font:getWidth(str)
    local k=math.min(1.24*size/font:getHeight(),width/math.max(1,w))
    g.setColor(color or paper)
    g.print(str,font,left and x or x+(width-w*k)/2,y-font:getHeight()*k/2,0,k,k)
end
local function box(x,y,w,h,color,r)
    g.setColor(color); g.rectangle('fill',x,y,w,h,r or 5)
end
local function shell(x,y,w,h,color)
    g.setColor(color)
    g.rectangle('fill',x+6,y,w-12,h)
    g.rectangle('fill',x+3,y+3,w-6,h-6)
    g.rectangle('fill',x,y+6,w,h-12)
end
local function button(id,str,x,y,w,tint,disabled)
    area(disabled and 'body' or id,x,y,w,28)
    local over=not disabled and hover==id
    local face=disabled and well or over and hot or tint or key
    box(x,y+2,w,26,base)
    if over and down then y=y+2 end
    box(x,y,w,25,face)
    if str then text(str,x+3,y+12,w-6,17,disabled and grey or face==mint and well or paper) end
    return face,y
end

-- Each press turns to the next strategy of this mode.
local function strategy(mode,x,y,w)
    local open=service.rollout
    button('strategy '..mode,'策略 '..scoreboard.strategies[open and modes[mode].strategy or 'fast'],x,y,w,nil,not open)
end

-- The cards to be moved before anything else is done.
local function moving(plan)
    local moves=plan and plan.moves
    return moves and not moves.done and moves
end

-- A single step goes on after the moves. Say with what, before it is granted.
local function following(plan)
    if moving(plan) and plan.final then
        local count=(plan.kind=='play' or plan.kind=='discard') and ' '..#plan.targets..' 张' or ''
        return '移好后'..plan.label..count..(plan.terms and '  '..plan.terms or '')
    end
end

local function decision(plan,label)
    box(10,64,192,38,well)
    local moves=moving(plan)
    if plan and not moves and not plan.ready and (plan.kind=='select' or plan.kind=='skip' or plan.kind=='cash' or plan.kind=='reroll_boss') then
        label,plan=plan.label,nil
    end
    if not plan then
        local status=guide.status or '等待就绪'
        -- Each action of full auto passes through this. It asks nothing of the player.
        if auto.running() and step.pending then status='等待结算' end
        if label and G.STATE==G.STATES.BLIND_SELECT and utf8.len(label)>7 then
            text(label,16,83,138,19,paper,true)
            text('等待',158,83,38,16,gold)
        elseif label then
            text(label,16,83,100,19,paper,true)
            text(status,120,83,76,16,gold)
        elseif guide.reason then
            text(status,16,74,180,16,gold)
            text(guide.reason,16,92,180,15,grey)
        else
            local waiting=status=='等待就绪' or status=='等待建议' or status=='等待结算' or status=='正在启动推理包'
            text(status,16,83,180,17,waiting and grey or gold)
        end
    elseif moves then
        text(moves.label,16,83,70,17,paper,true)
        local prompt=moves.ready and (moves.from..(moves.from<moves.to and ' 右移至 ' or ' 左移至 ')..moves.to) or '等待就绪'
        text(prompt,87,83,75,16,moves.ready and grey or gold)
        if moves.steps[2] then text(moves.index..'/'..#moves.steps,164,83,32,16) end
    elseif plan.pack or plan.shop or plan.kind=='use' then
        local prompt,color='确认',mint
        if not plan.ready then prompt,color='等待',gold
        elseif plan.cancel then prompt,color='取消误选',red
        elseif plan.pick and plan.pick.area==G.hand then prompt,color='还差 '..(#plan.targets-plan.selected)..' 张',grey
        elseif plan.pick then prompt,color='待选',grey end
        local wide=utf8.len(prompt)>2
        text(plan.label,15,83,wide and 118 or 142,17,paper,true)
        text(prompt,wide and 137 or 161,83,wide and 60 or 36,16,color)
    elseif not plan.targets then
        text(plan.label,16,83,180,19,paper,true)
    else
        local n=#plan.targets
        local prompt,color
        if not plan.ready then prompt,color='等待就绪',gold
        elseif plan.cancel then prompt,color='取消误选 '..plan.extra..' 张',red
        elseif plan.pick then prompt,color='还差 '..(n-plan.selected)..' 张',grey
        else prompt,color='已选 '..n..' 张',mint end
        text(plan.label,16,83,38,19,paper,true)
        text(prompt,56,83,86,16,color)
        for i=1,n do
            local x=194-(n-i+1)*10
            box(x,76,7,14,i<=plan.selected and mint or rim,2)
            if i>plan.selected then box(x+2,78,3,10,well,1) end
        end
    end
end

-- The open panel names the mode above; `alone` stands without it.
local function notice(alone)
    if step.status=='单步执行' then
        if not love.window.hasFocus() then return '单步暂停  F10 停止' end
        return alone and '单步执行  F10 停止' or 'F10 停止'
    elseif step.status=='已停止' and guide.status~='已停止' then return '已停止'
    elseif step.pending and not auto.on() then return '等待游戏确认，请勿重复提交' end
end

-- Why full auto stopped and what the player can do. `boxed` if the box above shows the state of the advice, which is
-- not said twice.
local function words(boxed)
    local why,what=auto.lines()
    if boxed then
        if why==guide.status or why==guide.reason then why=nil end
        if what==guide.status or what==guide.reason then what=nil end
    end
    if why then return why,what end
    return what,nil,what~=nil
end

-- Hours and minutes for a long time.
local function clock(seconds)
    seconds=math.floor(seconds)
    local minutes=math.floor(seconds/60)
    if minutes<60 then return ('%02d:%02d'):format(minutes,seconds%60) end
    return ('%d:%02d:%02d'):format(math.floor(minutes/60),minutes%60,seconds%60)
end

local function summary(plan,label)
    -- Of continuous play all of its runs are told, not the one at hand.
    local several=auto.kind()=='series'
    local view=full and 2 or several and 4 or auto.on() and 3 or 1
    local game=G.GAME
    local active=step.status=='单步执行'
    local mode=active and '单步' or several and '持续' or auto.on() and '自动' or '手动'
    text(mode,13,52,36,16,mode=='手动' and grey or auto.waiting() and not active and gold or mint,true)
    if shown(view,1) then text(several and series.progress() or '底注 '..game.round_resets.ante..'  回合 '..game.round,52,52,85,16,grey) end
    if shown(view,2) then text(clock(several and series.plan().seconds or love.timer.getTime()-starts[game]),142,52,58,17) end
    decision(plan,label)
    local message,after=notice(),following(plan)
    local second
    if not message then
        message,second=words(not plan and not label)
        if message then
        elseif guide.saveFailed or layout.failed or modes.failed then message='设置未保存'
        elseif series.trouble() then message=series.trouble()
        elseif plan and not after then message=plan.terms end
    end
    -- What a grant is about to do comes before trouble with the results, and the results stand here while nothing else
    -- has to be said.
    local open=full and page=='results'
    message=message or not after and scoreboard.trouble(open)
    if message then text(message,12,118,188,16,gold)
    elseif after then text(after,12,118,188,16,paper)
    elseif guide.hint then text(guide.hint,12,118,188,16,grey)
    elseif shown(view,4) and not open then text(several and scoreboard.told('本次',series.sum()) or scoreboard.line(),12,118,188,16,grey) end
    if second then text(second,12,141,188,16,paper); return end
    if speed.pending then
        text('就绪后 '..(speed.pending=='native' and '原版' or speed.pending..'×'),12,141,90,16,gold)
    elseif guide.more()=='rollout' then text('推演中',12,141,90,16,gold)
    elseif several then
        -- How long one piece of advice took is of no use to someone who is away.
        local rate=shown(view,3) and series.rate()
        if shown(view,3) then text('每小时 '..(rate and ('%.1f 局'):format(rate) or '暂无'),12,141,90,16,grey) end
    elseif shown(view,3) and (plan or label) and guide.elapsed then
        text(('耗时 %.2f 秒'):format(guide.elapsed),12,141,90,16,grey)
    end
    if shown(view,5) then
        text((speed.override and '速度 ' or '原版 ')..speed.current()..'×',106,141,94,16,grey)
    end
end

local function controls()
    button('guide',guide.visible and '隐藏指引' or '显示指引',10,156,66)
    button('start','单步',80,156,52,blue,not displayed or not displayed.executor or step.pending or step.status=='单步执行' or auto.running())
    button('analyze',service.stopped and '重试连接' or '重新分析',136,156,66,nil,not environment.supported or step.pending)
    button('hide','隐藏面板',10,188,66)
    button('stop','停止',80,188,52)
    button('close','关闭助手',136,188,66)
    local active=speed.override or 'native'
    button('1','1×',10,220,30,active==1 and mint,not speed.supported)
    button('4','4×',44,220,30,active==4 and mint,not speed.supported)
    button('native','恢复原版',78,220,58,active=='native' and mint,not speed.supported)
    strategy(auto.mode(),140,220,62)
    button('minus','缩小',10,252,47,nil,layout.locked or layout.zoom==8)
    text(layout.zoom*10 ..'%',59,265,46,16)
    button('plus','放大',107,252,47,nil,layout.locked or layout.zoom==15)
    button('reset','复位',158,252,44)
end

local function fieldSettings()
    button('view',views[fieldView],10,156,94,blue)
    for i,name in ipairs(fields) do
        local on=shown(fieldView,i)
        if fieldView==4 and i==3 then name='每小时' end
        button(i,name..(on and ' 开' or ' 关'),10+(i%2)*98,156+math.floor(i/2)*32,94,on and mint)
    end
    text('点左上角切换要设置的视图',12,266,188,16,grey)
end

-- Long names flow onto fixed-size pages, never into the next control.
local function rows(d)
    local lines={}
    local function add(s)
        local i=1
        while i<=#s do
            local j=utf8.offset(s,13,i) or #s+1
            lines[#lines+1]=s:sub(i,j-1)
            i=j
        end
    end
    if d.score then add('评分 '..d.score) end
    if d.simulations then add('推演 '..d.simulations..' 次') end
    if d.seconds then add('推演耗时 '..d.seconds..' 秒') end
    if d.change then add('建议变化：'..d.change) end
    for i,c in ipairs(d) do
        add('候选 '..i..'：'..c.name)
        if c.score then add('评分 '..c.score) end
    end
    return lines
end
local pages=setmetatable({},{__mode='k'})
-- Where the next click goes, for a table without markers. The status names
-- the places of a card to be moved.
local buttons={select='b_select',skip='b_skip_blind',cash='b_cash_out',open='b_open',pass='b_skip',use='b_use',reroll_boss='b_reroll_boss'}
local function direction(plan)
    if not plan.ready or moving(plan) then return end
    local card=plan.cancel or plan.pick
    if card then
        local area=card.area
        local unit=area==G.hand and '张手牌' or area==G.jokers and '张小丑牌' or area==G.consumeables and '张消耗牌'
            or area==G.shop_booster and '个卡包' or area==G.shop_vouchers and '张优惠券' or area==G.pack_cards and '张包内牌' or '件商品'
        for i,c in ipairs(area.cards) do
            if c==card then return (plan.cancel and '取消选择' or '选择')..'第 '..i..' '..unit end
        end
        return
    end
    local key=buttons[plan.kind] or plan.kind=='pick' and (plan.targets and 'b_use' or 'b_select')
    return '点击“'..(key and localize(key) or plan.buttonLabel or plan.label)..'”'
end

local function details(plan)
    -- Only while it can be asked. The box above tells of anything else.
    if not service.text() then text('已连接 '..service.identity.package,14,162,184,16,grey,true) end
    local d=plan and plan.details
    local where=plan and not guide.visible and direction(plan)
    if not d then
        if where then text(where,12,197,188,17) end
        return
    end
    if not pages[d] then pages[d],detailPage=rows(d),1 end
    local detailRows=pages[d]
    -- Where the next click goes takes the first of five rows, and keeps it while there is none. The page buttons take the last.
    local above=guide.visible and 0 or 1
    if where then text(where,12,182,188,17) end
    local size=5-above
    if #detailRows>size then size=size-1 end
    local count=math.max(1,math.ceil(#detailRows/size))
    detailPage=math.min(detailPage,count)
    for i=1,size do
        local line=detailRows[(detailPage-1)*size+i]
        if line then text(line,14,162+(i+above)*20,184,16,paper,true) end
    end
    if count>1 then
        button('prev','上一页',10,252,65,nil,detailPage==1)
        text(detailPage..'/'..count,76,265,60,16)
        button('next','下一页',137,252,65,nil,detailPage==count)
    end
end

local function footer(y)
    if full then
        local w=(163-2*(#tabs-1))/#tabs
        for i,tab in ipairs(tabs) do button(tab[1],tab[2],10+(i-1)*(w+2),y,w,page==tab[1] and blue) end
    elseif auto.asking() then
        button('go on','继续运行',10,y,80,blue)
        button('give up','放弃',93,y,80)
    elseif auto.on() then
        button('hide','隐藏面板',10,y,80,well)
        button('hold',auto.running() and '暂停' or '继续',93,y,80,blue,not auto.running() and not auto.resumable())
    else button('hide','隐藏面板',10,y,163,well) end
    if hover=='lock' then
        box(10,y,163,28,well)
        text(layout.locked and '解锁位置和缩放' or '锁定位置和缩放',14,y+13,155,16)
    end
    local face,t=button('lock',nil,176,y,26,layout.locked and gold)
    local x=layout.locked and 184 or 190
    g.setColor(face==gold and well or paper); g.setLineWidth(2.5)
    g.line(x,t+12,x,t+6,x+2,t+4,x+8,t+4,x+10,t+6,x+10,t+10)
    g.rectangle('fill',181,t+11,16,10,2)
    box(188,t+14,2,5,face,1)
end

-- A strip beside the button of the hidden panel, with its lower edge at `y`.
local function strip(y,first,second)
    local h=second and 54 or 32
    area('body',-86,y-h,192,h)
    box(-86,y-h,192,h,well)
    text(first,-82,y-h+16,184,16,gold)
    if second then text(second,-82,y-16,184,16,paper) end
end

-- Results that could not be written, below the place of that button.
local function unsaved()
    box(-86,34,192,32,well)
    text(scoreboard.unsaved(),-82,50,184,16,gold)
end

-- Where the panel itself does not stand: on the page that ends a run, in the menus, and in games it takes no part in.
function panel.aside(held)
    local why,what=auto.aside()
    local lost=scoreboard.unsaved()
    if not why and not lost then return end
    hover,down=panel.hit(love.mouse.getPosition()),held
    local w,h=g.getDimensions()
    local u=layout.unit()
    g.push('all'); g.origin(); g.setShader()
    left,top,scale=w-118*u,h/2-18*u,u
    g.translate(left,top); g.scale(u)
    used=0
    if why then strip(-8,why,what) end
    if auto.between() then
        button('hold',auto.running() and '暂停' or '继续',-86,-2,94,blue,not auto.running() and not auto.resumable())
        button('mode','取消',12,-2,94)
    end
    if lost then unsaved() end
    g.pop()
end

function panel.draw(plan,held)
    if not starts[G.GAME] then starts[G.GAME]=love.timer.getTime() end
    local label=not plan and guide.waitingLabel()
    displayed=plan
    hover,down=panel.hit(love.mouse.getPosition()),held
    used=0
    left,top,scale=position()
    local told=notice() or words()
    local warning=plan and (plan.warning or plan.shop and (hidden or told or guide.saveFailed or layout.failed or modes.failed) and plan.terms)
    if warning and (not hidden or guide.visible) then
        local w,h=g.getDimensions()
        local u=layout.unit()
        -- Packs deal the hand across the middle. Use the space to the
        -- left of the remaining-choice counter instead of covering targets.
        local width,x,y=320,.56,.37
        if plan.pack then width,x,y=204,.35,.92
        elseif plan.shop then
            -- Leave the raised offer's price and confirmation button clear.
            width,x,y=280,.414,.29
            local half=width*u/2
            if not hidden and top<h*y+18*u and top+height()*scale>h*y-18*u
                and left<w*x+half and left+212*scale>w*x-half then
                -- The far edge clears even a 150% panel covering the shelf.
                x=1-(half+8*u)/w
            end
        end
        g.push(); g.translate(w*x,h*y); g.scale(u)
        box(-width/2,-18,width,36,well)
        text(warning,6-width/2,0,width-12,21,gold)
        g.pop()
    end
    g.translate(left,top); g.scale(scale)
    if not guide.enabled or hidden then
        button(guide.enabled and 'restore' or 'open',guide.enabled and '显示面板' or '开启助手',0,0,110,blue)
        local message,second,below=guide.enabled and notice(true)
        if guide.enabled and not message then
            message,second,below=words(guide.visible and not plan and not label)
            message=message or auto.running() and (guide.more()=='rollout' and '推演中' or auto.kind()=='series' and '持续运行' or '自动运行')..'  F10 停止'
                or guide.reason and guide.hint or following(plan)
                or plan and not plan.shop and plan.terms
        end
        -- What to do goes below the reason, also where the box of the decision is what gives the reason.
        below=below and guide.visible
        if message then strip(guide.visible and not below and -46 or -8,message,second) end
        if scoreboard.unsaved() then area('body',-86,34,192,32); unsaved() end
        if guide.enabled and guide.visible then
            if service.experimental then
                area('body',-62,0,56,28)
                box(-62,0,56,27,well)
                text('实验性',-60,13,52,16,grey)
            end
            local up=below and 34 or 0
            area('body',-86,-44-up,192,38)
            g.translate(-96,-108-up)
            decision(plan,label)
        elseif guide.saveFailed or modes.failed then text('设置未保存',0,scoreboard.unsaved() and 83 or 47,110,16,gold) end
        return
    end
    local h=height()
    area('body',0,0,212,h)
    shell(0,0,212,h,base); shell(2,2,208,h-7,rim); shell(4,4,204,h-11,slate)
    area('drag',4,4,138,36)
    g.setColor(layout.locked and grey or gold)
    for i=0,2 do g.rectangle('fill',13+3*i,15+4*i,21-i*6,3) end
    text('JimboPilot',40,service.experimental and 16 or 21,98,21,paper,true)
    if service.experimental then text('实验性',40,34,98,16,grey,true) end
    button('expand',full and '收起' or '展开',146,9,56,blue)
    summary(plan,label)
    if full then
        if page=='controls' then controls()
        elseif page=='auto' then autopage.draw(text,button,strategy,panel)
        elseif page=='results' then scoreboard.draw(text,button,panel)
        elseif page=='fields' then fieldSettings()
        else details(plan) end
    end
    footer(h-39)
end
return panel
