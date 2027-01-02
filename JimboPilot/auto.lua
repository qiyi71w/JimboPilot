-- Plays the rest of one run for the player, or one run after the other. At each decision it asks step.lua for the same
-- one-time grant that a single step gets, and it never acts on the table itself. All it may do rests on `session`, which
-- is not written down anywhere: once that is gone, nothing is left that could act later or begin another run.
local guidance, speed, record, step, service, modes, advice, series, environment = ...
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
-- `mode` is 'auto' for this run alone and 'series' for the plan of series.lua. That one goes on past the page that ends a
-- run: `over` while it stands there, `since` when it began to count down, `deal` once the game was told to begin the next
-- run, and `wipe` what the game then draws over the page.
local session
-- What is said after it ended or could not begin.
local note
-- The speed that the player had.
local before

local function made()
    return record.made.player+record.made.step+record.made.auto
end

local function own() return modes[session.mode] end

-- The speed goes with whoever acts.
local function enter()
    before = speed.pending or speed.override or 'native'
    speed.request(own().speed)
end
local function leave()
    speed.request(before)
end

function auto.on() return session ~= nil end
function auto.running() return session ~= nil and not session.held end
-- Whoever plays now, as modes.lua calls it.
function auto.mode() return auto.running() and session.mode or 'manual' end
-- What was begun, also while it waits: 'auto', 'series' or nil.
function auto.kind() return session and session.mode end
-- Whether it stands between two runs: from the page that ends one until the next has been dealt.
function auto.between() return session ~= nil and session.over == true end
-- Whether the player still has to say what becomes of a plan that nobody plays.
function auto.asking()
    return session == nil and guidance.enabled and environment.supported and speed.playing() and series.plan() ~= nil
end
function auto.unattended() return session ~= nil and own().unfocused end
-- Whether nothing will be done until somebody else does something.
function auto.waiting() return session ~= nil and (session.held or session.away) ~= nil end

-- The end of the permission. A run that the game has not dealt yet is taken back, and the plan is over unless it is kept
-- for the player to decide.
local function close(keep)
    local mode = session.mode
    session = nil
    if mode ~= 'series' then return end
    series.revoke()
    if keep then series.leave() else series.drop() end
end

-- Waits for the player, whatever the reason. What the game has already taken is still settled by step.lua.
local function hold(kind, why)
    if session.deal then series.revoke(); session.deal = nil end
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
    if step.pending and not auto.between() then return '结果待确认' end
    return guidance.trouble()
end

-- Begins with the run at hand. `plan` is true to go on with the plan that waits, and only said for 'series'.
local function begin(mode, plan)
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
    note, session = nil, {mode=mode,run=game,paced=game,clock=now(),profile=G.SETTINGS.profile}
    if mode == 'series' then
        if plan then series.join() else series.begin() end
    end
    go()
    return true
end

-- For this run, or with 'series' for a new plan. A plan that waits is left as it is, and is asked about again afterwards.
function auto.start(mode)
    if mode == 'series' and auto.asking() then return false end
    return begin(mode or 'auto')
end

-- What the player decided about the plan that waits.
function auto.answer(yes)
    if not auto.asking() then return false end
    if yes then return begin('series',true) end
    series.drop()
    return true
end

-- Back to playing by hand. Tells whether there was anything to stop.
function auto.stop(why)
    if not session then return false end
    local running, page = auto.running(), auto.between() and G.OVERLAY_MENU or nil
    local what = session.mode == 'series' and '不再开下一局' or '按 F6 重新开启'
    close()
    step.cancel()
    if running then leave() end
    -- The question about a plan that waits comes back after a few words.
    note = why and {why=why,what=what,run=G.GAME,made=made(),page=page,till=auto.asking() and now()+BRIEF or nil} or nil
    return true
end

function auto.pause()
    if auto.running() then hold('player','已暂停') end
end

function auto.resume()
    if not session or not session.held or obstacle() then return false end
    if auto.between() then session.held, session.since = nil, now(); return true end
    if not speed.visible() then return false end
    go()
    return true
end

-- Whether it would go on if the player says so.
function auto.resumable()
    return session ~= nil and session.held ~= nil and not obstacle()
end

-- The speed is remembered for whoever plays now.
function auto.pace(value)
    if auto.running() then modes.set(session.mode,'speed',value) end
    return speed.request(value)
end

-- The speed for 'auto' or 'series', chosen before it begins or while it plays.
function auto.prefer(value, mode)
    modes.set(mode,'speed',value)
    if auto.mode() == mode then speed.request(value) end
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

-- Whether the game takes a click on what it has laid over the table. Most of its locks do not matter there, and those of
-- a run that has just begun stay until the page is gone.
local function clickable() return not G.screenwipe and not G.CONTROLLER.locks.frame end

