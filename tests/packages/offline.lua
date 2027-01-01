-- See offline.py. The working folder is the game data folder.
local data, part, detail = ...
local ffi = require('ffi')
local windows = jit.os == 'Windows'
ffi.cdef[[
void Sleep(unsigned long); int usleep(unsigned int); int kill(int, int);
void* OpenProcess(unsigned long, int, unsigned long); int GetExitCodeProcess(void*, unsigned long*); int CloseHandle(void*);
typedef struct { long s, n; } Moment; int clock_gettime(int, Moment*); unsigned long long GetTickCount64(void);
]]
local ahead = 0
local moment = not windows and ffi.new('Moment')
local function clock()
    if windows then return tonumber(ffi.C.GetTickCount64())/1000+ahead end
    ffi.C.clock_gettime(1, moment)
    return tonumber(moment.s)+tonumber(moment.n)/1e9+ahead
end
local function read(path)
    local f = io.open(path, 'rb')
    if not f then return end
    local text = f:read('*a')
    f:close()
    return text
end
love = {timer={getTime=clock}, filesystem={read=read, getSaveDirectory=function() return data end}}
JSON = dofile('json.lua')
local function file(name) return assert(loadfile('Mods/JimboPilot/'..name)) end
local pipe = file('pipe.lua')(data..'/Mods/JimboPilot/bin/')
local record = file('package.lua')()
local service = file('service.lua')(record, pipe)

local slowest = 0
local function frame(stake)
    local t = clock()
    service.update(stake == nil and 8 or stake)
    slowest = math.max(slowest, clock()-t)
    if windows then ffi.C.Sleep(1) else ffi.C.usleep(1000) end
end
local function ready() return service.state == 'ready' end
local function stopped() return service.stopped end
local function wait(test, limit)
    local t = clock()
    while not test() do
        assert(clock()-t < (limit or 60) and (test == stopped or not service.stopped), service.text())
        frame()
    end
end
local function same(a, b) if a ~= b then error(tostring(a)..' instead of '..tostring(b), 2) end end
local package = 'JimboPilot/packages/'..record.identity.package..'/'
local function starts() return tonumber(read(package..'starts') or 0) end
local function child() return tonumber(read('JimboPilot/package.log'):match('child (%d+)')) end
local function alive(pid)
    if not windows then
        -- One that ended and waits to be reaped has ended.
        local state = (read('/proc/'..pid..'/stat') or ''):match('%) (%u)')
        return state ~= nil and state ~= 'Z'
    end
    local h = ffi.C.OpenProcess(0x1000, 0, pid)
    if h == nil then return false end
    local code = ffi.new('unsigned long[1]')
    ffi.C.GetExitCodeProcess(h, code)
    ffi.C.CloseHandle(h)
    return code[0] == 259
end

local cases = {}

