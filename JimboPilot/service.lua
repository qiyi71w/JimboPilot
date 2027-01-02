-- The life of the inference package: start it from its manifest, agree with it,
-- keep it across runs, and end and replace it when it fails.
local record, pipe = ...
local now = love.timer.getTime
local STARTUP, WINDOW, FAULTS = 90, 600, 3
local folder = 'JimboPilot/packages/'..record.identity.package
local platform = jit.os:lower()..'-'..jit.arch
local service = {protocol=record.protocol,rollout=record.rollout}
local handle, deadline, listener, unsupported
local listeners, faults = {}, {}
local endings = {closed='推理包意外退出', overlong='推理包应答过长', failed='推理包无法启动'}

-- `state` is nil until a supported run needs the package, and again when it is
-- to be started anew.
local function stop(reason, hint)
    service.state, service.stopped, service.reason, service.hint = nil, true, reason, hint
end

local function mismatch(m)
    if m.protocol ~= record.protocol then return '推理包协议版本不符' end
    if m.platform ~= platform then return '推理包平台不符' end
    for k,v in pairs(record.identity) do
        if m[k] ~= v then return '推理包身份不符' end
    end
end

local function manifest()
    local text = love.filesystem.read(folder..'/manifest.json')
    if not text then return nil, '未找到推理包', '安装后按 F4 重试' end
    local ok, m = pcall(JSON.decode, text)
    local entry = ok and type(m) == 'table' and m.entry
    if type(entry) ~= 'table' or #entry == 0 then return nil, '推理包清单损坏', '重新安装后按 F4 重试' end
    for _,word in ipairs(entry) do
        if type(word) ~= 'string' then return nil, '推理包清单损坏', '重新安装后按 F4 重试' end
    end
    local reason = mismatch(m)
    if reason then return nil, reason, '更换后按 F4 重试' end
    return m
end

local function start()
    if not pipe.load() then return stop('缺少管道辅助库', '补全后按 F4 重试') end
    local m, reason, hint = manifest()
    if not m then return stop(reason, hint) end
    local root = love.filesystem.getSaveDirectory()..'/'
    handle = pipe.launch(root..folder, m.entry, root..'JimboPilot/package.log')
    service.state, deadline = 'starting', now()+STARTUP
    service.send(JSON.encode{v=record.protocol, op='hello', need=record.capabilities})
end

-- `f(reason)` runs once the failed connection is of no more use, and before
-- anything is cleared away or begun anew. Its process may still exist or have
-- ended by itself. Withdraw every grant that rests on its answers here.
function service.onFault(f)
    listeners[#listeners+1] = f
end

-- `f(message, line)` gets every message after the handshake. JSON.decode drops
-- null and cannot tell {} from []; use service.member for what is handed back.
-- There is one receiver: another call takes the place of the one before.
function service.onMessage(f)
    listener = f
end

function service.fault(reason)
    if not handle then return end
    local old = handle
    handle, deadline = nil, nil
    service.state = nil
    for _,f in ipairs(listeners) do f(reason) end
    pipe.stop(old)
    local t = now()
    while faults[1] and t-faults[1] >= WINDOW do table.remove(faults,1) end
    faults[#faults+1] = t
    if #faults >= FAULTS then stop(reason, '按 F4 重试')
    else service.reason, service.hint = reason, '正在重新启动' end
end

function service.retry()
    if not service.stopped then return end
    faults = {}
    service.stopped, service.reason, service.hint = nil, nil, nil
end

-- One message as a JSON line. False if there is nobody to take it.
function service.send(line)
    if not handle then return false end
    if pipe.send(handle, line) then return true end
    service.fault('推理包停止接收')
    return false
end

-- The text of one member of a JSON object, as it was sent.
function service.member(line, key)
    local depth, i, name = 0, 1, nil
    local from
    while true do
        local at, _, c = line:find('(["{}%[%],:])', i)
        if not at then return end
        i = at+1
        if c == '"' then
            local stop = at
            repeat
                stop = line:find('["\\]', stop+1)
                if not stop then return end
                local slash = line:byte(stop) == 92
                if slash then stop = stop+1 end
            until not slash
            if depth == 1 and not from then name = line:sub(at+1, stop-1) end
            i = stop+1
        elseif c == '{' or c == '[' then depth = depth+1
        elseif c == ':' then
            if depth == 1 and name == key then from = i end
        else
            if depth == 1 then
                if from then return line:sub(from, at-1) end
                name = nil
            end
            if c ~= ',' then depth = depth-1 end
        end
    end
end

local function agree(m)
    if m.event == 'reject' and (m.code == 'protocol' or m.code == 'capability') then
        return service.fault(m.code == 'protocol' and '推理包协议版本不符' or '推理包能力不符')
    elseif m.event == 'fatal' then return service.fault('推理包启动失败')
    elseif m.event ~= 'ready' then return service.fault('推理包应答无效') end
    local has = {}
    for _,name in ipairs(type(m.capabilities) == 'table' and m.capabilities or {}) do has[name] = true end
    for _,name in ipairs(record.capabilities) do
        if not has[name] then return service.fault('推理包能力不符') end
    end
    local reason = mismatch(m)
    if reason then return service.fault(reason) end
    service.identity = {package=m.package,engine=m.engine,sha256=m.sha256}
    service.state, deadline = 'ready', nil
    service.reason, service.hint = nil, nil
end

local function receive(line)
    local ok, m = pcall(JSON.decode, line)
    if not ok or type(m) ~= 'table' then return service.fault('推理包应答无效') end
    if m.v ~= record.protocol then return service.fault('推理包协议版本不符') end
    if service.state == 'starting' then agree(m)
    elseif listener then listener(m, line) end
end

-- Whether the package may be asked about this difficulty.
function service.accepts(stake) return record.stakes[stake] ~= nil end

-- `stake` is the difficulty of an ordinary run with the assistant on, else nil or false.
function service.update(stake)
    local standing = stake and record.stakes[stake]
    unsupported = stake and not standing
    service.experimental = standing == 'experimental'
    -- A few lines at a time, so that no flood of them holds up the frame.
    for _=1,8 do
        if not handle then break end
        local line, ending = pipe.poll(handle)
        if line then receive(line)
        else
            if ending then service.fault(endings[ending]) end
            break
        end
    end
    if deadline and now() >= deadline then service.fault('推理包启动超时') end
    if stake and not unsupported and not handle and not service.stopped then start() end
end

-- Why the package cannot be asked now, and what comes next if that needs
-- saying. Nil when it can.
function service.text()
    if unsupported then return '当前推理包不支持此难度' end
    if service.reason then return service.reason, service.hint end
    if service.state ~= 'ready' then return '正在启动推理包' end
end

return service
