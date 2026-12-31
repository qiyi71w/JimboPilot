-- For the Windows client on a desktop that is not shown. Windows gives no window there the focus. It also reports
-- the pointer as gone after every posted move, which SDL turns into a move to the corner.
local x, y = 0, 0
local moved = love.mousemoved
function love.mousemoved(toX,toY,...)
    if toX==0 and toY==0 then return end
    x, y = toX, toY
    return moved(toX,toY,...)
end
function love.mouse.getPosition() return x, y end
function love.window.hasFocus() return true end
