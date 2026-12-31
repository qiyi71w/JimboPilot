-- The package's process in the real client. Loaded by the private test profile.
local mode, fps = os.getenv('PROBE_MODE'), tonumber(os.getenv('PROBE_FPS'))
local guide, step, speed, service = JimboPilot.guidance, JimboPilot.step, JimboPilot.speed, JimboPilot.service
local now, dir = love.timer.getTime, os.getenv('HOME')..'/evidence/'
local log = assert(io.open(dir..'timing','w'))
local frame, clicks = 0, 0
local lastFrame, longest, counted, began
local function note(...)
    log:write(frame,'\t',now())
    for i=1,select('#',...) do log:write('\t',tostring(select(i,...))) end
    log:write('\n'); log:flush()
end
local function save(name,text)
    local f=assert(io.open(dir..name,'w')); f:write(text); f:close()
end
local function wait(label,test,limit)
    local t=now()
    while not test() do
        assert(now()-t<(limit or 30),'timeout '..label..' '..tostring(guide.status)..' '..tostring(service.state))
        coroutine.yield()
    end
    note(label,G.STATE,service.state,service.text())
end
local function frames(n) for _=1,n do coroutine.yield() end end
local function shot(label)
    note('capture',label,guide.status,guide.hint)
    -- Encoding the image holds up its own frame.
    local kept=longest; longest=nil
    love.graphics.captureScreenshot(label..'.png'); frames(3)
    longest=kept
end
local center,send=assert(loadfile(os.getenv('HOME')..'/probe/window_input.lua'))(save,wait,frames)
local function input(action,node,y)
    local key=action=='key'
    local x=0
    if type(node)=='table' then x,y=center(node) elseif not key then x=node end
    clicks=clicks+1
    note('send',clicks,action,key and node or x,y)
    send(clicks,{choice=key and node or action,action=action,x=x,y=y or 0,step=true,hold=.05})
