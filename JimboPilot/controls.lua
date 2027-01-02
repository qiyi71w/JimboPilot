local speed, guidance, environment, service, modes, scoreboard = ...
local g = love.graphics
local auto = JimboPilot.auto
local panel = assert(SMODS.load_file('panel.lua'))(speed,guidance,environment,service,modes,scoreboard)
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

-- How far the game's card shader brings a point towards the eye. This is the
-- `position` of its dissolve shader, which every card face is drawn with.
local function lean(card,x,y)
    local tilt = card.tilt_var
    if not tilt or G.SETTINGS.reduced_motion then return 0 end
    local w,h = g.getDimensions()
    -- Packs are bigger and tilt less.
    local unit = G.TILESCALE*G.TILESIZE*(card.mouse_damping or 1)
    local mid = math.sqrt(((x-w/2)^2+(y-h/2)^2)/(w*w+h*h))
    local reach = ((x-tilt.mx)^2+(y-tilt.my)^2)/(unit*unit)
    return 0.2*(-0.03-0.3*math.max(0,0.3-mid))*(card.hover_tilt or 0)*reach/(2-mid)
end

-- How many of the 71 columns of a sprite the card fills. All fill 93 of the 95 rows.
local function art(card)
    local set = card.ability.set
    return card.ability.consumeable and 63 or set=='Voucher' and 59 or set=='Booster' and 57 or 69
end

-- The corners clockwise from the top left, and the line around them.
local cx,cy,depth,outline = {},{},{},{}
local function frame(card,scale,color,neighbor)
    if card.REMOVED or not card.states.visible or card.VT.w<=0 then return end
    local x,y,w,h,r = project(card)
    w,h = w*art(card)/71+5*scale,h*93/95+5*scale
    -- Clip to the exposed part of the fan, leaving the next rank readable.
    local visible = w
    local drag = G.CONTROLLER.dragging.target
    if neighbor and neighbor.VT.w>0 and neighbor~=drag and card~=drag then
        local nx,_,nw = project(neighbor)
        visible = math.min(w,math.max(24*scale,nx-nw/2-x+w/2-2*scale))
    end
    local cos,sin = math.cos(r),math.sin(r)
    for i=1,4 do
        local u,v = (i==1 or i==4) and -w/2 or w/2,i<3 and -h/2 or h/2
        cx[i],cy[i] = x+u*cos-v*sin,y+u*sin+v*cos
        depth[i] = lean(card,cx[i],cy[i])
    end
    local k = visible/w
    for i=2,3 do
        local l = i==2 and 1 or 4
        cx[i],cy[i],depth[i] = cx[l]+(cx[i]-cx[l])*k,cy[l]+(cy[i]-cy[l])*k,depth[l]+(depth[i]-depth[l])*k
    end
    -- The picture is then bent like an old screen, by the numbers the game gives its CRT shader.
    local mx,my,crt = g.getWidth()/2,g.getHeight()/2,G.SETTINGS.GRAPHICS.crt*0.003
    for i=1,4 do
        local px,py = (cx[i]-mx)/mx/(1+depth[i]),(cy[i]-my)/my/(1+depth[i])
        cx[i] = mx+mx*px/(1-0.008*crt+0.07*crt*py*py)
        cy[i] = my+my*py/(1-0.008*crt+0.1*crt*px*px)
    end
    local n = 0
    for i=1,4 do
        local p,q = (i+2)%4+1,i%4+1
        local a = 7*scale/math.sqrt((cx[p]-cx[i])^2+(cy[p]-cy[i])^2)
        local b = 7*scale/math.sqrt((cx[q]-cx[i])^2+(cy[q]-cy[i])^2)
        for t=0,1,0.25 do
            local before,after = (1-t)^2*a,t^2*b
            outline[n+1] = cx[i]+before*(cx[p]-cx[i])+after*(cx[q]-cx[i])
            outline[n+2] = cy[i]+before*(cy[p]-cy[i])+after*(cy[q]-cy[i])
            n = n+2
        end
    end
    -- Without other signs on the cards, the width tells red from green too.
    local width = color==red and 4 or color==mint and 2 or 3
    g.setColor(base); g.setLineWidth((width+3)*scale); g.polygon('line',outline)
    g.setColor(color); g.setLineWidth(width*scale); g.polygon('line',outline)
    return x-(w-visible)/2,y,visible,h,r
end

