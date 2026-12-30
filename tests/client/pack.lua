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
local function center(node)
    local g=love.graphics
    g.push(); g.origin(); node:translate_container(); prep_draw(node,1)
    local x,y=g.transformPoint(node.VT.w/2,node.VT.h/2)
    g.pop(); g.pop(); return x,y
end
local function input(node,y,drag)
    local key=type(node)=='string'
    local x,tx,ty=0,920,490
    if type(drag)=='table' then tx,ty=center(drag); tx=tx+19 end
    if type(node)=='table' then x,y=center(node) elseif not key then x=node end
    clicks=clicks+1
    note('window',clicks,key and node or x,y)
    save('click'..clicks,JSON.encode({choice=key and node or 'click',x=x,y=y or 0,action=drag and 'drag' or key and 'key' or 'click',
        toX=tx,toY=ty,
        step=true,hold=.07,DISPLAY=os.getenv('DISPLAY'),XAUTHORITY=os.getenv('XAUTHORITY')}))
    wait('done '..clicks,function()
        local f=io.open(dir..'done'..clicks)
        if f then f:close(); return true end
    end)
    frames(2)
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
    local g=G.GAME
    note(label,g.dollars,g.round_scores.cards_purchased.amt,g.pack_choices,ids(G.shop_booster),ids(G.pack_cards),
        ids(G.jokers),ids(G.hand),G.STATE,step.status,...)