-- What keeps it from the table: the focus, or anything the game has laid over it.
local function absence()
    if not step.attended() and not own().unfocused then return 'focus' end
    if not speed.visible() then return 'menu' end
end

-- Seconds until the next run, by the clock of the wall.
local function left()
    local plan = modes.plan
    return session.since+plan.rest+(session.over and speed.result() == 'won' and plan.extra or 0)-now()
end

-- The next run is there. It is played on the same permission.
local function dealt()
    local s = session
    s.run, s.over, s.deal, s.wipe = G.GAME, nil, nil, nil
    s.offer, s.reread, s.page, s.made, s.moved, s.seen, s.told = nil, nil, nil, nil, now(), now(), 0
    series.join()
end

-- The game breaks if a run begins while it tells of what was achieved or unlocked.
local function telling() return G.achievement_notification ~= nil or G.E_MANAGER.queues.achievement[1] ~= nil end

-- On the page that ends a run.
local function between(result)
    local s = session
    if s.deal then return end
    -- Whatever way the player left that page, no other run follows by itself.
    if not result or G.screenwipe and G.screenwipe ~= s.wipe then return close() end
    if series.complete(true) then
        note = {why='持续运行结束，'..series.progress(),what='下一步由你选择',run=G.GAME,page=G.OVERLAY_MENU}
        return close()
    end
    if s.held then return end
    s.away = not step.attended() and not own().unfocused and 'focus' or nil
    -- A deal that was taken back still clears the screen.
    if s.away or G.screenwipe then s.since = now(); return end
    if left() > 0 or telling() or not clickable() then return end
    local deck, stake, good = series.choose()
    if not good then
        note = {why=localize{type='name_text',set='Back',key=deck.key}..' '..localize{type='name_text',set='Stake',key=G.P_CENTER_POOLS.Stake[stake].key}
            ..'还不能自动打',what='没有开下一局。你另开一局后可以继续',run=G.GAME,page=G.OVERLAY_MENU}
        return close(true)
    end
    s.deal = true
    series.deal(deck,stake,dealt)
    s.wipe = G.screenwipe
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
    if s.run ~= G.GAME or s.profile ~= G.SETTINGS.profile or G.STAGE ~= G.STAGES.RUN then return close() end
    if s.mode == 'series' then
        -- Time that the player takes is not time it plays. A prompt that it closes by itself is none of that.
        local idle = s.held or s.away == 'focus' or s.away == 'menu' and G.OVERLAY_MENU and not s.button
        if not idle then series.tick(now()-s.clock) end
        s.clock = now()
    end
    local result = speed.result()
    if s.over then return between(result) end
    if result and s.mode == 'series' then
        s.over, s.since, s.offer, s.away = true, now(), nil, nil
        return
    elseif result then
        close()
        note = {why='本局已打完，自动停止',what='下一步由你选择',run=G.GAME,page=G.OVERLAY_MENU}
        return
    end
    -- Between the last hand and that page there is nothing to do.
    if s.held or not speed.playing() then return end
    -- Every run begins with the speed of the game.
    if s.paced ~= s.run then s.paced = s.run; speed.request(own().speed) end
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
        elseif now()-s.up >= SHOWN and clickable() then button:click() end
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
    if s.acted and now()-s.since < own().gap then return end
    if step.start('auto') then s.acted = true end
end

-- Why it does not play on, and what the player can do.
function auto.lines()
    local s = session
    if not s then
        if note then return note.why, note.what end
        if auto.asking() then
            return '上次的持续运行还没打完', series.progress()..(series.plan().run == G.GAME.jimbopilot and '，接着打这局' or '，从这局接着计')
        end
        return
    end
    local held = s.held
    if not held then
        if s.away == 'focus' then return '窗口失焦，自动已暂停','切回窗口后继续' end
        if s.over then
            local seconds = s.deal and 0 or math.ceil(left())
            return seconds > 0 and seconds..' 秒后开下一局' or telling() and '解锁提示显示完后开下一局' or '即将开下一局', series.progress()
        end
        if now() < s.told then return 'F7 暂停  F10 停止' end
        return
    end
    if step.pending and not s.over then return held.why, '核对牌桌，请勿重复提交' end
    if held.kind == 'unclear' and held.pending then return '结果已确认', '按 F7 继续' end
    local trouble, hint = guidance.trouble()
    if trouble then return held.why, hint or trouble end
    if (held.kind == 'none' or held.kind == 'player' and guidance.hint) and guidance.stuck() then
        return held.why, guidance.hint and guidance.hint..'，再按 F7 继续' or '手动走这一步，再按 F7'
    end
    return held.why, '按 F7 继续'
end

-- Those of them that have to be told where the panel does not stand.
function auto.aside()
    if not speed.playing() then return auto.lines() end
end

return auto
