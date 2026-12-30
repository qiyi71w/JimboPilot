-- Only mounted in the isolated client. All table gestures use the X window.
local mode,fps=os.getenv('PROBE_MODE'),tonumber(os.getenv('PROBE_FPS'))
local route,case,rate=mode:sub(1,1),mode:sub(2,-2),tonumber(mode:sub(-1))
local guide,speed,step=JimboPilot.guidance,JimboPilot.speed,JimboPilot.step
local now,dir=love.timer.getTime,os.getenv('HOME')..'/evidence/'
local log=assert(io.open(dir..'timing','w'))
local frame,seq,serial,requests=0,0,0,{}
local function note(...)
    seq=seq+1
    log:write(seq,'\t',frame,'\t',now())
    for i=1,select('#',...) do log:write('\t',tostring(select(i,...))) end
    log:write('\n'); log:flush()
end
local function save(name,value)
    local file=assert(io.open(dir..name,'w')); file:write(value); file:close()
end
local function wait(label,predicate)
    local start=now()
    while not predicate() do
        assert(now()-start<60,'timeout '..label..' '..tostring(guide.status))
        coroutine.yield()
    end
    note(label,G.STATE,guide.status,step.status,speed.current())
end
local function frames(n) for i=1,n do coroutine.yield() end end
local function shot(name)
    note('capture',name,guide.status)
    love.graphics.captureScreenshot(name..'.png'); frames(2)
end
local function input(target,py)
    local key=type(target)=='string'
    local x,y=0,0
    if py then x,y=target,py
    elseif not key then
        local g=love.graphics
        g.push(); g.origin(); target:translate_container(); prep_draw(target,1)
        x,y=g.transformPoint(target.VT.w/2,target.VT.h/2)
        g.pop(); g.pop()
    end
    serial=serial+1
    note('send window',serial,target,x,y)
    save('click'..serial,JSON.encode({choice=key and target or 'click',action=key and 'key' or 'click',
        x=x,y=y,hold=.1,step=true,DISPLAY=os.getenv('DISPLAY'),XAUTHORITY=os.getenv('XAUTHORITY')}))
    wait('window '..serial,function()
        local f=io.open(dir..'done'..serial)
        if f then f:close(); return true end
    end)
    frames(2)
