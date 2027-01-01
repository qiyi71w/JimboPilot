local scene, speed, environment = ...
local preference = 'jimbopilot-mode'
local guidance = {enabled=love.filesystem.read(preference) ~= 'off', visible=true}
local source, standing, follow, down, run, profile, point, request, action, expired, settled

-- `reason` tells why there is no advice, `hint` what the player can do.
local function clear(status)
    if action then JimboPilot.step.cancel() end
    request, action = nil, nil
    if point then point.moves = nil end
    guidance.status, guidance.reason, guidance.hint, guidance.elapsed = status, nil, nil, nil
    return false
end

-- The answer to this table. It is not asked for again until more than the
-- selection changes.
local function settle(status)
    point.answered = true
    return clear(status)
end

local function currentRun()
    if G.STAGE == G.STAGES.RUN and G.GAME and not G.GAME.challenge and not G.GAME.win_notified
        and G.STATE ~= G.STATES.GAME_OVER then return G.GAME end
end

-- A grant that ended after moving a card left a table that this advice was
-- not given for. The rest of it is not done, and not shown either.
local function abandoned()
    return action and action.moved and not JimboPilot.step.holds(action)
end

local function current()
    if not point or run ~= currentRun() or profile ~= G.SETTINGS.profile or abandoned()
        or not scene.current(point,action) then return false end
    if action then return true end
    if point.answered then return not scene.moved(point) end
    return not scene.reorder.selectionChanged(point)
end

local function retire()
    expired = action and (point.phase=='hand' or action.shop or action.pack or action.moves) and not abandoned()
        and not scene.submitted(point) and run==currentRun() and scene.phase()==point.phase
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

-- Every part of an action is bound to the table of the request, before any
-- card moves. Moves come first. The rest waits for them as `final`, and one
-- grant covers both.
local function bind(a)
    local moves
    if a.kind == 'reorder' or a.moves ~= nil then
        moves = scene.reorder.bind(point,a)
        if not moves or a.kind == 'reorder' then return moves end
    end
    local part
    if point.shop and a.kind=='open' or point.pack and (a.kind=='pick' or a.kind=='pass') then part = scene.pack
    elseif a.kind=='use' then part = scene.consume
    elseif a.kind=='sell' or point.shop and scene.shop.kinds[a.kind] then part = scene.shop
    elseif scene.round.owns(a.kind) and (point.select or point.cash) then part = scene.round
    elseif point.phase == 'hand' then part = scene.hand
    else return end
    local plan,reason = part.bind(point,a)
    if plan and moves then plan.moves,plan.final,plan.executor = moves,plan.executor,scene.reorder.executor end
    return plan,reason
end

-- A fresh callback is the request token. It authorizes no game operation,
-- and holds no reference to a native object or to the original observation.
-- `more` says that the provider may still change its mind: 'open', or
-- 'rollout' once it thinks about that. With `kept` the action stays the very
-- same, and only what is told about it is new.
local function receive(token, result)
    if request ~= token then return false end
    if not current() then return retire() end
    local refused = type(result) == 'table' and label(result.refused)
    if point.started and not refused then
        -- A late revision cannot replace a claimed action, but a changed
        -- target observed here must still invalidate the grant immediately.
        JimboPilot.step.recheck()
        return false
    end
    local rev = type(result) == 'table' and result.revision
    if token.revision and type(rev) == 'number' and rev <= token.revision then return false end
    if type(result) ~= 'table' or result.protocol ~= 1 then return settle('建议版本不兼容') end
    if type(rev) ~= 'number' or rev % 1 ~= 0 or rev < 1 then return settle('建议格式错误') end
    -- Withdrawing advice also withdraws a grant that rests on it.
    if refused then
        settle('当前局面没有建议')
        guidance.reason = refused
        return true
    end
    if point.select or point.cash or scene.ready(point.phase) then
        local reason = scene.validate(point)
        if reason then return clear(reason) end
    end
    token.revision = rev
    if result.kept then
        if not action then return false end
        if token.more == 'rollout' then guidance.elapsed = love.timer.getTime()-token.start end
        token.more = result.more
        if result.details and action.kind~='discard' then action.details = details(result.details) end
        return true
    end
    local a = result.action
    if a == nil then return settle('暂无建议') end
    if type(a) ~= 'table' then return settle('建议不可用') end
    clear('等待就绪')
    request, token.more = token, result.more
    local reason
    action,reason = bind(a)
    if not action then return settle(reason or '建议不可用') end
    point.answered = nil
    point.useItem = action.kind=='use' and action.item or nil
    point.sale = action.inventory
    if action.kind~='discard' then action.details=details(result.details) end
    guidance.elapsed = love.timer.getTime()-token.start
    guidance.status = '等待就绪'
    return true
