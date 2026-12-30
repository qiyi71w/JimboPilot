-- Mounted only in the launcher's private copy of the loader.
local mode,fps=os.getenv('PROBE_MODE'),tonumber(os.getenv('PROBE_FPS'))
local suite,rate=mode:sub(2,-2),tonumber(mode:sub(-1))
local name=({H='hand',J='jokers'})[mode:sub(1,1)]
local guide,speed,step=JimboPilot.guidance,JimboPilot.speed,JimboPilot.step
local now,dir=love.timer.getTime,os.getenv('HOME')..'/evidence/'
local log=assert(io.open(dir..'timing','w'))
local seq,frame,clicks,requests=0,0,0,{}
local function note(...)
    seq=seq+1
    log:write(seq,'\t',frame,'\t',now())
    for i=1,select('#',...) do log:write('\t',tostring(select(i,...))) end
    log:write('\n'); log:flush()
end
local function save(file,value)
    local f=assert(io.open(dir..file,'w')); f:write(value); f:close()
end
local function frames(n) for i=1,n do coroutine.yield() end end
local function wait(label,test)
    local start=now()
    while not test() do
        assert(now()-start<45,'timeout '..label..' '..tostring(guide.status))
        frames(1)
    end
    note(label,guide.status,step.status,speed.current())
end
local function shot(label)
    note('capture',label,guide.status)
    love.graphics.captureScreenshot(label..'.png'); frames(2)
end
local function center(node)
    local g=love.graphics
    g.push(); g.origin(); node:translate_container(); prep_draw(node,1)
    local x,y=g.transformPoint(node.VT.w/2,node.VT.h/2)
    g.pop(); g.pop(); return x,y
