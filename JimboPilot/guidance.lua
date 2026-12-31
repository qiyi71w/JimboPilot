local scene, speed, environment, service = ...
local preference = 'jimbopilot-mode'
local guidance = {enabled=love.filesystem.read(preference) ~= 'off', visible=true}
local source, run, profile, history, point, request, action, expired

local function clear(status)
    if action then JimboPilot.step.cancel() end
    request, action = nil, nil
    if point then point.reorder = nil end
    guidance.status, guidance.hint, guidance.elapsed = status, nil, nil
    return false
end

local function currentRun()
    if G.STAGE == G.STAGES.RUN and G.GAME and not G.GAME.challenge and not G.GAME.win_notified
        and G.STATE ~= G.STATES.GAME_OVER then return G.GAME end
end

local function current()
    return point and run == currentRun() and profile == G.SETTINGS.profile and scene.current(point,action)
        and (action or not scene.reorder.selectionChanged(point))
end

local function retire()
    expired = action and (point.phase=='hand' or action.shop or action.pack or action.kind=='reorder') and not point.submitted
        and run==currentRun() and scene.phase()==point.phase
    scene.release()
    point = nil
    return clear(expired and '指引已失效' or '等待就绪')
end

local utf8 = require('utf8')
local function label(s)
    return type(s)=='string' and #s<=256 and s:find('%S') and not s:find('%c') and utf8.len(s) and s
end

local function finite(n)
    return type(n)=='number' and math.abs(n)<math.huge
end

