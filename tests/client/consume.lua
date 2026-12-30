-- Mounted by the isolated loader. Fixtures end before the first request.
local mode, fps = os.getenv('PROBE_MODE'), tonumber(os.getenv('PROBE_FPS'))
local suite, effect, rate = mode:sub(1,1), mode:sub(2,2), tonumber(mode:sub(3))
local key = assert(({S='c_sun',H='c_hanged_man',M='c_hermit',W='c_wheel_of_fortune',E='c_ectoplasm',X='c_hex',A='c_ankh'})[effect])
local guide, step, speed = JimboPilot.guidance, JimboPilot.step, JimboPilot.speed
local now, path = love.timer.getTime, os.getenv('HOME')..'/evidence/'
local log = assert(io.open(path..'timing','w'))
local frame, seq, clicks, requests = 0, 0, 0, {}
local function note(...)
    seq=seq+1
    log:write(seq,'\t',frame,'\t',now())
    for i=1,select('#',...) do log:write('\t',tostring(select(i,...))) end
    log:write('\n'); log:flush()
end
local function save(name,text)
    local f=assert(io.open(path..name,'w')); f:write(text); f:close()
end
local function frames(n) for i=1,n do coroutine.yield() end end
local function wait(label,condition)
    local start=now()
    while not condition() do
        assert(now()-start<(label=='menu' and 80 or label=='cash' and 40 or 15),'timeout '..label..' '..tostring(guide.status))
        coroutine.yield()
    end
    note(label,guide.status,step.status,speed.current())
end
local function shot(label)
    note('capture',label,guide.status)
    love.graphics.captureScreenshot(label..'.png'); frames(2)
end
local function input(action,target)
    local x,y=0,0
    if type(target)=='table' then
        local g=love.graphics
        g.push(); g.origin(); target:translate_container(); prep_draw(target,1)
        x,y=g.transformPoint(target.VT.w/2,target.VT.h/2)
        g.pop(); g.pop()
    end
    clicks=clicks+1
    note('window',clicks,action,type(target)=='table' and target.ID or target,x,y)
    save('click'..clicks,JSON.encode({choice=action=='key' and target or action,action=action,step=true,
        x=x,y=y,hold=.12,DISPLAY=os.getenv('DISPLAY'),XAUTHORITY=os.getenv('XAUTHORITY')}))
    wait('done '..clicks,function()
        local f=io.open(path..'done'..clicks)
        if f then f:close(); return true end
    end)
    frames(2)
end
local function click(card)
    local before=not not card.highlighted
    input('click',card)
    wait('selected '..card.ID,function() return speed.ready() and before~=not not card.highlighted end)
