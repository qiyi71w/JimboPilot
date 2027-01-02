local guidance, speed, record = ...
local step = {}
local now = love.timer.getTime
local job, receipt, noticeUntil
local input, focused = false, true

local function menu(target)
    local button = target and target.config and target.config.button
    return button == 'options' or button == 'run_info'
        or target and G.deck and G.deck.cards and G.deck.cards[1] == target
end

-- Whether the player has the window in front.
function step.attended()
    return focused and love.window.hasFocus() and not love.window.isMinimized()
end

local function available(by)
    return (step.attended() or by == 'auto' and JimboPilot.auto.unattended()) and speed.visible() and not input
        and not G.CONTROLLER.L_cursor_queue and not G.CONTROLLER.text_input_hook
        and not G.CONTROLLER.held_keys.r
        and not (love.mouse.isDown(1) and menu(G.CONTROLLER.cursor_down.target))
end

function step.cancel()
    if not job then return end
    local auto = job.grant.by == 'auto'
    job = nil
    -- Full auto says itself why it does not go on.
    if auto then step.status = nil; return end
    step.status = '已停止'
    noticeUntil = now()+1.2
end

-- `taken` if the player did something at the table. That ends full auto only while it plays, not while it waits for
-- the player. It takes its own grant back and gives the speed back, and the advice stays for the player.
function step.stop(taken)
    input = true
    local auto = JimboPilot.auto
    if (not taken or auto.running()) and auto.stop(taken and '你已接管，自动停止' or '自动已停止') then return end
    step.cancel()
    if not receipt and guidance.enabled then
        step.status, noticeUntil = '已停止', now()+1.2
    end
    guidance.interrupt()
    speed.restore()
end

local function queue(grant)
    -- The only pending work is this replaceable local slot. Never enqueue
    -- a future click or a timer in the game's event manager.
    -- A single step lets the player follow. Full auto waits for the game alone.
    job = {grant=grant, due=now()+(grant.by == 'auto' and 0 or 0.32)}
end

-- One grant for the action advised now. `by` is 'auto' for full auto and left out for a single step.
function step.start(by)
    by = by or 'step'
    if job or receipt or not guidance.enabled or not available(by) then return false end
    if by == 'step' and JimboPilot.auto.running() then return false end
    local action = guidance.claim()
    if not action then return false end
    noticeUntil, step.status = nil, by == 'step' and '单步执行' or nil
    queue({by=by, action=action, state=action.executor.begin(action), run=G.GAME, profile=G.SETTINGS.profile})
    return true
end

-- Whether a grant is out, or what was done with it is still to be settled.
function step.busy()
    return job ~= nil or receipt ~= nil
end

-- Whether the game gave no sign of having taken the click at all.
function step.unaccepted()
    return receipt ~= nil and receipt.unaccepted
end

-- Whether the current grant is for this very action.
function step.holds(action)
    return job ~= nil and job.grant.action == action
end

function step.recheck()
    local ticket = job
    if not ticket then return false end
    local grant = ticket.grant
    local plan = guidance.plan()
    if plan ~= grant.action or not plan.executor.matches(grant.state,plan) then
        step.cancel()
        return false
    end
    -- What was done before needs its page first, or it could not be counted.
    return plan.ready and available(grant.by) and not record.changed() and ticket == job
end

function step.wake(ticket)
    if ticket ~= job or not step.recheck() or now() < ticket.due then return end
    local grant = ticket.grant
    local action = grant.action
    -- Re-read at the synchronous boundary. A stop inside validation wins.
    if not step.recheck() or ticket ~= job then return end
    record.agent = grant.by
    local confirm, unaccepted = action.executor.send(grant.state,action)
    if confirm then
        job, noticeUntil = nil, nil
        receipt = {run=grant.run, profile=grant.profile, confirm=confirm, unaccepted=unaccepted}
        guidance.analyze()
        step.pending, step.status = true, '结果待确认'
        guidance.status = step.status
    elseif job == ticket then
        if action.executor.matches(grant.state,action) then queue(grant) else step.cancel() end
    end
end

function step.update()
    if noticeUntil and (now() >= noticeUntil or not guidance.enabled) then
        noticeUntil, step.status = nil, nil
    end
    if receipt then
        if receipt.run ~= G.GAME or receipt.profile ~= G.SETTINGS.profile or G.STAGE ~= G.STAGES.RUN then
            receipt, step.pending, step.status = nil, nil, nil
        elseif not step.pending or receipt.confirm() then
            if step.pending then
                step.pending, step.status = nil, '已提交'
                guidance.status = step.status
            end
            if speed.ready() then receipt, step.status = nil, nil end
        end
    elseif job then step.wake(job) end
    input = false
end

-- Balatro pumps releases and keys before the last deferred mouse press.
-- Block the whole input batch, even for an already-released button. Resolve
-- the native press before Controller:update can start a drag or click.
local function takeover()
    if job or receipt or JimboPilot.auto.running() then step.stop(true) end
end
-- Whether a click can be meant for the table, or for the page that ends a run while full auto stands there.
local function live()
    return not G.SETTINGS.paused or JimboPilot.auto.between()
end
local function pressTarget(target)
    if target and target ~= G.ROOM and not menu(target) then takeover() end
end
-- Mixed mouse batches can contain a later explicit speed choice. Resolve
-- takeover at the press, not after that choice at controller update.
local checked
function step.blockInput(target)
    input=true
    if target and live() then
        checked=G.CONTROLLER.L_cursor_queue
        pressTarget(target.states.click.can and target or target:can_drag())
    end
end
local left = Controller.L_cursor_press
function Controller:L_cursor_press(...)
    local result = left(self,...)
    if not self.cursor_down.handled and live() and (not checked or checked~=self.L_cursor_queue) then
        pressTarget(self.cursor_down.target)
    end
    checked=nil
    return result
end

-- What a click is for while the game has locked its controls. It does not say what is under the cursor then.
local function under(x, y)
    local c, unit = G.CONTROLLER, G.TILESCALE*G.TILESIZE
    c:get_cursor_collision({x=x/unit,y=y/unit})
    for _,node in ipairs(c.collision_list) do
        if node.states.hover.can then return node.states.click.can and node or node:can_drag() end
    end
end
local down, up = love.mousepressed, love.mousereleased
function love.mousepressed(x,y,b,...)
    input = true
    local c = G.CONTROLLER
    if G.screenwipe and JimboPilot.auto.between() then
        -- The game tells of nothing under the cursor while it wipes the screen for the next run.
        takeover()
    elseif live() then
        -- Native right-click clears a selection even over the empty table.
        if b == 2 and G.hand and G.hand.highlighted[1] then takeover()
        elseif b == 2 or (b == 1 and (c.locked or c.locks.frame)) then
            local target = c.hovering.target or c.focused.target
            pressTarget(target and target ~= G.ROOM and target or under(x,y))
        end
    end
    return down(x,y,b,...)
end
function love.mousereleased(...)
    input = true
    return up(...)
end

local key, focus = love.keypressed, love.focus
function love.keypressed(k,scan,repeatKey,...)
    if k == 'f10' then step.stop(); return end
    if k == 'f9' then
        if not repeatKey then step.start() end
        return
    end
    if k == 'escape' or k == 'r' then input = true end
    if k == 'r' and not G.SETTINGS.paused then takeover() end
    return key(k,scan,repeatKey,...)
end
function love.focus(value)
    focused, input = value, true
    if focus then return focus(value) end
end

return step
