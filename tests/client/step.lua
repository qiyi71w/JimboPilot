-- Loaded by the private test profile, never by the player mod.
local mode, fps = os.getenv('PROBE_MODE'), tonumber(os.getenv('PROBE_FPS'))
local suite, rate = mode:sub(1,-2), tonumber(mode:sub(-1))
local guide, speed, step = JimboPilot.guidance, JimboPilot.speed, JimboPilot.step
local now, dir = love.timer.getTime, os.getenv('HOME')..'/evidence/'
local log = assert(io.open(dir..'timing','w'))
local frame, seq, clicks, requests = 0, 0, 0, {}
local function note(...)
    seq = seq+1
    log:write(seq,'\t',frame,'\t',now())
    for i=1,select('#',...) do log:write('\t',tostring(select(i,...))) end
    log:write('\n'); log:flush()
end
local function save(name, text)
    local f=assert(io.open(dir..name,'w')); f:write(text); f:close()
end
local function wait(label, predicate)
    local t=now()
    while not predicate() do
        assert(now()-t<(label=='menu' and 80 or 30),'timeout '..label..' '..tostring(guide.status))
        coroutine.yield()
    end
    note(label,G.STATE,guide.status,speed.current())
end
local function frames(n) for i=1,n do coroutine.yield() end end
local function shot(label)
    note('capture',label,guide.status)
    love.graphics.captureScreenshot(label..'.png'); frames(2)
end
local function center(node)
    if not node then return 0,0 end
    local g=love.graphics
    g.push(); g.origin(); node:translate_container(); prep_draw(node,1)
    local x,y=g.transformPoint(node.VT.w/2,node.VT.h/2)
    g.pop(); g.pop(); return x,y
end
local function input(action,node,other)
    local key=type(node)=='string'
    local x,y=center(not key and type(node)=='table' and node)
    local tx,ty=center(action=='drag' and other)
    if type(node)=='number' then x,y=node,other end
    clicks=clicks+1
    note('send',clicks,action,key and node or x,y)
    save('click'..clicks,JSON.encode({choice=key and node or action,x=x,y=y,action=action,step=true,hold=key and other or .12,
        toX=tx,toY=ty,DISPLAY=os.getenv('DISPLAY'),XAUTHORITY=os.getenv('XAUTHORITY')}))
    wait('done '..clicks,function()
        local f=io.open(dir..'done'..clicks)
        if f then f:close(); return true end
    end)
    frames(2)