end

local function ask()
    local view,reason = scene.record.read(point.phase)
    if not view then return settle(reason) end
    local token = {start=love.timer.getTime(),waiting=expired and '指引失效，等待建议' or '等待建议'}
    clear(token.waiting)
    request = token
    source(view,function(result) return receive(token,result) end)
end

function guidance.analyze()
    scene.release()
    point, expired = nil, nil
    clear('等待就绪')
end

function guidance.interrupt()
    if request and not action and not point.answered then clear('已停止') end
end

-- Whether the advice shown may still be replaced, as the provider puts it. Nothing replaces it once it is being carried
-- out.
function guidance.more()
    return action and not point.started and request.more or nil
end

-- Why nothing more comes for this table: it was 'answered' without an action, or the advice was 'lost'.
function guidance.stuck()
    if point and not action and not request then return point.answered and 'answered' or 'lost' end
end

-- Why there can be no advice at all, and what comes next if that needs saying.
function guidance.trouble()
    if not environment.supported then return environment.reason end
    if not source then return '未连接建议源' end
    if standing then return standing() end
end

-- `status()` tells why the provider cannot be asked now and what comes next,
-- or returns nil. `followed()` runs when the record has a new page although
-- the advice still stands. Both can be left out.
function guidance.setSource(provider, status, followed)
    source, standing, follow, down = provider, status, followed, nil
    guidance.analyze()
end

-- What this provider said is void, along with any grant that rests on it.
function guidance.withdraw(provider)
    if source == provider then guidance.analyze() end
end

function guidance.toggleMarkers()
    guidance.visible = not guidance.visible
end

function guidance.toggle()
    guidance.enabled = not guidance.enabled
    guidance.analyze()
    if not guidance.enabled then
        JimboPilot.auto.stop()
        speed.restore()
    end
    guidance.saveFailed = not love.filesystem.write(preference,guidance.enabled and 'on' or 'off')
end

-- An open pack can be left without advice, if its own button allows it.
local function skipHint()
    if not scene.ready('pack') then return end
    local allowed = scene.pack.skippable()
    if allowed ~= nil then guidance.hint = allowed and '可以跳过卡包' or '现在不能跳过卡包' end
end

local function check()
    local ready = not not scene.ready(point.phase)
    local moves = action and action.moves
    if moves then
        local reason = scene.validate(point)
        if reason then clear(reason); return end
        local there = scene.reorder.refresh(moves,ready)
        -- The player made another table of it. That one gets advice of its own.
        if moves.lost then retire(); return end
        if not there then
            action.ready = moves.ready
            guidance.status = action.ready and moves.label or '等待就绪'
            return action
        end
        if action == moves then
            point.submitted = true
            clear('已到位')
            return
        end
    end
    if (point.select or point.cash) and (not action or scene.round.owns(action.kind)) then
        local reason = scene.validate(point)
        if reason then clear(reason); return end
        if action then
            reason = scene.round.refresh(point,action,ready)
            if reason then clear(reason); return end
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
    local previous = settled
    settled = nil
    local nextRun = currentRun()
    if nextRun ~= run or profile ~= G.SETTINGS.profile then
        run, profile = nextRun, G.SETTINGS.profile
        guidance.analyze()
    end
    if not run or not guidance.enabled then return end
    if not environment.supported then return clear(environment.reason) end
    if JimboPilot.step.pending then guidance.status = '结果待确认'; return end
    local status, hint = guidance.trouble()
    if not source then guidance.status = status; return end
    if status then
        if point then guidance.analyze() end
        down, guidance.status, guidance.hint = true, status, hint
        return
    end
    if down then down = nil; clear('等待就绪') end
    if point and (not current() or (point.started and request and not action and not point.answered)) then retire() end
    if point then
        if point.answered then
            if point.pack then skipHint() end
        elseif request then check() end
        -- Advice follows its cards to other places, but each move is a
        -- command of its own and needs its page.
        if not action or not scene.record.changed() then return end
    end
    local phase = scene.phase()
    if not phase or not scene.ready(phase) then return end
    -- One quiet frame can fall between two animations. Trust the second.
    settled = phase
    if previous ~= phase then return end
    if point then
        -- Another page ends what was still thought about the last one.
        request.more = nil
        if scene.record.read(phase) and follow then follow() end
        return
    end
    local reason
    point, reason = scene.capture(phase)
    if not point then return clear(reason) end
    ask()
    if request and not point.answered then check() end
end

return guidance
