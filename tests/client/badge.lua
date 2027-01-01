-- Reads what one frame prints, to see that the panel calls a stake experimental exactly once and always in the same place.
local note=...
local g=love.graphics
local faults,places={},{}
local badge={}

local function printed()
    local rows,native={},g.print
    g.print=function(str,font,x,y,r,sx,sy,...)
        if type(font)=='userdata' and type(str)=='string' then
            -- The glyphs fill about seven tenths of their line.
            local w,h=font:getWidth(str)*(sx or 1),font:getHeight()*(sy or sx or 1)
            local left,top=g.transformPoint(x,y+.15*h)
            local right,bottom=g.transformPoint(x+w,y+.85*h)
            rows[#rows+1]={str,left,top,right,bottom}
        end
        return native(str,font,x,y,r,sx,sy,...)
    end
    coroutine.yield()
    g.print=native
    return rows
end

-- `view` names a shape of the panel, `expected` is how many marks it must have, and the rest are texts that must stand beside it.
function badge.look(label,view,expected,...)
    local rows,marks=printed(),{}
    local function fault(why) faults[#faults+1]=label..': '..why; note('badge',label,why) end
    for _,row in ipairs(rows) do if row[1]=='实验性' then marks[#marks+1]=row end end
    if #marks~=expected then fault(#marks..' marks instead of '..expected) end
    for _,text in ipairs({...}) do
        local found
        for _,row in ipairs(rows) do found=found or row[1]:find(text,1,true) end
        if not found then fault('no '..text) end
    end
    local m=marks[1]
    if not m then return end
    local w,h=g.getDimensions()
    if m[2]<0 or m[3]<0 or m[4]>w or m[5]>h then fault('outside of the window') end
    for _,row in ipairs(rows) do
        if row~=m and row[2]<m[4] and m[2]<row[4] and row[3]<m[5] and m[3]<row[5] then fault('over '..row[1]) end
    end
    local key=view..' '..w..'x'..h
    local at=places[key]
    if at and math.abs(at[2]-m[2])+math.abs(at[3]-m[3])>1 then fault('moved') end
    places[key]=at or m
    note('badge',label,key,#marks,m[2],m[3])
end
function badge.check() assert(not faults[1],table.concat(faults,'; ')) end
return badge
