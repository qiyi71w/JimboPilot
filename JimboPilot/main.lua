local speed = assert(SMODS.load_file('speed.lua'))()
JimboPilot = {speed = speed}

local update = love.update
function love.update(dt)
    update(dt)
    speed.update()
end

assert(SMODS.load_file('controls.lua'))(speed)
