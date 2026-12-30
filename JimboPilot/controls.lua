local speed, guidance = ...
local g = love.graphics
local panel = assert(SMODS.load_file('panel.lua'))(speed,guidance)
local base, gold, mint, red = panel.base, panel.gold, panel.mint, panel.red
local colors = {pick=gold, selected=mint, cancel=red}
local held = {}

local function box(x,y,w,h,color)
    g.setColor(color)
    g.rectangle('fill',x,y,w,h,4)
end

local function project(node)
    g.push(); node:translate_container(); prep_draw(node,1)
    local x,y = g.transformPoint(node.VT.w/2,node.VT.h/2)
    local ax,ay = g.transformPoint(node.VT.w,node.VT.h/2)
    g.pop(); g.pop()
    local w = 2*math.sqrt((ax-x)^2+(ay-y)^2)
    return x,y,w,w*node.VT.h/node.VT.w,math.atan2(ay-y,ax-x)
end

local function mark(node,scale,color,neighbor,anchor,move)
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
    -- Shop prices occupy the top centre; raised inventory cards can touch
    -- the top of the screen. Keep the badge beside the price and in view.
    if not move and not anchor and G.STATE==G.STATES.SHOP and node.area
        and (node.area==G.shop_jokers or node.area==G.jokers or node.area==G.consumeables) then
        x=x-w/2+10*scale
        y=math.max(y,h/2+25*scale)
    end
    g.push()
    if anchor=='right' then g.translate(x+w/2+13*scale,y); g.rotate(math.pi/2)
    elseif move then
        local above = y-h/2-13*scale
        g.translate(x,above<11*scale and y+h/2+13*scale or above)
    else g.translate(x,y+(anchor=='bottom' and 1 or -1)*(h/2+13*scale)) end
    g.scale(scale)
    if move and color==gold then
        box(-11,-10,22,20,base)
        if move.from>move.to then g.scale(-1,1) end
        g.setColor(gold); g.setLineWidth(3); g.setLineJoin('bevel')
        g.line(-7,0,6,0); g.line(0,-6,6,0,0,6)
    elseif move then
        local font = G.LANG.font.FONT
        local label = '第 '..move.to..' 位'
        local k = 18/font:getHeight()
        local width = font:getWidth(label)*k
        box(-width/2-6,-11,width+12,22,base)
        g.setColor(mint); g.print(label,font,-width/2,-9,0,k,k)
    elseif color==gold then
        if anchor=='bottom' then g.scale(1,-1) end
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
    if plan.kind=='reorder' then
        if plan.ready then
            local cards=plan.list.area.cards
            mark(plan.card,scale,gold,cards[plan.from+1],nil,plan)
            mark(cards[plan.to],scale,mint,cards[plan.to+1],nil,plan)
        end
        return
    end
    if plan.kind=='use' then mark(plan.item,scale,plan.item.highlighted and mint or gold,nil,'bottom') end
    if plan.shop and plan.card then
        if plan.cancel then mark(plan.cancel,scale,red) end
        mark(plan.card,scale,plan.card.highlighted and mint or gold)
    elseif plan.targets then
        for i,card in ipairs(G.hand.cards) do
            local color = colors[plan.marks[card]]
            if color then mark(card,scale,color,G.hand.cards[i+1]) end
        end
    end
    if plan.node then mark(plan.node,scale,gold,nil,plan.kind=='use' and 'right') end
end

local draw = love.draw
function love.draw()
    draw()
    if not speed.visible() then panel.cancelDrag(); return end
    g.push('all')
    g.origin(); g.setShader()
    local plan = guidance.plan()
    if plan and guidance.visible then markers(plan,panel.unit()) end
    panel.draw(plan,held[1])
    g.pop()
end

local collision = Controller.get_cursor_collision
function Controller:get_cursor_collision(cursor)
    if not self.HID.controller and not self.dragging.target and (held[1] or panel.hit(love.mouse.getPosition())) then
        self.collision_list = EMPTY(self.collision_list)
        self.nodes_at_cursor = EMPTY(self.nodes_at_cursor)
        return
    end
    return collision(self,cursor)
end

local press, release = love.mousepressed, love.mousereleased
function love.mousepressed(x,y,b,...)
    local i = panel.hit(x,y)
    -- Balatro defers press until after the event pump. A same-frame release
    -- may already have run; only a still-down button owns a future release.
    held[b] = nil
    if love.mouse.isDown(b) then held[b] = i ~= nil end
    if not i then return press(x,y,b,...) end
    if b == 1 then panel.press(i,x,y,held[b]) end
end

function love.mousereleased(x,y,b,...)
    local owned = held[b]
    held[b] = nil
    if owned then
        if b == 1 then panel.release(x,y) end
        return
    end
    if owned == nil and panel.hit(x,y) then return end
    return release(x,y,b,...)
end

local wheel = love.wheelmoved
function love.wheelmoved(x,y,...)
    if panel.hit(love.mouse.getPosition()) then return panel.wheel(y) end
    if wheel then return wheel(x,y,...) end
end

local down,up = love.keypressed,love.keyreleased
local keys = {f1='expand',f2='compact',f3='guide',f4='analyze'}
function love.keypressed(k,scan,repeated,...)
    if keys[k] and speed.visible() and guidance.enabled and not G.CONTROLLER.text_input_hook then
        if not repeated then panel.press(keys[k]) end
        held[k]=true
        return
    end
    return down(k,scan,repeated,...)
end

function love.keyreleased(k,...)
    if held[k] then held[k]=nil; return end
    return up(k,...)
end
