local speed, guidance = ...
local g = love.graphics
local base, rim, slate = {0.065,0.09,0.10}, {0.39,0.48,0.49}, {0.18,0.25,0.28}
local well, key, hot = {0.10,0.14,0.16}, {0.25,0.35,0.38}, {0.10,0.38,0.50}
local paper, gold, mint = {1,1,0.97}, {1,0.81,0.28}, {0.37,1,0.77}
local red, grey = {1,0.48,0.44}, {0.75,0.82,0.84}
local colors = {pick=gold, selected=mint, cancel=red}
local choices = {1, 4, 'native'}
local keys = {
    {10,43,55,'1×'}, {70,43,55,'4×'}, {130,43,74,'恢复原版'},
    {10,122,94,'重新分析'}, {110,122,94,'关闭助手'}, {10,158,94,'隐藏指引'}
}
local held = {}

local function layout()
    local w, h = g.getDimensions()
    local scale = math.min(w/1280, h/720)
    return w-222*scale, h/2-146*scale, scale
end

local function hit(x, y)
    if not speed.visible() then return end
    local left, top, scale = layout()
    x, y = (x-left)/scale, (y-top)/scale
    if not guidance.enabled then
        if x>=110 and x<204 and y>=122 and y<151 then return 5 end
        return
    end
    if x < 0 or x >= 214 or y < 0 or y >= 196 then return end
    for i,k in ipairs(keys) do
        if x>=k[1] and x<k[1]+k[3] and y>=k[2] and y<k[2]+29 then return i end
    end
    return 0
end

local function box(x,y,w,h,color)
    g.setColor(color)
    g.rectangle('fill',x,y,w,h,4)
end

local function text(str,x,y,width,color)
    local font = G.LANG.font.FONT
    local natural = font:getWidth(str)
    local k = math.min(22/font:getHeight(), width/natural)
    g.setColor(color)
    g.print(str, font, x+(width-natural*k)/2, y-font:getHeight()*k/2, 0, k,k)
end

local function project(node)
    g.push(); node:translate_container(); prep_draw(node,1)
    local x,y = g.transformPoint(node.VT.w/2,node.VT.h/2)
    local ax,ay = g.transformPoint(node.VT.w,node.VT.h/2)
    g.pop(); g.pop()
    local w = 2*math.sqrt((ax-x)^2+(ay-y)^2)
    return x,y,w,w*node.VT.h/node.VT.w,math.atan2(ay-y,ax-x)
end

local function mark(node,scale,color,neighbor)
    if node.REMOVED or not node.states.visible or node.VT.w<=0 then return end
    local x,y,w,h,r = project(node)
    w,h = w+5*scale,h+5*scale
    -- Clip to the exposed part of the fan, leaving the next rank readable.
    local drag = G.CONTROLLER.dragging.target
    if neighbor and neighbor.VT.w>0 and neighbor~=drag and node~=drag then
        local nx,_,nw = project(neighbor)
        local visible = math.min(w,math.max(24*scale,nx-nw/2-x+w/2-2*scale))
        x,w = x-(w-visible)/2,visible
    end
    g.push(); g.translate(x,y); g.rotate(r)
    g.setColor(base); g.setLineWidth(6*scale)
    g.rectangle('line',-w/2,-h/2,w,h,7*scale)
    g.setColor(color); g.setLineWidth((color==mint and 2 or 3)*scale)
    g.rectangle('line',-w/2,-h/2,w,h,7*scale)
    g.pop()
    g.push(); g.translate(x,y-h/2-13*scale); g.scale(scale)
    if color==gold then
        g.setColor(base); g.polygon('fill',-11,-6,11,-6,0,6)
        g.setColor(color); g.polygon('fill',-7,-4,7,-4,0,3)
    else
        box(-11,-10,22,20,base)
        g.setColor(color); g.setLineWidth(3); g.setLineJoin('bevel')
        if color==mint then g.line(-6,0,-2,4,6,-5)
        else g.line(-5,-5,5,5); g.line(5,-5,-5,5) end
    end
    g.pop()
end

