local environment = assert(SMODS.load_file('environment.lua'))()
local speed = assert(SMODS.load_file('speed.lua'))(environment)
local scene = assert(SMODS.load_file('scene.lua'))(speed)
local pipe = assert(SMODS.load_file('pipe.lua'))(SMODS.current_mod.path..'bin/')
local service = assert(SMODS.load_file('service.lua'))(assert(SMODS.load_file('package.lua'))(), pipe)
local guidance = assert(SMODS.load_file('guidance.lua'))(scene, speed, environment)
local record = scene.record
assert(SMODS.load_file('saved.lua'))(record, scene.page)
local step = assert(SMODS.load_file('step.lua'))(guidance, speed, record)
local modes = assert(SMODS.load_file('modes.lua'))()
local advice = assert(SMODS.load_file('advice.lua'))(guidance, service, scene.page, record, modes)
local tally = assert(SMODS.load_file('tally.lua'))()
local results = assert(SMODS.load_file('results.lua'))(record, guidance, advice, service, environment, scene.page.encode)
local series = assert(SMODS.load_file('series.lua'))(results, tally, modes, service, scene.page.encode)
local auto = assert(SMODS.load_file('auto.lua'))(guidance, speed, record, step, service, modes, advice, series, environment)
JimboPilot = {speed = speed, guidance = guidance, step = step, service = service, page = scene.page, record = record, advice = advice,
    auto = auto, results = results, series = series}
guidance.setSource(advice.request, service.text, advice.follow)

local update = love.update
function love.update(dt)
    update(dt)
    record.update()
    speed.update()
    -- Before the step: a package that failed withdraws its grant in this same frame.
    service.update(environment.supported and guidance.enabled and (speed.playing() or auto.between()) and G.GAME.stake)
    advice.update()
    guidance.update()
    auto.update()
    step.update()
    results.update()
    series.update()
end

local scoreboard = assert(SMODS.load_file('scoreboard.lua'))(results, tally)
assert(SMODS.load_file('controls.lua'))(speed, guidance, environment, service, modes, scoreboard)
