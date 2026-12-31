local speed = assert(SMODS.load_file('speed.lua'))()
local scene = assert(SMODS.load_file('scene.lua'))(speed)
local guidance = assert(SMODS.load_file('guidance.lua'))(scene, speed)
local step = assert(SMODS.load_file('step.lua'))(guidance, speed)
JimboPilot = {speed = speed, guidance = guidance, step = step, page = scene.page}

local update = love.update
function love.update(dt)
    update(dt)
    speed.update()
    guidance.update()
    step.update()
end

assert(SMODS.load_file('controls.lua'))(speed, guidance)
