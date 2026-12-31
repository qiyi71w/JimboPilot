-- Mounted only by tests/launch.py in a disposable client profile.
local mode,fps = os.getenv('PROBE_MODE'),tonumber(os.getenv('PROBE_FPS'))
local suite,kind,rate = mode:match('^(%u%a*)_(%l+)(%d)$')
rate=tonumber(rate)
local guide,speed,step = JimboPilot.guidance,JimboPilot.speed,JimboPilot.step
local dir,now = os.getenv('HOME')..'/evidence/',love.timer.getTime
local log=assert(io.open(dir..'timing','w'))
local frame,seq,clicks,requests = 0,0,0,{}
local function note(...)
    seq=seq+1
    log:write(seq,'\t',frame,'\t',now())
    for i=1,select('#',...) do log:write('\t',tostring(select(i,...))) end
    log:write('\n'); log:flush()
end
local function save(name,text)
    local f=assert(io.open(dir..name,'w')); f:write(text); f:close()
end
local function wait(label,predicate)
    local t=now()
    while not predicate() do
        assert(now()-t<(label=='menu' and 80 or 30),'timeout '..label..' '..tostring(guide.status))
        coroutine.yield()
    end
    note(label,G.STATE,guide.status,step.status,speed.current())
end
local function frames(n) for i=1,n do coroutine.yield() end end
local function shot(label)
    note('capture',label,guide.status)
    love.graphics.captureScreenshot(label..'.png'); frames(2)
end
local center,windowInput=assert(loadfile(os.getenv('HOME')..'/probe/window_input.lua'))(save,wait,frames)
local function input(node,y,cancel)
    local key=type(node)=='string'
    local x,tx,ty=0
    if type(y)=='table' then tx,ty=center(y); tx=tx+16 end
    if cancel then tx,ty=920,490 end
    if type(node)=='table' then x,y=center(node) elseif not key then x=node end
    clicks=clicks+1
    note('window',clicks,key and node or x,y)
    windowInput(clicks,{choice=key and node or 'click',x=x,y=y or 0,action=tx and 'drag' or key and 'key' or 'click',toX=tx,toY=ty,
        step=true,hold=.07})