end
local function input(action,target,dest)
    local x,y,tx,ty=0,0,0,0
    if action=='panel' then x,y=855,385
    elseif action~='key' then x,y=center(target) end
    if dest then
        tx,ty=center(dest)
        tx=tx+(tx>x and 1 or -1)*love.graphics.getWidth()*(dest.rank==#dest.area.cards and .05 or .022)
    end
    clicks=clicks+1
    note('input',clicks,action,type(target)=='table' and target.ID or target,x,y,tx,ty)
    save('click'..clicks,JSON.encode({choice=action=='key' and target or action,step=true,action=action,
        x=x,y=y,toX=tx,toY=ty,hold=.12,DISPLAY=os.getenv('DISPLAY'),XAUTHORITY=os.getenv('XAUTHORITY')}))
    wait('done '..clicks,function()
        local f=io.open(dir..'done'..clicks)
        if f then f:close(); return true end
    end)
    frames(2)
end
local function ids(cards)
    local out={}
    for i,c in ipairs(cards) do out[i]=c.ID end
    return table.concat(out,',')
end
local function source(view,reply)
    requests[#requests+1]={view=view,reply=reply}
    note('request',#requests,view.phase,table.concat(view.actions,','),ids(G[name].cards))
    save('request'..#requests..'.json',JSON.encode(view))
end
local function offer(req,rev,moves)
    local n=#G[name].cards
    local ok=req.reply{protocol=1,revision=rev or 1,action={kind='reorder',area=name,
        moves=moves or {{card=1,to=n},{card=2,to=n}}}}
    note('reply',rev or 1,ok,guide.status)
    return ok
end
local gate={starts=0,sends=0,placements=0}
local function instrument(area,executor)
    local start,cancel,wake=step.start,step.cancel,step.wake
    local send,matches=executor.send,executor.matches
    local last,inside,checks
    function step.start()
        local ok=start()
        if ok then gate.starts=gate.starts+1 end
        note('authorize',ok,gate.starts,step.status)
        return ok
    end
    function step.cancel()
        local active=step.status=='单步执行'
        cancel()
        if active and step.status=='已停止' then note('revoked',step.status,ids(area.cards),gate.sends) end
    end
    function step.wake(ticket)
        if ticket~=last then
            note('queued',ticket,ticket.grant,ticket.grant.action,ticket.due)
            last=ticket
        end
        if gate.hold==gate.sends then gate.held=ticket; return end
        inside,checks=ticket,0
        wake(ticket)
        inside=nil
    end
    function gate.release(ticket)
        local count=gate.sends
        assert(now()>=ticket.due)
        wake(ticket)
        assert(count==gate.sends)
        note('blocked',ticket,gate.sends)
    end
    function executor.matches(state,a)
        local valid=matches(state,a)
        if inside and now()>=inside.due then
            checks=checks+1
            if checks==2 and valid and a.ready then
                note('final check',inside,a.card.ID,a.from,a.to)
                if gate.before then gate.before=nil; note('internal stop before'); step.stop() end
            end
        end
        return valid
    end
    function executor.send(state,a)
        assert(inside and speed.ready() and love.window.hasFocus() and a.ready)
        gate.sends=gate.sends+1
        note('dispatch',inside,a.card.ID,a.from,a.to,ids(area.cards),speed.current())
        gate.dispatching=true
        local receipt=send(state,a)
        gate.dispatching=nil
        return receipt
    end
    local align=area.align_cards
    local order=ids(area.cards)
    function area:align_cards(...)
        align(self,...)
        local actual=ids(self.cards)
        if actual~=order then
            order=actual
            local drag=G.CONTROLLER.dragging.target
            note('native order',gate.dispatching and 'step' or drag and drag.ID or 'context',order,step.status)
            if gate.dispatching then
                for i,c in ipairs(self.cards) do assert(c.rank==i and c.area==self) end
                gate.placements=gate.placements+1
                if gate.after==gate.placements then note('internal stop after'); step.stop() end
                if gate.uncertain then
                    gate.obscure=true
                    note('obscured rank')
                end
            end
        end
        if gate.obscure then
            self.cards[1].rank=nil
            if suite=='Recover' then gate.obscure=false end
        end
    end
    local key,press,up=love.keypressed,Controller.L_cursor_press,love.mousereleased
    function love.keypressed(k,...)
        note('key',k); key(k,...)
        if k=='f10' and gate.held then gate.release(gate.held) end
    end
    function Controller:L_cursor_press(...)
        local result=press(self,...)
        note('window down',self.cursor_down.target and self.cursor_down.target.ID,step.status)
        return result
    end
    function love.mousereleased(...)
        note('window up',ids(area.cards),step.status); up(...)
    end
end
local function hold(count)
    gate.hold,gate.held=count,nil
    local starts=gate.starts
    input('key','F9')
    assert(gate.starts==starts+1)
    wait('held '..count,function() return gate.held and now()>=gate.held.due and speed.ready() end)
    return gate.held
end
local function player(c)
    local sends=gate.sends
    frames(10)
    input('click',c)
    wait('player '..c.ID,function() return c.highlighted and speed.ready() end)
    assert(gate.sends==sends and gate.placements==sends)
    shot('player')
end
local function guards(req,plan,area,a,b)
    local cards=area.cards
    local old=hold(0)
    assert(not offer(req,2) and guide.plan()==plan)
    -- Same faces, same row, different objects in the slots. No input event
    -- here: it must be the grant's expected order that blocks dispatch.
    cards[1],cards[2]=b,a
    area:set_ranks(); area:align_cards()
    note('twins',b.ID,a.ID,ids(cards))
    gate.hold=nil; frames(15)
    assert(gate.sends==0 and step.status~='单步执行' and guide.plan()==plan and plan.card==a and plan.from==2)
    gate.release(old); shot('twins')
    local again=hold(0)
    local order=ids(cards)
    area:remove_card(a); area:emplace(a,'front')
    cards[1],cards[2]=b,a
    area:set_ranks(); area:align_cards()
    assert(ids(cards)==order)
    note('return',a.ID,a.rank,ids(cards))
    assert(not guide.plan() and not offer(req,3))
    gate.release(again)
    wait('new point',function() return requests[2] and speed.ready() end)
    assert(not guide.plan() and gate.sends==0)
    shot('returned')
    local fresh=requests[#requests]
    assert(offer(fresh,1,{{card=2,to=1}}))
    assert(guide.plan().card==a)
    local new=hold(0)
    gate.release(old); gate.release(again)
    local selected=cards[1]
    selected:click()
    note('unexpected selection',selected.ID,selected.highlighted)
    gate.hold=nil; frames(8); gate.release(new)
    assert(gate.sends==0 and step.status~='单步执行' and selected.highlighted)
    selected:click(); frames(8)
    input('key','F9')
    wait('new grant succeeded',function() return cards[1]==a and not step.pending and speed.ready() end)
    assert(gate.sends==1 and not offer(fresh,2))
    gate.release(old); gate.release(again); gate.release(new)
    player(a)
end

local function race(req,plan,area,a,b)
    local old=hold(0)
    input('key','F9'); assert(gate.starts==1 and not offer(req,2))
    input('key','F10'); assert(gate.sends==0 and step.status~='单步执行')
    assert(speed.request(rate)); frames(3)
    local nextTicket=hold(0)
    gate.release(old)
    assert(nextTicket.grant.action==old.grant.action and nextTicket.grant~=old.grant)
    gate.before=true; gate.hold=nil
    wait('stopped before',function() return not gate.before end)
    gate.release(nextTicket); assert(gate.sends==0 and step.status=='已停止')
    assert(speed.request(rate)); frames(3)
    local ticket=hold(0)
    local lock=G.CONTROLLER.locks
    lock.frame=true
    gate.hold=nil; step.wake(ticket)
    assert(gate.sends==0 and step.status=='单步执行' and not plan.ready)
    lock.frame=nil
    gate.after=1
    wait('stopped after',function() return gate.placements==1 end)
    frames(12)
    assert(area.cards[#area.cards]==a and area.cards[1]==b and step.status~='单步执行')
    assert(not offer(req,3) and guide.plan()==plan and plan.card==b and gate.sends==1)
    gate.release(ticket); gate.release(old)
    shot('interrupted')
    assert(speed.request(rate)); frames(3)
    local final=hold(1)
    gate.release(ticket); gate.after=2; gate.hold=nil
    wait('final acceptance',function() return gate.placements==2 end)
    assert(step.pending and not step.start())
    gate.release(final); gate.release(old)
    shot('accepted')
end

local function same(a,b)
    if type(a)~='table' then return a==b end
    if type(b)~='table' then return false end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local function fresh()
    local n=#requests
    guide.analyze()
    wait('fresh',function() return #requests>n end)
    return requests[#requests]
end
local function visibility(area,a)
    a:flip()
    wait('hidden',function() return a.sprite_facing=='back' and a.VT.w==a.T.w and speed.ready() end)
    local hidden=fresh()
    assert(hidden.view.areas[name].cards[1].unknown and hidden.view.areas[name].reorder)
    if name=='hand' then a:set_base(area.cards[3].config.card)
    else a:set_edition({foil=true},true,true) end
    frames(10)
    local pair=fresh()
    assert(same(hidden.view,pair.view) and offer(pair))
    shot('concealed')
    a:flip()
    wait('revealed',function() return a.sprite_facing=='front' and a.VT.w==a.T.w and speed.ready() end)
    assert(not offer(pair,2))
    local shown=fresh()
    assert(not shown.view.areas[name].cards[1].unknown and not same(pair.view,shown.view))
    for _,moves in ipairs({{},{{card=0,to=2}},{{card=1,to=1}},{{card=1,to=2.5}},
        {{card=1,to=2},{card=1,to=3}},{{card=1,to=2},[3]={card=2,to=3}}}) do
        assert(not offer(fresh(),1,moves) and not step.start())
    end
    local req=fresh()
    assert(not req.reply{protocol=1,revision=1,action={kind='reorder',area='consumeables',moves={{card=1,to=2}}}})
    a.states.drag.can=false
    local blocked=fresh()
    assert(not blocked.view.areas[name].reorder and not offer(blocked))
    a.states.drag.can=true
    req=fresh()
    assert(offer(req) and offer(req,2,{{card=2,to=1}}))
    local plan=guide.plan()
    assert(plan.card==area.cards[2] and plan.ready and not offer(req,1))
    a.states.visible=false
    assert(not guide.plan().ready)
    a.states.visible=true
    assert(guide.plan()==plan and plan.ready)
    instrument(area,plan.executor)
    local ticket=hold(0)
    if name=='jokers' then a.sell_cost=a.sell_cost+1 else a:set_base(area.cards[#area.cards].config.card) end
    gate.hold=nil; frames(6)
    gate.release(ticket)
    assert(not guide.plan() and gate.sends==0 and not offer(req,3))
    shot('invalidated'); player(area.cards[2])
end

local function cashButton()
    for _,box in ipairs(G.I.UIBOX) do
        local e=box:get_UIE_by_ID('cash_out_button')
        if e and e.config.button=='cash_out' then return e end
    end
    error('cash button unavailable')
end

local function stage(req,area,before)
    local phase=suite:lower()
    local cards=area.cards
    local function settled(n)
        wait('cycle '..n,function() return requests[n+1] and not step.pending and speed.ready() end)
        local nextReq=requests[n+1]
        local v=nextReq.view
        assert(v.phase==phase and not v.areas.hand and v.areas.jokers.reorder)
        assert(same(v.actions,req.view.actions) and v.dollars==req.view.dollars and #v.orders==2*n)
        assert(not offer(req,2))
        note('cycle result',n,ids(cards),gate.starts,gate.sends,v.dollars)
        if n<3 then assert(offer(nextReq)) end
        frames(12)
    end
    for i=1,2 do input('drag',cards[1],cards[3]); frames(12) end
    settled(1); assert(gate.sends==0)
    local middle=cards[2]
    local old=hold(1)
    input('key','F10'); frames(10)
    assert(gate.sends==1 and guide.plan().card==middle and guide.plan().ready)
    shot('takeover'); gate.release(old); gate.hold=nil
    input('key','F9'); settled(2)
    assert(gate.sends==2); gate.release(old)
    input('key','F9'); settled(3)
    assert(ids(cards)==before and gate.starts==3 and gate.sends==4 and gate.placements==4)
    shot('restored')
    input('click',suite=='Cash' and cashButton() or G.shop:get_UIE_by_ID('next_round_button'))
    local nextPhase=suite=='Cash' and 'shop' or 'blind'
    wait('next stage',function() return requests[#requests].view.phase==nextPhase and speed.ready() end)
    gate.release(old); assert(gate.sends==4); shot('next')
end

-- Keep an actual old grant through a win, cash-out, shop and a second deal.
-- Choose fixed positions only; look for returning identities after each draw.
local function returned(req,area)
    local seen,moves={},{}
    local n=#area.cards
    for i,c in ipairs(area.cards) do
        seen[c]=true
        moves[i]={card=i,to=i==n and n-1 or n}
    end
    assert(offer(req,1,moves))
    local plan=guide.plan()
    instrument(area,plan.executor)
    local old=hold(0)
    local function phase(what)
        wait(what,function() return requests[#requests].view.phase==what and speed.ready() end)
        frames(10); gate.release(old)
        assert(not offer(req,2) and not guide.plan() and gate.sends==0)
        local view=requests[#requests].view
        assert(view.areas.jokers.reorder and (what=='hand' or not view.areas.hand))
        shot(what)
    end
    input('click',area.cards[1])
    assert(step.status~='单步执行' and area.cards[1].highlighted)
    gate.hold=nil
    input('click',G.buttons:get_UIE_by_ID('play_button'))
    phase('cash')
    input('click',cashButton()); phase('shop')
    input('click',G.shop:get_UIE_by_ID('next_round_button')); phase('blind')
    input('click',G.blind_select_opts.big:get_UIE_by_ID('select_blind_button')); phase('hand')
    for i=0,4 do
        note('deal',i,ids(G.hand.cards))
        for _,card in ipairs(G.hand.cards) do
            if seen[card] then
                note('returned',card.ID,card.rank)
                assert(not offer(req,3) and not card.highlighted and not guide.plan())
                gate.release(old); assert(gate.sends==0)
                player(card); return
            end
        end
        assert(i<4,'no returning object')
        for j=1,5 do input('click',G.hand.cards[j]) end
        local left=G.GAME.current_round.discards_left
        input('click',G.buttons:get_UIE_by_ID('discard_button'))
        wait('draw',function() return G.GAME.current_round.discards_left==left-1 and speed.ready() end)
        frames(12)
    end
end
local function missingRank(req,area,a,b)
    local cards=area.cards
    gate.uncertain=true
    input('key','F9')
    wait('pending',function() return step.pending end)
    local landed=ids(cards)
    assert(cards[#cards]==a and cards[1]==b and b.rank==nil)
    shot('pending')
    if suite=='Recover' then
        wait('native recovery',function() return requests[2] and not step.pending and speed.ready() end)
        assert(#requests[2].view.orders==1 and offer(requests[2]))
        frames(18)
        assert(guide.plan().card==b and guide.plan().ready)
    else
        frames(16); input('key','F9'); input('key','F10')
        assert(step.pending and b.rank==nil and gate.obscure)
        note('still obscured',b.ID,b.rank,step.pending)
        if suite=='Replace' then
            area:remove_card(b); area:emplace(b,'front')
            gate.obscure=false
        elseif suite=='Changed' then
            -- Move away and back with real window events. The restored row
            -- cannot be credited to a dispatch whose continuity was broken.
            gate.obscure=false
            cards[1],cards[2]=cards[2],cards[1]
            area:set_ranks(); area:align_cards(); frames(12)
            input('drag',b,cards[1])
        end
        frames(10)
        assert(step.pending and guide.status=='结果待确认' and not requests[2])
        shot('unconfirmed')
    end
    note('rank evidence',ids(cards),b.rank,step.pending,gate.starts,gate.sends,#requests)
    assert(ids(cards)==landed and gate.sends==1 and gate.starts==1 and not offer(req,2))
    if suite~='Pending' then
        for i,c in ipairs(cards) do assert(c.rank==i and c.area==area) end
    else assert(b.rank==nil) end
    player(b)
end

local function silent(req,area,a,b)
    local cards=area.cards
    assert(not req.view.orders)
    if suite=='Select' then
        local before=ids(cards)
        input('click',a); frames(8)
        assert(a.highlighted and not offer(req))
        local selected=requests[#requests]
        assert(selected~=req and selected.view.areas[name].cards[1].selected and offer(selected))
        local plan=guide.plan()
        assert(plan and plan.card==a and plan.ready)
        instrument(area,plan.executor)
        frames(24); shot('selected')
        assert(ids(cards)==before and gate.sends==0 and not offer(req,2))
        local old=hold(0)
        input('click',a); frames(12); gate.release(old)
        assert(not a.highlighted and guide.plan()==plan and plan.card==a and gate.sends==0)
        gate.hold=nil
        input('key','F9')
        wait('fresh authorization',function() return cards[#cards]==b and not step.pending and speed.ready() end)
        assert(gate.starts==2 and gate.sends==2 and cards[#cards-1]==a)
        gate.release(old); player(cards[1]); return
    end
    input('drag',a,cards[#cards]); frames(12)
    local one=requests[#requests]
    assert(one~=req and cards[#cards]==a and cards[1]==b and not offer(req))
    assert(#one.view.orders==1 and one.view.orders[1].order[#cards]==1)
    input('drag',b,cards[#cards]); frames(12)
    local two=requests[#requests]
    note('silent',ids(cards),#requests,#two.view.orders)
    assert(cards[#cards-1]==a and cards[#cards]==b and #two.view.orders==2 and not offer(one))
    assert(same(two.view,fresh().view))
    area:remove_card(a); area:emplace(a,'front')
    frames(12); assert(same(fresh().view.orders,two.view.orders))
    player(b)
end

local function run()
    local common={M=true,A=true,Cut=true,Race=true,Guard=true,View=true,Select=true,Silent=true,
        Pending=true,Recover=true,Changed=true,Replace=true}
    local specific={Return='hand',Blind='jokers',Cash='jokers',Shop='jokers'}
    assert(name and (common[suite] or specific[suite]==name) and (rate==1 or rate==4),
        'unknown reorder scenario: '..mode)
    wait('menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end)
    G.FPS_CAP=fps
    local w=suite=='Race' and 640 or 960
    love.window.updateMode(w,w*9/16,{fullscreen=false,vsync=0}); love.resize(w,w*9/16)
    note('window',love.graphics.getDimensions())
    G.FUNCS.start_run(nil,{stake=1,seed=os.getenv('PROBE_SEED')})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    local later=suite=='Cash' or suite=='Shop'
    if suite=='Return' or later then
        G.GAME.dollars=40; level_up_hand(nil,'High Card',true,99)
    end
    if suite=='Return' then
        add_joker('j_juggler',nil,true); add_joker('j_joker',nil,true)
    elseif name=='jokers' then
        for _,k in ipairs({'j_joker','j_joker','j_half'}) do add_joker(k,nil,true) end
    end
    frames(14); wait('fixture',speed.ready)
    assert(speed.request(rate) and speed.current()==rate)
    if suite~='Blind' then
        input('click',G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'))
        wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    end
    frames(12)
    if later then
        input('click',G.hand.cards[1])
        input('click',G.buttons:get_UIE_by_ID('play_button'))
        wait('cash',function() return G.STATE==G.STATES.ROUND_EVAL and speed.ready() end)
        frames(12)
        if suite=='Shop' then
            input('click',cashButton())
            wait('shop',function() return G.STATE==G.STATES.SHOP and speed.ready() end)
            frames(12)
        end
    end
    local area=G[name]
    local cards=area.cards
    local a,b,n=cards[1],cards[2],#cards
    if name=='hand' and suite~='Return' then b:set_base(a.config.card) end
    local before=ids(cards)
    assert(guide.status=='未连接建议源')
    input('key','F9'); assert(ids(cards)==before and not step.status)
    guide.setSource(source)
    wait('initial',function() return requests[1] end)
    local req=requests[1]
    if suite=='Select' or suite=='Silent' then return silent(req,area,a,b) end
    if suite=='Return' then return returned(req,area) end
    if suite=='View' then return visibility(area,a) end
    assert(offer(req) and req.view.areas[name].reorder)
    local plan=assert(guide.plan())
    wait('visible',function() return guide.plan()==plan and plan.ready end)
    assert(plan.card==a and plan.to==n)
    instrument(area,plan.executor)
    local original={unpack(cards)}
    note('start',before,a.ID,b.ID,rate,fps)
    shot('first'); frames(10)
    assert(ids(cards)==before and gate.sends==0)
    if later then return stage(req,area,before) end
    if suite=='Guard' then return guards(req,plan,area,a,b) end
    if suite=='Pending' or suite=='Recover' or suite=='Replace' or suite=='Changed' then
        return missingRank(req,area,a,b)
    end
    if suite=='Race' then
        race(req,plan,area,a,b)
    elseif suite=='M' then
        input('key','F1'); shot('full')
        input('panel','details'); input('key','F3'); shot('details'); input('key','F3')
        input('key','F2'); input('key','F2'); shot('hidden')
        input('drag',a,cards[n])
    elseif suite=='Cut' then
        local old=hold(1)
        assert(cards[n]==a and cards[1]==b and guide.plan().card==b)
        shot('first-accepted')
        input('drag',b,cards[n-1])
        frames(12)
        assert(step.status~='单步执行' and gate.sends==1 and cards[n]==a and cards[1]~=b)
        local live=guide.plan()
        assert(live==plan and live.card==b and live.from==b.rank and live.to==n)
        assert(not offer(req,2)); gate.release(old)
        note('takeover',ids(cards),live.card.ID,live.from,live.to)
        shot('takeover'); player(cards[1]); return
    else
        input('key','F9')
    end
    if suite~='Race' then
        wait('placement',function() return cards[n]==a end)
        assert(cards[1]==b and guide.plan()==plan and plan.card==b and not offer(req,2))
        if suite=='M' then wait('second ready',function() return guide.plan()==plan and plan.ready end) end
        shot('second')
        if suite=='M' then
            frames(10); input('drag',b,cards[n])
        end
    end
    wait('settled',function() return requests[2] and speed.ready() end)
    local g,r=G.GAME,G.GAME.current_round
    note('final',ids(cards),ids(area.highlighted),gate.starts,gate.sends,gate.placements,r.hands_left,r.discards_left,g.chips,g.dollars)
    assert(cards[n-1]==a and cards[n]==b and not step.pending and #area.highlighted==0)
    for i=1,n-2 do assert(cards[i]==original[i+2]) end
    assert(g.dollars==req.view.dollars)
    if suite=='Blind' then
        local v=requests[2].view
        assert(v.phase=='blind' and not v.areas.hand and v.blind==req.view.blind and same(v.actions,req.view.actions))
        assert(v.actions[1]=='select' and v.actions[2]=='skip' and v.actions[3]=='reorder')
    else
        assert(r.hands_left==4 and r.discards_left==4 and g.chips==0)
    end
    assert(gate.sends==(suite=='M' and 0 or 2) and not offer(req,3))
    assert(#requests[2].view.orders==2 and offer(requests[2],1,{{card=n,to=1}}))
    frames(14); shot('left')
    player(cards[1])
end
local co,update=coroutine.create(run),love.update
function love.update(dt)
    local status=step.status
    update(dt)
    if status~=step.status then note('status',step.status,guide.status) end
    local ok,err=coroutine.resume(co)
    frame=frame+1
    if not ok or coroutine.status(co)=='dead' then
        save('result',ok and 'ok' or debug.traceback(co,tostring(err)))
        love.event.quit()
    end
end
