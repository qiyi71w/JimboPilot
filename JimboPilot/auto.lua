-- Plays the rest of one run for the player. At each decision it asks step.lua for the same one-time grant that a single
-- step gets, and it never acts on the table itself. All it may do rests on `session`, which is not written down
-- anywhere: once that is gone, nothing is left that could act later.
local guidance, speed, record, step, service, modes, advice = ...
local now = love.timer.getTime
-- Seconds without an accepted command or a new page before it stops, and how long a few words stay.
local STALL, BRIEF = 90, 4
-- How long an unlocked card stays in view.
local SHOWN = 1
local auto = {}
-- `held` is why it waits for the player, `away` why it waits for the table to come back. `offer` is the action that
-- would be next, `since` when it could first be done, and `shown` whether the player could see that it is next. `moved`
-- is when something last went on. The time away from the table and the time of a rollout do not count, so it is pushed on
-- by what passed since the last look, `seen`.
local session
-- What is said after it ended or could not begin.
local note
-- The speed that the player had.
local before

local function made()
    return record.made.player+record.made.step+record.made.auto
end

-- The speed goes with whoever acts.
local function enter()
    before = speed.pending or speed.override or 'native'
    speed.request(modes.auto.speed)
end
local function leave()
    speed.request(before)
end

function auto.on() return session ~= nil end
function auto.running() return session ~= nil and not session.held end
-- Whoever plays now, as modes.lua calls it.
function auto.mode() return auto.running() and 'auto' or 'manual' end
function auto.unattended() return modes.auto.unfocused end
-- Whether nothing will be done until somebody else does something.
function auto.waiting() return session ~= nil and (session.held or session.away) ~= nil end

-- Waits for the player, whatever the reason. What the game has already taken is still settled by step.lua.
local function hold(kind, why)
    session.held, session.offer, session.away = {kind=kind,why=why,pending=step.pending}, nil, nil
    step.cancel()
    leave()
end

local function go()
    local s = session
    s.held, s.reread, s.moved, s.seen, s.told = nil, nil, now(), now(), now()+BRIEF
    enter()
    -- Advice that is there or on its way still counts, if it was made the way full auto wants it.
    local serves = advice.serves()
    if not step.busy() and (not serves or not guidance.plan() and guidance.stuck()) then guidance.analyze() end
end

-- Why it cannot play now.
local function obstacle()
    if step.pending then return '结果待确认' end
    return guidance.trouble()
end

function auto.start()
    if session or G.STAGE ~= G.STAGES.RUN then return false end
    local game = G.GAME
    local why = game.challenge and '挑战模式不支持自动' or (game.win_notified or game.won) and '通关后不支持自动'
    if not why then
        -- Under a menu nobody would see it begin.
        if not speed.visible() then return false end
        why = obstacle()
    end
    if why then
        note = {why='现在不能开启自动',what=why,run=game,till=now()+BRIEF}
        return false
    end
    note, session = nil, {run=game,profile=G.SETTINGS.profile}
    go()
    return true
end

-- Back to playing by hand. Tells whether there was anything to stop.
function auto.stop(why)
    if not session then return false end
    local running = auto.running()
    session = nil
    step.cancel()
    if running then leave() end
    note = why and {why=why,what='按 F6 重新开启',run=G.GAME,made=made()} or nil
    return true
end

function auto.pause()
    if auto.running() then hold('player','已暂停') end
end

function auto.resume()
    if not session or not session.held or not speed.visible() or obstacle() then return false end
    go()
    return true
end

-- Whether it would go on if the player says so.
function auto.resumable()
    return session ~= nil and session.held ~= nil and not obstacle()
end

-- The speed is remembered for whoever plays now.
function auto.pace(value)
    if auto.running() then modes.set('auto','speed',value) end
    return speed.request(value)
end

-- The speed for full auto, chosen before it begins or while it plays.
function auto.prefer(value)
    modes.set('auto','speed',value)
    if auto.running() then speed.request(value) end
end

service.onFault(function(reason)
    if auto.running() then hold('fault',reason) end
end)

-- The game shows what was unlocked over the table and waits for its own button. That is no decision of the run.
local function unlocked()
    local overlay = G.OVERLAY_MENU
    local node = overlay and overlay:get_UIE_by_ID('overlay_menu_back_button')
    return node and node.config.button == 'continue_unlock' and node
