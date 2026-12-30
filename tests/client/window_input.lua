-- Window probes share the launcher's click/done protocol. Each driver owns
-- its gesture geometry, event log and readiness checks.
local save,wait,frames=...
local dir=os.getenv('HOME')..'/evidence/'
local display,authority=os.getenv('DISPLAY'),os.getenv('XAUTHORITY')

local function center(node)
    local g=love.graphics
    g.push(); g.origin(); node:translate_container(); prep_draw(node,1)
    local x,y=g.transformPoint(node.VT.w/2,node.VT.h/2)
    g.pop(); g.pop(); return x,y
end

local function send(number,event,label)
    event.DISPLAY,event.XAUTHORITY=display,authority
    save('click'..number,JSON.encode(event))
    local path=dir..'done'..number
    wait(label or 'done '..number,function()
        local f=io.open(path)
        if f then f:close(); return true end
    end)
    if event.step then frames(2) end
end

return center,send
