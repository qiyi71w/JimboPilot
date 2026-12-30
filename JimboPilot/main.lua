local speed = assert(SMODS.load_file('speed.lua'))()
local scene = assert(SMODS.load_file('scene.lua'))(speed)
local guidance = assert(SMODS.load_file('guidance.lua'))(scene, speed)
JimboPilot = {speed = speed, guidance = guidance}

local update = love.update
function love.update(dt)
    update(dt)
    speed.update()
    guidance.update()
end

assert(SMODS.load_file('controls.lua'))(speed, guidance)