end

-- What keeps it from the table: the focus, or anything the game has laid over it.
local function absence()
    if not step.attended() and not modes.auto.unfocused then return 'focus' end
    if not speed.visible() then return 'menu' end
end

-- After every picture of the game, with the advice that it shows. A window that is not drawn keeps nothing waiting.
function auto.drawn(plan)
    if not session or not session.offer then return end
    session.drew = true
    if plan == session.offer and plan.ready then session.shown = true end
end

function auto.update()
    if note and (note.run ~= G.GAME or note.till and now() >= note.till or note.made and note.made ~= made()
        or note.page and note.page ~= G.OVERLAY_MENU) then note = nil end
    local s = session
    if not s then return end
    if s.run ~= G.GAME or s.profile ~= G.SETTINGS.profile or G.STAGE ~= G.STAGES.RUN then session = nil; return end
    if speed.result() then
        session = nil
        note = {why='本局已打完，自动停止',what='下一步由你选择',run=G.GAME,page=G.OVERLAY_MENU}
        return
    end
    -- Between the last hand and that page there is nothing to do.
    if s.held or not speed.playing() then return end
    -- What ends it here ends it under a menu or without the focus too. Coming back does not ask again.
    if step.unaccepted() then return hold('unclear','结果待确认') end
    if not step.busy() and guidance.stuck() == 'answered' then return hold('none',guidance.reason or guidance.status) end
    local away, passed = absence(), now()-s.seen
    s.seen = now()
    if away or s.away or guidance.more() then s.moved = s.moved+passed end
    if away then
        if not s.away then s.offer = nil; step.cancel() end
        s.away = away
        local button = away == 'menu' and unlocked()
        if not button then s.button = nil
        elseif s.button ~= button then s.button, s.up = button, now()
        elseif now()-s.up >= SHOWN and not G.CONTROLLER.locked and not G.CONTROLLER.locks.frame then button:click() end
        return
    end
    if s.away then
        -- Whatever was done meanwhile, the table is read again.
        s.away, s.button = nil, nil
        if not step.busy() then guidance.analyze() end
        return
    end
    if s.page ~= record.page or s.made ~= made() then s.page, s.made, s.moved = record.page, made(), now() end
    if now()-s.moved >= STALL then return hold('unclear','结果待确认') end
    if step.busy() then s.offer = nil; return end
    local plan = guidance.plan()
    if not plan then
        s.offer = nil
        -- Advice can be lost to a table that is still changing. Another look is no second try: nothing was done.
        if guidance.stuck() then
            if s.reread == s.made then return hold('none',guidance.reason or guidance.status) end
            s.reread = s.made
            guidance.analyze()
        end
        return
    end
    -- Advice that may still change is not acted on. A rollout has its own limit.
    if guidance.more() then s.offer = nil; return end
    if not plan.ready then return end
    -- The player sees what comes before it is done, even without a gap.
    if plan ~= s.offer then s.offer, s.since, s.drew, s.shown = plan, now(), false, false; return end
    if s.drew and not s.shown then return end
    if s.acted and now()-s.since < modes.auto.gap then return end
    if step.start('auto') then s.acted = true end
end

-- Why it does not play on, and what the player can do.
function auto.lines()
    local s = session
    if not s then
        if note then return note.why, note.what end
        return
    end
    local held = s.held
    if not held then
        if s.away == 'focus' then return '窗口失焦，自动已暂停','切回窗口后继续' end
        if now() < s.told then return 'F7 暂停  F10 停止' end
        return
    end
    if step.pending then return held.why, '核对牌桌，请勿重复提交' end
    if held.kind == 'unclear' and held.pending then return '结果已确认', '按 F7 继续' end
    local trouble, hint = guidance.trouble()
    if trouble then return held.why, hint or trouble end
    if held.kind == 'none' and guidance.stuck() then
        return held.why, guidance.hint and guidance.hint..'，再按 F7 继续' or '手动走这一步，再按 F7'
    end
    return held.why, '按 F7 继续'
end

-- Those of them that have to be told where the panel does not stand.
function auto.aside()
    if not speed.playing() then return auto.lines() end
end

return auto
