local speed = ...
local g = love.graphics
local base, rim, slate = {0.065,0.09,0.10}, {0.39,0.48,0.49}, {0.18,0.25,0.28}
local well, key, hot = {0.10,0.14,0.16}, {0.25,0.35,0.38}, {0.10,0.38,0.50}
local paper, gold, mint = {1,1,0.97}, {1,0.81,0.28}, {0.37,1,0.77}
local choices = {1, 4, 'native'}
local labels = {'1×', '4×', '恢复原版'}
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
    if x < 0 or x >= 214 or y < 0 or y >= 84 then return end
    if y >= 43 and y < 72 then
        if x >= 10 and x < 65 then return 1 end
        if x >= 70 and x < 125 then return 2 end
        if x >= 130 and x < 204 then return 3 end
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

local draw = love.draw
function love.draw()
    draw()
    if not speed.visible() then return end
    local left, top, scale = layout()
    local hover = hit(love.mouse.getPosition())
    g.push('all')
    g.origin(); g.translate(left,top); g.scale(scale); g.setShader()
    box(0,0,214,84,base); box(2,2,210,77,rim); box(4,4,206,73,slate)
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
    for i, value in ipairs(choices) do
        local x, width = 10+60*(i-1), i==3 and 74 or 55
        local selected = (speed.override or 'native') == value
        local bg = not speed.supported and well or selected and mint or hover==i and hot or key
        box(x,46,width,26,base); box(x,43,width,26,bg)
        text(labels[i],x+3,56,width-6,bg==mint and well or paper)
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
    if not i then return press(x,y,b,...) end
    held[b] = true
    if b == 1 and i > 0 then speed.request(choices[i]) end
end

function love.mousereleased(x,y,b,...)
    if not held[b] then return release(x,y,b,...) end
    held[b] = nil
end
