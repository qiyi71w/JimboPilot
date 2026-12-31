local speed,guide,environment,service = ...
local step = JimboPilot.step
local layout = assert(SMODS.load_file('layout.lua'))()
local g,utf8 = love.graphics,require('utf8')
local base,rim,slate = {0.065,0.09,0.10},{0.39,0.48,0.49},{0.18,0.25,0.28}
local well,key,hot = {0.10,0.14,0.16},{0.25,0.35,0.38},{0.10,0.38,0.50}
local paper,gold,mint = {1,1,0.97},{1,0.81,0.28},{0.37,1,0.77}
local red,grey,blue = {1,0.48,0.44},{0.77,0.86,0.86},{0.025,0.38,0.65}
local panel = {base=base,gold=gold,mint=mint,red=red,unit=layout.unit,cancelDrag=layout.finish}
local full,hidden,page,fieldView = false,false,'controls',1
local fields = {'进度','计时','耗时','战绩','速度'}
local starts=setmetatable({},{__mode='k'})
local areas,used,hover,down = {},0
local detailPage = 1
local displayed,left,top,scale

local function height() return full and 328 or 204 end
local function shown(view,index) return layout.fields[view]:sub(index,index)=='1' end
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
    if not scale or not speed.visible() then return end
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
    if layout.dragging() then return end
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
    elseif id=='controls' or id=='details' or id=='fields' then page=id; detailPage=1
    elseif id=='prev' then detailPage=detailPage-1
    elseif id=='next' then detailPage=detailPage+1
    elseif id=='view' then fieldView=3-fieldView
    elseif type(id)=='number' then layout.toggle(fieldView,id)
    elseif id=='1' or id=='4' or id=='native' then speed.request(tonumber(id) or id) end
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