end
local function processes(how)
    clicks=clicks+1
    send(clicks,{watch=how or 'look'})
    local f=assert(io.open(dir..'processes'..clicks..'.json')); local rows=JSON.decode(f:read('*a')); f:close()
    -- Lovely opens a console for the game itself on Windows.
    for i=#rows,1,-1 do if rows[i][2]=='conhost.exe' then table.remove(rows,i) end end
    note('processes',clicks,#rows)
    return rows
end
local function same(a,b)
    assert(#a==#b and #a>0)
    for i=1,#a do assert(a[i][1]==b[i][1],'another process') end
end
local function menu()
    wait('menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end,80)
    frames(5)
end
local function measure() longest,counted=0,0 end
local function run(stake)
    -- The game holds a frame itself while it sets up a run, with or without a package.
    measure()
    G.FUNCS.start_run(nil,{stake=stake,seed=os.getenv('PROBE_SEED')})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    frames(10)
    note('frames','run start',counted,'longest',longest)
    longest=nil
end
local function connected() return service.state=='ready' end
-- What the package's own work took of a frame.
local work=0
local update=service.update
function service.update(...)
    local t=now()
    update(...)
    work=math.max(work,now()-t)
end
local function measured(label)
    note('frames',label,counted,'longest',longest,'service',work)
    -- Drawing the full panel for the first time took up to .35 s on a busy host that renders in software. The
    -- package's own share is what must stay small, and a wait for it would last seconds.
    assert(longest<.5 and work<.05,label..': a frame took '..longest..', the package '..work)
    longest=nil
end

-- What each key changed before the next line of the game ran.
local key=love.keypressed
local pressed={}
function love.keypressed(k,...)
    local enabled,status=guide.enabled,step.status
    key(k,...)
    pressed[k]={frame=frame,from=enabled,enabled=guide.enabled,before=status,status=step.status}
    note('key',k,enabled,guide.enabled,status,step.status)
end
-- The next update draws from what the key left behind.
local function urgent(label)
    guide.setSource(function(_,reply) reply{protocol=1,revision=1,action={kind='select',blind='Small'}} end)
    wait(label..' plan',function() return guide.plan() and guide.plan().ready end)
    local wake,held=step.wake
    function step.wake(job) held=job; job.due=now()+5; return wake(job) end
    input('key','F9'); assert(held and step.status=='单步执行')
    input('key','F10')
    step.wake=wake
    assert(pressed.f10.before=='单步执行' and pressed.f10.status=='已停止')
    frames(5); assert(G.STATE==G.STATES.BLIND_SELECT and G.GAME.round==0)
    guide.setSource(nil)
    input('key','F8')
    assert(pressed.f8.from and not pressed.f8.enabled and not guide.enabled)
    shot(label..'-closed')
    -- The button at the right edge, 110 units wide.
    local w,h=love.graphics.getDimensions()
    input('click',w-63*math.min(w/1280,h/720),h/2)
    assert(guide.enabled)
end

local cases={}
local function reuse()
    run(1)
    note('white',service.text())
    assert(service.text()=='当前推理包不支持此难度' and not service.state and #processes()==0)
    shot('stake')
    G.FUNCS.go_to_menu(); menu()
    assert(not service.state)
    run(8)
    assert(service.state)
    measure()
    if not connected() then shot('starting') end
    wait('connected',connected,90)
    measured('starting')
    frames(5); shot('connected')
    local first=processes()
    input('key','F1'); shot('connected-full'); input('key','F1')
    G.FUNCS.go_to_menu(); menu()
    assert(connected())
    run(8); same(first,processes())
    input('key','F8'); assert(not guide.enabled); frames(20)
    guide.toggle(); frames(5)
    G.FUNCS.go_to_menu(); menu(); run(1); frames(5)
    assert(connected()); same(first,processes())
end
function cases.Live() reuse() end
function cases.Kill() reuse(); return 'kill' end
function cases.Quit() run(8); wait('connected',connected); processes() end
function cases.Crash() run(8); wait('connected',connected); return 'kill' end

function cases.Missing()
    run(8)
    assert(service.text()=='未找到推理包' and guide.status=='未找到推理包')
    shot('missing'); measure(); input('key','F1'); frames(5); measured('panel'); shot('missing-full')
    input('click',G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'))
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
end

local function hanging(whole)
    run(8)
    measure()
    assert(service.state=='starting' and guide.status=='正在启动推理包')
    shot('starting')
    urgent('hanging')
    assert(service.state=='starting')
    if whole then
        wait('expired',function() return service.reason end,95)
        note('waited',now()-began)
        assert(service.reason=='推理包启动超时' and math.abs(now()-began-90)<.5)
        frames(3); shot('restarting')
    else for _=1,300 do coroutine.yield() end end
    measured('hanging')
    processes()
end
function cases.Silent() hanging(true) end
function cases.Half() hanging() end

function cases.Long()
    run(8)
    measure()
    wait('stopped',function() return service.stopped end)
    assert(guide.status=='推理包应答过长' or service.reason=='推理包应答过长')
    urgent('stopped')
    measured('long')
    shot('overlong')
end

function cases.Exit()
    run(8)
    measure()
    wait('stopped',function() return service.stopped end)
    frames(3)
    assert(guide.status=='推理包意外退出' and guide.hint=='按 F4 重试')
    shot('stopped')
    input('key','F1'); shot('stopped-full')
    input('key','F2'); input('key','F2'); shot('stopped-hidden'); input('key','F2')
    frames(60); assert(service.stopped)
    input('key','F4')
    wait('connected',connected)
    measured('exits')
    frames(3); shot('recovered')
    processes()
end

-- Advice from a test source while the package runs beside it: guidance and one
-- single step, on any platform.
function cases.Step()
    run(8)
    wait('connected',connected,90)
    note('speed',speed.supported,speed.reason)
    local requests={}
    guide.setSource(function(_,reply) requests[#requests+1]=reply end)
    input('key','F1')
    wait('request',function() return requests[1] end)
    assert(requests[1]{protocol=1,revision=1,action={kind='select',blind='Small'}})
    wait('guided',function() return guide.target() end); shot('guided-blind')
    input('click',guide.target())
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and requests[2] end)
    assert(requests[2]{protocol=1,revision=1,action={kind='play',cards={1,2}}})
    wait('marked',function() return guide.plan() and guide.plan().ready end); shot('guided-hand')
    local round=G.GAME.current_round
    local hands,a,b=round.hands_left,G.hand.cards[1],G.hand.cards[2]
    input('key','F9')
    wait('played',function() return round.hands_left==hands-1 end)
    wait('settled',function() return requests[3] end)
    assert(a.area~=G.hand and b.area~=G.hand and round.hands_left==hands-1 and #G.hand.highlighted==0)
    assert(speed.supported==(jit.os=='Linux') and (speed.supported or speed.reason=='倍率未验证' and not speed.request(4)))
    shot('stepped')
    processes()
end

local co=coroutine.create(function()
    menu()
    G.FPS_CAP=fps
    love.window.updateMode(960,540,{fullscreen=false,vsync=0}); love.resize(960,540)
    note('client',jit.os,G.VERSION,love.window.hasFocus())
    if cases[mode]()=='kill' then
        save('result','ok')
        processes('kill')
        frames(500); error('still here')
    end
end)
local nativeUpdate=love.update
function love.update(dt)
    local t=now()
    if longest and lastFrame then
        longest,counted=math.max(longest,t-lastFrame),counted+1
        if t-lastFrame>.1 then note('slow',t-lastFrame,'service',work) end
    end
    lastFrame=t
    nativeUpdate(dt)
    if not began and service.state then began=t end
    local ok,err=coroutine.resume(co)
    frame=frame+1
    if not ok or coroutine.status(co)=='dead' then
        save('result',ok and 'ok' or debug.traceback(co,tostring(err)))
        love.event.quit()
    end
end