end
local function source(view,reply)
    requests[#requests+1]={view=view,reply=reply}
    note('request',#requests,view.phase,view.dollars,view.rerollCost,table.concat(view.actions,','))
    save('request'..#requests..'.json',JSON.encode(view))
end
local function reply(req,action,revision)
    local ok=req.reply{protocol=1,revision=revision or 1,action=action}
    note('reply',action.kind,action.area,action.slot,revision or 1,ok,guide.status)
    return ok
end
local function click(card)
    local was=not not card.highlighted
    input(card)
    wait('player '..card.ID,function() return speed.ready() and was~=not not card.highlighted end)
end
local function ids(area)
    local result={}
    if area and area.cards then for i,c in ipairs(area.cards) do result[i]=c.ID end end
    return table.concat(result,',')
end
local function state(label,...)
    local g,l=G.GAME,G.CONTROLLER.locks
    note(label,g.dollars,g.round_scores.cards_purchased.amt,g.round_scores.times_rerolled.amt,
        ids(G.shop_jokers),ids(G.jokers),ids(G.consumeables),l.selling_card,l.shop_reroll,l.toggle_shop,G.STATE,step.status,...)
end
local gate={starts=0,sends=0,calls=0,received=0}
local callbacks={buy='buy_from_shop',sell='sell_card',reroll='reroll_shop',leave='toggle_shop'}
local function instrument(executor)
    local key,down,up=love.keypressed,love.mousepressed,love.mousereleased
    local wake,start,stop,cancel=step.wake,step.start,step.stop,step.cancel
    local inside,checks
    function gate.release(ticket)
        assert(ticket and now()>=ticket.due)
        local n=gate.sends
        wake(ticket); assert(n==gate.sends); note('blocked stale',ticket)
    end
    function love.keypressed(k,...)
        note('key',k); key(k,...)
        if k=='f10' and gate.hold then gate.release(gate.ticket); gate.hold=false end
    end
    function love.mousepressed(x,y,b,...) note('down',x,y,b); down(x,y,b,...) end
    function love.mousereleased(x,y,b,...) note('up',x,y,b); up(x,y,b,...) end
    function step.start()
        local ok=start()
        if ok then gate.starts=gate.starts+1 end
        state('authorize',ok,gate.starts); return ok
    end
    function step.cancel()
        local active=step.status=='单步执行'
        cancel()
        if active and step.status=='已停止' then state('revoked',gate.starts) end
    end
    function step.stop() stop(); state('stopped',gate.starts) end
    function step.wake(job)
        if job~=gate.ticket then gate.ticket=job; note('queue',job,job.grant,job.due) end
        if gate.hold and now()>=job.due and (gate.hold=='first' or guide.target()) then gate.blocked=true; return end
        inside,checks=job,0
        wake(job); inside=nil
    end
    local matches,send=executor.matches,executor.send
    function executor.matches(s,a)
        local ok=matches(s,a)
        if inside and now()>=inside.due and ok and a.ready then
            checks=checks+1
            if checks==2 then
                state('last check',inside,a.kind,a.node and a.node.config.button)
                if a.node and gate.before then gate.before=false; step.stop() end
            end
        end
        return ok
    end
    function executor.send(s,a)
        gate.sends=gate.sends+1
        state('dispatch',a.kind,(a.cancel or a.pick or a.node).ID,gate.sends)
        local receipt=send(s,a)
        if receipt then
            assert(not step.start())
            return function()
                local ok=receipt()
                if ok then
                    gate.received=gate.received+1; state('confirmed',gate.received)
                    if gate.cut=='Accepted' then gate.cut=nil; step.stop() end
                end
                return ok
            end
        end
    end
    for action,name in pairs(callbacks) do
        local native=G.FUNCS[name]
        G.FUNCS[name]=function(e,...)
            gate.calls=gate.calls+1
            local c=e and e.config.ref_table
            state('native in',action,c and c.ID,gate.calls)
            assert(action==gate.kind and (not gate.card or gate.card==c))
            local result=native(e,...)
            state('native return',action,c and c.ID)
            if action=='buy' then assert(c.area==G.shop_jokers and gate.count==G.GAME.round_scores.cards_purchased.amt)
            else assert(G.CONTROLLER.locks[({sell='selling_card',reroll='shop_reroll',leave='toggle_shop'})[action]]) end
            if gate.cut=='Return' then gate.cut=nil; step.stop() end
            return result
        end
    end
    local emplace,remove=CardArea.emplace,CardArea.remove_card
    function CardArea:emplace(c,...)
        local watch=c==gate.card and gate.kind=='buy' and self~=G.shop_jokers
        if watch then
            state('before transfer',c.ID,c.area)
            if gate.cut=='Transfer' then gate.cut=nil; step.stop() end
        end
        local result=emplace(self,c,...)
        if watch then
            state('after transfer',c.ID,c.area==self)
            assert(c.area==self and G.GAME.round_scores.cards_purchased.amt==gate.count)
            gate.transferred=true
            if gate.cut=='After' then gate.cut=nil; step.stop() end
        end
        return result
    end
    function CardArea:remove_card(c,...)
        local result=remove(self,c,...)
        if c and (c==gate.card or self==G.shop_jokers) then state('removed',c.ID,c.area) end
        return result
    end
    local money=ease_dollars
    function ease_dollars(delta,...)
        state('money scheduled',delta)
        return money(delta,...)
    end
    local recalc=G.HUD.recalculate
    local last=G.GAME.dollars
    function G.HUD:recalculate(...)
        if G.GAME.dollars~=last then
            last=G.GAME.dollars; state('money applied')
            if gate.cut=='Credit' then
                assert(G.CONTROLLER.locks.selling_card and gate.card.area==G.jokers and step.pending)
                gate.cut=nil; step.stop()
            end
        end
        return recalc(self,...)
    end
end

local function enter()
    wait('menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end)
    G.FPS_CAP=fps
    local w=(suite=='Credit' or suite=='Gold' and fps==12) and 640 or 960
    love.window.updateMode(w,w*9/16,{fullscreen=false,vsync=0}); love.resize(w,w*9/16)
    note('size',love.graphics.getDimensions())
    local start=Game.start_run
    function Game:start_run(args)
        start(self,args)
        G.GAME.dollars=40; level_up_hand(nil,'High Card',true,99)
        add_joker('j_juggler',nil,true); add_joker('j_joker',nil,true)
        if suite=='Playing' then
            G.GAME.joker_rate,G.GAME.tarot_rate,G.GAME.planet_rate,G.GAME.playing_card_rate=0,0,0,10
        elseif suite=='Item' then add_joker('c_sun',nil,true) end
    end
    G.FUNCS.start_run(nil,{stake=suite=='Gold' and 8 or suite=='Orange' and 7 or 1,seed=os.getenv('PROBE_SEED')})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    assert(speed.request(4)); frames(5)
    G.FUNCS.select_blind(G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'))
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    G.hand.cards[1]:click(); G.FUNCS.play_cards_from_highlighted(G.buttons:get_UIE_by_ID('play_button'))
    wait('cash',function() return G.STATE==G.STATES.ROUND_EVAL and speed.ready() end)
    for _,box in ipairs(G.I.UIBOX) do
        local button=box:get_UIE_by_ID('cash_out_button')
        if button and button.config.button then G.FUNCS.cash_out(button); break end
    end
    wait('shop',function() return G.STATE==G.STATES.SHOP and speed.ready() end)
    assert(speed.request(rate) and speed.current()==rate)
    frames(10); state('fixture',mode,fps)
    assert(guide.status==(suite=='Gold' and '未找到推理包' or '当前推理包不支持此难度'))
    input('F9'); assert(not step.status and not guide.target()); shot('offline')
    guide.setSource(source)
    wait('first request',function() return requests[1] end)
    assert(#requests[1].view.transactions==0)
end

local function transaction(action,scenario)
    local req=requests[#requests]
    local g=G.GAME
    local area=action=='buy' and 'shop_jokers' or action=='sell' and 'jokers' or nil
    if suite=='Item' then area='consumeables' end
    local slot=area and (suite=='Planet' and 2 or 1)
    local card=area and G[area].cards[slot]
    local face=card and req.view.areas[area].cards[slot]
    local suggestion={kind=action,area=area,slot=slot}
    if suite=='Item' or suite=='Planet' then assert(card.ability.consumeable) end
    if suite=='Playing' then assert(card.ability.set=='Default') end
    local cash,buys,rolls=g.dollars,g.round_scores.cards_purchased.amt,g.round_scores.times_rerolled.amt
    local price=action=='buy' and card.cost or action=='sell' and -card.sell_cost or action=='reroll' and g.current_round.reroll_cost or 0
    local stock=G.shop_jokers.cards[1]
    local calls,starts,received,sends=gate.calls,gate.starts,gate.received,gate.sends
    gate.kind,gate.card,gate.count=action,card,buys
    assert(reply(req,suggestion))
    local plan=assert(guide.plan())
    if not gate.instrumented then instrument(plan.executor); gate.instrumented=true end
    state('target',action,card and card.ID,price,plan.label,plan.ready)
    shot(action..'-plan'); frames(10)
    assert(gate.calls==calls and gate.starts==starts and gate.sends==sends)
    if card and (scenario=='Manual' or scenario=='Normal') then
        click(G[area].cards[2]); shot('wrong'); assert(guide.plan().cancel and not guide.target())
        assert(not reply(req,{kind='leave'},2) and guide.plan()==plan)
    end
    if scenario=='Manual' then
        if card then
            click(G[area].cards[2]); click(card)
            wait('selected',guide.target); shot('selected')
            if action=='sell' then
                input('F1'); shot('full'); input(856,384); shot('details')
                input('F1'); input('F2'); shot('hidden'); input('F2')
            end
        end
        input(assert(guide.target())); assert(gate.starts==starts)
        if action=='sell' then
            wait('manual lock',function() return G.CONTROLLER.locks.selling_card end)
            assert(guide.status=='等待就绪' and not guide.plan() and not step.start())
            shot('manual-lock')
        end
    else
        if scenario=='Mouse' then gate.hold='first'
        elseif suite=='Gold' or suite=='Orange' then gate.hold=true
        elseif scenario=='Before' then gate.hold=true
        elseif scenario=='Final' then gate.before=true
        elseif scenario=='Credit' or scenario=='Transfer' or scenario=='After' and action=='buy' then gate.cut=scenario
        elseif scenario=='Return' or scenario=='Accepted' then gate.cut=scenario end
        input('F9'); assert(gate.starts==starts+1 and not step.start())
        assert(not reply(req,suggestion,2))
        if suite=='Gold' or suite=='Orange' then
            gate.blocked=false
            wait('confirmation',function() return gate.blocked and guide.target() end)
            if suite=='Gold' then
                local s=love.graphics.getWidth()/960
                shot('moved-price')
                assert(guide.plan()==plan and plan.card==card and step.status=='单步执行' and g.dollars==cash)
                input(480*s,330*s); shot('reset-price'); input('F1')
            end
            shot('confirm-price'); input('F2'); shot('hidden-confirm'); input('F2')
            gate.hold=nil
        elseif scenario=='Mouse' then
            wait('held before selection',function() return gate.blocked end)
            input('F9'); assert(gate.starts==starts+1)
            click(G.jokers.cards[2]); gate.hold=nil
            assert(step.status=='已停止' and not speed.override)
            gate.release(gate.ticket); frames(10)
            assert(not reply(req,suggestion,99) and gate.calls==calls and gate.sends==sends and g.dollars==cash)
            shot('player'); return
        elseif gate.hold then
            wait('held',function() return gate.blocked end); shot('held'); input('F10')
        end
        if scenario=='Before' or scenario=='Final' then
            wait('cancelled',function() return step.status=='已停止' end)
            assert(not gate.hold and not gate.before and gate.calls==calls and g.dollars==cash)
            gate.release(gate.ticket); frames(10)
            assert(not reply(req,suggestion,99) and gate.calls==calls); shot('stopped')
            click(G.jokers.cards[2]); assert(gate.calls==calls); shot('player'); return
        end
        wait('submitted',function() return gate.calls>calls end)
        assert(step.pending and not step.start())
        if scenario=='Unclear' then
            -- Withhold the balance proof while allowing the actual transfer
            -- and purchase counter to settle. Restore it only after takeover.
            assert(g.dollars==cash)
            g.dollars=cash+1
            wait('transfer without proof',function() return gate.transferred and speed.ready() end)
            input('F10'); input('F9'); gate.release(gate.ticket); frames(15)
            assert(step.pending and guide.status=='结果待确认' and gate.calls==1 and gate.received==0)
            assert(requests[#requests]==req and not reply(req,suggestion,99) and g.dollars==cash+1-price)
            shot('unclear'); g.dollars=g.dollars-1
        end
        if scenario=='After' and not card or scenario=='Window' then
            love.graphics.captureScreenshot('pending.png')
            input('F10')
        else shot('pending') end
    end
    wait('settled',function() return requests[#requests]~=req and speed.ready() end)
    state('settled',action,gate.sends,gate.calls,gate.received)
    local view=requests[#requests].view
    local history=view.transactions
    local entry=history[#history]
    assert(#history==#req.view.transactions+1 and entry.kind==action and entry.price==math.abs(price))
    assert(entry.area==area and entry.ante==req.view.ante and entry.round==req.view.round)
    assert(#view.submissions==#req.view.submissions and not guide.status:find('失效'))
    if face then assert(entry.card.key==face.key and entry.card.sell==face.sell and entry.card.cost==face.cost)
    else assert(not entry.card) end
    if scenario=='Second' then assert(history[1].kind=='sell' and history[1].card.key=='j_juggler' and history[1].price==2) end
    if scenario=='First' then entry.card.key='changed by provider' end
    assert(not step.pending and not gate.cut and gate.calls==calls+1 and not reply(req,suggestion,99))
    assert(g.dollars==cash-price and g.round_scores.cards_purchased.amt==buys+(action=='buy' and 1 or 0))
    assert(g.round_scores.times_rerolled.amt==rolls+(action=='reroll' and 1 or 0))
    if action=='buy' then
        assert(gate.transferred and card.area==(card.ability.consumeable and G.consumeables or card.ability.set=='Joker' and G.jokers or G.deck))
    elseif action=='sell' then assert(card.area~=G[area] and stock.area==G.shop_jokers)
    elseif action=='reroll' then assert(stock~=G.shop_jokers.cards[1])
    else assert(not G.shop and G.STATE==G.STATES.BLIND_SELECT) end
    if scenario~='Manual' then
        gate.release(gate.ticket); assert(gate.received==received+1)
    end
    shot(action..'-settled'); frames(10)
    if scenario=='Credit' or scenario=='Window' or scenario=='Return' or scenario=='After' or scenario=='Transfer' or scenario=='Accepted' then
        assert(not speed.override and not speed.pending)
    end
    if scenario=='First' then return end
    if scenario=='Credit' then
        local nextReq=requests[#requests]
        assert(nextReq.view.dollars==cash-price and #nextReq.view.areas.jokers.cards==1)
        assert(reply(nextReq,{kind='buy',area='shop_jokers',slot=1}))
        assert(guide.plan().card==stock and not stock.highlighted)
        gate.release(gate.ticket); input('F10'); frames(12)
        assert(gate.starts==1 and gate.calls==1 and not stock.highlighted and g.dollars==cash-price)
        shot('no-follow-on')
    end
    if action=='leave' then
        input(G.blind_select_opts.big:get_UIE_by_ID('select_blind_button'))
        wait('player blind',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    else click(G.jokers.cards[1]) end
    assert(gate.calls==calls+1); shot('player')
end
local function refresh()
    local req=requests[#requests]
    guide.analyze()
    wait('reanalysis',function() return requests[#requests]~=req and speed.ready() end)
    return requests[#requests]
end
local function same(a,b)
    if type(a)~='table' then return a==b end
    if type(b)~='table' then return false end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local order={kind='buy',area='shop_jokers',slot=1}
local function restrictions()
    local initial=requests[1]
    local g=G.GAME
    local deck,random=G.deck.cards,g.pseudorandom
    local seed=random.seed
    deck[1],deck[2]=deck[2],deck[1]
    random.seed,random.unseen='PRIVATE',.76
    local hidden=refresh()
    assert(same(initial.view,hidden.view)); note('hidden equal')
    deck[1],deck[2]=deck[2],deck[1]
    random.seed,random.unseen=seed,nil
    assert(not reply(initial,order,9))
    assert(reply(hidden,{kind='leave'}) and reply(hidden,order,2))
    assert(not reply(hidden,{kind='leave'},1) and guide.plan().kind=='buy')
    instrument(guide.plan().executor)
    for _,bad in ipairs({{kind='buy',area='shop_vouchers',slot=1},{kind='buy',area='shop_booster',slot=1},
        {kind='buy',area='shop_jokers',slot=0},{kind='sell',area='shop_jokers',slot=1},{kind='buy_and_use'}}) do
        assert(not reply(refresh(),bad) and not guide.plan() and not step.start())
    end
    local function refuse(a,reason,label)
        local req=refresh()
        assert(not reply(req,a) and guide.status:find(reason) and not guide.target() and not step.start())
        shot(label); return req.view
    end
    local balance=g.dollars
    g.dollars=0
    local poor=refuse(order,'余额不足','poor')
    assert(not poor.areas.shop_jokers.cards[1].canBuy and not poor.areas.shop_vouchers.cards[1].canRedeem)
    refuse({kind='reroll'},'余额不足','poor-roll')
    g.dollars=balance
    local held=G.jokers.cards[1]
    held:set_eternal(true)
    refuse({kind='sell',area='jokers',slot=1},'永恒','eternal')
    G.jokers.cards[2]:set_eternal(true); g.dollars=0
    local only=refresh()
    assert(#only.view.areas.jokers.cards==2 and only.view.areas.jokers.reorder and not only.view.areas.hand)
    assert(same(only.view.actions,{'leave','reorder'}) and reply(only,{kind='leave'}))
    shot('only-leave'); frames(12); assert(gate.calls==0 and gate.starts==0 and guide.target())
    g.dollars=balance; G.jokers.cards[2]:set_eternal(false); held:set_eternal(false)
    for _,key in ipairs({'j_half','j_banner','j_raised_fist','c_sun','c_moon'}) do add_joker(key,nil,true) end
    wait('full inventory',speed.ready)
    local full=refuse(order,'已满','full')
    local second=full.areas.shop_jokers.cards[2]
    assert(not second.canBuy and second.canBuyAndUse)
    refuse({kind='buy',area='shop_jokers',slot=2},'已满','full-consumables')
    click(held); assert(gate.calls==0 and gate.sends==0); shot('player')
end

local function guards()
    local g=G.GAME
    local req=requests[1]
    local stock=G.shop_jokers
    local first,price,cash=stock.cards[1],g.current_round.reroll_cost,g.dollars
    assert(reply(req,{kind='reroll'}))
    instrument(guide.plan().executor)
    gate.kind='reroll'
    input(assert(guide.target()))
    wait('revealed stock',function() return requests[#requests]~=req and speed.ready() end)
    assert(not reply(req,order,2) and g.dollars==cash-price and stock.cards[1]~=first)
    assert(requests[#requests].view.rerolls==1 and requests[#requests].view.areas.shop_jokers.cards[1].key==stock.cards[1].config.center.key)
    cash=g.dollars
    gate.kind='buy'
    local last
    for _,change in ipairs({'balance','replacement','both','reentry','cost','button','missing','selection'}) do
        req=refresh()
        local original=stock.cards[1]
        gate.card=original
        assert(reply(req,order))
        local plan=assert(guide.plan())
        gate.hold,gate.blocked='first',false
        input('F9')
        wait('armed '..change,function() return gate.blocked end)
        if last then gate.release(last) end
        last=gate.ticket
        state('change '..change,original.ID)
        if change=='balance' or change=='both' then g.dollars=0 end
        if change=='replacement' or change=='both' then
            local twin=copy_card(original)
            create_shop_card_ui(twin)
            stock:remove_card(original); stock:emplace(twin,'front')
            assert(twin~=original and twin.cost==original.cost and twin.config.center==original.config.center)
            original:remove()
        elseif change=='reentry' then
            stock:remove_card(original); stock:emplace(original,'front')
        elseif change=='cost' then original.cost=original.cost+1
        elseif change=='button' then plan.confirm.config.button='use_card'
        elseif change=='missing' then original.children.buy_button.UIRoot=nil
        elseif change=='selection' then stock.cards[2]:click() end
        gate.hold=nil
        assert(not reply(req,order,3) and step.status=='已停止')
        gate.release(last)
        if change=='button' then plan.confirm.config.button='buy_from_shop'
        elseif change=='missing' then original.children.buy_button.UIRoot=plan.confirm
        elseif change=='cost' then original.cost=original.cost-1
        elseif change=='selection' then stock.cards[2]:click() end
        wait('ready '..change,speed.ready); frames(5)
        state('guarded '..change,stock.cards[1].ID)
        if change=='balance' or change=='replacement' or change=='both' then
            assert(guide.status=='指引失效，等待建议'); shot(change)
        end
        assert(#requests[#requests].view.transactions==1 and requests[#requests].view.transactions[1].kind=='reroll')
        assert(gate.calls==1 and gate.sends==0 and g.round_scores.cards_purchased.amt==0)
        assert(g.dollars==((change=='balance' or change=='both') and 0 or cash))
        g.dollars=cash
    end
    click(stock.cards[1]); assert(gate.calls==1); shot('player')
end

local function renew()
    local req=requests[1]
    assert(reply(req,order))
    local plan=assert(guide.plan())
    instrument(plan.executor)
    gate.kind,gate.card,gate.count='buy',plan.card,0
    gate.hold=true
    input('F9'); wait('selected',function() return gate.blocked end)
    local old=gate.ticket
    input('F10'); assert(step.status=='已停止' and not gate.hold and gate.calls==0)
    gate.hold,gate.blocked=true,false
    input('F9'); wait('same target',function() return gate.blocked end)
    assert(old.grant~=gate.ticket.grant and old.grant.action==gate.ticket.grant.action)
    gate.release(old); assert(not reply(req,order,3))
    local node=guide.target()
    node.states.click.can=false; gate.hold=nil
    frames(6); assert(guide.plan()==plan and not plan.ready and not guide.target() and gate.calls==0)
    assert(guide.status=='等待就绪' and #req.view.transactions==0)
    shot('locked'); node.states.click.can=true
    wait('settled',function() return requests[#requests]~=req and speed.ready() end)
    gate.release(old); gate.release(gate.ticket)
    assert(gate.starts==2 and gate.calls==1 and gate.received==1 and plan.card.area==G.jokers)
    assert(G.GAME.dollars==req.view.dollars-plan.price and G.GAME.round_scores.cards_purchased.amt==1)
    click(G.jokers.cards[1]); shot('player')
end
local sale={kind='sell',area='jokers',slot=1}
local function full()
    for _,key in ipairs({'j_half','j_banner','j_raised_fist'}) do add_joker(key,nil,true) end
    wait('full inventory',speed.ready); frames(16)
    local req=refresh()
    local first,second,shelf=G.jokers.cards[1],G.jokers.cards[2],G.shop_jokers.cards[1]
    assert(reply(req,sale)); instrument(guide.plan().executor)
    gate.kind,gate.card='sell',first
    click(second); click(shelf)
    assert(second.highlighted and shelf.highlighted and #G.jokers.cards==G.jokers.config.card_limit)
    shot('both')
    local original=second.click
    function second:click()
        self.click=original
        original(self)
        assert(not self.highlighted and not shelf.highlighted)
        if gate.sends==1 then G.shop_jokers.cards[2]:click() end
    end
    input('F9'); wait('unexpected selection',function() return step.status=='已停止' end)
    assert(gate.calls==0 and gate.sends==1 and G.shop_jokers.cards[2].highlighted)
    gate.release(gate.ticket); click(second); click(shelf)
    assert(second.highlighted and shelf.highlighted and guide.plan().card==first)
    input('F9'); wait('sold',function() return requests[#requests]~=req and speed.ready() end)
    assert(gate.calls==1 and gate.received==1 and first.area~=G.jokers and G.GAME.dollars==53)
    assert(#requests[#requests].view.transactions==1 and not second.highlighted and not shelf.highlighted)
    shot('after'); click(second)
end

local function move()
    local area=G.jokers
    local first,second=area.cards[1],area.cards[2]
    area:remove_card(second); second:remove()
    second=add_joker('j_juggler',nil,true); wait('duplicate',speed.ready); frames(18)
    local req=refresh()
    assert(same(req.view.areas.jokers.cards[1],req.view.areas.jokers.cards[2]) and reply(req,sale))
    local plan=assert(guide.plan()); instrument(plan.executor)
    gate.hold,gate.kind,gate.card='first','sell',first
    input('F9'); wait('armed',function() return gate.blocked end)
    input(first,second); assert(step.status=='已停止'); frames(18); shot('after-drag')
    assert(area.cards[2]==first and guide.plan()==plan and plan.card==first and req==requests[#requests])
    assert(not reply(req,sale,2) and gate.calls==0)
    gate.release(gate.ticket); gate.blocked=false
    input('F9'); wait('armed again',function() return gate.blocked end)
    area.cards[1],area.cards[2]=first,second
    assert(not reply(req,sale,3) and step.status=='已停止' and gate.calls==0)
    gate.release(gate.ticket); gate.hold=nil
    for _,change in ipairs({'reentry','replacement'}) do
        area:remove_card(first)
        local target=first
        if change=='replacement' then
            first:remove(); target=add_joker('j_juggler',nil,true); area:remove_card(target)
        end
        area:emplace(target,'front')
        assert(not reply(req,sale,4) and not guide.plan() and not step.start())
        req=refresh(); assert(#req.view.transactions==0 and reply(req,sale))
        assert(guide.plan().card==target and target.config.center==first.config.center)
        first=target
    end
    local stock=G.shop_jokers.cards
    stock[1],stock[2]=stock[2],stock[1]
    assert(not reply(req,sale,5) and not guide.plan() and not step.start())
    stock[1],stock[2]=stock[2],stock[1]
    req=refresh(); assert(reply(req,sale))
    gate.card=first
    frames(18); shot('replacement')
    input(first,second); frames(18); state('reordered',first.ID,second.ID); shot('reordered')
    assert(area.cards[2]==first and guide.plan().card==first)
    input('F9'); wait('sold',function() return requests[#requests]~=req and speed.ready() end)
    assert(gate.calls==1 and gate.received==1 and first.area~=area and area.cards[1]==second)
    shot('sold'); click(second)
end

local function terms()
    local held,offer=G.jokers.cards[1],G.shop_jokers.cards[1]
    local gold=suite=='Gold'
    for _,card in ipairs({held,offer}) do
        card:set_eternal(false); card:set_perishable(true); card:set_rental(gold)
    end
    held.ability.perish_tally=3; frames(10)
    local req=refresh()
    local face,owned=req.view.areas.shop_jokers.cards[1],req.view.areas.jokers.cards[1]
    assert(face.perishable and face.perishTally==5 and owned.perishable and owned.perishTally==3)
    assert(not not face.rental==gold and not not owned.rental==gold)
    if gold then assert(face.rentalRate==3 and owned.rentalRate==3) end
    assert(reply(req,order)); instrument(guide.plan().executor); gate.instrumented=true; shot('terms')
    input('F2'); shot('hidden-price'); input('F2')
    gate.hold='first'; input('F9'); wait('armed',function() return gate.blocked end)
    shot('running-price'); input('F1'); shot('expanded-price')
    if gold then
        local u=love.graphics.getWidth()/1280
        input(1191*u,514*u); input(1115*u,381*u); input(1115*u,445*u)
        shot('running-no-record'); input(1115*u,445*u); shot('running-record')
    end
    input('F1')
    held.ability.perish_tally=2
    assert(not reply(req,order,2) and step.status=='已停止'); gate.release(gate.ticket)
    if gold then
        req=refresh(); assert(reply(req,sale)); shot('sale-terms')
        G.GAME.rental_rate=4
        assert(not reply(req,sale,2) and not guide.plan() and not step.start())
        G.GAME.rental_rate=3
    end
    held.facing,held.sprite_facing='back','back'
    req=refresh(); assert(req.view.areas.jokers.cards[1].unknown and not reply(req,sale))
    held.ability.perish_tally,held.ability.rental=1,not gold
    assert(same(req.view,refresh().view) and gate.calls==0 and gate.sends==0)
    note('hidden terms equal'); click(offer)
    gate.hold=nil
    if gold then
        -- Place the 150% panel over the rental strip before authorizing.
        local s=love.graphics.getWidth()/960
        input('F1')
        for z=10,14 do
            local u=.075*z
            input((952.5-82*u)*s,(math.min(532.5-328*u,159)+265*u)*s)
        end
        clicks=clicks+1
        windowInput(clicks,{choice='drag',step=true,action='drag',x=759*s,y=180*s,toX=323*s,toY=53*s,hold=.12})
        frames(6); shot('moved')
    end
    refresh(); transaction('buy','First')
end

local function run()
    enter()
    local t,f=now(),frame
    if suite=='Hold' then
        local action={kind=kind}
        local alt={kind=kind=='leave' and 'reroll' or 'leave'}
        local req=requests[#requests]
        assert(reply(req,action)); instrument(guide.plan().executor); gate.kind=kind
        refresh()
        local hold=dofile(os.getenv('HOME')..'/probe/hold.lua')
        local v=hold(gate,requests,reply,refresh,input,wait,shot,note,action,alt)
        assert(#v.transactions==1 and v.transactions[1].kind==kind)
        assert(v.dollars==req.view.dollars-(kind=='leave' and 0 or req.view.rerollCost))
    elseif suite=='Limits' then restrictions()
    elseif suite=='Full' then full()
    elseif suite=='Move' then move()
    elseif suite=='Orange' or suite=='Gold' then terms()
    elseif suite=='Guard' then guards()
    elseif suite=='Renew' then renew()
    elseif suite=='Trade' then transaction('sell','First'); transaction('buy','Second'); assert(gate.starts==2)
    else transaction(kind,suite) end
    note('fps',(frame-f)/(now()-t))
end
local co=coroutine.create(run)
local update=love.update
function love.update(dt)
    local before=step.status
    update(dt)
    if gate.observe then gate.observe() end
    if before~=step.status then state('status',guide.status) end
    local ok,err=coroutine.resume(co)
    frame=frame+1
    if not ok or coroutine.status(co)=='dead' then
        save('result',ok and 'ok' or debug.traceback(co,tostring(err)))
        love.event.quit()
    end
end