end
local spectral=kind=='ankh' or kind=='hex'
local targetKey=({sun='c_sun',remove='c_hanged_man',ankh='c_ankh',hex='c_hex'})[kind]
local function enter()
    wait('menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end)
    G.FPS_CAP=fps
    local w=fps==12 and 640 or 960
    love.window.updateMode(w,w*9/16,{fullscreen=false,vsync=0}); love.resize(w,w*9/16)
    note('size',love.graphics.getDimensions())
    local start=Game.start_run
    function Game:start_run(args)
        start(self,args)
        G.GAME.dollars=40; level_up_hand(nil,'High Card',true,99)
        if suite=='History' then add_joker('c_hermit',nil,true) end
        if suite=='Follow' or suite=='Take' then add_joker('c_sun',nil,true) end
        if spectral or suite=='Order' then
            for _,key in ipairs({'j_joker','j_juggler','j_sly'}) do add_joker(key,nil,true) end
        end
    end
    G.FUNCS.start_run(nil,{stake=suite=='Gold' and 8 or 1,seed=os.getenv('PROBE_SEED')})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    assert(speed.request(4)); frames(5)
    G.FUNCS.select_blind(G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'))
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    G.hand.cards[1]:click(); G.FUNCS.play_cards_from_highlighted(G.buttons:get_UIE_by_ID('play_button'))
    wait('cash',function() return G.STATE==G.STATES.ROUND_EVAL and speed.ready() end)
    if targetKey then
        local key=spectral and 'p_spectral_normal_1' or 'p_arcana_normal_1'
        G.GAME.current_round.used_packs={key,'p_buffoon_normal_2'}
        local center=G.P_CENTERS[key]
        local spawn=center.create_card
        function center:create_card(card,i)
            if i==1 then return {set=spectral and 'Spectral' or 'Tarot',area=G.pack_cards,key=targetKey,skip_materialize=true} end
            return spawn(self,card,i)
        end
    elseif suite=='Guard' then
        G.GAME.current_round.used_packs={'p_buffoon_normal_2','p_buffoon_normal_2'}
    elseif kind=='double' then
        G.GAME.modifiers.booster_choice_mod=1
    elseif kind=='standard' then
        G.GAME.current_round.used_packs={'p_standard_normal_1','p_buffoon_normal_2'}
    end
    for _,box in ipairs(G.I.UIBOX) do
        local button=box:get_UIE_by_ID('cash_out_button')
        if button and button.config.button then G.FUNCS.cash_out(button); break end
    end
    wait('shop',function() return G.STATE==G.STATES.SHOP and speed.ready() end)
    assert(speed.request(rate) and speed.current()==rate)
    frames(10); state('fixture',mode,fps)
    assert(guide.status=='未连接建议源')
    input('F9'); assert(not step.status and not guide.target()); shot('offline')
    guide.setSource(source)
    wait('first request',function() return requests[1] end)
    assert(#requests[1].view.transactions==0)
end
local gate={starts=0,sends=0,calls=0,received=0}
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
        note('key',k,step.status,speed.current()); key(k,...)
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
        if active and step.status=='已停止' then
            gate.revoked=gate.ticket
            state('revoked',gate.starts,gate.revoked)
        end
    end
    function step.stop() stop(); state('stopped',gate.starts) end
    function step.wake(job)
        if job~=gate.ticket then gate.ticket=job; note('queue',job,job.grant,job.due) end
        -- Don't race the executor's later clock read across the due time.
        -- Intercept this ticket immediately; report it only once it is due.
        if gate.hold and (gate.hold=='first' or guide.target()) then
            gate.blocked=now()>=job.due
            return
        end
        inside,checks=job,0
        wake(job); inside=nil
    end
    local matches,send=executor.matches,executor.send
    function executor.matches(s,a)
        local ok=matches(s,a)
        if inside and ok and a.ready then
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
        state('dispatch',a.kind,(a.cancel or a.pick or a.node).ID,gate.sends,speed.current())
        if suite=='Race' then assert(speed.current()==rate) end
        local receipt=send(s,a)
        if receipt then
            assert(not step.start())
            return function()
                local ok=receipt()
                if ok then
                    gate.received=gate.received+1; state('confirmed',gate.received)
                end
                return ok
            end
        end
    end
    -- Hide a synchronous receipt at the boundary, after native acceptance.
    -- Restore the original field in the same frame, before natural effects.
    if suite=='Unclear' then
        local function mask(t,key)
            local value=assert(t[key]); t[key]=nil
            gate.mask=function() t[key]=value end
            state('masked',key,value)
        end
        local open=Card.open
        function Card:open(...)
            local result=open(self,...)
            if kind=='open' then mask(self,'opening') end
            return result
        end
        local finish=G.FUNCS.end_consumeable
        function G.FUNCS.end_consumeable(...)
            local result=finish(...)
            if kind=='pass' then mask(G.GAME,'STOP_USE') end
            return result
        end
        local place=CardArea.emplace
        function CardArea:emplace(card,...)
            local result=place(self,card,...)
            if kind=='pick' and self==G.jokers and card==gate.card then mask(G.CONTROLLER.locks,'use') end
            return result
        end
        local consume=Card.use_consumeable
        function Card:use_consumeable(area,...)
            local result=consume(self,area,...)
            if area==G.pack_cards and targetKey then mask(G.GAME.consumeable_usage,targetKey) end
            return result
        end
    end
    for _,name in ipairs({'use_card','skip_booster'}) do
        local native=G.FUNCS[name]
        G.FUNCS[name]=function(node,...)
            local c=node.config.ref_table
            local action=name=='skip_booster' and 'pass' or c.area==G.shop_booster and 'open'
                or c.area==G.consumeables and 'use' or 'pick'
            local old,count=c and c.area,G.GAME.round_scores.cards_purchased.amt
            gate.calls=gate.calls+1
            state('native in',action,c and c.ID,gate.calls)
            assert(gate.action==action and (not gate.card or gate.card==c))
            gate.button=node
            local result=native(node,...)
            if gate.mask then gate.mask(); gate.mask=nil; gate.masked=true; state('receipt restored') end
            if action=='open' then assert(c.opening and c.area~=old and G.GAME.round_scores.cards_purchased.amt==count+1)
            elseif action=='pass' then assert(G.GAME.STOP_USE>0 and G.booster_pack)
            elseif action=='use' then assert(c.area~=old and G.GAME.consumeable_usage.c_sun.count==1)
            else
                assert(c.area~=old and G.CONTROLLER.locks.use)
                if targetKey then assert(G.GAME.consumeable_usage[targetKey].count==1)
                else assert(c.area==(kind=='standard' and G.deck or G.jokers)) end
            end
            state('native accepted',action,c and c.ID,G.GAME.STOP_USE,G.CONTROLLER.locks.use)
            if gate.after then gate.after=false; step.stop() end
            return result
        end
    end
end
-- Hold only an already-due local ticket. The actual gate, validation,
-- synchronous native click and its asynchronous effects still run unmodified.
local function arm(where)
    if suite=='Race' then assert(speed.request(rate) and speed.current()==rate) end
    gate.blocked,gate.hold=false,where
    input('F9')
    wait('armed '..where,function() return gate.blocked end)
    return gate.ticket
end
local function races(req,order,plan)
    local sends,calls=gate.sends,gate.calls
    local first=arm('first'); input('F10')
    assert(not gate.hold and gate.sends==sends and gate.calls==calls and step.status=='已停止')
    assert(not reply(req,order,8))
    local old=arm('last'); gate.release(first)
    local node=assert(guide.target()); shot(order.kind..'-ready')
    input('F10'); assert(not gate.hold and gate.calls==calls and guide.target()==node)
    shot(order.kind..'-stopped')
    assert(speed.request(rate) and speed.current()==rate)
    gate.before=true; input('F9'); gate.release(old)
    wait('stopped inside check',function() return not gate.before end)
    assert(step.status=='已停止' and gate.calls==calls and guide.target()==node)
    local stale=gate.ticket
    local fresh=arm('last'); gate.release(stale)
    node.disable_button=true; gate.hold=false
    frames(4); state('temporarily disabled',node.ID)
    assert(step.status=='单步执行' and not guide.target() and gate.calls==calls)
    shot(order.kind..'-waiting')
    node.disable_button=nil; gate.after=true
    assert(guide.target()==node and guide.plan()==plan)
    state('unlock',fresh)
    wait('same-frame cut',function() return not gate.after end)
    assert(step.pending and gate.calls==calls+1)
    gate.release(fresh); input('F10'); shot(order.kind..'-pending')
end
local function perform(order,card)
    local req=requests[#requests]
    local label=order.kind..#requests
    assert(reply(req,order))
    local plan=assert(guide.plan())
    assert(plan.item==card)
    if order.cards then state('effect targets',plan.targets[1].ID,plan.targets[2].ID) end
    if order.kind=='pick' then
        if spectral then assert(plan.warning:find('非永恒'))
        elseif suite=='Gold' then assert(plan.warning:find('易腐 5 轮') and plan.warning:find('租金 $3',1,true))
        elseif kind=='pick' then assert(not plan.warning) end
    end
    if not gate.installed then instrument(plan.executor); gate.installed=true end
    gate.action,gate.card=order.kind,card
    local calls,starts,sends=gate.calls,gate.starts,gate.sends
    state('target',order.kind,card and card.ID,plan.label)
    assert(not plan.label:find('ERROR'))
    shot(label..'-initial'); frames(10)
    assert(gate.calls==calls and gate.sends==sends and gate.starts==starts)
    if order.cards then
        click(G.hand.cards[3]); assert(guide.plan().cancel==G.hand.cards[3]); shot('wrong')
        assert(not reply(req,{kind='pass'},2))
    end
    if suite=='Race' then races(req,order,plan)
    elseif suite=='Manual' then
        if card then click(card) end
        if order.cards then
            assert(not guide.target()); click(G.hand.cards[3]); click(plan.targets[1]); assert(not guide.target())
            shot('partial'); click(plan.targets[2])
        end
        wait('manual ready',function() return guide.target() end)
        assert(gate.starts==0 and gate.sends==0)
        shot(label..'-ready'); input('F1'); shot(label..'-full')
        local unit=love.graphics.getWidth()/1280
        input(1141*unit,513*unit); shot(label..'-details')
        input('F2'); input('F2'); shot(label..'-hidden'); input('F2')
        -- Use is partly behind the card. Aim at its visible caption.
        if plan.targets then
            local node=assert(guide.target())
            local x,y=center(node)
            local _,cy=center(card)
            input(x,y+(y-cy)*.79)
        else input(guide.target()) end
    elseif suite=='Window' then
        local held=arm('first')
        local other=order.kind=='open' and G.shop_booster.cards[2] or G.pack_cards.cards[2]
        click(other); gate.hold=false; gate.release(held)
        assert(gate.calls==calls and gate.sends==sends and step.status=='已停止')
        assert(not reply(req,order,9)); shot(label..'-taken')
        input('F9'); assert(gate.starts==starts+2)
    else
        input('F9'); assert(gate.starts==starts+1)
        input('F9'); assert(gate.starts==starts+1 and not reply(req,order,3))
    end
    wait('accepted',function() return gate.calls>calls end)
    if suite=='Window' then
        assert(step.pending and not speed.ready()); input('F10')
    end
    assert(not reply(req,order,4))
    if suite~='Manual' then assert(gate.sends>sends); gate.release(gate.ticket) end
    if gate.masked then
        wait('natural effect',function() return speed.ready() and (order.kind=='open' and G.booster_pack or order.kind~='open' and G.STATE==G.STATES.SHOP) end)
        local dispatched=gate.sends
        input('F9'); input('F10'); input('F9'); gate.release(gate.ticket); frames(12)
        assert(step.pending and guide.status=='结果待确认' and requests[#requests]==req and not guide.target())
        assert(gate.sends==dispatched and gate.calls==calls+1 and gate.starts==starts+1 and gate.received==calls)
        state('unconfirmed',guide.status); shot('unconfirmed')
        click((order.kind=='open' and G.pack_cards or G.shop_booster).cards[1])
        assert(step.pending and gate.calls==calls+1 and gate.sends==dispatched)
        state('player'); return
    end
    wait('settled',function() return requests[#requests]~=req and speed.ready() end)
    frames(10); state('natural',order.kind); shot(label..'-settled')
    assert(not reply(req,order,5) and gate.calls==calls+1 and not guide.plan())
    if suite~='Manual' then assert(gate.received==gate.calls); gate.release(gate.ticket) end
    local view=requests[#requests].view
    assert(#view.packs==gate.calls and view.packs[gate.calls].kind==order.kind)
    assert(view.submissions[1].kind=='play')
    if suite=='History' then
        assert(#view.transactions==1 and view.transactions[1].kind=='reroll')
        assert(#view.submissions==2 and view.submissions[2].kind=='use' and view.submissions[2].key=='c_hermit')
    else assert(#view.transactions==0 and #view.submissions==1) end
    return view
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
local function invalid(order,where,label,change,restore)
    local req=refresh()
    assert(reply(req,order))
    if not gate.installed then instrument(guide.plan().executor); gate.installed=true end
    local old=arm(where)
    local sends,calls=gate.sends,gate.calls
    state('change',label); change(); gate.hold=false
    step.wake(old); assert(step.status=='已停止')
    assert(not guide.target() and not reply(req,order,20) and not step.start())
    if restore then restore() end
    gate.release(old)
    assert(gate.sends==sends and gate.calls==calls)
end

local function quotes(opening)
    local mods=G.GAME.modifiers
    local function check(size,choices)
        local face=refresh().view.areas.shop_booster.cards[1]
        note('quote',face.key,face.cost,face.size,face.choices)
        assert(face.size==size and face.choices==choices)
    end
    check(2,1)
    invalid(opening,'first','offer size',function() mods.booster_size_mod=1 end,function() mods.booster_size_mod=nil end)
    invalid(opening,'last','offer choices',function() mods.booster_choice_mod=1 end,function() mods.booster_choice_mod=nil end)
    mods.booster_size_mod=1; check(3,1)
    mods.booster_choice_mod=8; check(3,3)
    mods.booster_size_mod=-2; check(1,1)
    mods.booster_size_mod,mods.booster_choice_mod=nil,nil
    check(2,1)
end

local function guards()
    local g=G.GAME
    local opening={kind='open',slot=1}
    local pick={kind='pick',slot=1,cards=targetKey and {1,2}}
    local first=requests[1]
    assert(not first.view.areas.pack_cards and not reply(first,pick))
    local deck=G.deck.cards
    deck[1],deck[2]=deck[2],deck[1]
    assert(same(first.view,refresh().view)); note('hidden deck equal')
    deck[1],deck[2]=deck[2],deck[1]
    local stock=G.shop_booster.cards[1]
    local center=stock.config.center
    if not targetKey then
        local key='j_popcorn'
        function center:create_card(card,i)
            return {set='Joker',area=G.pack_cards,key=i==1 and key or 'j_joker',skip_materialize=true}
        end
        local before=refresh(); key='j_juggler'
        assert(same(before.view,refresh().view)); note('unopened pair equal')
    end
    local cash=g.dollars; g.dollars=0
    local poor=refresh(); assert(not poor.view.areas.shop_booster.cards[1].canOpen and not reply(poor,opening))
    assert(guide.status:find('余额不足') and not step.start()); shot('poor'); g.dollars=cash
    local price=stock.cost
    invalid(opening,'first','price',function() stock.cost=price+1 end,function() stock.cost=price end)
    if not targetKey then quotes(opening) end
    invalid(opening,'last','balance',function() g.dollars=cash-1 end,function() g.dollars=cash end)
    local box=stock.children.buy_button
    invalid(opening,'last','wrong button',function() box.parent=G.shop_booster.cards[2] end,function() box.parent=stock end)
    refresh(); perform(opening,stock)
    local entry=requests[#requests]
    local area=G.pack_cards
    local card=area.cards[1]
    local function reject(action)
        local req=refresh(); assert(not reply(req,action) and not guide.plan() and not step.start())
    end
    reject(opening); reject({kind='pick',slot=0}); reject({kind='pick',slot=1,area='shop_jokers'})
    reject({kind='pick',slot=1,cards={1,1}})
    if targetKey then
        local a,b=G.hand.cards[1],G.hand.cards[2]
        local original=a.config.card
        a:flip(); wait('back',function() return a.sprite_facing=='back' and speed.ready() end)
        local hidden=refresh()
        a:set_base(b.config.card); local pair=refresh()
        assert(a.config.card~=original and pair.view.areas.hand.cards[1].unknown and same(hidden.view,pair.view))
        note('hidden target equal'); a:set_base(original); a:flip()
        wait('face',function() return a.sprite_facing=='front' and speed.ready() end)
        invalid(pick,'last','hand leaves',function() G.hand:remove_card(a); G.hand:emplace(a,'front') end,function() frames(12) end)
        refresh(); perform(pick,card)
        assert(g.consumeable_usage[targetKey].count==1); click(G.shop_booster.cards[1]); state('player'); return
    end
    assert(card.config.center.key=='j_juggler')
    local limit=G.jokers.config.card_limit
    G.jokers.config.card_limit=0
    local full=refresh()
    assert(#full.view.actions==1 and full.view.actions[1]=='pass' and not reply(full,pick) and not step.start())
    shot('full'); G.jokers.config.card_limit=limit
    local choices=g.pack_choices
    invalid(pick,'first','choices',function() g.pack_choices=choices+1 end,function() g.pack_choices=choices end)
    invalid(pick,'last','control rebuilt',function()
        local old=assert(guide.target()); card:highlight(false); card:highlight(true)
        assert(old.REMOVED); note('removed control',old.ID)
    end,function() frames(6) end)
    invalid(pick,'last','leave and return',function() area:remove_card(card); area:emplace(card,'front') end,function() frames(8) end)
    local req=refresh(); assert(reply(req,pick))
    local old=arm('last'); local original=assert(guide.target())
    local retained=gate.sends
    gate.action,gate.card='pass',nil
    local function skip(node)
        if node.config.func=='can_skip_booster' then return node end
        for _,child in pairs(node.children) do local found=skip(child); if found then return found end end
    end
    input(assert(skip(G.booster_pack.UIRoot))); gate.hold=false
    assert(not reply(req,pick,50)); gate.release(old)
    wait('return',function() return G.STATE==G.STATES.SHOP and speed.ready() end)
    assert(gate.calls==2 and gate.sends==retained and original.REMOVED and area.REMOVED)
    assert(not reply(req,pick,51)); gate.release(old)
    local replacement=G.shop_booster.cards[1]
    assert(replacement~=stock and replacement.config.center==center)
    local nextReq=refresh(); assert(reply(nextReq,opening)); gate.card,gate.action=replacement,'open'
    input('F9'); gate.release(old)
    wait('new pack',function() return G.pack_cards~=area and G.booster_pack and speed.ready() end)
    local current=G.pack_cards.cards[1]
    assert(current~=card and current.config.center==card.config.center)
    assert(not reply(entry,pick,52) and not reply(req,pick,53) and not reply(first,opening,54))
    gate.release(old); assert(gate.calls==3 and not current.highlighted and #G.jokers.cards==0)
    local new=refresh(); assert(reply(new,pick)); gate.card,gate.action=current,'pick'
    local grant=arm('last'); assert(guide.target()~=original); gate.release(old); gate.hold=false
    wait('new selection',function() return G.STATE==G.STATES.SHOP and speed.ready() end)
    gate.release(grant); gate.release(old)
    assert(gate.calls==4 and G.jokers.cards[1]==current and #G.jokers.cards==1 and g.dollars==cash-2*price)
    local history=refresh().view.packs
    assert(#history==4 and history[2].kind=='pass' and history[3].kind=='open' and history[4].kind=='pick')
    state('same face retired',card.ID,current.ID,original.ID); shot('returned'); click(current); state('player')
end
local function gold(card)
    local order={kind='pick',slot=1}
    local held=G.jokers.cards
    local protected=held[1]
    if spectral then
        assert(card.config.center.key==targetKey and #held==3)
        protected:set_eternal(false)
        local before=refresh()
        protected:set_eternal(true)
        local after=refresh()
        assert(not before.view.areas.jokers.cards[1].eternal and after.view.areas.jokers.cards[1].eternal)
        note('public protection',protected.ID,protected.config.center.key)
        protected:flip(); wait('concealed',function() return protected.sprite_facing=='back' and speed.ready() end)
        local hidden=refresh(); protected:set_eternal(false)
        assert(hidden.view.areas.jokers.cards[1].unknown and same(hidden.view,refresh().view))
        note('hidden protection equal'); protected:flip()
        wait('revealed',function() return protected.sprite_facing=='front' and speed.ready() end)
        invalid(order,'last','protection',function() protected:set_eternal(true) end)
        assert(protected.ability.eternal)
    else
        card:set_eternal(false); card:set_perishable(true); card:set_rental(true)
        local req=refresh()
        local item=req.view.areas.pack_cards.cards[1]
        assert(item.perishTally==5 and item.rentalRate==3 and reply(req,order)); shot('terms')
        click(card); wait('confirm',function() return guide.target() end); shot('confirm')
        input('F1'); shot('full'); input('F2'); input('F2'); shot('hidden'); input('F2')
        invalid(order,'last','rental',function() G.GAME.rental_rate=4 end,function() G.GAME.rental_rate=3 end)
        invalid(order,'last','perish',function() card.ability.perish_tally=4 end,function() card.ability.perish_tally=5 end)
    end
    local original={unpack(held)}
    refresh(); local starts=gate.starts
    local v=perform(order,card)
    assert(gate.starts==starts+1 and gate.calls==2)
    if spectral then
        local survived,changed,copy=0,0,nil
        for _,j in ipairs(held) do
            state('survivor',j.ID,j.config.center.key,j.ability.eternal,j.edition and j.edition.key)
            if j.edition and j.edition.key=='e_polychrome' then changed=changed+1 end
            if j==original[1] or j==original[2] or j==original[3] then survived=survived+1 else copy=j end
        end
        assert(protected.area==G.jokers and not protected.REMOVED and survived<3)
        if kind=='ankh' then
            assert(copy and survived==1+(copy.config.center~=protected.config.center and 1 or 0))
            for _,j in ipairs(original) do
                assert((j.area==G.jokers)==(j==protected or j.config.center==copy.config.center))
            end
        else
            assert(not copy and changed==1)
            for _,j in ipairs(held) do assert(j==protected or j.edition.key=='e_polychrome') end
        end
    else
        local j=v.areas.jokers.cards[1]
        assert(held[1]==card and j.perishTally==5 and j.rentalRate==3)
    end
    return v
end

local function reorder(name)
    local req=requests[#requests]
    local area=G[name]
    local a,b,c=area.cards[1],area.cards[2],area.cards[3]
    local pack,choices=G.pack_cards.cards[1],G.GAME.pack_choices
    local starts=gate.starts
    local order={kind='reorder',area=name,moves={{card=1,to=3}}}
    assert(req.view.areas[name].reorder and reply(req,order))
    wait('ready '..name,function() return guide.plan().ready end)
    local plan=guide.plan()
    assert(plan.card==a and plan.to==3)
    local executor=plan.executor
    local send=executor.send
    local sent=false
    function executor.send(s,action)
        assert(not sent and action==plan and action.card==a and gate.starts==starts+1)
        state('move dispatch',gate.ticket,name,a.ID,action.from,action.to)
        sent=true
        return send(s,action)
    end
    state('move',name,a.ID,b.ID,c.ID,pack.ID)
    shot(name..'-move')
    assert(area.cards[1]==a and gate.starts==starts)
    input('F9')
    wait('landed '..name,function() return requests[#requests]~=req and speed.ready() end)
    gate.release(gate.ticket)
    frames(12)
    executor.send=send
    assert(sent and gate.starts==starts+1 and gate.calls==1 and not step.pending and not guide.plan())
    assert(not reply(req,{kind='pick',slot=1,cards={1,2}},2))
    assert(area.cards[1]==b and b.rank==1 and area.cards[2]==c and c.rank==2 and area.cards[3]==a and a.rank==3)
    assert(G.pack_cards.cards[1]==pack and choices==G.GAME.pack_choices)
    local v=requests[#requests].view
    assert(v.phase=='pack' and v.choices==choices and v.dollars==req.view.dollars and #v.packs==1)
    local last=v.orders[#v.orders]
    assert(last.area==name and table.concat(last.order,',',1,3)=='2,3,1')
    state('ordered',name,b.ID,c.ID,a.ID,pack.ID)
    shot(name..'-landed')
end
local function follow(pack)
    local req=requests[#requests]
    local item=G.consumeables.cards[1]
    local order={kind='use',item=1,cards={1,2}}
    assert(item.config.center.key=='c_sun' and reply(req,order)); frames(6)
    local plan=assert(guide.plan())
    local a,b,c=unpack(G.hand.cards)
    local original={}
    for _,card in ipairs(G.hand.cards) do original[card]=card.base.suit end
    local starts=gate.starts
    gate.action,gate.card='use',item
    state('before drag',a.ID,b.ID,item.ID); shot('use')
    local old=suite=='Take' and arm('first')
    input(a,nil,c); frames(20)
    state('after drag',a.ID,b.ID,#requests); shot('after')
    assert(G.hand.cards[3]==a and G.hand.cards[1]==b and guide.plan()==plan and requests[#requests]==req)
    assert(plan.targets[1]==a and plan.targets[2]==b and plan.marks[a] and plan.marks[b] and not plan.marks[c])
    assert(not reply(req,{kind='pass'},2) and gate.calls==1 and item.area==G.consumeables)
    if old then
        assert(gate.revoked==old and gate.starts==starts+1)
        gate.release(old); gate.hold=false
    else assert(gate.starts==starts) end
    input('F9'); assert(gate.starts==starts+(old and 2 or 1))
    if old then gate.release(old) end
    wait('inventory used',function() return speed.ready() and requests[#requests]~=req end)
    local v=requests[#requests].view
    assert(gate.calls==2 and not step.pending and not guide.plan() and #G.consumeables.cards==0)
    assert(v.phase=='pack' and v.choices==req.view.choices and G.pack_cards.cards[1]==pack)
    assert(#v.packs==1 and G.GAME.round_scores.cards_purchased.amt==1 and v.dollars==req.view.dollars)
    local use=v.submissions[2]
    assert(#v.submissions==2 and use.kind=='use' and use.key=='c_sun' and #use.cards==2)
    for _,card in ipairs({a,b}) do
        local found=false
        for _,face in ipairs(use.cards) do
            if face.rank==card.base.value and face.suit==original[card] then found=true end
        end
        assert(found)
    end
    for card,suit in pairs(original) do
        state('effect',card.ID,suit,card.base.suit)
        assert(card.area==G.hand and card.base.suit==((card==a or card==b) and 'Hearts' or suit))
    end
    -- The pack slides back on screen after the inventory effect settles.
    wait('pack on screen',function()
        local _,y=center(pack)
        return y<love.graphics.getHeight() and math.abs(pack.VT.y-pack.T.y)<0.05
    end)
    shot('used'); click(pack); assert(gate.calls==2)
end
local function run()
    local routes={Normal={pick=true,pass=true,sun=true,remove=true,standard=true,double=true},Order={remove=true},
        Manual={pick=true,pass=true,sun=true,remove=true}, Guard={pick=true,sun=true}, History={sun=true},
        Hold={pass=true}, Follow={remove=true}, Take={remove=true},
        Unclear={open=true,pick=true,pass=true,sun=true}, Window={pick=true,pass=true,sun=true,remove=true},
        Race={pick=true,pass=true,sun=true,remove=true}, Gold={terms=true,ankh=true,hex=true}}
    assert(routes[suite] and routes[suite][kind] and (rate==1 or rate==4) and (fps==12 or fps==24),'unknown pack scenario')
    enter()
    local t,f=now(),frame
    if suite=='History' then
        local function granted(action)
            local req=requests[#requests]
            assert(reply(req,action)); input('F9')
            wait('prior '..action.kind,function() return requests[#requests]~=req and speed.ready() end)
            assert(not reply(req,action,9))
        end
        granted({kind='reroll'}); granted({kind='use',item=1})
        assert(G.GAME.dollars==66 and #G.consumeables.cards==0)
    elseif suite=='Guard' then guards(); return end
    local req=requests[#requests]
    assert(req.view.areas.shop_booster.cards[1].canOpen,'no open action')
    local item=G.shop_booster.cards[1]
    local price,cash=item.cost,G.GAME.dollars
    local v=perform({kind='open',slot=1},item)
    if gate.masked then return end
    assert(v.phase=='pack' and v.dollars==cash-price and v.packs[1].price==price and v.choices==(kind=='double' and 2 or 1))
    local quote=req.view.areas.shop_booster.cards[1]
    assert(quote.size==#v.areas.pack_cards.cards and quote.choices==v.choices)
    if suite=='History' then v.packs[1].card.key='changed'; v.packs[1].price=999 end
    local card,box=G.pack_cards.cards[1],G.booster_pack
    if suite=='Follow' or suite=='Take' then return follow(card) end
    if suite=='Hold' then
        gate.action,gate.card='pass',nil
        local hold=dofile(os.getenv('HOME')..'/probe/hold.lua')
        v=hold(gate,requests,reply,refresh,input,wait,shot,note,{kind='pass'},{kind='pick',slot=1})
        assert(v.phase=='shop' and v.dollars==cash-price and #v.packs==2 and v.packs[2].kind=='pass')
        return
    end
    if suite=='Order' then
        reorder('jokers'); reorder('hand')
        v=requests[#requests].view
    end
    local original,suits={},{}
    for i,c in ipairs(G.hand.cards) do original[i]=c; suits[c]=c.base.suit end
    if suite=='Gold' then v=gold(card)
    elseif kind=='pass' then
        click(card); local previous=card.children.use_button
        v=perform({kind='pass'})
        if gate.masked then return end
        -- Native remove_all erases list entries before removing their cards;
        -- a detached card can still hold its obsolete area reference.
        state('retired',previous.REMOVED,card.REMOVED,card.area and card.area.REMOVED)
        assert(previous.REMOVED and card.REMOVED and (not card.area or card.area.REMOVED))
    else
        if targetKey then assert(card.config.center.key==targetKey and v.areas.pack_cards.cards[1].use) end
        v=perform({kind='pick',slot=1,cards=targetKey and {1,2}},card)
        if gate.masked then return end
        if kind=='double' then
            assert(v.choices==1 and v.phase=='pack' and #G.pack_cards.cards==1 and gate.calls==2 and G.jokers.cards[1]==card)
            v=perform({kind='pick',slot=1},G.pack_cards.cards[1]); assert(#G.jokers.cards==2)
        elseif targetKey then
            assert(#v.packs[2].targets==2 and #G.consumeables.cards==0)
            for i,c in ipairs(original) do
                state('effect',c.ID,suits[c],c.base.suit,c.area==G.deck)
                if kind=='remove' and i<=2 then assert(c.area~=G.deck)
                else assert(c.area==G.deck and c.base.suit==(kind=='sun' and i<=2 and 'Hearts' or suits[c])) end
            end
            assert(#G.deck.cards==(kind=='remove' and 50 or 52))
        else assert(card.area==(kind=='standard' and G.deck or G.jokers)) end
    end
    assert(box.REMOVED and not G.booster_pack and v.phase=='shop' and v.dollars==cash-price and v.purchases==1)
    assert(gate.button.REMOVED and #v.areas.shop_booster.cards==1 and v.areas.shop_booster.cards[1].canOpen)
    assert(v.packs[1].price==price and v.packs[1].card.key==req.view.areas.shop_booster.cards[1].key)
    click(G.shop_booster.cards[1]); state('player'); shot('player')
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