local function replay(picks)
    local pages, run = {}, {}
    for line in io.lines('pages.tsv') do
        local row = {}
        for field in (line..'\t'):gmatch('([^\t]*)\t') do row[#row+1] = field end
        pages[#pages+1] = row
    end
    local answers = assert(io.open('answers.jsonl', 'wb'))
    local inbox = {}
    service.onMessage(function(m, line) inbox[#inbox+1] = {m, line} end)
    local function take()
        wait(function() return inbox[1] end, 20)
        return unpack(table.remove(inbox, 1))
    end
    local function register(row, n, command, counts)
        assert(service.send(('{"v":1,"op":"page","game":"%s","n":%d,"command":%s,"turned":[],"visible":%s,"counts":%s}')
            :format(row[1], n, command, row[3], counts)))
        local m, line = take()
        assert(m.event == 'page' and m.game == row[1] and m.n == n, line)
        return assert(service.member(line, 'counts'))
    end
    local id = 0
    local function ask(row, n)
        id = id+1
        assert(service.send(('{"v":1,"op":"ask","game":"%s","point":"%d","id":%d,"page":%d,"targets":%s,"previous":%s,"ready":true,"think":false}')
            :format(row[1], n, id, n, row[5], row[6])))
        local m, line = take()
        assert(m.event == 'immediate' and m.id == id and m.point == tostring(n), line)
        local last, text = take()
        assert(last.event == 'end' and last.id == id, text)
        return assert(service.member(line, 'action'))
    end
    wait(ready, 90)
    local size = 0
    for i, row in ipairs(pages) do
        run[i] = register(row, i, row[2], 'null')
        size = math.max(size, #run[i])
        answers:write('{"n":', i, ',"counts":', run[i])
        if row[4] then
            row.action = ask(row, i)
            answers:write(',"id":', row[4], ',"action":', row.action)
        end
        answers:write('}\n')
    end
    answers:close()
    print('largest counts: '..size..' bytes; longest frame: '..math.floor(slowest*1e4)/10 ..' ms')
    if not picks then return end
    -- A page with its own counts leaves them as they are, and the next page is the same as ever.
    for i, row in ipairs(pages) do
        same(register(row, i, 'null', run[i]), run[i])
        local after = pages[i+1]
        if after and after[1] == row[1] then same(register(after, i+1, after[2], 'null'), run[i+1]) end
    end
    for pick in picks:gmatch('%d+') do
        pick = tonumber(pick)
        service.fault('test')
        service.retry()
        wait(ready, 90)
        id = 0
        local compared = 0
        for i = pick, #pages do
            local row = pages[i]
            if row[1] ~= pages[pick][1] then break end
            same(register(row, i, i == pick and 'null' or row[2], i == pick and run[i] or 'null'), run[i])
            if row[4] then same(ask(row, i), row.action) end
            compared = compared+1
        end
        print('page '..pick..' of '..pages[pick][1]..': '..compared..' pages equal after the restart')
        ahead = ahead+600
    end
    -- What the package must refuse, and that it goes on afterwards.
    local row, after = pages[1], pages[2]
    local function refused(code, n, command, counts, turned, visible)
        assert(service.send(('{"v":1,"op":"page","game":"%s","n":%d,"command":%s,"turned":%s,"visible":%s,"counts":%s}')
            :format(row[1], n, command, turned or '[]', visible or row[3], counts)))
        local m, line = take()
        assert(m.event == 'page-error' and m.code == code and m.n == n, code..': '..line)
    end
    local kept = run[1]
    refused('counts', 1, 'null', (kept:gsub('"v":1', '"v":2')))
    refused('counts', 1, 'null', '{}')
    refused('counts', 1, 'null', (kept:gsub('"missed":0', '"missed":-1')))
    refused('invalid', 1, after[2], kept)
    refused('order', 2, after[2], 'null')
    same(register(row, 1, 'null', 'null'), kept)
    refused('order', 3, after[2], 'null')
    refused('order', 2, after[2], 'null') -- the page went with the refusal
    register(row, 1, 'null', 'null')
    refused('turned', 1, 'null', 'null', '[{"slot":0,"card":{}}]')
    refused('page', 1, 'null', 'null', nil, '{}')
    refused('page', 1, 'null', 'null', nil, (row[3]:gsub('"stake":8', '"stake":9')))
    register(row, 1, 'null', 'null')
    assert(service.send(('{"v":1,"op":"ask","game":"%s","point":"x","id":%d,"page":2,"targets":%s,"previous":null,"ready":true,"think":false}')
        :format(row[1], id+1, row[5])))
    same(take().event, 'reject')
    -- A new page ends the question about the last one.
    local thinking
    for i, p in ipairs(pages) do
        if p[4] and p[3]:find('"state":"SELECTING_HAND"', 1, true) then thinking = i; break end
    end
    row = pages[thinking]
    register(row, thinking, 'null', run[thinking])
    assert(service.send(('{"v":1,"op":"ask","game":"%s","point":"y","id":%d,"page":%d,"targets":%s,"previous":%s,"ready":true,"think":true}')
        :format(row[1], id+2, thinking, row[5], row[6])))
    assert(service.send(('{"v":1,"op":"page","game":"%s","n":%d,"command":null,"turned":[],"visible":%s,"counts":%s}')
        :format(row[1], thinking, row[3], run[thinking])))
    local last
    repeat
        local m = take()
        if m.event == 'end' then last = m.reason end
    until m.event == 'page'
    same(last, 'superseded')
    print('refusals and supersession as agreed')
end
function cases.replay() replay() end
function cases.resume() replay(detail) end

-- The bridge says hello by itself, and again to the process that follows one that was told to quit.
function cases.messages()
    local inbox, poll = {}, pipe.poll
    function pipe.poll(handle)
        local line, ending = poll(handle)
        if line then inbox[#inbox+1] = line end
        return line, ending
    end
    local answers, cut = assert(io.open('answers.jsonl', 'wb')), {}
    for row in io.lines('messages.tsv') do
        local op, text = row:match('^([^\t]*)\t(.*)$')
        if op == 'expect' then
            local line, m
            repeat
                wait(function() return inbox[1] end, 90)
                line = table.remove(inbox, 1)
                m = JSON.decode(line)
            -- How far a question came before it was cut short differs from time to time.
            until m.event == text or not cut[m.id] or m.event ~= 'thinking' and m.event ~= 'update'
            answers:write(line, '\n')
        elseif op == 'cut' then cut[tonumber(text)] = true
        elseif op ~= 'hello' then assert(service.send(text)) end
    end
    answers:close()
end

function cases.missing()
    frame(); same(service.text(), '未找到推理包')
    frame(); assert(stopped() and service.send('{}') == false)
end

function cases.library()
    frame(); same(service.text(), '缺少管道辅助库')
    same(starts(), 0)
end

function cases.unreadable()
    frame(); same(service.text(), '推理包清单损坏')
    same(starts(), 0)
end

local reasons = {protocol='推理包协议版本不符', v='推理包协议版本不符', platform='推理包平台不符', capabilities='推理包能力不符'}
function cases.manifest()
    frame(); same(service.text(), reasons[detail] or '推理包身份不符')
    for _=1,50 do frame() end
    same(starts(), 0)
end

function cases.refused()
    wait(stopped)
    same(service.text(), reasons[detail] or '推理包身份不符')
    same(starts(), 3)
    same(read(package..'received'):gsub('hello', ''), '\n\n\n')
end

function cases.absent()
    wait(stopped)
    same(service.text(), '推理包无法启动')
end

function cases.failing()
    local expected = {half='推理包启动超时', silent='推理包启动超时', long='推理包应答过长', exit='推理包意外退出'}
    if detail == 'half' or detail == 'silent' then
        for n=1,3 do
            wait(function() return starts() == n end)
            ahead = ahead+88
            for _=1,20 do frame() end
            same(service.state, 'starting')
            ahead = ahead+2
            wait(function() return service.stopped or service.state == 'starting' and service.reason end)
        end
    end
    wait(stopped)
    local reason, hint = service.text()
    same(reason, expected[detail]); same(hint, '按 F4 重试')
    same(starts(), 3)
    for _=1,50 do frame() end
    same(starts(), 3)
    -- Repaired by the player, then tried again by hand.
    local f = assert(io.open(package..'script.json', 'wb')); f:write('["ready"]'); f:close()
    service.retry()
    wait(ready)
    same(starts(), 4)
    assert(slowest < .05, 'a frame took '..slowest)
end

function cases.scope()
    record.stakes[5] = nil
    for _=1,20 do frame(false) end
    same(starts(), 0)
    for _=1,20 do frame(5) end
    same(starts(), 0); same(service.text(), '当前推理包不支持此难度')
    wait(ready)
    same(service.text(), nil)
    for _=1,20 do frame(false) end
    for _=1,20 do frame(5) end
    for _=1,20 do frame() end
    assert(ready() and starts() == 1)
end

function cases.order()
    local seen, heard, old = {}, {}, nil
    service.onMessage(function(m)
        heard[#heard+1] = m.start
        if m.start == 1 and #heard == 3 then service.fault('test') end
    end)
    service.onFault(function(reason)
        seen[#seen+1] = reason
        old = child()
        assert(alive(old), 'ended before the client was told')
        same(starts(), 1)
        same(service.send('{}'), false)
    end)
    wait(function() return #seen == 1 end)
    same(service.text(), 'test')
    wait(ready)
    same(starts(), 2)
    wait(function() return not alive(old) end, 5)
    assert(service.send('{"op":"page","game":"g","n":1}'))
    wait(function() return heard[4] end)
    for _=1,50 do frame() end
    -- Ninety-seven more of the first process never arrived.
    same(table.concat(heard, ' '), '1 1 1 2')
end

function cases.spaced()
    local function fail() wait(ready); service.fault('test') end
    fail(); ahead = ahead+590
    fail(); ahead = ahead+20
    fail(); assert(not stopped())
    fail(); assert(stopped())
end

function cases.gone()
    wait(ready)
    local pid = child()
    -- Not reading the end of it, only writing to it.
    local t = clock()
    while clock()-t < 2 do
        if service.state then service.send('{"op":"none"}') end
        if windows then ffi.C.Sleep(20) else ffi.C.usleep(20000) end
    end
    assert(not alive(pid), 'the child outlived the package')
    wait(function() return starts() == 2 end)
    wait(ready)
end

cases[part]()