local function decision(plan,label)
    box(10,64,192,38,well)
    if plan and (plan.kind=='select' or plan.kind=='skip' or plan.kind=='cash') and not plan.ready then
        label,plan=plan.label,nil
    end
    if not plan then
        local status=guide.status or '等待就绪'
        if label and G.STATE==G.STATES.BLIND_SELECT and utf8.len(label)>7 then
            text(label,16,83,138,19,paper,true)
            text('等待',158,83,38,16,gold)
        elseif label then
            text(label,16,83,100,19,paper,true)
            text(status,120,83,76,16,gold)
        else
            local waiting=status=='等待就绪' or status=='等待建议' or status=='正在启动推理包' or status=='推理包已连接'
            text(status,16,83,180,17,waiting and grey or gold)
        end
    elseif plan.kind=='reorder' then
        text(plan.label,16,83,70,17,paper,true)
        local prompt=plan.ready and (plan.from..(plan.from<plan.to and ' 右移至 ' or ' 左移至 ')..plan.to) or '等待就绪'
        text(prompt,87,83,75,16,plan.ready and grey or gold)
        text(plan.index..'/'..#plan.steps,164,83,32,16)
    elseif plan.pack then
        local n=plan.targets and #plan.targets or 0
        local prompt=not plan.ready and '等待就绪' or plan.cancel and '取消误选' or plan.pick==plan.item and plan.item and '待选'
            or plan.pick and '还差 '..(n-plan.selected)..' 张' or '确认'
        local color=not plan.ready and gold or plan.cancel and red or plan.pick and grey or mint
        text(plan.label,15,83,n>0 and 82 or 111,17,paper,true)
        text(prompt,n>0 and 100 or 129,83,65,16,color)
        if n>0 then text(plan.selected..'/'..n,166,83,30,16,plan.selected==n and mint or grey) end
    elseif plan.kind=='use' then
        local n=#plan.targets
        local prompt,color='点使用',mint
        if not plan.ready then prompt,color='等待就绪',gold
        elseif plan.cancel then prompt,color='取消误选',red
        elseif plan.pick==plan.item then prompt,color='选消耗牌',grey
        elseif plan.pick then prompt,color='还差 '..(n-plan.selected)..' 张',grey end
        text(plan.label,16,83,82,17,paper,true)
        text(prompt,100,83,65,16,color)
        if n>0 then text(plan.selected..'/'..n,166,83,30,16,plan.selected==n and mint or grey) end
    elseif plan.shop then
        local sell=plan.kind=='sell'
        local prompt=not plan.ready and '等待' or plan.cancel and '改选' or plan.pick and '待选' or '确认'
        local color=not plan.ready and gold or plan.cancel and red or plan.pick and grey or mint
        text(plan.label,15,83,sell and 94 or 137,17,paper,true)
        text(prompt,sell and 111 or 155,83,sell and 29 or 40,16,color)
        if sell then text('不可撤销',143,83,54,16,gold) end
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

local function notice(compact)
    if step.status=='单步执行' then
        return love.window.hasFocus() and '单步执行  F10 停止' or '单步暂停  F10 停止'
    elseif step.status=='已停止' and guide.status~='已停止' then return '已停止，手动操作'
    elseif step.pending then return compact and '待确认，勿重复提交' or '等待游戏确认，请勿重复提交' end
end

local function summary(plan,label)
    local view=full and 2 or 1
    local game=G.GAME
    local active=step.status=='单步执行'
    text(active and '单步' or '手动',13,52,36,16,active and mint or grey,true)
    if shown(view,1) then text('底注 '..game.round_resets.ante..'  回合 '..game.round,52,52,85,16,grey) end
    if shown(view,2) then
        local seconds=math.floor(love.timer.getTime()-starts[game])
        text(('%02d:%02d'):format(math.floor(seconds/60),seconds%60),142,52,58,17)
    end
    decision(plan,label)
    local record=shown(view,4)
    local message=notice(record)
    if not message then
        if guide.saveFailed or layout.failed then message='设置未保存'
        elseif plan and plan.shop then message=plan.terms end
    end
    if message then text(message,12,118,record and 106 or 188,16,gold)
    elseif guide.hint then text(guide.hint,12,118,record and 106 or 188,16,grey) end
    if record then text('战绩 暂不可用',123,118,77,16,grey) end
    if speed.pending then
        text('就绪后 '..(speed.pending=='native' and '原版' or speed.pending..'×'),12,141,90,16,gold)
    elseif shown(view,3) and (plan or label) and guide.elapsed then
        text(('耗时 %.2f 秒'):format(guide.elapsed),12,141,90,16,grey)
    end
    if shown(view,5) then
        text(environment.supported and speed.reason or (speed.override and '速度 ' or '原版 ')..speed.current()..'×',106,141,94,16,grey)
    end
end

local function controls()
    button('guide',guide.visible and '隐藏指引' or '显示指引',10,156,66)
    button('start','单步',80,156,52,blue,not displayed or not displayed.executor or step.pending or step.status=='单步执行')
    button('analyze',service.stopped and '重试连接' or '重新分析',136,156,66,nil,not environment.supported or step.pending)
    button('hide','隐藏面板',10,188,66)
    button('stop','停止',80,188,52)
    button('close','关闭助手',136,188,66)
    local active=speed.override or 'native'
    button('1','1×',10,220,50,active==1 and mint,not speed.supported)
    button('4','4×',64,220,50,active==4 and mint,not speed.supported)
    button('native','恢复原版',118,220,84,active=='native' and mint,not speed.supported)
    button('minus','缩小',10,252,47,nil,layout.locked or layout.zoom==8)
    text(layout.zoom*10 ..'%',59,265,46,16)
    button('plus','放大',107,252,47,nil,layout.locked or layout.zoom==15)
    button('reset','复位',158,252,44)
end

local function fieldSettings()
    button('view',fieldView==1 and '精简字段' or '完整字段',10,156,94,blue)
    for i,name in ipairs(fields) do
        local on=shown(fieldView,i)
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
local function selectionHint(plan)
    if not plan.ready then return '等待就绪' end
    local card=plan.cancel or plan.pick
    if not card then return end
    if guide.visible then
        if plan.cancel then return plan.pack and '先取消误选' or '取消红叉标出的牌' end
        return '选择金框标出的牌'
    end
    local action=plan.cancel and '取消选择' or '选择'
    local unit=card.area==G.hand and '张手牌' or plan.kind=='open' and '个卡包' or '张包内牌'
    for i,c in ipairs(card.area.cards) do
        if c==card then return action..'第 '..i..' '..unit end
    end
end

local function details(plan)
    local d=plan and plan.details
    if not d and plan and plan.pack then
        text(plan.label,12,175,188,17)
        text(plan.kind=='open' and '余额 $'..G.GAME.dollars or '还可选择 '..plan.pack.choices..' 次',12,199,188,16)
        local hint=selectionHint(plan) or guide.visible and '点击金框中的按钮'
            or plan.kind=='pass' and '点击跳过按钮' or plan.kind=='open' and '点击打开按钮'
            or '点击所选牌下方的按钮'
        text(hint,12,223,188,17)
        return
    end
    if not d and plan and plan.kind=='use' then
        local nextStep=not plan.ready and '等待就绪' or plan.cancel and '取消多选的手牌'
            or plan.pick==plan.item and '选择库存中的消耗牌' or plan.pick and '继续选择手牌' or '点击使用按钮'
        text(nextStep,12,197,188,17)
        if plan.warning then text(plan.warning,12,222,188,16,gold) end
        return
    end
    if not d then
        if plan and plan.kind=='reorder' then
            text(plan.ready and ('第 '..plan.from..' 位拖到第 '..plan.to..' 位') or '等待就绪',12,197,188,17)
            return
        end
        if plan and plan.shop then
            text(plan.label,12,175,188,17)
            text('余额 $'..G.GAME.dollars..'   下限 $'..G.GAME.bankrupt_at,12,199,188,16)
            text(not plan.ready and '等待就绪' or plan.cancel and '先取消误选' or plan.pick and '选中目标牌'
                or '点击'..plan.buttonLabel,12,223,188,17)
            return
        end
        local step=plan and (not plan.ready and '等待就绪'
            or plan.kind=='cash' and '点击'..localize('b_cash_out')..'按钮'
            or plan.kind=='select' and '点击选择按钮'
            or plan.kind=='skip' and '点击跳过盲注按钮'
            or selectionHint(plan) or '点击'..plan.label..'按钮')
        if step then text(step,12,197,188,17) end
        return
    end
    if not pages[d] then pages[d],detailPage=rows(d),1 end
    local detailRows=pages[d]
    local count=math.ceil(#detailRows/4)
    for i=1,4 do
        local line=detailRows[(detailPage-1)*4+i]
        if line then text(line,14,145+i*23,184,16,paper,true) end
    end
    if count>1 then
        button('prev','上一页',10,252,65,nil,detailPage==1)
        text(detailPage..'/'..count,76,265,60,16)
        button('next','下一页',137,252,65,nil,detailPage==count)
    end
end

local function footer(y)
    if full then
        button('controls','控制',10,y,46,page=='controls' and blue)
        button('details','详情',60,y,46,page=='details' and blue)
        button('fields','字段',110,y,46,page=='fields' and blue)
    else button('hide','隐藏面板',10,y,145,well) end
    if hover=='lock' then
        box(10,y,146,28,well)
        text(layout.locked and '解锁位置和缩放' or '锁定位置和缩放',14,y+13,137,16)
    end
    local face,t=button('lock',nil,160,y,42,layout.locked and gold)
    local x=layout.locked and 176 or 186
    g.setColor(face==gold and well or paper); g.setLineWidth(2.5)
    g.line(x,t+12,x,t+6,x+2,t+4,x+8,t+4,x+10,t+6,x+10,t+10)
    g.rectangle('fill',173,t+11,16,10,2)
    box(180,t+14,2,5,face,1)
end

function panel.draw(plan,held)
    if not starts[G.GAME] then starts[G.GAME]=love.timer.getTime() end
    local label=not plan and guide.waitingLabel()
    displayed=plan
    hover,down=panel.hit(love.mouse.getPosition()),held
    used=0
    left,top,scale=position()
    local warning=plan and plan.warning
    if plan and plan.shop and (hidden or notice() or guide.saveFailed or layout.failed) then warning=plan.terms end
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
        local message=guide.enabled and notice()
        if message then
            local top=guide.visible and -78 or -40
            area('body',-86,top,192,32)
            box(-86,top,192,32,well)
            text(message,-82,top+16,184,16,gold)
        end
        if guide.enabled and guide.visible then
            area('body',-86,-44,192,38)
            g.translate(-96,-108)
            decision(plan,label)
        elseif guide.saveFailed then text('设置未保存',0,47,110,16,gold) end
        return
    end
    local h=height()
    area('body',0,0,212,h)
    shell(0,0,212,h,base); shell(2,2,208,h-7,rim); shell(4,4,204,h-11,slate)
    area('drag',4,4,138,36)
    g.setColor(layout.locked and grey or gold)
    for i=0,2 do g.rectangle('fill',13+3*i,15+4*i,21-i*6,3) end
    text('JimboPilot',40,21,98,21,paper,true)
    button('expand',full and '收起' or '展开',146,9,56,blue)
    summary(plan,label)
    if full then
        if page=='controls' then controls()
        elseif page=='fields' then fieldSettings()
        else details(plan) end
    end
    footer(h-39)
end
return panel
