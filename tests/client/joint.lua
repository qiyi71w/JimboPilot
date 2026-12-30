-- Mounted only in the disposable client. All controls use the X window.
local mode,fps=os.getenv('PROBE_MODE'),tonumber(os.getenv('PROBE_FPS'))
local suite,rate=mode:match('^(%a+)([14])$')
rate=tonumber(rate)
local discard=suite:sub(1,4)=='Draw'
local cash=suite:sub(1,4)=='Cash'
local takeover=suite:find('Take')~=nil
local cut=takeover or suite:find('Cut')~=nil
local guide,speed,step=JimboPilot.guidance,JimboPilot.speed,JimboPilot.step
local now,dir=love.timer.getTime,os.getenv('HOME')..'/evidence/'
local log=assert(io.open(dir..'timing','w'))
local frame,seq,inputs=0,0,0
local function note(...)
    seq=seq+1
    log:write(seq,'\t',frame,'\t',now())
    for i=1,select('#',...) do log:write('\t',tostring(select(i,...))) end
    log:write('\n'); log:flush()
end
local function save(name,value)
    local f=assert(io.open(dir..name,'w')); f:write(value); f:close()
end
local function frames(n) for i=1,n do coroutine.yield() end end
local function wait(label,test)
    local deadline=now()+60
    while not test() do
        assert(now()<deadline,'timeout: '..label)
        frames(1)
    end
    note(label,G.STATE,guide.status,step.status,speed.current(),speed.pending)
end
local function shot(name)
    note('capture',name); love.graphics.captureScreenshot(name..'.png'); frames(2)
end
local function center(node)
    local g=love.graphics
    g.push(); g.origin(); node:translate_container(); prep_draw(node,1)
    local x,y=g.transformPoint(node.VT.w/2,node.VT.h/2)
    g.pop(); g.pop(); return x,y
end
local function input(action,x,y,tx,ty)
    local key=action=='key' and x
    if type(x)=='table' then x,y=center(x) end
    inputs=inputs+1
    note('window',inputs,action,x,y)
    save('click'..inputs,JSON.encode({step=true,choice=key or action,action=action,x=key and 0 or x or 0,
        y=y or 0,toX=tx,toY=ty,hold=key and y or .1,DISPLAY=os.getenv('DISPLAY'),XAUTHORITY=os.getenv('XAUTHORITY')}))
    wait('done '..inputs,function()
        local f=io.open(dir..'done'..inputs)
        if f then f:close(); return true end
    end)
    frames(2)
end
local buttons={expand={1232,234},start={1163,381},stop={1163,413},guide={1100,381},analyze={1220,381},
    hide={1100,413},close={1220,413},show={1215,356},[1]={1093,445},[4]={1150,445}}
local scale
local function panel(id)
    local p=buttons[id]
    input('click',p[1]*scale,p[2]*scale)
