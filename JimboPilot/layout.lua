-- Store only the panel's geometry and per-view display choices, never game state.
local file = 'jimbopilot-layout'
local layout = {zoom=10,locked=false,fields={'11111','11111'}}
-- Coordinates are ten-thousandths of free space. 10001 keeps the initial
-- title at the same height in compact and full view until the player moves it.
local anchorX,anchorY,drag
local saved = love.filesystem.read(file)
if saved then
    local x,y,z,locked,a,b = saved:match('^(%d+) (%d+) (%d+) ([01]) ([01]+) ([01]+)$')
    if x and tonumber(x)<=10000 and tonumber(y)<=10001 and tonumber(z)>=8 and tonumber(z)<=15 and #a==5 and #b==5 then
        anchorX,anchorY = tonumber(x),tonumber(y)
        layout.zoom,layout.locked = tonumber(z),locked=='1'
        layout.fields[1],layout.fields[2] = a,b
    end
end

function layout.save()
    local value = ('%d %d %d %d %s %s'):format(anchorX or 10000,anchorY or 10001,layout.zoom,
        layout.locked and 1 or 0,layout.fields[1],layout.fields[2])
    layout.failed = not love.filesystem.write(file,value)
end

-- The fields of a view with this one turned on or off.
function layout.flip(bits,index)
    local value = bits:sub(index,index)=='1' and '0' or '1'
    return bits:sub(1,index-1)..value..bits:sub(index+1)
end

function layout.toggle(view,index)
    layout.fields[view] = layout.flip(layout.fields[view],index)
    layout.save()
end

function layout.reset()
    anchorX,anchorY,layout.zoom,layout.locked = nil,nil,10,false
    layout.save()
end

function layout.unit()
    local w,h = love.graphics.getDimensions()
    return math.min(w/1280,h/720)
end

local function snap(pixel,limit,margin)
    if pixel<margin*2.4 then return margin end
    if pixel>limit-margin*2.4 then return limit-margin end
    return pixel
end

-- Keep a fraction of the usable travel, so snapped edges survive a resize.
local function travel(height)
    local w,h = love.graphics.getDimensions()
    local unit = layout.unit()
    local scale = unit*layout.zoom/10
    return w-212*scale,h-height*scale,unit*10,scale
end

function layout.position(height)
    local w,h,m,s = travel(height)
    if drag then
        local x,y = love.mouse.getPosition()
        return snap(x-drag.x,w,m),snap(y-drag.y,h,m),s
    end
    local x = m+(w-2*m)*(anchorX or 10000)/10000
    local y = anchorY and anchorY<=10000 and m+(h-2*m)*anchorY/10000
        or math.min(h-m,love.graphics.getHeight()/2-14.8*m)
    return x,y,s
end

function layout.start(x,y,height)
    local l,t = layout.position(height)
    drag={x=x-l,y=y-t,startX=x,startY=y}
end

function layout.finish(x,y,height)
    if not drag then return end
    if x and (x~=drag.startX or y~=drag.startY) then
        local w,h,m = travel(height)
        anchorX = math.floor(10000*(snap(x-drag.x,w,m)-m)/(w-2*m)+0.5)
        anchorY = math.floor(10000*(snap(y-drag.y,h,m)-m)/(h-2*m)+0.5)
        layout.save()
    end
    drag=nil
end

function layout.dragging() return drag~=nil end
return layout