end
local function source(view,reply)
    requests[#requests+1]={view=view,reply=reply}
    note('request',#requests,view.phase,view.hands,view.discards,view.score)
    save('request'..#requests..'.json',JSON.encode(view))
end
local function reply(req,kind,revision)
    local ok=req.reply{protocol=1,revision=revision or 1,action={kind=kind,cards={1,2}}}
    note('reply',kind,revision or 1,ok)
    return ok
end
local function click(c)
    local before=not not c.highlighted
    input('click',c)
    wait('player '..c.ID,function() return speed.ready() and before~=not not c.highlighted end)
end
local function ids(cards)
    local result={}
    for i,c in ipairs(cards) do result[i]=c.ID end
    return table.concat(result,',')
end
local gate={starts=0,sends=0,accepted=0,losses=0}
local function instrument(executor)
    local start,stop,cancel,wake=step.start,step.stop,step.cancel,step.wake
    local current, inside, checks
    local function snapshot(label,...)
        local g=G.GAME
        note(label,...)
        if not G.hand then note('hand released',G.STATE); return end
        note('state',ids(G.hand.highlighted),g.round_scores.cards_played.amt,g.round_scores.cards_discarded.amt,
            g.current_round.hands_left,g.current_round.discards_left,g.chips,step.status,speed.current(),G.STATE)
    end
    function step.start()
        local ok=start()
        if ok then gate.starts=gate.starts+1; gate.sent=0 end
        snapshot('authorize',ok,gate.starts)
        return ok
    end
    function step.cancel()
        local active=step.status=='单步执行'
        cancel()
        if active and step.status=='已停止' then snapshot('revoked',gate.starts) end
    end
    function step.stop()
        stop(); snapshot('stop',gate.starts)
    end
    function step.wake(job)
        if job~=current then
            current=job
            if gate.delay then job.due=now()+gate.delay; gate.delay=nil end
            note('queue',gate.starts,job,job.grant,job.grant.action,job.due)
        end
        if gate.hold==gate.sent then gate.blocked=job; return end
        inside,checks=job,0
        wake(job)
        inside=nil
    end
    function gate.release(stale)
        local n=gate.sends
        assert(stale and now()>=stale.due)
        note('old wake',stale,stale.grant)
        wake(stale)
        assert(n==gate.sends)
        note('blocked',stale)
    end
    local matches,send=executor.matches,executor.send
    function executor.matches(state,action)
        local ok=matches(state,action)
        if inside and now()>=inside.due then
            checks=checks+1
            if checks==2 and ok and action.ready then
                note('final check',inside,action.node and action.node.config.id)
                if gate.before and action.node then
                    gate.before=false
                    note('injected before'); step.stop()
                end
            end
        end
        return ok
    end
    function executor.send(state,action)
        assert(love.window.hasFocus() and speed.ready() and not G.SETTINGS.paused)
        gate.sends,gate.sent=gate.sends+1,gate.sent+1
        local c=action.cancel or action.pick
        snapshot('dispatch',gate.starts,inside,c and c.ID or action.node.config.id)
        return send(state,action)
    end
    local native=Card.click
    function Card:click(...)
        snapshot('card in',self.ID,inside or 'window/context')
        local result=native(self,...)
        snapshot('card out',self.ID)
        return result
    end
    local unmark=CardArea.unhighlight_all
    function CardArea:unhighlight_all(...)
        if self==G.hand then note('unmark',step.status,ids(self.highlighted)) end
        return unmark(self,...)
    end
    for kind,counter in pairs({play='cards_played',discard='cards_discarded'}) do
        local key=kind..'_cards_from_highlighted'
        local submit=G.FUNCS[key]
        G.FUNCS[key]=function(...)
            local score=G.GAME.round_scores[counter]
            local count=score.amt
            gate.objects=ids(G.hand.highlighted)
            snapshot('native in',kind,inside or 'window')
            local result=submit(...)
            snapshot('native out',kind,score.amt-count)
            if score.amt-count==2 then
                gate.accepted=gate.accepted+1
                gate.acceptFrame=frame
                if gate.after then
                    gate.after=false
                    note('injected after'); step.stop()
                end
            end
            return result
        end
    end
    local key,down,up,focus=love.keypressed,love.mousepressed,love.mousereleased,love.focus
    function love.keypressed(k,...)
        note('key',k)
        if k=='f10' then gate.busy=not speed.ready(); note('urgent',gate.busy,G.STATE) end
        key(k,...)
        if k=='f10' and gate.window then
            gate.release(gate.window); gate.window=nil
        end
    end
    function love.mousepressed(x,y,b,...)
        note('down',b,x,y,love.mouse.isDown(b))
        if b==1 and not love.mouse.isDown(b) and gate.up==frame then gate.tap=true end
        down(x,y,b,...)
    end
    function love.mousereleased(x,y,b,...)
        gate.up=frame
        note('up',b,x,y); up(x,y,b,...)
    end
    function love.focus(v)
        note('focus',v)
        focus(v)
        if not v then
            gate.losses=gate.losses+1
            if gate.onLoss then gate.onLoss() end
        end
    end
end
local function run()
    wait('menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end)
    G.FPS_CAP=fps
    local width=suite=='Race' and 640 or 960
    local height=width*9/16
    love.window.updateMode(width,height,{fullscreen=false,vsync=0}); love.resize(width,height)
    note('window size',love.graphics.getDimensions())
    G.FUNCS.start_run(nil,{stake=1,seed=os.getenv('PROBE_SEED')})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    assert(speed.request(rate) and speed.current()==rate)
    frames(12)
    input('click',G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'))
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    frames(12)
    local h=G.hand.cards
    local a,b,w=h[1],h[2],h[5]
    assert(guide.status=='未连接建议源')
    input('key','F9'); assert(#G.hand.highlighted==0)
    guide.setSource(source)
    wait('first request',function() return requests[1] end)
    local req=requests[1]
    local discard=suite=='AD' or suite=='MD' or suite=='Draw' or suite=='Cuts'
    local kind=discard and 'discard' or 'play'
    assert(reply(req,kind))
    instrument(guide.plan().executor)
    note('initial',suite,ids(h),a.ID,b.ID,w.ID,rate,fps)
    local function authorize(n,early)
        gate.hold,gate.blocked=n,nil
        local starts=gate.starts
        input('key','F9')
        assert(gate.starts==starts+1)
        if n then
            wait('barrier '..n,function() return gate.blocked and (early or now()>=gate.blocked.due) and speed.ready() end)
            assert(gate.sent==n and gate.accepted==0)
            return gate.blocked
        end
    end
    local function refresh()
        local count=#requests
        guide.analyze()
        wait('new request',function() return #requests>count end)
        req=requests[#requests]
        assert(reply(req,kind))
        return req
    end
    if suite=='Guard' then
        local first=authorize(0)
        assert(not reply(req,'discard',2) and guide.plan().kind=='play')
        input('key','F10')
        gate.hold=nil; gate.release(first)
        assert(#G.hand.highlighted==0 and gate.sends==0)
    end
    click(w); shot('wrong')
    if suite=='MP' or suite=='MD' then
        click(w); click(a); click(b)
        input('click',assert(guide.target()))
        assert(gate.starts==0 and gate.sends==0)
    elseif suite=='AP' or suite=='AD' then
        authorize(2)
        assert(a.highlighted and not w.highlighted and not b.highlighted)
        shot('running')
        local starts=gate.starts
        input('key','F9'); assert(gate.starts==starts and not reply(req,kind,2))
        gate.hold=nil
    else
        local cases=assert(loadfile(os.getenv('HOME')..'/probe/step_cases.lua'))({
            gate=gate,req=req,rate=rate,authorize=authorize,refresh=refresh,reply=reply,
            input=input,click=click,wait=wait,frames=frames,shot=shot,note=note,
        })
        if not cases[suite]() then return end
    end
    wait('accepted',function() return gate.accepted>0 end)
    local sent=gate.sends
    assert(gate.objects==ids({a,b}) and not w.highlighted)
    if suite=='AP' or suite=='Race' then
        assert(step.pending and guide.status=='结果待确认' and not step.start())
        shot('pending')
    elseif suite=='Draw' or suite=='Score' then
        assert(not speed.ready())
        input('key','F10'); assert(gate.busy)
        input('right',w); note('in flight',G.STATE,speed.ready())
        if suite=='Score' then
            input('click',w); input('drag',w,G.hand.cards[#G.hand.cards])
            assert(not w.highlighted and not speed.ready())
        end
    end
    wait('settled',function() return requests[#requests]~=req and speed.ready() end)
    local g,r=G.GAME,G.GAME.current_round
    note('final',ids(G.hand.cards),r.hands_left,r.discards_left,g.chips,gate.accepted,gate.sends)
    assert(r.hands_left==(discard and 4 or 3) and r.discards_left==(discard and 3 or 4))
    assert(g.chips==(discard and 0 or 16) and #G.hand.cards==8 and #G.hand.highlighted==0)
    assert(a.area~=G.hand and b.area~=G.hand and w.area==G.hand)
    assert(not step.pending and not reply(req,kind,99) and gate.accepted==1)
    if suite=='Draw' or suite=='Score' or suite=='Race' then assert(not speed.override and not speed.pending) end
    assert(reply(requests[#requests],kind))
    shot('settled'); frames(12)
    assert(#G.hand.highlighted==0 and sent==gate.sends)
    click(G.hand.cards[1]); assert(gate.sends==sent and gate.accepted==1)
    shot('player')
end
local co=coroutine.create(run)
local update=love.update
function love.update(dt)
    local before=step.status
    update(dt)
    if before~=step.status then
        note('status',step.status,guide.status,speed.current())
        if step.status=='已提交' and (suite=='AP' or suite=='AD') then
            love.graphics.captureScreenshot('confirmed.png')
        end
    end
    local ok,err=coroutine.resume(co)
    -- Events pumped before update belong to the upcoming update.
    frame=frame+1
    if not ok or coroutine.status(co)=='dead' then
        save('result',ok and 'ok' or debug.traceback(co,tostring(err)))
        love.event.quit()
    end
end