local function markers(plan,scale)
    if plan.targets then
        for i,card in ipairs(G.hand.cards) do
            local color = colors[plan.marks[card]]
            if color then mark(card,scale,color,G.hand.cards[i+1]) end
        end
    end
    if plan.node then mark(plan.node,scale,gold) end
end

local function decision(plan)
    box(10,83,194,30,well)
    if not plan or not plan.targets or guidance.saveFailed then
        text('手动',13,98,42,paper)
        text(guidance.saveFailed and '设置未保存' or guidance.status,58,98,142,plan and mint or gold)
        return
    end
    local n = #plan.targets
    local prompt,color
    if plan.extra>0 then prompt,color = '取消误选 '..plan.extra..' 张',red
    elseif plan.pick then prompt,color = '还差 '..(n-plan.selected)..' 张',grey
    else prompt,color = '已选 '..n..' 张',mint end
    text(plan.label,13,98,38,paper)
    text(prompt,53,98,93,color)
    for i=1,n do
        local x = 200-10*(n-i+1)
        g.setColor(i<=plan.selected and mint or rim)
        g.rectangle(i<=plan.selected and 'fill' or 'line',x,92,6,12,1)
    end
end

local draw = love.draw
function love.draw()
    draw()
    if not speed.visible() then return end
    local left, top, scale = layout()
    local hover = hit(love.mouse.getPosition())
    g.push('all')
    g.origin(); g.setShader()
    local plan = guidance.plan()
    if plan and guidance.visible then markers(plan,scale) end
    g.translate(left,top); g.scale(scale)
    if not guidance.enabled then
        box(108,120,98,33,base); box(110,122,94,26,hover==5 and hot or key)
        text('开启助手',113,135,88,paper)
        if guidance.saveFailed then text('未保存',10,135,94,gold) end
        g.pop(); return
    end
    box(0,0,214,196,base); box(2,2,210,189,rim); box(4,4,206,185,slate)
    box(10,10,194,27,well)
    local current = (speed.override and '速度 ' or '原版 ')..speed.current()..'×'
    text(current,12,23,84,paper)
    local status, color = '完整动画', mint
    if not speed.supported then
        status, color = speed.reason, gold
    elseif speed.pending then
        local nextValue = speed.pending == 'native' and '原版' or speed.pending..'×'
        status, color = '就绪后 '..nextValue, gold
    end
    text(status,97,23,105,color)
    decision(plan)
    if plan and not plan.ready then text('等待就绪',110,171,94,gold)
    elseif guidance.elapsed then text(('手动 %.2f 秒'):format(guidance.elapsed),110,171,94,paper) end
    keys[6][4] = guidance.visible and '隐藏指引' or '显示指引'
    for i,k in ipairs(keys) do
        local x,y,width = k[1],k[2],k[3]
        local selected = (speed.override or 'native') == choices[i]
        local bg = i<5 and not speed.supported and well or selected and mint or hover==i and hot or key
        box(x,y+3,width,26,base); box(x,y,width,26,bg)
        text(k[4],x+3,y+13,width-6,bg==mint and well or paper)
    end
    g.pop()
end

local collision = Controller.get_cursor_collision
function Controller:get_cursor_collision(cursor)
    if not self.HID.controller and not self.dragging.target and hit(love.mouse.getPosition()) then
        self.collision_list = EMPTY(self.collision_list)
        self.nodes_at_cursor = EMPTY(self.nodes_at_cursor)
        return
    end
    return collision(self,cursor)
end

local press, release = love.mousepressed, love.mousereleased
function love.mousepressed(x,y,b,...)
    local i = hit(x,y)
    -- Balatro defers press until after the event pump. A same-frame release
    -- may already have run; only a still-down button owns a future release.
    held[b] = nil
    if love.mouse.isDown(b) then held[b] = i ~= nil end
    if not i then return press(x,y,b,...) end
    if b ~= 1 then return end
    if i == 6 then guidance.toggleMarkers()
    elseif i == 5 then guidance.toggle()
    elseif i == 4 and speed.supported then guidance.analyze()
    elseif choices[i] then speed.request(choices[i]) end
end

function love.mousereleased(x,y,b,...)
    local panel = held[b]
    held[b] = nil
    if panel or (panel == nil and hit(x,y)) then return end
    return release(x,y,b,...)
end