-- A card to move shows which way, and the card in its place the number it will have.
local function move(card,scale,color,neighbor,step)
    local x,y,w,h,r = frame(card,scale,color,neighbor)
    if not x then return end
    local above = y-h/2-13*scale
    g.push()
    if color==gold and above<11*scale then
        -- Keep the arrow beside the raised top corner, away from the
        -- sell button at mid-height and the tooltip below the card.
        local side = step.from<step.to and -1 or 1
        local offset = w/2+h/2*math.abs(math.sin(r))+16*scale
        g.translate(x+side*offset,11*scale)
    else g.translate(x,math.max(11*scale,above)) end
    g.scale(scale)
    if color==gold then
        box(-11,-10,22,20,base)
        if step.from>step.to then g.scale(-1,1) end
        g.setColor(gold); g.setLineWidth(3); g.setLineJoin('bevel')
        g.line(-7,0,6,0); g.line(0,-6,6,0,0,6)
    else
        local font = G.LANG.font.FONT
        local label = '第 '..step.to..' 位'
        local k = 18/font:getHeight()
        local width = font:getWidth(label)*k
        box(-width/2-6,-11,width+12,22,base)
        g.setColor(mint); g.print(label,font,-width/2,-9,0,k,k)
    end
    g.pop()
end

-- Where there is room for an arrow: beyond the edge that a card leaves in view,
-- or beside a button that stands on its own.
local sides = {
    buy='below',redeem='below',open='below',pick='below',buy_use='right',sell='right',use='right',
    select='above',skip='below',reroll_boss='below',cash='left',pass='right',
    play='left',discard='right',reroll='left',leave='left'
}
local function arrow(node,scale,kind)
    if node.REMOVED or not node.states.visible or node.VT.w<=0 then return end
    local x,y,w,h = project(node)
    local side = sides[kind]
    -- The last consumable can stand so close to the edge of a narrow window that its buttons touch it.
    if side=='right' and x+w/2+20*scale>g.getWidth() then
        side,x = kind=='sell' and 'above' or 'below',x+w/2-14*scale
    end
    g.push(); g.translate(x,y)
    if side=='left' then g.translate(-w/2,0); g.rotate(math.pi/2)
    elseif side=='right' then g.translate(w/2,0); g.rotate(-math.pi/2)
    elseif side=='above' then g.translate(0,-h/2); g.rotate(math.pi)
    else g.translate(0,h/2) end
    g.scale(scale)
    g.setColor(base); g.polygon('fill',0,1,14,20,-14,20)
    g.setColor(gold); g.polygon('fill',0,5.5,9,17.5,-9,17.5)
    g.pop()
end

local function markers(plan,scale)
    local moves = plan.moves
    if moves and not moves.done then
        if moves.ready then
            local cards = moves.cards
            move(moves.card,scale,gold,cards[moves.from+1],moves)
            move(cards[moves.to],scale,mint,cards[moves.to+1],moves)
        end
        return
    end
    local card = plan.item or plan.card
    if card then
        -- Of a trade that is the only card to take back. Hand cards have their marks.
        local wrong = plan.wrong or plan.card and plan.cancel
        if wrong then frame(wrong,scale,red) end
        frame(card,scale,card.highlighted and mint or gold)
    end
    if plan.targets then
        for i,target in ipairs(G.hand.cards) do
            local color = colors[plan.marks[target]]
            if color then frame(target,scale,color,G.hand.cards[i+1]) end
        end
    end
    if plan.node then arrow(plan.node,scale,plan.kind) end
end

local draw = love.draw
function love.draw()
    draw()
    if not speed.visible() then panel.cancelDrag(); panel.aside(held[1]); return end
    g.push('all')
    g.origin(); g.setShader()
    local plan = guidance.plan()
    if plan and guidance.visible then markers(plan,panel.unit()) end
    panel.draw(plan,held[1])
    g.pop()
    auto.drawn(plan)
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
    -- Under a menu both can only keep full auto from going on.
    if (k=='f6' or k=='f7' and auto.on()) and guidance.enabled and G.STAGE==G.STAGES.RUN and not G.CONTROLLER.text_input_hook then
        if not repeated then panel.press(k=='f6' and 'mode' or 'hold') end
        held[k]=true
        return
    end
    if keys[k] and (speed.visible() or k=='f4' and auto.between()) and guidance.enabled and not G.CONTROLLER.text_input_hook then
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