-- The provider keeps its tables. Only copy display values for this revision.
local function details(d)
    if type(d)~='table' then return end
    local out = {}
    if finite(d.score) then out.score=d.score end
    if finite(d.simulations) and d.simulations>=0 and d.simulations%1==0 then out.simulations=d.simulations end
    if finite(d.seconds) and d.seconds>=0 then out.seconds=d.seconds end
    if label(d.change) then out.change=d.change end
    if type(d.candidates)=='table' then
        for _,candidate in ipairs(d.candidates) do
            if type(candidate)=='table' and label(candidate.name) then
                out[#out+1]={name=candidate.name,score=finite(candidate.score) and candidate.score or nil}
            end
        end
    end
    if next(out) then return out end
end

-- A fresh callback is the request token. It authorizes no game operation,
-- and holds no reference to a native object or to the original observation.
local function receive(token, result)
    if request ~= token then return false end
    if not current() then return retire() end
    if point.started then
        -- A late revision cannot replace a claimed action, but a changed
        -- target observed here must still invalidate the grant immediately.
        JimboPilot.step.recheck()
        return false
    end
    local rev = type(result) == 'table' and result.revision
    if token.revision and type(rev) == 'number' and rev <= token.revision then return false end
    if type(result) ~= 'table' or result.protocol ~= 1 then return clear('建议版本不兼容') end
    if type(rev) ~= 'number' or rev % 1 ~= 0 or rev < 1 then return clear('建议格式错误') end
    if point.select or point.cash or scene.ready(point.phase) then
        local reason = scene.validate(point)
        if reason then return clear(reason) end
    end
    token.revision = rev
    local a = result.action
    if a == nil then return clear('暂无建议') end
    if type(a) ~= 'table' then return clear('建议不可用') end
    point.reorder = nil
    if a.kind == 'reorder' then
        action = scene.reorder.bind(point,a)
        if not action then return clear('建议不可用') end
    elseif point.shop and a.kind=='open' or point.pack and (a.kind=='pick' or a.kind=='pass') then
        local reason
        action,reason = scene.pack.bind(point,a)
        if not action then return clear(reason or '建议不可用') end
    elseif a.kind=='use' then
        action = scene.consume.bind(point,a)
        if not action then return clear('建议不可用') end
    elseif point.phase == 'shop' and scene.shop.kinds[a.kind] then
        local reason
        action, reason = scene.shop.bind(point,a)
        if not action then return clear(reason or '建议不可用') end
    elseif scene.round.owns(a.kind) and (point.select or point.cash) then
        action = scene.round.bind(point,a)
        if not action then return clear('建议不可用') end
    elseif point.phase == 'hand' then
        action = scene.hand.bind(point,a)
        if not action then return clear('建议不可用') end
    else return clear('建议不可用') end
    point.useItem = action.kind=='use' and action.item or nil
    if action.kind~='discard' then action.details=details(result.details) end
    guidance.elapsed = love.timer.getTime()-token.start
    guidance.status = '等待就绪'
    return true
end

local function ask()
    local token = {start=love.timer.getTime(),waiting=expired and '指引失效，等待建议' or '等待建议'}
    clear(token.waiting)
    request = token
    source(scene.view(point,history),function(result) return receive(token,result) end)
end

function guidance.analyze()
    scene.release()
    point, expired = nil, nil
    clear('等待就绪')
end

function guidance.interrupt()
    if request and not action then clear('已停止') end
end

function guidance.setSource(provider)
    source = provider
    guidance.analyze()
end

function guidance.toggleMarkers()
    guidance.visible = not guidance.visible
end

function guidance.toggle()
    guidance.enabled = not guidance.enabled
    guidance.analyze()
    if not guidance.enabled then speed.restore(); scene.track(nil) end
    guidance.saveFailed = not love.filesystem.write(preference,guidance.enabled and 'on' or 'off')
end

local function check()
    local ready = not not scene.ready(point.phase)
    if action and action.kind == 'reorder' then
        local reason = scene.validate(point)
        if reason then clear(reason); return end
        if scene.reorder.refresh(action,ready) then
            point.submitted = true
            clear('已到位')
            return
        end
        guidance.status = action.ready and action.label or '等待就绪'
        return action
    end
    if (point.select or point.cash) and (not action or scene.round.owns(action.kind)) then
        local reason = scene.validate(point)
        if reason then clear(reason); return end
        if action then
            scene.round.refresh(point,action,ready)
            guidance.status = action.ready and action.label or '等待就绪'
            if action.ready or point.started then return action end
        else guidance.status = ready and request.waiting or '等待就绪' end
        return
    end
    if action and (action.pack or action.shop or action.kind=='use' or point.phase == 'hand') then
        local handler = action.pack and scene.pack or action.shop and scene.shop or action.kind=='use' and scene.consume or scene.hand
        local reason = handler.refresh(action,ready)
        if reason then clear(reason); return end
        guidance.status = action.ready and action.label or '等待就绪'
        return action
    end
    if not ready then guidance.status = '等待就绪'; return end
    if request then guidance.status = request.waiting end
end

function guidance.plan()
    if not action then return end
    if current() then return check() end
    retire()
end

-- While a round button is locked, only its label is available before
-- the action starts. A started plan can remain bound without a usable node.
function guidance.waitingLabel()
    if action and guidance.status=='等待就绪' and current() and not scene.validate(point) then
        return action.label
    end
end

-- Freeze this particular request, not just its suggestion's value. A fresh
-- request always binds a different action even for identical targets.
function guidance.claim()
    local plan = guidance.plan()
    if plan and plan.executor and not point.pressed and (not scene.round.owns(plan.kind) or plan.ready) then
        point.started = true
        return plan
    end
end

function guidance.target()
    local plan = guidance.plan()
    return plan and plan.node
end

function guidance.update()
    local nextRun = currentRun()
    if nextRun ~= run or profile ~= G.SETTINGS.profile then
        run, profile, history = nextRun, G.SETTINGS.profile, {submissions={},transactions={},packs={}}
        scene.track(nil)
        guidance.analyze()
    end
    if not run or not guidance.enabled then return end
    if not environment.supported then return clear(environment.reason) end
    scene.track(history.submissions)
    scene.shop.track(history.transactions)
    scene.pack.track(history.packs)
    scene.reorder.observe(history,scene.phase())
    if JimboPilot.step.pending then guidance.status = '结果待确认'; return end
    if not source then guidance.status, guidance.hint = service.text(); return end
    if point and (not current() or (point.started and request and not action)) then retire() end
    if point then
        if request then check() end
        return
    end
    local phase = scene.phase()
    if not phase or not scene.ready(phase) then return end
    local reason
    point, reason = scene.capture(phase)
    if not point then return clear(reason) end
    local last = history[#history]
    if not last or last.phase ~= phase or last.blind ~= point.blind or last.ante ~= point.ante or last.round ~= point.round then
        last = {phase=phase,blind=point.blind,ante=point.ante,round=point.round}
        history[#history+1] = last
    end
    if point.select then last.rule, last.tag = point.choices[point.blind].key, point.tagKey end
    if point.cash then last.payout = point.payout end
    ask()
    if request then check() end
end

return guidance
