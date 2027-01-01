-- Continuous play: one run after the other. This keeps the plan: how many runs, the one being played and how long it has
-- been played. How many are done the results know. The permission to play is the session of auto.lua and stands in no
-- file, so a plan that is found again does nothing but ask the player.
local results, tally, modes, service, encode = ...
local now = love.timer.getTime
-- Seconds until the clock of the plan is written once more, and until a failed write is tried again.
local CLOCK, RETRY = 60, 5
local series = {}
-- Dice of our own, so that the game's never notice.
local dice = love.math.newRandomGenerator(os.time(), math.floor(now()*1e6)%2^32)
-- The plan of this profile: its `id`, the name of the `run` it stands in, `goal` runs or 0 for no end, the `seconds`
-- played, and whether this run is the `last` one all the same.
local plan, profile
-- Whether it is being played, and the results by which one that waits was last looked at.
local held, looked
-- When something is to be written again, and a file of a plan that is over but could not be removed.
local due, waste

local function path(n) return 'JimboPilot/plan-'..n..'.jsonl' end
local function name(text) return type(text) == 'string' and #text == 16 and not text:find('%X') end
-- The plan of a line, or nil if it is none.
local function parse(line)
    local ok, p = pcall(JSON.decode,line)
    if not ok or type(p) ~= 'table' or p.v ~= 1 or not name(p.id) or not name(p.run) then return end
    local goal, seconds = p.goal, p.seconds
    if type(goal) ~= 'number' or goal < 0 or goal > 1e6 or goal%1 ~= 0 then return end
    if type(seconds) ~= 'number' or not (seconds >= 0 and seconds < math.huge) or type(p.last) ~= 'boolean' then return end
    return {id=p.id,run=p.run,goal=goal,seconds=seconds,last=p.last}
end

-- The file is only added to, each line in full and with a line break of its own. A write that is broken off leaves the
-- plan as it was.
local function write()
    love.filesystem.createDirectory('JimboPilot')
    local good = love.filesystem.append(path(profile),'\n'..encode{v=1,id=plan.id,run=plan.run,goal=plan.goal,seconds=math.floor(plan.seconds),last=plan.last})
    plan.noted = good and math.floor(plan.seconds) or nil
    series.failed, due = not good, now()+(good and CLOCK or RETRY)
end
local function remove()
    local file = path(profile)
    waste = love.filesystem.getInfo(file) and not love.filesystem.remove(file) and file or nil
    due = now()+RETRY
end

-- The plan that waits or is being played. Its file is read when the profile is first seen.
function series.plan()
    if profile ~= G.SETTINGS.profile then
        profile, plan, held, looked, series.failed, series.damaged = G.SETTINGS.profile, nil, nil, nil, nil, nil
        local text = love.filesystem.read(path(profile))
        if text then
            for line in text:gmatch('[^\n]+') do plan = parse(line) or plan end
            series.damaged = not plan
        end
    end
    -- The client ended before it could put the plan away, or the player finished its last run without an answer.
    if plan and not held then
        local rows = results.entries()
        if rows ~= looked then
            looked = rows
            if series.complete() then series.drop() end
        end
    end
    return plan
end

-- The sums of its runs.
local counted, whose, sum
function series.sum()
    local rows = results.entries()
    if counted ~= rows or whose ~= plan.id then
        counted, whose, sum = rows, plan.id, tally.sum(tally.select(rows,{plan=plan.id}))
    end
    return sum
end
local function done() local s = series.sum(); return s.won+s.lost end

-- Whether no other run is to follow. `over`: the run at hand has ended.
function series.complete(over)
    if plan.goal > 0 and done() >= plan.goal then return true end
    if not plan.last or over then return plan.last end
    for _,one in ipairs(results.entries()) do if one.id == plan.run then return one.result ~= nil end end
    return false
end

function series.progress() return '已完成 '..done()..(plan.goal > 0 and '/'..plan.goal or '')..' 局' end
-- Runs in an hour of play, or nil before the first is done.
function series.rate()
    local n = done()
    return n > 0 and plan.seconds > 0 and n*3600/plan.seconds or nil
end
function series.trouble()
    if series.failed then return '持续计划未保存，会自动重试' end
    if series.damaged then return '持续计划读不出，已忽略' end
end

