local scene, speed = ...
local preference = 'jimbopilot-mode'
local guidance = {enabled=love.filesystem.read(preference) ~= 'off'}
local source, run, profile, history, point, request, action

local function clear(status)
    request, action = nil, nil
    guidance.status = status
    return false
end

local function currentRun()
    if G.STAGE == G.STAGES.RUN and G.GAME and not G.GAME.challenge and not G.GAME.win_notified
        and G.STATE ~= G.STATES.GAME_OVER then return G.GAME end
end

local function current()
    return point and run == currentRun() and profile == G.SETTINGS.profile and scene.current(point)
end

-- A fresh callback is the request token. It authorizes no game operation,
-- and holds no reference to a native object or to the original observation.
local function receive(token, result)
    if request ~= token then return false end
    if not current() then return clear('局面已变化') end
    local rev = type(result) == 'table' and result.revision
    if token.revision and type(rev) == 'number' and rev <= token.revision then return false end
    if type(result) ~= 'table' or result.protocol ~= 1 then return clear('建议版本不兼容') end
    if type(rev) ~= 'number' or rev % 1 ~= 0 or rev < 1 then return clear('建议格式错误') end
    if scene.ready(point.phase) then
        local reason = scene.validate(point)
        if reason then return clear(reason) end
    end
    token.revision = rev
    local a = result.action
    if a == nil then return clear('暂无建议') end
    if point.phase ~= 'blind' or type(a) ~= 'table' or a.blind ~= point.blind
        or (a.kind ~= 'select' and a.kind ~= 'skip') or not point[a.kind] then return clear('建议不可用') end
    action = {kind=a.kind, node=point[a.kind], label=(a.kind=='select' and '选择' or '跳过')..point.name}
    guidance.status = '等待就绪'
    return true
end

local function ask()
    clear('等待建议')
    local token = {}
    request = token
    source(scene.view(point,history),function(result) return receive(token,result) end)
end

function guidance.analyze()
    scene.release()
    point = nil
    clear('等待就绪')
end

function guidance.setSource(provider)
    source = provider
    guidance.analyze()
end

function guidance.toggle()
    guidance.enabled = not guidance.enabled
    guidance.analyze()
    if not guidance.enabled then speed.restore() end
    guidance.saveFailed = not love.filesystem.write(preference,guidance.enabled and 'on' or 'off')
end

local function check()
    if not scene.ready(point.phase) then guidance.status = '等待就绪'; return end
    local reason = scene.validate(point)
    if reason then return clear(reason) end
    if action then
        guidance.status = action.label
        return action.node
    end
    if request then guidance.status = '等待建议' end
end

function guidance.target()
    if action and current() then return check() or nil end
end

function guidance.update()
    local nextRun = currentRun()
    if nextRun ~= run or profile ~= G.SETTINGS.profile then
        run, profile, history = nextRun, G.SETTINGS.profile, {}
        guidance.analyze()
    end
    if not run or not guidance.enabled then return end
    if not speed.supported then return clear(speed.reason) end
    if not source then guidance.status = '未连接建议源'; return end
    if point and not current() then guidance.analyze() end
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
        history[#history+1] = {phase=phase,blind=point.blind,ante=point.ante,round=point.round}
    end
    ask()
    if request then check() end
end

return guidance
