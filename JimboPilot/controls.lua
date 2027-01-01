local speed, guidance, environment, service = ...
local g = love.graphics
local panel = assert(SMODS.load_file('panel.lua'))(speed,guidance,environment,service)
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

local function mark(node,scale,color,neighbor,anchor,move,cover)
    if node.REMOVED or not node.states.visible or node.VT.w<=0 then return end
    local x,y,w,h,r = project(node)
    -- The pack's Use node extends behind the card. Only the exposed
    -- strip below the card can receive a player's click.
    if cover then
        local _,cy,_,ch=project(cover)
        local hidden=math.max(0,cy+ch/2-(y-h/2))
        if hidden>=h then return end
        y,h=y+hidden/2,h-hidden
    end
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
    if not move and not anchor and node.area
        and (node.area==G.shop_jokers or node.area==G.shop_vouchers or node.area==G.shop_booster or node.area==G.jokers
            or node.area==G.consumeables) then
        x=x-w/2+10*scale
        y=math.max(y,h/2+25*scale)
    end
    g.push()
    if anchor=='right' then g.translate(x+w/2+13*scale,y); g.rotate(math.pi/2)
    elseif move then
        local above=y-h/2-13*scale
        if color==gold and above<11*scale then
            -- Keep the arrow beside the raised top corner, away from the
            -- sell button at mid-height and the tooltip below the card.
            local side=move.from<move.to and -1 or 1
            local offset=w/2+h/2*math.abs(math.sin(r))+16*scale
            g.translate(x+side*offset,11*scale)
        else g.translate(x,math.max(11*scale,above)) end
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
    local moves=plan.moves
    if moves and not moves.done then
        if moves.ready then
            local cards=moves.cards
            mark(moves.card,scale,gold,cards[moves.from+1],nil,moves)
            mark(cards[moves.to],scale,mint,cards[moves.to+1],nil,moves)
        end
        return
    end
    if plan.pack and plan.item then
        if plan.wrong then mark(plan.wrong,scale,red) end
        mark(plan.item,scale,plan.item.highlighted and mint or gold)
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
    if plan.node then
        mark(plan.node,scale,gold,nil,(plan.kind=='use' or plan.pack) and 'right',nil,plan.pack and plan.item)
    end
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

-- The native controller has one left press/release slot per update. In a
-- mixed pump keep the first pair and let the controller perform the click
-- or drag at its usual boundary, with its usual locks. Never replay a tap.
local collision = Controller.get_cursor_collision
local mixedQueue,pressed
local function atPress(c,x,y)
    local unit=G.TILESCALE*G.TILESIZE
    collision(c,{x=x/unit,y=y/unit})
    c:set_cursor_hover()
    return c.cursor_hover.target
end
local left = Controller.L_cursor_press
function Controller:L_cursor_press(...)
    if not mixedQueue or self.L_cursor_queue~=mixedQueue then return left(self,...) end
    local previous=self.hovering.target
    -- A menu or changed scene must not redirect the press to a new object.
    self.hovering.target=self.cursor_hover.target==pressed and pressed or G.ROOM
    local result=left(self,...)
    self.hovering.target=previous
    mixedQueue,pressed=nil,nil
    return result
end
function Controller:get_cursor_collision(cursor)
    local queued=self.L_cursor_queue
    if mixedQueue and queued==mixedQueue then
        local unit=G.TILESCALE*G.TILESIZE
        return collision(self,{x=queued.x/unit,y=queued.y/unit})
    end
    if not self.HID.controller and not self.dragging.target and (held[1] or panel.hit(love.mouse.getPosition())) then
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

-- The game defers only its last mouse press. Look ahead within this pump
-- when the table comes first: a pure game batch goes to the original loop
-- unchanged, including touch and its release-before-press ordering.
local poll,press = love.event.poll,love.mousepressed
local pending,first,last={},1,0
local panelInput,panelPress
local function lookAhead(nextEvent)
    while true do
        local name,x,y,b,d,e,f=nextEvent()
        if not name then return end
        last=last+1
        local row=pending[last] or {}
        pending[last]=row
        row[1],row[2],row[3],row[4],row[5],row[6],row[7]=name,x,y,b,d,e,f
        if name=='mousepressed' and panel.hit(x,y) then return true end
    end
end
local function readEvent(nextEvent)
    if first>last then return nextEvent() end
    local row=pending[first]
    first=first+1
    local name,x,y,b,d,e,f=unpack(row,1,7)
    for i=1,7 do row[i]=nil end
    return name,x,y,b,d,e,f
end
function love.mousepressed(x,y,b,...)
    if panelPress then
        if b==1 then panel.press(panelPress,x,y,love.mouse.isDown(b)) end
    elseif held[b]~='extra' then return press(x,y,b,...) end
end
local function tablePress(x,y,b,d,e,f)
    local c=G.CONTROLLER
    if b==1 and mixedQueue and pressed~=G.ROOM then
        held[b]='extra'
        love.handlers.mousepressed(x,y,b,d,e,f)
        return
    end
    local previous=c.hovering.target
    local target=atPress(c,x,y)
    c.hovering.target=target
    love.handlers.mousepressed(x,y,b,d,e,f)
    c.hovering.target=previous
    if b==1 and c.L_cursor_queue then
        mixedQueue,pressed=c.L_cursor_queue,target
        JimboPilot.step.blockInput(target)
    end
end
local function events(nextEvent)
    while true do
        local name,x,y,b,d,e,f=readEvent(nextEvent)
        if name~='mousepressed' then return name,x,y,b,d,e,f end
        local id=panel.hit(x,y)
        held[b]=id~=nil
        if id then
            panelPress,panelInput=id,true
            love.handlers.mousepressed(x,y,b,d,e,f)
            panelPress=nil
        else
            JimboPilot.step.blockInput()
            if not panelInput and last==0 and not d and speed.visible() then panelInput=lookAhead(nextEvent) end
            if not panelInput or d then return name,x,y,b,d,e,f end
            tablePress(x,y,b,d,e,f)
        end
    end
end
function love.event.poll()
    panelInput,first,last=false,1,0
    mixedQueue,pressed=nil,nil
    return events,poll()
end

local release = love.mousereleased
function love.mousereleased(x,y,b,...)
    local owned = held[b]
    held[b] = nil
    if owned then
        if owned=='extra' then return end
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