end
local function source(view,reply)
    requests[#requests+1]={view=view,reply=reply}
    save('request'..#requests..'.json',JSON.encode(view))
    note('request',#requests,view.phase,view.blind,view.round,view.dollars,view.payout)
end
local function decision(phase,previous)
    wait(phase,function()
        local req=requests[#requests]
        return req and req~=previous and req.view.phase==phase and speed.ready()
    end)
    frames(8)
    return requests[#requests]
end
local function offer(req,kind,revision)
    local action={kind=kind}
    if kind~='cash' then action.blind=req.view.blind end
    local ok=req.reply{protocol=1,revision=revision or 1,action=action}
    note('offer',kind,revision,ok,guide.status)
    return ok
end
local function fixture()
    local g=G.GAME
    local r=g.round_resets
    if route=='M' then
        r.ante=8; r.blind_ante=8; r.blind_choices.Boss='bl_final_vessel'; r.blind_tags.Big='tag_investment'
        g.dollars=40
        level_up_hand(nil,'High Card',true,199)
        add_joker('j_half','polychrome',true)
        for _,key in ipairs({'j_hanging_chad','j_bloodstone','j_certificate','j_juggler','c_cryptid','c_sun'}) do
            add_joker(key,nil,true)
        end
    else
        r.blind_choices.Boss='bl_psychic'; r.blind_tags.Small='tag_investment'; r.blind_tags.Big='tag_double'
    end
end
local function findButton(callback)
    local function visit(node)
        if not node.states.visible or node.REMOVED then return end
        if node.config.button==callback then return node end
        for _,child in pairs(node.children) do
            local match=visit(child)
            if match then return match end
        end
    end
    for _,box in ipairs(G.I.UIBOX) do
        if not box.REMOVED and box.states.visible then
            local match=visit(box.UIRoot)
            if match then return match end
        end
    end
end
local function button(req,kind)
    if kind=='cash' then return assert(findButton('cash_out')) end
    local name=req.view.blind
    local box=G.blind_select_opts[name:lower()]
    if kind=='select' then return box:get_UIE_by_ID('select_blind_button') end
    return box:get_UIE_by_ID('tag_'..name).children[2]
end
local gate={accepted=0,sent=0,started=0}
local function instrument(executor)
    local start,cancel,wake=step.start,step.cancel,step.wake
    local send,matches=executor.send,executor.matches
    local inside,checks
    function step.start()
        local ok=start()
        if ok then gate.started=gate.started+1 end
        note('grant',ok,gate.started)
        return ok
    end
    function step.cancel()
        local active=step.status=='单步执行'
        cancel()
        if active and step.status=='已停止' then note('revoked',gate.started,step.status) end
    end
    function step.wake(job)
        if job~=gate.job then
            gate.job=job
            note('queued',job,job.grant,job.due)
        end
        if gate.hold then return end
        inside,checks=job,0
        wake(job)
        inside=nil
    end
    function gate.stale(job)
        local n=gate.sent
        assert(job and now()>=job.due)
        wake(job)
        assert(gate.sent==n)
        note('blocked',job,job.grant)
    end
    function executor.matches(state,action)
        local ok=matches(state,action)
        if inside and now()>=inside.due and ok and action.ready then
            checks=checks+1
            if checks==2 then
                note('final check',inside,state)
                if gate.before then
                    gate.before=false
                    step.stop(); note('injected before',step.status)
                end
            end
        end
        return ok
    end
    function executor.send(state,action)
        assert(inside and speed.ready() and action.node==gate.target and action.kind==gate.kind)
        gate.sent=gate.sent+1
        note('dispatch',inside,action.kind,state,gate.sent)
        return send(state,action)
    end
    for kind,key in pairs({cash='cash_out',select='select_blind',skip='skip_blind'}) do
        local native=G.FUNCS[key]
        G.FUNCS[key]=function(node)
            local g=G.GAME
            local skips=g.skips or 0
            note('native',kind,node,inside or 'window',g.round,g.dollars,g.blind_on_deck)
            assert(node==gate.target and gate.kind==kind)
            if case=='G' then assert(not inside and step.status=='已停止') end
            native(node)
            if kind=='select' then assert(g.facing_blind)
            elseif kind=='skip' then assert(g.skips==skips+1 and g.tags[#g.tags]==node.config.ref_table)
            else assert(not node.config.button and G.round_eval.alignment.offset.y>0) end
            gate.accepted=gate.accepted+1
            note('accepted',kind,node,gate.accepted,g.round,g.dollars,g.blind_on_deck,g.skips,#g.tags)
            if gate.after then
                gate.after=false
                step.stop(); note('injected after',gate.accepted)
            end
        end
    end
    local key,down,up=love.keypressed,love.mousepressed,love.mousereleased
    function love.keypressed(k,...)
        note('key',k); key(k,...)
        if gate.urgent and k=='f10' then
            gate.stale(gate.job); gate.urgent=false
        end
    end
    function love.mousepressed(x,y,b,...) note('down',b,x,y); down(x,y,b,...) end
    function love.mousereleased(x,y,b,...) note('up',b,x,y); up(x,y,b,...) end
end
local function hold()
    local started=gate.started
    gate.hold=true
    input('F9')
    assert(gate.started==started+1 and step.status=='单步执行')
    wait('due',function() return now()>=gate.job.due end)
    return gate.job
end
local function race(req,kind,node,name)
    local old=hold()
    input('F9')
    assert(gate.job==old and not offer(req,kind,2))
    gate.urgent=true; input('F10')
    assert(not gate.urgent and step.status=='已停止')
    assert(speed.request(rate))
    local cut=hold()
    assert(cut~=old and cut.grant~=old.grant)
    gate.stale(old)
    gate.before,gate.hold=true,false
    frames(2)
    assert(not gate.before and step.status=='已停止')
    gate.stale(cut)
    assert(speed.request(rate))
    local live=hold()
    gate.stale(cut)
    local elapsed=guide.elapsed
    node.states.click.can=false
    gate.hold=false
    frames(4)
    assert(step.status=='单步执行' and not guide.target() and not guide.plan().ready and guide.elapsed==elapsed)
    shot(name..'-waiting')
    assert(live==gate.job)
    gate.after=true
    node.states.click.can=true
    return old
end
local function same(a,b)
    if type(a)~='table' or type(b)~='table' then return a==b end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local function hiddenPair(req,kind)
    local rng,deck,shop=G.GAME.pseudorandom,G.deck.cards,G.shop_jokers
    local seed=rng.seed
    rng.seed='HIDDEN'; deck[1],deck[2]=deck[2],deck[1]
    G.shop_jokers={cards={{cost=909}}}
    guide.analyze()
    local fresh=decision(req.view.phase,req)
    G.shop_jokers=shop
    rng.seed=seed; deck[1],deck[2]=deck[2],deck[1]
    assert(same(req.view,fresh.view) and not offer(req,kind,8))
    note('hidden pair equal',kind,#requests)
    return fresh
end
local function guard(req,kind,node,name)
    input('F2'); shot(name..'-hidden'); input('F1')
    input(855,387); shot(name..'-full')
    input('F3'); shot(name..'-no-mark'); input('F3')
    local old=hold()
    local callback=node.config.button
    node.config.button='options'
    assert(not offer(req,kind,2))
    node.config.button=callback
    gate.stale(old)
    assert(not guide.plan() and not guide.waitingLabel() and not guide.elapsed and step.status=='已停止')
    shot(name..'-invalid'); input('F2')
    local function renew()
        guide.analyze()
        local nextReq=decision(req.view.phase,req)
        assert(not offer(req,kind,3) and offer(nextReq,kind) and guide.target()==node)
        req=nextReq
    end
    renew(); old=hold()
    local siblings=node.parent.children
    local slot
    for i,v in pairs(siblings) do if v==node then slot=i end end
    siblings[assert(slot)]=nil
    step.wake(old); assert(not guide.plan())
    siblings[slot]=node
    assert(not guide.plan() and not offer(req,kind,4))
    gate.stale(old)
    renew(); old=hold()
    local other={}
    for k,v in pairs(node) do other[k]=v end
    siblings[slot]=other
    assert(not guide.plan())
    siblings[slot]=node
    gate.stale(old)
    renew(); old=hold()
    local owner,key
    if kind=='cash' then owner,key=G.GAME.current_round,'dollars'
    elseif kind=='skip' then owner,key=G.GAME,'skips'
    else owner,key=G.GAME.round_resets,'blind_ante' end
    local value=owner[key]
    owner[key]=(value or 0)+1
    assert(not offer(req,kind,5) and not guide.plan())
    owner[key]=value
    gate.stale(old)
    renew(); old=hold()
    input(node)
    gate.hold=false
    gate.stale(old)
    assert(step.status=='已停止')
    return req
end
local function act(req,kind,phase)
    if case=='G' then req=hiddenPair(req,kind) end
    local node=button(req,kind)
    local name=kind..'-'..req.view.blind
    assert(offer(req,kind) and guide.target()==node)
    local plan=guide.plan()
    if not gate.kind then instrument(plan.executor) end
    gate.kind,gate.target=kind,node
    local accepted,sent,started=gate.accepted,gate.sent,gate.started
    note('target',name,node,node.config.button,plan.label,req.view.payout)
    shot(name)
    frames(12)
    assert(gate.accepted==accepted and gate.sent==sent and guide.target()==node)
    local stale
    if case=='M' then
        gate.manual=req
        input(node)
        assert(not gate.manual,'manual press not observed')
    elseif case=='G' then req=guard(req,kind,node,name)
    elseif case=='R' then stale=race(req,kind,node,name)
    else input('F9') end
    wait('accept '..name,function() return gate.accepted>accepted end)
    if stale then
        assert(not gate.after and step.pending and not step.start())
        gate.stale(stale)
        shot(name..'-pending')
        input('F10')
    end
    assert(not offer(req,kind,2) and not guide.target())
    local nextReq=decision(phase,req)
    assert(not step.pending and not offer(req,kind,3))
    local count=(case=='M' or case=='G') and 0 or 1
    local grants=case=='G' and 5 or case=='R' and 3 or count
    assert(gate.accepted==accepted+1 and gate.sent==sent+count and gate.started==started+grants)
    if stale then
        gate.stale(stale)
        assert(not speed.pending and not speed.override and speed.request(rate))
    end
    note('settled',name,gate.accepted,gate.sent,G.GAME.dollars,G.GAME.round,G.GAME.skips,G.GAME.chips)
    shot(name..'-next')
    return nextReq
end
local function play()
    input(G.hand.cards[1]); assert(#G.hand.highlighted==1)
    note('legal hand',G.hand.cards[1].ID)
    input(G.buttons:get_UIE_by_ID('play_button'))
end
local function reward(req)
    local hand=act(req,'select','hand')
    assert(hand.view.round==1 and hand.view.blind=='Small' and hand.view.activeBlind.key=='bl_small')
    play()
    wait('evaluating',function() return G.STATE==G.STATES.ROUND_EVAL end)
    assert(not guide.target() and not speed.ready() and not findButton('cash_out'))
    shot('before-cash')
    local cash=decision('cash')
    assert(cash.view.payout==11 and cash.view.dollars==40 and cash.view.actions[1]=='cash' and #cash.view.actions==1)
    assert(cash.view.reward==3 and cash.view.required==50000 and cash.view.score==G.GAME.chips)
    local shop=act(cash,'cash','shop')
    assert(shop.view.dollars==51 and G.GAME.previous_round.dollars==51 and not G.round_eval)
    local entry=shop.view.history[#shop.view.history-1]
    assert(entry.phase=='cash' and entry.payout==11)
    local slot=G.shop_jokers.cards[1]
    assert(offer(shop,'cash')==false and not guide.target())
    input(assert(findButton('reroll_shop')))
    local fresh=decision('shop',shop)
    assert(fresh.view.dollars==51-shop.view.rerollCost and slot~=G.shop_jokers.cards[1])
    assert(not offer(cash,'cash',4))
    note('legal reroll',slot,G.shop_jokers.cards[1],fresh.view.dollars)
end
local function skips(req)
    for i,tag in ipairs({'tag_investment','tag_double'}) do
        assert(req.view.blinds[i].tag==tag and req.view.actions[2]=='skip')
        req=act(req,'skip','blind')
        assert(req.view.blind==(i==1 and 'Big' or 'Boss') and req.view.tags[i]==tag)
        assert(G.GAME.skips==i and G.GAME.round==0)
        assert(req.view.history[i].tag==tag and req.view.blindProgress[i==1 and 'Small' or 'Big']=='Skipped')
    end
    assert(#req.view.actions==1 and req.view.actions[1]=='select' and not offer(req,'skip'))
    assert(not guide.target() and not step.start())
    guide.analyze(); req=decision('blind',req)
    local hand=act(req,'select','hand')
    assert(hand.view.activeBlind.key=='bl_psychic' and hand.view.round==1)
    for i=1,4 do
        play()
        if i<4 then
            wait('next play',function() return speed.ready() and G.GAME.current_round.hands_left==4-i end)
            frames(8)
        end
    end
    wait('loss',function() return G.OVERLAY_MENU and G.SETTINGS.paused and G.STATE==G.STATES.GAME_OVER end)
    frames(24); shot('loss')
    assert(not offer(req,'select',4) and not step.start() and G.OVERLAY_MENU and G.STATE==G.STATES.GAME_OVER)
end
local function run()
    wait('menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end)
    G.FPS_CAP=fps
    local width=case=='R' and 640 or 960
    love.window.updateMode(width,width*9/16,{fullscreen=false,vsync=0}); love.resize(width,width*9/16)
    local start=Game.start_run
    function Game:start_run(args)
        start(self,args); fixture()
    end
    G.FUNCS.start_run(nil,{stake=1,seed=os.getenv('PROBE_SEED')})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    assert(speed.request(rate) and speed.current()==rate)
    assert(guide.status=='未连接建议源' and not guide.target())
    guide.setSource(source)
    local req=decision('blind')
    note('initial',route,case,rate,fps)
    if route=='M' then reward(req) else skips(req) end
    note('final',gate.started,gate.sent,gate.accepted)
end
local co=coroutine.create(run)
local update=love.update
function love.update(dt)
    local before=step.status
    local money=G.GAME and G.GAME.dollars
    local state=G.STATE
    update(dt)
    if G.GAME and (money~=G.GAME.dollars or state~=G.STATE) then
        note('transition',state,G.STATE,money,G.GAME.dollars,step.status)
    end
    if before~=step.status then note('status',step.status,guide.status,G.STATE) end
    if gate.manual and G.CONTROLLER.is_cursor_down then
        assert(not offer(gate.manual,gate.kind,9) and not guide.target() and not step.start())
        gate.manual=nil
        note('manual owns press',gate.target)
    end
    local ok,err=coroutine.resume(co)
    frame=frame+1
    if not ok or coroutine.status(co)=='dead' then
        save('result',ok and 'ok' or debug.traceback(co,tostring(err)))
        love.event.quit()
    end
end