-- The run at hand is the one the plan stands in from now on.
function series.join()
    held, plan.run = true, G.GAME.jimbopilot
    results.join(plan.id)
    write()
end
function series.begin()
    series.plan()
    remove()
    local p = modes.plan
    plan = {id=('%08x%08x'):format(dice:random(0,2^32-1),dice:random(0,2^32-1)),goal=p.endless and 0 or p.goal,seconds=0,last=false}
    series.damaged, waste = nil, nil
    series.join()
end
function series.drop()
    plan, held, series.failed = nil, nil, nil
    remove()
end
-- It waits for the player from now on.
function series.leave() held, looked = nil, nil end
-- Ends the plan with the run at hand, or no longer.
function series.finish()
    plan.last = not plan.last
    write()
end
function series.tick(seconds)
    plan.seconds = plan.seconds+seconds
    if now() >= due then write() end
end
function series.update()
    if waste and now() >= due then
        waste, due = not love.filesystem.remove(waste) and waste or nil, now()+RETRY
    end
end

-- The highest difficulty that the profile has reached with a deck, as the game offers it for a new run.
local function highest(deck)
    local own = G.PROFILES[G.SETTINGS.profile]
    local usage, best = own.deck_usage[deck.key] or {wins_by_key={}}, 1
    for i,stake in ipairs(G.P_CENTER_POOLS.Stake) do
        if own.all_unlocked or SMODS.check_applied_stakes(stake,usage) then best = i end
    end
    return best
end
local function decks()
    local list = {}
    for _,deck in ipairs(G.P_CENTER_POOLS.Back) do if deck.unlocked then list[#list+1] = deck end end
    return list
end
-- Which of these decks comes next.
function series.draw(list) return list[dice:random(#list)] end
-- The deck and the difficulty of the next run, and whether the package plays that. There is one draw and no second.
function series.choose()
    local deck, stake = G.GAME.selected_back.effect.center, G.GAME.stake
    if modes.plan.deck == 'random' then
        deck = series.draw(decks())
        stake = highest(deck)
    end
    return deck, stake, service.accepts(stake)
end
-- The decks that could come up although the package does not play them.
function series.missing()
    local list = {}
    for _,deck in ipairs(decks()) do if not service.accepts(highest(deck)) then list[#list+1] = deck end end
    return list
end

-- The game begins a run in steps of its own: a wipe, then the old run goes, then the new one is there. Up to the last one
-- the deal can be taken back. `args` is what the game hands back at that step.
local deal
function series.deal(deck, stake, begun)
    deal = {args={stake=stake},begun=begun,back=G.GAME.viewed_back,queues={}}
    -- The game clears these at once. They hold what the page of a win still needs to go on to the payout.
    for key,queue in pairs(G.E_MANAGER.queues) do deal.queues[key] = {unpack(queue)} end
    G.GAME.viewed_back = Back(deck)
    G.FUNCS.start_run(nil,deal.args)
end
function series.revoke()
    if deal then deal.void = true end
end

local delete, start = Game.delete_run, Game.start_run
-- The old run goes together with the coming of the new one, so that there is no moment without either.
function Game:delete_run(...)
    if deal and not deal.reached then deal.reached = true; return end
    return delete(self,...)
end
function Game:start_run(args, ...)
    local d = deal
    if not d or args ~= d.args then return start(self,args,...) end
    deal = nil
    if d.void then
        G.GAME.viewed_back = d.back
        for key,kept in pairs(d.queues) do
            local queue, there = G.E_MANAGER.queues[key], {}
            for _,event in ipairs(queue) do there[event] = true end
            for _,event in ipairs(kept) do if not there[event] then queue[#queue+1] = event end end
        end
        return
    end
    delete(self)
    start(self,args,...)
    d.begun()
end

-- A deleted profile takes its plan along.
local erase = G.FUNCS.delete_profile
function G.FUNCS.delete_profile(...)
    local n = G.focused_profile
    local was = G.PROFILES[n]
    erase(...)
    if G.PROFILES[n] == was then return end
    love.filesystem.remove(path(n))
    if n == profile then plan, series.damaged = nil, nil end
end

local quit = love.quit
function love.quit(...)
    if plan and plan.noted ~= math.floor(plan.seconds) then write() end
    return quit and quit(...)
end

return series