end
local requests={}
local function source(view,reply)
    requests[#requests+1]=reply
    save('request'..#requests..'.json',JSON.encode(view))
    note('request',#requests,view.phase,view.hands,view.discards,view.score)
end
local function offer(kind,slots)
    local reply=requests[#requests]
    assert(reply{protocol=1,revision=1,action={kind=kind,cards=slots or {1,2}}})
    note('offer',#requests,kind); frames(2)
    return reply
end
local sends,grants,stops=0,0,0
local ticket,delay,release,deadline,waited,accepted,lostBusy
local function observe(executor)
    local wake,start,stop,cancel,send=step.wake,step.start,step.stop,step.cancel,executor.send
    release=wake
    local key,down,focus=love.keypressed,love.mousepressed,love.focus
    function love.keypressed(k,...)
        note('key',k,G.STATE,speed.current(),speed.pending); return key(k,...)
    end
    function love.mousepressed(x,y,b,...)
        note('press',x,y,b,G.STATE,speed.current(),speed.pending); return down(x,y,b,...)
    end
    function love.focus(value)
        if not value then
            lostBusy=not speed.ready()
            love.graphics.captureScreenshot('blur.png')
        end
        note('focus',value,G.STATE,step.status,speed.ready()); return focus(value)
    end
    function step.start()
        local ok=start()
        if ok then grants=grants+1 end
        note('authorize',ok,grants); return ok
    end
    function step.stop()
        stops=stops+1; stop(); note('stopped',step.status,speed.current(),speed.pending)
    end
    function step.cancel()
        local active=step.status=='单步执行'
        cancel()
        if active and step.status=='已停止' then note('revoked',grants,speed.current(),speed.pending) end
    end
    function step.wake(t)
        if ticket~=t then
            ticket=t
            if suite=='Clock' then delay=({.5,5,0})[sends+1] end
            if delay then t.due=now()+delay end
            if suite=='Clock' and sends==1 then deadline=now() end
            note('queued',grants,t,t.grant,t.due)
        end
        if deadline and now()>=deadline+.25 then
            note('deadline',now()-deadline,speed.current()); assert(now()<t.due); deadline=nil
        end
        return wake(t)
    end
    function executor.send(state,action)
        sends=sends+1
        local card=action.cancel or action.pick
        note('dispatch',sends,grants,ticket,card and card.ID or action.node.config.id,speed.current())
        assert(speed.ready() and love.window.hasFocus() and not G.OVERLAY_MENU)
        local g=G.GAME
        local counter=g.round_scores[action.kind=='discard' and 'cards_discarded' or 'cards_played']
        local count=counter.amt
        note('due delta',now()-ticket.due)
        assert(now()>=ticket.due)
        local confirm=send(state,action)
        if not card then
            accepted=counter.amt-count
            note('native',accepted,g.current_round.hands_left,g.current_round.discards_left,g.chips)
        elseif suite=='Button' and sends==1 then
            -- Observe the natural gap in the selection frame, before the
            -- real button callback is updated. Do not create a fake lock.
            waited=not guide.target()
            note('selection frame',waited,G.buttons:get_UIE_by_ID('play_button').config.button)
        end
        return confirm
    end
end
local function stale(old)
    local n=sends
    wait('stale due',function() return now()>=old.due end)
    note('release',old); release(old); assert(sends==n); note('blocked',old)
end
local function xtest(args)
    assert(os.execute('xdotool search --onlyvisible --name Balatro '..args)==0)
end
local function tap(id)
    local x,y
    if type(id)=='table' then x,y=center(id)
    else x,y=buttons[id][1]*scale,buttons[id][2]*scale end
    return ('mousemove --window %%1 %d %d mousedown 1 mouseup 1'):format(x,y)
end
local function batch(command,count)
    local events={}
    local down,up=love.mousepressed,love.mousereleased
    function love.mousepressed(x,y,b,...)
        note('burst down',x,y,b); events[#events+1]={frame,x,y,b}; return down(x,y,b,...)
    end
    function love.mousereleased(x,y,b,...)
        note('burst up',x,y,b); return up(x,y,b,...)
    end
    -- XTEST writes the whole gesture before the next pump, not Lua callbacks.
    note('X input',command); xtest(command)
    frames(3)
    love.mousepressed,love.mousereleased=down,up
    assert(#events==(count or 2) and events[1][1]==events[#events][1],'missed same-frame presses')
end
local function burst(first,second)
    batch(tap(first)..' '..tap(second))
end
local function controls()
    local h=G.hand.cards
    delay=2
    panel('start'); assert(grants==1,'panel grant')
    local old=ticket
    shot('running'); panel('stop'); shot('stop')
    assert(stops==1 and not speed.override and step.status=='已停止')
    stale(old); assert(sends==0)
    burst('start','stop'); assert(grants==2 and stops==2 and sends==0)
    burst('stop','start'); assert(grants==2 and stops==3 and sends==0)
    burst('guide',h[3]); assert(h[3].highlighted and not guide.visible)
    burst(h[4],'guide'); assert(h[4].highlighted and guide.visible)
    assert(#G.hand.highlighted==2 and grants==2 and sends==0)
    input('click',h[3]); assert(not h[3].highlighted and h[4].highlighted)
end
local function mixed()
    local h=G.hand.cards
    local round=G.GAME.current_round
    local hands,discards=round.hands_left,round.discards_left
    input('click',h[1]); assert(h[1].highlighted)
    local button=G.buttons:get_UIE_by_ID('play_button')
    local callback=assert(button.config.button)
    local play=G.FUNCS[callback]
    local fired=0
    G.FUNCS[callback]=function(...)
        fired=fired+1; note('native play',fired); return play(...)
    end
    local x,y=center(button)
    local endAtPlay=(' mousemove --window %%1 %d %d'):format(x,y)
    batch(tap('guide')..' '..tap(h[3])..endAtPlay)
    assert(h[3].highlighted and h[1].highlighted and #G.hand.highlighted==2)
    batch(tap(h[3])..' '..tap('guide')..endAtPlay)
    assert(not h[3].highlighted and #G.hand.highlighted==1)
    local cx,cy=center(h[3])
    batch(tap('guide')..(' mousemove --window %%1 %d %d mousedown 1'):format(cx,cy)..endAtPlay..' mouseup 1')
    assert(not h[3].highlighted and not G.CONTROLLER.dragging.target)
    batch(tap(h[3])..' '..tap('guide')..' '..tap(h[4]),3)
    frames(6); shot('first')
    assert(h[3].highlighted and not h[4].highlighted and #G.hand.highlighted==2)
    input('click',h[3]); assert(not h[3].highlighted and h[1].highlighted)
    assert(fired==0 and round.hands_left==hands and round.discards_left==discards and sends==0)
    G.FUNCS[callback]=play
    delay=2
    local right='mousemove --window %1 330 260 mousedown 3 mouseup 3'
    for i=1,4 do
        panel(rate); panel('start'); assert(grants==i)
        local old=ticket
        local player=i<=2 and right or tap(h[3])
        local choice=tap(5-rate)
        local playerFirst=i%2==1
        batch(playerFirst and player..' '..choice or choice..' '..player)
        stale(old)
        note('ordered',i,sends,stops,speed.current(),speed.pending,#G.hand.highlighted)
        assert(stops==i and sends==0 and not speed.pending and speed.current()==(playerFirst and 5-rate or 2))
        if i<=2 then
            assert(#G.hand.highlighted==0)
            input('click',h[1]); assert(h[1].highlighted)
        else assert(h[3].highlighted==playerFirst) end
    end
    assert(round.hands_left==hands and round.discards_left==discards and not accepted)
end
local function switches()
    delay=2; panel('start'); assert(grants==1)
    local old=ticket
    burst('close','close'); stale(old); shot('closed')
    assert(not guide.enabled and #requests==1 and sends==0 and speed.current()==2)
    burst('show','show'); wait('reopened',function() return requests[2] end)
    assert(guide.enabled and #requests==2 and not requests[1]{protocol=1,revision=2})
    offer('play'); stale(old); shot('reopened')
    assert(sends==0 and grants==1 and not step.status and #requests==2)
    burst('close','close'); frames(10)
    assert(not guide.enabled and #requests==2 and not guide.plan() and not speed.override)
    G:save_settings(); frames(10)
end
local function settlement()
    local oldReply=requests[1]
    local nextRate=5-rate
    local switched=suite~='Button' and suite~='Clock'
    local expires
    local n=suite=='Button' and 1 or 2
    local stage=cash and G.STATES.ROUND_EVAL or discard and G.STATES.DRAW_TO_HAND or G.STATES.HAND_PLAYED
    delay=0
    xtest(tap('start'))
    wait('accepted',function() return accepted end)
    local old=ticket
    assert(accepted==n and sends==n+1 and grants==1 and step.pending)
    if suite=='Clock' then assert(not deadline) end
    if suite=='Button' then assert(waited) end
    love.graphics.captureScreenshot('pending.png')
    if suite=='Score' then
        input('focus'); assert(lostBusy and love.window.hasFocus() and sends==3)
    end
    if switched then
        wait('in flight',function() return G.STATE==stage end)
        assert(not speed.ready())
        xtest(tap(nextRate))
        frames(1)
        note('registered',G.STATE,speed.current(),speed.pending,step.status)
        expires=now()+3
        assert(speed.pending==nextRate and speed.current()==rate and not speed.ready() and G.STATE==stage)
        stale(old)
        love.graphics.captureScreenshot('queued.png')
        if cut then
            if takeover and cash then
                input('right',G.jokers.cards[1])
                note('cash target',G.CONTROLLER.hovering.target==G.jokers.cards[1])
            elseif takeover then
                local target=assert(G.hand.cards[3])
                local x,y=center(target)
                note('takeover',target.ID,x,y,G.CONTROLLER.locked,G.CONTROLLER.hovering.target==G.ROOM)
                xtest(('mousemove --window %%1 %d %d mousedown 3 mouseup 3'):format(x,y))
            else xtest('key F10') end
            frames(1)
            note('cut',G.STATE,speed.current(),speed.pending)
            assert(stops==1 and not speed.ready() and speed.pending=='native' and speed.current()==rate)
            stale(old)
        end
    end
    local timeout=now()+30
    while not speed.ready() do
        assert(now()<timeout and speed.current()==rate and G.SETTINGS.GAMESPEED==2)
        frames(1)
    end
    local g,r=G.GAME,G.GAME.current_round
    note('settled',G.STATE,speed.current(),speed.pending,g.chips,r.hands_left,r.discards_left)
    assert(not step.pending and not speed.pending and speed.current()==(cut and 2 or switched and nextRate or rate))
    assert(not oldReply{protocol=1,revision=2} and #requests==2)
    assert(g.round_scores.cards_played.amt==(discard and 0 or n) and g.round_scores.cards_discarded.amt==(discard and n or 0))
    if not cash then
        assert(r.hands_left==(discard and 4 or 3) and r.discards_left==(discard and 3 or 4))
        assert(#G.hand.cards==8 and g.chips==(discard and 0 or 16))
    end
    if expires then wait('old timer',function() return now()>=expires end) end
    stale(old); frames(10)
    assert(sends==n+1 and grants==1 and not speed.pending and speed.current()==(cut and 2 or switched and nextRate or rate))
    shot('settled')
    if cash then
        local button
        for _,box in ipairs(G.I.UIBOX) do
            local node=box:get_UIE_by_ID('cash_out_button')
            if node and node.config.button=='cash_out' then button=node end
        end
        assert(G.STATE==G.STATES.ROUND_EVAL and g.chips>=g.blind.chips)
        input('click',assert(button))
        wait('shop',function() return G.STATE==G.STATES.SHOP and speed.ready() end)
    else
        offer('play'); frames(10)
        assert(sends==n+1 and grants==1)
        if suite=='Draw' then
            delay=.5
            panel('start'); assert(grants==2 and ticket.grant~=old.grant)
            stale(old)
            wait('fresh grant settled',function() return requests[3] and speed.ready() end)
            assert(g.round_scores.cards_played.amt==2 and r.hands_left==3 and r.discards_left==3 and sends==6)
            frames(10)
        end
        local card=G.hand.cards[1]
        input('click',card); assert(card.highlighted and sends==(suite=='Draw' and 6 or n+1))
    end
end
local function interrupt()
    local h=G.hand.cards
    -- Reach the pre-dispatch cut even with two window gestures and a
    -- screenshot at 12 FPS. Still wait past the ticket's actual deadline.
    delay=3
    panel('start'); local old=ticket
    panel('close'); assert(not guide.enabled and not guide.plan() and not speed.override)
    shot('closed'); panel('show'); wait('reopened',function() return requests[2] end)
    assert(not requests[1]{protocol=1,revision=2} and guide.enabled)
    offer('play'); stale(old); shot('reopened')
    assert(grants==1 and sends==0)
    panel(rate); panel('start'); old=ticket
    panel('hide'); shot('hidden')
    input('key','F10'); assert(stops==1 and not speed.override and sends==0)
    stale(old); shot('hidden-stop'); panel('show')
    panel(rate); panel('analyze'); local silent=requests[#requests]
    assert(guide.status=='等待建议' and not guide.plan())
    panel('hide'); input('key','F10'); shot('silent-stop')
    assert(not silent{protocol=1,revision=1,action={kind='play',cards={1}}})
    assert(stops==2 and not speed.override and sends==0)
    panel('show'); panel(rate); panel('analyze'); local late=offer('play')
    panel('start'); old=ticket
    note('disconnect fixture'); guide.setSource(nil); frames(2)
    assert(guide.status=='未连接建议源' and not guide.plan())
    input('key','F10'); assert(not speed.override and stops==3 and not late{protocol=1,revision=2})
    guide.setSource(source); frames(2); offer('play'); stale(old); frames(12)
    assert(grants==3 and sends==0)
    input('click',h[3]); assert(h[3].highlighted and not accepted)
end
local function isolate()
    local h=G.hand.cards
    input('click',h[5]); panel(5-rate); panel('guide'); panel('guide')
    assert(grants==0 and speed.current()==5-rate and h[5].highlighted)
    delay=7
    panel('start'); assert(grants==1)
    input('hover',h[4]); assert(G.CONTROLLER.hovering.target==h[4]); shot('hover')
    input('click',370,165); assert(G.CONTROLLER.cursor_down.target==G.ROOM)
    input('right',560,150); panel(rate)
    local x,y=center(h[1]); input('drag',545,117,x,y)
    shot('cover'); input('right',x,y+35); input('click',x,y+35)
    assert(h[5].highlighted and #G.hand.highlighted==1 and speed.current()==rate and sends==0 and grants==1)
    note('isolated',h[5].ID,speed.current(),step.status)
    delay=0
    wait('success',function() return accepted end)
    assert(accepted==2 and sends==4 and grants==1 and speed.override==rate)
    wait('next hand',function() return speed.ready() and requests[2] end)
    assert(G.GAME.chips==16 and speed.override==rate and #G.hand.highlighted==0)
    input('key','F2'); input('key','F2'); frames(10)
    local first=G.hand.cards[1]; input('click',first)
    assert(first.highlighted and speed.override==rate and sends==4)
end
local function pause()
    local h=G.hand.cards
    delay=1
    panel('start'); local old=ticket
    input('key','Escape'); assert(G.SETTINGS.paused and G.OVERLAY_MENU)
    wait('paused',function() return now()>old.due end)
    assert(sends==0); shot('paused')
    input('key','F8'); assert(not guide.enabled and speed.pending=='native')
    input('key','Escape'); wait('closed return',speed.ready); stale(old)
    assert(not speed.override and sends==0 and not guide.plan())
    panel('show'); wait('fresh',function() return requests[2] end); offer('play'); panel(rate)
    panel('start'); old=ticket
    input('key','Escape'); assert(G.OVERLAY_MENU)
    wait('menu due',function() return now()>old.due end)
    input('key','F10'); assert(stops==1 and speed.current()==rate and speed.pending=='native')
    input('key','Escape'); wait('menu stopped',speed.ready); stale(old)
    assert(sends==0 and not speed.override)
    panel(rate); panel('start'); old=ticket
    input('click',G.HUD:get_UIE_by_ID('run_info_button')); assert(G.OVERLAY_MENU)
    wait('popup due',function() return now()>old.due end)
    note('changed fixture'); h[6]:click(); frames(3)
    input('key','Escape'); wait('popup changed',speed.ready); stale(old)
    assert(sends==0 and h[6].highlighted); input('click',h[6]); assert(not h[6].highlighted)
    panel('start'); old=ticket
    input('key','Escape'); assert(G.OVERLAY_MENU)
    wait('return due',function() return now()>old.due end); assert(sends==0)
    delay=.55; input('key','Escape')
    wait('resumed',function() return sends==1 end)
    input('focus'); assert(love.window.hasFocus() and h[1].highlighted)
    wait('accepted',function() return accepted end)
    wait('settled',speed.ready)
    assert(sends==3 and accepted==2 and speed.override==rate and G.GAME.chips==16)
    frames(12); input('click',G.hand.cards[1]); assert(#G.hand.highlighted==1)
end
local function find(node,name,id)
    if node.REMOVED or not node.states.visible then return end
    if node.config.button==name and (not id or node.config.id==id) then return node end
    for _,child in pairs(node.children) do
        local result=find(child,name,id)
        if result then return result end
    end
end
local function press(name,id)
    local button
    wait(name,function()
        for _,box in ipairs(G.I.UIBOX) do
            if not box.REMOVED and box.states.visible then
                button=find(box.UIRoot,name,id)
                if button then return true end
            end
        end
    end)
    frames(15); input('click',button)
end
local function reenter()
    local game,h=G.GAME,G.hand.cards
    delay=1; panel('start'); local old=ticket
    input('key','Escape'); assert(G.OVERLAY_MENU)
    press('go_to_menu')
    wait('main menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end)
    stale(old); assert(not guide.plan() and not requests[1]{protocol=1,revision=2})
    press('setup_run','main_menu_play')
    wait('continue',function() return G.SETTINGS.current_setup=='Continue' end)
    press('start_setup_run')
    wait('return',function() return G.STAGE==G.STAGES.RUN and not G.screenwipe and (G.OVERLAY_MENU or requests[2]) end)
    if G.OVERLAY_MENU then press('continue_unlock') end
    wait('same hand',function() return requests[2] and speed.ready() end)
    assert(game~=G.GAME and h~=G.hand.cards and not guide.plan())
    offer('play'); frames(15); stale(old)
    assert(sends==0 and not speed.override and #G.hand.highlighted==0)
    input('click',G.hand.cards[4]); assert(G.hand.cards[4].highlighted)
end
local function quitting()
    delay=3; panel('start'); assert(grants==1 and sends==0 and step.status=='单步执行')
    G:save_settings(); frames(10); assert(speed.override==rate and sends==0)
end
local function restarted()
    frames(30); assert(grants==0 and sends==0 and not step.status and #G.hand.highlighted==0)
    input('click',G.hand.cards[1]); assert(G.hand.cards[1].highlighted)
end
local cases={Panel=controls,Mixed=mixed,Switch=switches,Interrupt=interrupt,Isolate=isolate,Pause=pause,Reenter=reenter,
    Quit=quitting,Restart=restarted,Button=settlement,Clock=settlement,Score=settlement,Draw=settlement,
    Cash=settlement,DrawCut=settlement,ScoreCut=settlement,CashCut=settlement,
    DrawTake=settlement,ScoreTake=settlement,CashTake=settlement}
local function run()
    wait('menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end)
    assert(G.SETTINGS.GAMESPEED==2,'restart with the native 2x settings from X')
    note('runtime',G.VERSION,SMODS.version,SMODS.Mods.Lovely.version,love.getVersion(),G.SETTINGS.GAMESPEED,fps)
    G.FPS_CAP=fps
    scale=(suite=='Panel' or suite=='Interrupt' or suite=='Mixed' or suite=='Switch') and .75 or .5
    local w,h=1280*scale,720*scale
    love.window.updateMode(w,h,{fullscreen=false,vsync=0}); love.resize(w,h)
    G.FUNCS.start_run(nil,{stake=1,seed=os.getenv('PROBE_SEED')})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    if cash then level_up_hand(nil,'High Card',true,100) end
    if suite=='CashTake' then add_joker('j_joker',nil,true) end
    frames(10); panel('expand'); assert(not speed.override and not speed.pending)
    if suite~='Restart' then panel(rate); assert(speed.override==rate) end
    input('click',G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'))
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    frames(10)
    assert(not guide.plan() and not step.status and guide.status=='未连接建议源')
    if suite=='Interrupt' then
        panel('start'); panel('hide'); input('key','F9'); input('key','F10'); shot('no-source')
        assert(not speed.override and #G.hand.highlighted==0 and step.status=='已停止')
        panel('show'); panel(rate)
    end
    guide.setSource(source)
    wait('initial',function() return requests[1] end)
    offer(discard and 'discard' or 'play',suite=='Button' and {1} or nil); observe(guide.plan().executor)
    assert(cases[suite],suite)()
    shot('player'); note('final',sends,grants,stops,speed.current(),G.GAME.chips)
end
local co=coroutine.create(run)
local update=love.update
function love.update(dt)
    local before=step.status
    update(dt)
    if before~=step.status then note('status',step.status,guide.status,speed.current()) end
    local ok,err=coroutine.resume(co)
    frame=frame+1
    if not ok or coroutine.status(co)=='dead' then
        save('result',ok and 'ok' or debug.traceback(co,tostring(err)))
        love.event.quit()
    end
end
