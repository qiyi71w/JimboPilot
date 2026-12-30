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

-- When one pump contains both a panel press and a table press, the last
-- frame's hover is not the native target. Use the current collision result
-- just for native resolution; the controller owns all subsequent hover work.
local panelInput
local left = Controller.L_cursor_press
function Controller:L_cursor_press(...)
    if not panelInput or not self.L_cursor_queue or not self.HID.mouse then return left(self,...) end
    local previous=self.hovering.target
    self.hovering.target=self.cursor_hover.target
    local result=left(self,...)
    self.hovering.target=previous
    return result
end

local collision = Controller.get_cursor_collision
function Controller:get_cursor_collision(cursor)
    if not self.HID.controller and not self.dragging.target and (held[1] or panel.hit(love.mouse.getPosition())) then
        -- A table tap and a panel tap can arrive together. The native press
        -- still needs its own hit test, not the last position over the panel.
        local queued=self.L_cursor_queue
        if queued then
            local unit=G.TILESCALE*G.TILESIZE
            return collision(self,{x=queued.x/unit,y=queued.y/unit})
        end
        self.collision_list = EMPTY(self.collision_list)
        self.nodes_at_cursor = EMPTY(self.nodes_at_cursor)
        return
    end
    return collision(self,cursor)
end

-- The native pump keeps only the last press and delivers it after releases
-- and keys. Consume panel gestures in poll order, leaving the game's press
-- (including its touch handling) to the original pump.
local poll,press = love.event.poll,love.mousepressed
local panelPress
function love.mousepressed(x,y,b,...)
    if not panelPress then return press(x,y,b,...) end
    if b==1 then panel.press(panelPress,x,y,love.mouse.isDown(b)) end
end
local function events(nextEvent)
    while true do
        local name,x,y,b,d,e,f=nextEvent()
        if name~='mousepressed' then return name,x,y,b,d,e,f end
        local id=panel.hit(x,y)
        held[b]=id~=nil
        if not id then
            JimboPilot.step.blockInput()
            return name,x,y,b,d,e,f
        end
        panelPress,panelInput=id,true
        love.handlers.mousepressed(x,y,b,d,e,f)
        panelPress=nil
    end
end
function love.event.poll()
    panelInput=false
    return events,poll()
end

local release = love.mousereleased
function love.mousereleased(x,y,b,...)
    local owned = held[b]
    held[b] = nil
    if owned then
        panelInput=true
        if b == 1 then panel.release(x,y) end
        return
    end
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
    -- The native menu covers the panel. Closing must still revoke the
    -- suspended grant before the player returns to the table.
    if k=='f8' and guidance.enabled and G.STAGE==G.STAGES.RUN and not G.CONTROLLER.text_input_hook then
        if not repeated then guidance.toggle() end
        held[k]=true
        return
    end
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