end
local function provider(view,reply)
    requests[#requests+1]={view=view,reply=reply}
    note('request',#requests,view.phase,view.dollars)
    save('request'..#requests..'.json',JSON.encode(view))
end
local slots=(effect=='S' or effect=='H') and {1,2} or {}
local function suggest(req,revision,cards,item)
    local ok=req.reply{protocol=1,revision=revision or 1,action={kind='use',item=item or 1,cards=cards or slots}}
    note('reply',revision or 1,ok)
    return ok
end
local function usage()
    local entry=G.GAME.consumeable_usage[key]
    return entry and entry.count or 0
end
local function ids(cards)
    local list={}
    for i,c in ipairs(cards) do list[i]=c.ID..(c.highlighted and '*' or '')..':'..(c.base.suit or c.config.center.key) end
    return table.concat(list,',')
end
local function snapshot(label,...)
    note(label,ids(G.hand.cards),ids(G.consumeables.cards),usage(),G.GAME.dollars,#G.playing_cards,G.STATE,...)
end
local gate={starts=0,sends=0,accepted=0}
local function instrument(item,executor)
    local start,cancel,wake=step.start,step.cancel,step.wake
    local send,matches=executor.send,executor.matches
    local native=G.FUNCS.use_card
    local inside,checks
    function step.start()
        local ok=start()
        if ok then gate.starts=gate.starts+1 end
        snapshot('authorize',ok,gate.starts)
        return ok
    end
    function step.cancel()
        local active=step.status=='单步执行'
        cancel()
        if active then snapshot('revoked',gate.starts) end
    end
    function step.wake(job)
        if job~=gate.job then gate.job=job; note('queued',job,job.due) end
        if gate.hold==gate.sends then gate.blocked=job; return end
        inside,checks=job,0
        wake(job)
        inside=nil
    end
    function gate.release(job)
        local n=gate.sends
        assert(now()>=job.due)
        wake(job)
        assert(n==gate.sends); note('old blocked',job)
    end
    function executor.matches(state,plan)
        local ok=matches(state,plan)
        if inside and now()>=inside.due then
            checks=checks+1
            if checks==2 and ok and plan.ready then
                note('final check',inside,plan.node and plan.node.ID)
                if gate.before and plan.node then gate.before=nil; note('inject before'); step.stop() end
            end
        end
        return ok
    end
    function executor.send(state,plan)
        assert(inside and speed.ready() and love.window.hasFocus())
        gate.sends=gate.sends+1
        snapshot('dispatch',inside,(plan.cancel or plan.pick or plan.node).ID)
        local receipt=send(state,plan)
        if gate.usage then
            G.GAME.consumeable_usage=gate.usage
            gate.usage=nil
            note('counter visible again',usage())
        end
        return receipt
    end
    function G.FUNCS.use_card(node,...)
        snapshot('native in',inside or 'window',node.ID,node.config.ref_table.ID,ids(G.hand.highlighted))
        assert(node.config.ref_table==item and item.area==G.consumeables and node==gate.button)
        assert(#G.hand.highlighted==#slots)
        for _,i in ipairs(slots) do assert(gate.original[i].highlighted) end
        local result=native(node,...)
        snapshot('native out',G.CONTROLLER.locks.use)
        assert(item.area~=G.consumeables and usage()==1 and G.CONTROLLER.locks.use)
        gate.accepted=gate.accepted+1
        if suite=='U' then
            -- Withhold one observation only at the synchronous receipt check.
            -- Preserve the native counter table and restore it before update.
            gate.usage=G.GAME.consumeable_usage
            G.GAME.consumeable_usage={}
            note('counter unavailable')
        end
        if gate.after then gate.after=nil; note('inject after'); step.stop() end
        return result
    end
    local keypress,down=love.keypressed,love.mousepressed
    function love.keypressed(k,...)
        note('key',k); keypress(k,...)
        if k=='f10' and gate.window then gate.release(gate.window); gate.window=nil end
    end
    function love.mousepressed(x,y,b,...)
        note('press',x,y,b); down(x,y,b,...)
    end
end
local function authorize(n)
    gate.blocked,gate.hold=nil,gate.sends+n
    local previous=gate.starts
    input('key','F9')
    wait('barrier '..n,function() return gate.blocked and now()>=gate.blocked.due and speed.ready() end)
    assert(gate.sends==gate.hold and gate.accepted==0 and gate.starts==previous+1)
    return gate.blocked
end
local function refresh()
    local n=#requests
    guide.analyze()
    wait('fresh request',function() return #requests>n end)
    return requests[#requests]
end
local function stopped(req,old)
    assert(step.status=='已停止' and usage()==0 and gate.accepted==0)
    gate.release(old)
    assert(not suggest(req,90))
    snapshot('stopped',old)
end
local function races(item,req)
    local a=gate.original[1]
    local old=authorize(0)
    gate.window=old
    input('key','F10')
    assert(not gate.window and gate.sends==0 and not item.highlighted)
    stopped(req,old)
    if #slots>0 then
        assert(speed.request(rate))
        old=authorize(2)
        assert(a.highlighted and not gate.original[2].highlighted and not guide.target())
        input('right',a); stopped(req,old)
        assert(#G.hand.highlighted==0)
    end
    assert(speed.request(rate))
    old=authorize(#slots+1)
    gate.button=assert(guide.target())
    shot('ready'); gate.window=old
    input('key','F10')
    assert(not gate.window and guide.target()==gate.button)
    stopped(req,old)
    assert(item.area==G.consumeables and item.highlighted and #G.hand.highlighted==#slots)
    shot('stopped')
    assert(speed.request(rate))
    local same=authorize(0)
    assert(old.grant~=same.grant and old.grant.action==same.grant.action)
    gate.release(old)
    gate.before,gate.hold=true,nil
    wait('before hit',function() return not gate.before end)
    stopped(req,same)
    local previous=req
    req=refresh(); assert(not suggest(previous,91) and suggest(req))
    assert(speed.request(rate))
    local fresh=authorize(0)
    assert(same.grant.action~=fresh.grant.action)
    gate.release(same)
    note('temporary lock',fresh)
    local lock=G.CONTROLLER.lock_input
    G.CONTROLLER.lock_input=true; gate.hold=nil; frames(4)
    assert(not guide.target() and gate.accepted==0 and step.status=='单步执行')
    shot('waiting')
    G.CONTROLLER.lock_input=lock
    assert(guide.target()==gate.button)
    note('unlock')
    gate.after=true
    wait('after hit',function() return not gate.after end)
    assert(gate.accepted==1 and not speed.ready())
    gate.release(fresh); input('key','F10')
    return req
end
local function same(a,b)
    if type(a)~='table' then return a==b end
    if type(b)~='table' then return false end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local function guards(item,req)
    local a,b=gate.original[1],gate.original[2]
    local function reject(cards,slot,area)
        req=refresh()
        assert(not req.reply{protocol=1,revision=1,action={kind='use',item=slot,cards=cards,area=area}})
        assert(not guide.plan() and guide.status=='建议不可用' and not step.start())
        note('rejected',slot,area,JSON.encode(cards))
    end
    reject({1},2); reject({1},1,'jokers'); reject({1,1},1); reject({1,2,3,4},1); reject({},1)
    local original=a.config.card
    a:flip(); wait('back',function() return a.sprite_facing=='back' and speed.ready() end)
    local hidden=refresh()
    a:set_base(b.config.card)
    local pair=refresh()
    assert(a.config.card~=original and same(hidden.view,pair.view) and pair.view.areas.hand.cards[1].unknown)
    note('hidden pair',#requests-1,#requests)
    a:set_base(original); a:flip()
    wait('front',function() return a.sprite_facing=='front' and speed.ready() end)
    req=refresh(); assert(suggest(req))
    local old=authorize(3)
    local button=assert(guide.target())
    local function invalidate(label,change,restore)
        note('change',label)
        change(); gate.hold=nil; step.wake(old)
        assert(not guide.plan() and step.status=='已停止')
        restore(); stopped(req,old); assert(not guide.target())
        req=refresh(); assert(suggest(req))
        old=authorize(0)
    end
    local box=item.children.use_button
    gate.hold=nil
    button.disable_button=true; frames(4)
    assert(not guide.target() and gate.accepted==0 and step.status=='单步执行')
    button.disable_button=nil
    box.states.visible=false; frames(4)
    assert(not guide.target() and gate.accepted==0 and step.status=='单步执行')
    box.states.visible=true; assert(guide.target()==button)
    invalidate('detached',function() item.children.use_button=nil end,function() item.children.use_button=box end)
    local siblings=button.parent.children
    local index
    for i,node in pairs(siblings) do if node==button then index=i end end
    invalidate('missing node',function() siblings[index]=nil end,function() siblings[index]=button end)
    invalidate('wrong object',function() button.config.ref_table=b end,function() button.config.ref_table=item end)
    invalidate('wrong callback',function() button.config.button='sell_card' end,function() button.config.button='use_card' end)
    invalidate('limit',function() item.ability.consumeable.mod_num=1 end,function() item.ability.consumeable.mod_num=3 end)
    invalidate('same control regenerated',function() item:highlight(false); item:highlight(true) end,function() end)
    invalidate('returned target',function() G.hand:remove_card(a); G.hand:emplace(a,'front') end,function() end)
    invalidate('returned item',function() G.consumeables:remove_card(item); G.consumeables:emplace(item) end,function() end)
    note('same slot replacement')
    local other=add_joker(key,nil,true)
    G.consumeables:remove_card(item)
    assert(G.consumeables.cards[1]==other and item~=other)
    gate.hold=nil; step.wake(old); stopped(req,old)
    assert(not guide.plan() and other.area==G.consumeables and not other.highlighted)
    G.consumeables:emplace(item)
    wait('replacement',function() return speed.ready() end)
    req=refresh(); assert(suggest(req,1,slots,2))
    local cards=G.consumeables.cards
    cards[1],cards[2]=cards[2],cards[1]
    G.consumeables:set_ranks(); G.consumeables:align_cards()
    assert(guide.plan().item==item and not suggest(req,2,slots,1))
    snapshot('twins')
    old=authorize(0)
    cards[1],cards[2]=cards[2],cards[1]
    G.consumeables:set_ranks(); G.consumeables:align_cards()
    gate.hold=nil; step.wake(old); stopped(req,old)
    click(gate.original[5]); assert(gate.accepted==0 and usage()==0)
    snapshot('player'); shot('player')
end
local function acorn()
    local start=Game.start_run
    function Game:start_run(args)
        start(self,args)
        local r=G.GAME.round_resets
        r.ante,r.blind_ante,r.blind_choices.Boss=8,8,'bl_final_acorn'
        r.blind_tags.Small,r.blind_tags.Big='tag_investment','tag_double'
    end
    G.FUNCS.start_run(nil,{stake=1,seed=os.getenv('PROBE_SEED')})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    assert(speed.request(rate)); frames(15)
    local joker=add_joker('j_joker',nil,true)
    local item=add_joker(key,nil,true)
    for _,name in ipairs({'Small','Big'}) do
        frames(20)
        input('click',G.blind_select_opts[name:lower()]:get_UIE_by_ID('tag_'..name).children[2])
        wait('skip',function() return G.GAME.blind_on_deck~=name and G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    end
    frames(30); input('click',G.blind_select_opts.boss:get_UIE_by_ID('select_blind_button'))
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    frames(12)
    assert(not item.highlighted and not joker.edition and joker.facing=='back' and joker.sprite_facing=='back')
    guide.setSource(provider); wait('first',function() return requests[1] end)
    local plain=requests[1].view
    assert(plain.areas.jokers.cards[1].unknown and not plain.areas.consumeables.cards[1].use)
    shot('plain')
    joker.edition={foil=true,key='e_foil'}
    local foil=refresh()
    note('hidden pair',same(plain,foil.view),joker.facing,joker.sprite_facing,item.highlighted)
    assert(same(plain,foil.view) and not suggest(foil) and not step.start())
    shot('foil')
    joker:flip()
    wait('revealed',function() return joker.sprite_facing=='front' and joker.VT.w==joker.T.w and speed.ready() end)
    local shown=refresh()
    assert(shown.view.areas.jokers.cards[1].edition=='e_foil' and not shown.view.areas.consumeables.cards[1].use)
    assert(not suggest(shown) and not item:can_use_consumeable())
    joker.edition=nil; frames(4)
    local allowed=refresh()
    assert(allowed.view.areas.consumeables.cards[1].use and suggest(allowed))
    instrument(item,guide.plan().executor)
    click(item); gate.button=assert(guide.target()); shot('revealed')
    local old=authorize(0)
    joker.edition={foil=true,key='e_foil'}
    frames(4)
    assert(not item:can_use_consumeable() and not gate.button.config.button and not guide.target())
    gate.hold=nil; stopped(allowed,old)
    assert(gate.sends==0 and gate.accepted==0 and item.area==G.consumeables)
    snapshot('native refused'); shot('refused')
    joker.edition=nil; frames(4)
    local fresh=refresh()
    assert(suggest(fresh) and guide.target()==gate.button)
    local job=authorize(0)
    gate.release(old); gate.hold=nil
    wait('accepted',function() return gate.accepted==1 end)
    gate.release(job)
    wait('settled',function() return speed.ready() and requests[#requests]~=fresh end)
    assert(gate.sends==1 and usage()==1 and item.area~=G.consumeables and not step.pending)
    if effect=='E' then assert(joker.edition.negative and G.hand.config.card_limit==7)
    elseif effect=='X' then assert(joker.edition.polychrome) end
    snapshot('after reveal',joker.edition and joker.edition.key,G.hand.config.card_limit)
    click(G.hand.cards[1]); shot('player')
end
local function shop()
    local start=Game.start_run
    function Game:start_run(args)
        start(self,args)
        G.GAME.dollars=40
        level_up_hand(nil,'High Card',true,99)
        add_joker('c_hermit',nil,true)
    end
    G.FUNCS.start_run(nil,{stake=1,seed=os.getenv('PROBE_SEED')})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    assert(speed.request(4)); frames(12)
    input('click',G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'))
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    click(G.hand.cards[1]); input('click',G.buttons:get_UIE_by_ID('play_button'))
    wait('cash',function() return G.STATE==G.STATES.ROUND_EVAL and speed.ready() end)
    for _,box in ipairs(G.I.UIBOX) do
        local button=box:get_UIE_by_ID('cash_out_button')
        if button and button.config.button then input('click',button); break end
    end
    wait('shop',function() return G.STATE==G.STATES.SHOP and speed.ready() end)
    assert(speed.request(rate)); frames(10)
    local item,initial=G.consumeables.cards[1],G.GAME.dollars
    guide.setSource(provider); wait('first',function() return requests[1] end)
    local req=requests[1]
    assert(initial>=20 and req.view.phase=='shop' and not req.view.areas.hand and suggest(req))
    instrument(item,guide.plan().executor)
    snapshot('initial'); shot('initial')
    local old=authorize(1); gate.button=assert(guide.target()); shot('ready')
    gate.window=old; input('key','F10'); stopped(req,old)
    assert(item.highlighted and gate.button==guide.target() and G.GAME.dollars==initial)
    local job=authorize(0)
    gate.release(old); gate.hold=nil
    wait('accepted',function() return gate.accepted==1 end)
    gate.release(job); assert(not suggest(req,3))
    wait('shop settled',function() return speed.ready() and G.STATE==G.STATES.SHOP end)
    frames(12)
    assert(gate.sends==2 and usage()==1 and G.GAME.dollars==initial+20 and #G.consumeables.cards==0)
    if suite=='U' then
        input('key','F9'); input('key','F10'); input('key','F9'); frames(12)
        assert(#requests==1 and step.pending and guide.status=='结果待确认' and not guide.target())
        assert(gate.starts==2 and gate.sends==2 and gate.accepted==1)
        snapshot('no retry',guide.status); shot('unconfirmed')
    else
        assert(#requests==2 and not step.pending and requests[2].view.dollars==initial+20)
        local history=requests[2].view.submissions
        assert(#history==2 and history[1].kind=='play' and history[2].kind=='use' and history[2].key==key)
        snapshot('settled'); shot('settled')
    end
    input('click',G.shop:get_UIE_by_ID('next_round_button'))
    wait('next blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    assert(usage()==1 and gate.accepted==1 and gate.sends==2)
    snapshot('player'); shot('player')
end
local function protection(item,req)
    local held=G.jokers.cards
    local protected=held[1]
    protected:set_eternal(true)
    local pair=refresh()
    assert(not req.view.areas.jokers.cards[1].eternal and pair.view.areas.jokers.cards[1].eternal)
    assert(suggest(pair)); instrument(item,guide.plan().executor); shot('protected')
    local old=authorize(0)
    protected:set_eternal(false); frames(5)
    stopped(pair,old); assert(not guide.plan() and gate.sends==0)
    protected:flip(); wait('concealed',function() return protected.sprite_facing=='back' and speed.ready() end)
    local hidden=refresh(); protected:set_eternal(true)
    assert(hidden.view.areas.jokers.cards[1].unknown and same(hidden.view,refresh().view))
    note('hidden protection equal'); protected:flip()
    wait('revealed',function() return protected.sprite_facing=='front' and speed.ready() end)
    local original={unpack(held)}
    local fresh=refresh(); assert(suggest(fresh))
    local job=authorize(1); gate.button=assert(guide.target())
    gate.release(old); gate.hold=nil
    wait('accepted',function() return gate.accepted==1 end)
    gate.release(job)
    wait('settled',function() return speed.ready() and requests[#requests]~=fresh end)
    assert(usage()==1 and gate.sends==2 and gate.starts==2 and #G.consumeables.cards==0)
    local chosen
    for _,j in ipairs(held) do
        note('survivor',j.ID,j.config.center.key,j.ability.eternal,j.edition and j.edition.key)
        if effect=='X' and j.edition and j.edition.polychrome or effect=='A' and j~=original[1] and j~=original[2] and j~=original[3] then
            assert(not chosen); chosen=j.config.center
        end
    end
    assert(chosen and protected.area==G.jokers and not protected.REMOVED)
    for _,j in ipairs(original) do
        assert((j.area==G.jokers)==(j==protected or j.config.center==chosen))
    end
    shot('settled')
end
local function run()
    wait('menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end)
    G.FPS_CAP=fps
    local width=suite=='R' and 640 or 960
    love.window.updateMode(width,width*9/16,{fullscreen=false,vsync=0}); love.resize(width,width*9/16)
    note('size',love.graphics.getDimensions())
    if suite=='B' then return acorn() end
    if suite=='N' or suite=='U' then return shop() end
    local gold=effect=='X' or effect=='A'
    G.FUNCS.start_run(nil,{stake=gold and 8 or 1,seed=os.getenv('PROBE_SEED')})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    assert(speed.request(rate) and speed.current()==rate)
    local item=add_joker(key,nil,true)
    if gold then
        for _,id in ipairs({'j_joker','j_half','j_sly'}) do add_joker(id,nil,true):set_eternal(false) end
    end
    frames(12)
    input('click',G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'))
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    frames(10)
    assert(item.area==G.consumeables and guide.status=='未连接建议源')
    input('key','F9'); assert(not item.highlighted and usage()==0)
    guide.setSource(provider)
    wait('first',function() return requests[1] end)
    local req=requests[1]
    local info=assert(req.view.areas.consumeables.cards[1].use)
    if gold then return protection(item,req) end
    assert(info.min==(#slots>0 and 1 or 0) and info.max==({S=3,H=2,M=0})[effect])
    assert(info.area==(#slots>0 and 'hand' or 'none') and not not info.remove==(effect=='H'))
    assert(suggest(req))
    local initial,original,suits=G.GAME.dollars,{},{}
    for i,c in ipairs(G.hand.cards) do original[i],suits[c]=c,c.base.suit end
    gate.original=original
    local a,b,w=original[1],original[2],original[5]
    local plan=assert(guide.plan())
    instrument(item,plan.executor)
    snapshot('initial',item.ID,a.ID,b.ID)
    assert(not guide.target() and not item.highlighted and #G.hand.highlighted==0)
    shot('initial')
    if suite=='G' then guards(item,req); return end
    if #slots>0 then
        assert(suits[a]~='Hearts' and suits[b]~='Hearts')
        click(w); assert(plan.cancel==w and not guide.target()); shot('wrong')
        assert(not suggest(req,2,{3}))
    end
    if suite=='M' then
        click(item)
        if #slots>0 then
            assert(not guide.target())
            click(w); click(a); assert(not guide.target()); shot('partial'); click(b)
        end
        wait('usable',function() return guide.target() end)
        gate.button=guide.target()
        assert(gate.starts==0 and gate.sends==0 and usage()==0)
        shot('ready'); input('key','F1'); shot('full'); input('key','F2'); input('key','F2'); shot('hidden')
        input('click',gate.button)
    elseif suite=='R' then
        req=races(item,req)
    else
        assert(suite=='A')
        input('key','F9'); assert(gate.starts==1)
        input('key','F9'); assert(gate.starts==1 and not suggest(req,3))
        wait('usable',function() return guide.target() end)
        gate.button=guide.target(); shot('ready')
    end
    wait('accepted',function() return gate.accepted==1 end)
    assert(not guide.target() and not suggest(req,99) and not step.start())
    local sent=gate.sends
    assert(sent==(suite=='M' and 0 or #slots>0 and (suite=='R' and 6 or 5) or 2))
    shot('pending')
    wait('settled',function() return speed.ready() and requests[#requests]~=req end)
    snapshot('settled',gate.accepted,sent)
    assert(not step.pending and usage()==1 and #G.consumeables.cards==0 and not guide.plan())
    local history=requests[#requests].view.submissions
    assert(#history==1 and history[1].kind=='use' and history[1].key==key and #history[1].cards==#slots)
    for i=1,#slots do assert(history[1].cards[i].suit==suits[original[i]]) end
    if suite=='R' then assert(not speed.override and not speed.pending) end
    assert(G.GAME.dollars==initial*(effect=='M' and 2 or 1))
    assert(#G.playing_cards==(effect=='H' and 50 or 52))
    for i,c in ipairs(original) do
        if effect=='H' and i<=2 then assert(c.area~=G.hand and c.REMOVED)
        else assert(c.area==G.hand and c.base.suit==(effect=='S' and i<=2 and 'Hearts' or suits[c])) end
    end
    assert(G.GAME.current_round.hands_left==4 and G.GAME.current_round.discards_left==4 and G.GAME.chips==0)
    frames(10); shot('settled')
    click(w); assert(gate.sends==sent and gate.accepted==1 and w.highlighted)
    snapshot('player'); shot('player')
end
local co,update=coroutine.create(run),love.update
function love.update(dt)
    local old=step.status
    update(dt)
    if old~=step.status then note('status',step.status,guide.status) end
    local ok,err=coroutine.resume(co)
    frame=frame+1
    if not ok or coroutine.status(co)=='dead' then
        save('result',ok and 'ok' or debug.traceback(co,tostring(err)))
        love.event.quit()
    end
end
