local speed, guidance = ...
local g = love.graphics
local base, rim, slate = {0.065,0.09,0.10}, {0.39,0.48,0.49}, {0.18,0.25,0.28}
local well, key, hot = {0.10,0.14,0.16}, {0.25,0.35,0.38}, {0.10,0.38,0.50}
local paper, gold, mint = {1,1,0.97}, {1,0.81,0.28}, {0.37,1,0.77}
local choices = {1, 4, 'native'}
local keys = {
    {10,43,55,'1×'}, {70,43,55,'4×'}, {130,43,74,'恢复原版'},
    {10,122,94,'重新分析'}, {110,122,94,'关闭助手'}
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
    if x < 0 or x >= 214 or y < 0 or y >= 160 then return end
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

local function mark(node,scale)
    g.push(); node:translate_container(); prep_draw(node,1)
    local x,y = g.transformPoint(0,0)
    local right,bottom = g.transformPoint(node.VT.w,node.VT.h)
    g.pop(); g.pop()
    for i,color in ipairs({base,gold}) do
        g.setColor(color); g.setLineWidth((i==1 and 7 or 3)*scale)
        g.rectangle('line',x-4*scale,y-4*scale,right-x+8*scale,bottom-y+8*scale,5*scale)
        local cx = (x+right)/2
        local p = (i==1 and 13 or 9)*scale
        g.polygon('fill',cx-p,y-2*p-7*scale,cx+p,y-2*p-7*scale,cx,y-7*scale)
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
    local target = guidance.target()
    if target then mark(target,scale) end
    g.translate(left,top); g.scale(scale)
    if not guidance.enabled then
        box(108,120,98,33,base); box(110,122,94,26,hover==5 and hot or key)
        text('开启助手',113,135,88,paper)
        if guidance.saveFailed then text('未保存',10,135,94,gold) end
        g.pop(); return
    end
    box(0,0,214,160,base); box(2,2,210,153,rim); box(4,4,206,149,slate)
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
    box(10,83,194,30,well)
    text('手动',13,98,42,paper)
    text(guidance.saveFailed and '设置未保存' or guidance.status,58,98,142,target and mint or gold)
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
    if i == 5 then guidance.toggle()
    elseif i == 4 and speed.supported then guidance.analyze()
    elseif choices[i] then speed.request(choices[i]) end
end

function love.mousereleased(x,y,b,...)
    local panel = held[b]
    held[b] = nil
    if panel or (panel == nil and hit(x,y)) then return end
    return release(x,y,b,...)
end
