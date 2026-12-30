local guidance, speed = ...
local step = {}
local now = love.timer.getTime
local job, receipt, noticeUntil
local input, focused = false, true

local function menu(target)
    local button = target and target.config and target.config.button
    return button == 'options' or button == 'run_info'
        or target and G.deck and G.deck.cards and G.deck.cards[1] == target
end

local function available()
    return focused and love.window.hasFocus() and speed.visible() and not input
        and not G.CONTROLLER.L_cursor_queue and not G.CONTROLLER.text_input_hook
        and not G.CONTROLLER.held_keys.r
        and not (love.mouse.isDown(1) and menu(G.CONTROLLER.cursor_down.target))
end

function step.cancel()
    if not job then return end
    job = nil
    step.status = '已停止'
    noticeUntil = now()+1.2
end

function step.stop()
    step.cancel()
    guidance.interrupt()
    speed.restore()
end

local function queue(grant)
    -- The only pending work is this replaceable local slot. Never enqueue
    -- a future click or a timer in the game's event manager.
    job = {grant=grant, due=now()+0.32}
end

function step.start()
    if job or receipt or not guidance.enabled or not available() then return false end
    local action = guidance.claim()
    if not action then return false end
    noticeUntil, step.status = nil, '单步执行'
    queue({action=action, state=action.executor.begin(action), run=G.GAME, profile=G.SETTINGS.profile})
    return true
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
    return plan.ready and available() and ticket == job
end

function step.wake(ticket)
    if ticket ~= job or not step.recheck() or now() < ticket.due then return end
    local grant = ticket.grant
    local action = grant.action
    -- Re-read at the synchronous boundary. A stop inside validation wins.
    if not step.recheck() or ticket ~= job then return end
    local confirm = action.executor.send(grant.state,action)
    if confirm then
        job, noticeUntil = nil, nil
        receipt = {run=grant.run, profile=grant.profile, confirm=confirm}
        guidance.analyze()
        step.pending, step.status = true, '结果待确认'
        guidance.status = step.status
    elseif job == ticket then
        if action.executor.matches(grant.state,action) then queue(grant) else step.cancel() end
    end
end

function step.update()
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
    if job or receipt then step.stop() end
end
local function pressTarget(target)
    if target and target ~= G.ROOM and not menu(target) then takeover() end
end
local left = Controller.L_cursor_press
function Controller:L_cursor_press(...)
    local result = left(self,...)
    if not self.cursor_down.handled and not G.SETTINGS.paused then
        pressTarget(self.cursor_down.target)
    end
    return result
end

local down, up = love.mousepressed, love.mousereleased
function love.mousepressed(x,y,b,...)
    input = true
    local c = G.CONTROLLER
    if not G.SETTINGS.paused then
        -- Native right-click clears a selection even over the empty table.
        if b == 2 and G.hand and G.hand.highlighted[1] then takeover()
        elseif b == 2 or (b == 1 and (c.locked or c.locks.frame)) then
            pressTarget(c.hovering.target or c.focused.target)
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

-- A short notice on the game canvas leaves the actual hand guidance intact.
-- Do not enqueue presentation events: even a toast can delay readiness.
local draw = love.draw
function love.draw()
    draw()
    if not (job or noticeUntil) or not guidance.enabled or not speed.visible() then return end
    if noticeUntil and now() >= noticeUntil then noticeUntil, step.status = nil, nil; return end
    local text = job and '单步执行  F10 停止' or step.status
    local g, font = love.graphics, G.LANG.font.FONT
    local w,h = g.getDimensions()
    local scale = 28*math.min(w/1280,h/720)/font:getHeight()
    local x,y = (w-font:getWidth(text)*scale)/2,h*.18
    g.push('all'); g.origin(); g.setShader()
    g.setColor(.06,.09,.10); g.print(text,font,x+1,y+2,0,scale)
    g.setColor(1,.9,.5); g.print(text,font,x,y,0,scale)
    g.pop()
end

return step
