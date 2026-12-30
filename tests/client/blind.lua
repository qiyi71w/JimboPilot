-- Mounted by the disposable loader. All decisions after fixture startup use X input.
local mode = os.getenv('PROBE_MODE')
local dir = os.getenv('HOME')..'/evidence/'
local log = assert(io.open(dir..'timing','w'))
local now = love.timer.getTime
local pilot, speed = JimboPilot.guidance, JimboPilot.speed
local requests, clicks = {}, 0
local function note(...)
    log:write(now())
    for i=1,select('#',...) do log:write('\t',tostring(select(i,...))) end
    log:write('\n'); log:flush()
end
local function save(name, text)
    local f=assert(io.open(dir..name,'w')); f:write(text); f:close()
end
local function wait(label, predicate)
    local start = now()
    while not predicate() do
        assert(now()-start<(label=='menu' and 75 or 24),'timeout '..label..' state='..G.STATE..' status='..tostring(pilot.status))
        coroutine.yield()
    end
    note(label,G.STATE,G.SETTINGS.profile,pilot.status,speed.current(),#requests)
end
local function frames(n) for i=1,n do coroutine.yield() end end
-- Default 1280x720 controls; moved or scaled layouts supply their own points.
local toggle={1232,234}
local controls={expand=toggle,compact=toggle,analyze={1213,381}}
local function input(choice,x,y,hold,gesture,toX,toY)
    if x==nil then x,y=unpack(controls[choice]) end
    clicks = clicks+1
    note('window',clicks,choice,x,y)
    save('click'..clicks,JSON.encode({choice=choice,x=x,y=y,hold=hold,action=hold and 'key' or gesture or 'click',toX=toX,toY=toY,
        DISPLAY=os.getenv('DISPLAY'),XAUTHORITY=os.getenv('XAUTHORITY')}))
    wait('done '..choice,function()
        local f=io.open(dir..'done'..clicks)
        if f then f:close(); return true end
    end)
end
local function center(node)
    local g=love.graphics
    g.push(); g.origin(); node:translate_container(); prep_draw(node,1)
    local x,y=g.transformPoint(node.VT.w/2,node.VT.h/2)
    g.pop(); g.pop(); return x,y
end
local function source(view,reply)
    note('request',#requests+1,view.phase,view.blind)
    requests[#requests+1]={view=view,reply=reply}
    save('request'..#requests..'.json',JSON.encode(view))
end
local function reply(req,kind,blind,revision,version)
    local ok=req.reply({protocol=version or 1, revision=revision or 1, action={kind=kind,blind=blind}})
    note('reply',kind,blind,revision,ok,pilot.status)
    return ok
end
local function same(a,b)
    if type(a)~='table' then return a==b end
    if type(b)~='table' then return false end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local function find(node,button,id)
    if node.REMOVED or not node.states.visible then return end
    if node.config.button==button and (not id or node.config.id==id) then return node end
    for _,child in pairs(node.children) do
        local result=find(child,button,id)
        if result then return result end
    end
end
local function press(button,id)
    local target
    wait(button,function()
        if G.screenwipe or G.CONTROLLER.locked and not G.SETTINGS.paused or G.CONTROLLER.locks.frame then return end
        for _,box in ipairs(G.I.UIBOX) do
            if not box.REMOVED and box.states.visible then
                target=find(box.UIRoot,button,id)
                if target then return true end
            end
        end
    end)
    frames(15)
    input(button,center(target))
end
local function nextRequest(count,phase)
    wait(phase,function() return #requests>count and requests[#requests].view.phase==phase end)
    return requests[#requests]
end
local function profile(i)
    press('profile_select')
    press('change_tab','tab_but_'..i)
    press('load_profile')
    wait('profile '..i,function() return G.STATE==G.STATES.MENU and G.SETTINGS.profile==i and not G.screenwipe and G.MAIN_MENU_UI end)
end
local function shot(label)
    note('capture',label,pilot.status)
    love.graphics.captureScreenshot(label..'.png'); frames(3)
end
local function resumeHand(fresh,hand)
    local cards,count=G.hand.cards,#requests
    input('Escape',0,0,.14)
    press('go_to_menu')
    wait('returned',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end)
    assert(not reply(fresh,'skip','Small',2) and not hand.reply({protocol=1,revision=1}))
    profile(2); profile(1)
    assert(count==#requests)
    press('setup_run','main_menu_play')
    wait('continue selected',function() return G.SETTINGS.current_setup=='Continue' end)
    press('start_setup_run')
    wait('reentry',function() return G.STAGE==G.STAGES.RUN and not G.screenwipe and (G.OVERLAY_MENU or #requests>count) end)
    if G.OVERLAY_MENU then
        assert(#requests==count and not pilot.target())
        press('continue_unlock')
    end
    local resumed=nextRequest(count,'hand')
    shot('continued')
    assert(cards~=G.hand.cards and same(hand.view.areas.hand,resumed.view.areas.hand))
    assert(same(resumed.view.activeBlind,hand.view.activeBlind))
    return resumed
end
local function lifecycle(req,select)
    assert(reply(req,'select','Small'))
    input('Escape',0,0,.14)
    assert(G.OVERLAY_MENU and not pilot.target())
    input('Escape',0,0,.14)
    wait('menu return',function() return pilot.target()==select end)
    local count,game=#requests,G.GAME
    input('r',0,0,1.4)
    local fresh=nextRequest(count,'blind')
    assert(G.GAME~=game and same(req.view,fresh.view) and not reply(req,'skip','Small',2))
    assert(not pilot.target())
    input('select',center(G.blind_select_opts.small:get_UIE_by_ID('select_blind_button')))
    local hand=nextRequest(count+1,'hand')
    local resumed=resumeHand(fresh,hand)
    assert(same(resumed.view.activeBlind,{key='bl_small',disabled=false}))
    assert(resumed.view.historyScope=='observed' and same(resumed.view.history,{{phase='hand',round=1,ante=1,blind='Small'}}))
    assert(same(resumed.view.blindProgress,{Small='Current',Big='Upcoming',Boss='Upcoming'}))
    press('run_info','run_info_button')
    press('change_tab','tab_but_'..localize('b_blinds'))
    frames(12); shot('public-blinds')
    input('Escape',0,0,.14)
    wait('back to continued hand',function() return speed.ready() and pilot.status=='等待建议' end)
    assert(not hand.reply({protocol=1,revision=2}) and not reply(req,'select','Small',3))
    assert(pilot.status=='等待建议' and not pilot.target() and #G.hand.highlighted==0)
    input('card',center(G.hand.cards[2]))
    assert(#G.hand.highlighted==1)
    note('same faces, new objects, manual selection',#G.hand.highlighted)
end
local function analyze()
    local n=#requests
    input('analyze')
    return nextRequest(n,'blind')
end
local function blindPair(req)
    local g=G.GAME
    local deck,rng,shop=G.deck.cards,g.pseudorandom,G.shop_jokers
    local seed=rng.seed
    rng.seed='PRIVATE'; rng.diagnostic=0.298
    deck[1],deck[2]=deck[2],deck[1]
    G.shop_jokers={cards={{cost=909}}}
    local next=analyze()
    deck[1],deck[2]=deck[2],deck[1]
    G.shop_jokers=shop; rng.seed=seed; rng.diagnostic=nil
    assert(same(req.view,next.view) and not reply(req,'select','Small',2))
    note('hidden pair equal')
    return next
end
local function failures(req,select)
    req=blindPair(req)
    assert(not reply(req,'select','Small',0))
    frames(10)
    assert(pilot.status=='建议格式错误' and not pilot.target())
    shot('revision-zero')
    local fresh=analyze()
    assert(reply(fresh,'select','Small',1) and pilot.target()==select)
    assert(not reply(req,'skip','Small',2) and pilot.target()==select)
    shot('revision-one')
    req=analyze()
    assert(not req.reply({protocol=1,revision=1}) and pilot.status=='暂无建议')
    shot('empty'); req=analyze()
    assert(not reply(req,'select','Small',1,2) and pilot.status=='建议版本不兼容')
    shot('version')
    req=analyze()
    assert(not reply(req,'skip','Boss') and pilot.status=='建议不可用')
    shot('illegal')
    req=analyze()
    assert(reply(req,'skip','Small') and reply(req,'select','Small',3))
    assert(not reply(req,'skip','Small',2) and not reply(req,'skip','Small',3) and pilot.target()==select)
    local live,elapsed=assert(pilot.plan()),assert(pilot.elapsed)
    local function locked(label)
        assert(not pilot.plan() and not pilot.target() and pilot.status=='等待就绪')
        assert(pilot.waitingLabel()==live.label and pilot.elapsed==elapsed)
        note('display only',live.label,elapsed,#requests)
        shot(label)
    end
    G.CONTROLLER.locks.test=true
    frames(5); locked('locked')
    input('compact'); locked('locked-compact')
    G.CONTROLLER.locks.test=nil
    wait('unlocked',function() return pilot.target()==select end)
    assert(pilot.plan()==live and pilot.elapsed==elapsed and not pilot.waitingLabel())
    shot('revalidated-compact')
    input('expand'); shot('revalidated')
    local skip=G.blind_select_opts.small:get_UIE_by_ID('tag_Small').children[2]
    G.CONTROLLER.locks.test=true
    frames(5)
    skip.config.button='select_blind'
    assert(not pilot.plan() and not pilot.waitingLabel() and not pilot.target())
    shot('ambiguous-locked')
    G.CONTROLLER.locks.test=nil
    wait('ambiguous after unlock',function() return pilot.status=='目标不唯一' end)
    assert(not pilot.target() and pilot.status=='目标不唯一')
    assert(not pilot.waitingLabel() and not pilot.elapsed)
    shot('ambiguous'); skip.config.button='skip_blind'
    frames(4); assert(not pilot.target() and not reply(req,'select','Small',4))
    req=analyze()
    assert(reply(req,'select','Small') and pilot.target()==select)
    select.config.button=nil
    frames(2); assert(not pilot.target() and pilot.status=='选择按钮已失效')
    assert(not pilot.waitingLabel() and not pilot.elapsed)
    shot('missing'); select.config.button='select_blind'
    frames(4); assert(not pilot.target() and not reply(req,'select','Small',2))
    return analyze()
end
local closedPending, releases, panelDown = false, 0, false
local function closeDuringDraw()
    local discards=G.GAME.current_round.discards_left
    local count,initial=#requests,releases
    input('drag off panel',1216,270,nil,'drag',center(G.hand.cards[1]))
    assert(panelDown and releases==initial and #G.hand.highlighted==0 and not G.CONTROLLER.dragging.target)
    assert(#requests==count)
    for i=1,5 do input('card',center(G.hand.cards[i])) end
    assert(#G.hand.highlighted==5)
    -- The source is silent: each changed selection supersedes the pending
    -- observation. Freeze the request count at the last hand before closing.
    count=#requests
    for i=1,5 do assert(requests[count].view.areas.hand.cards[i].selected) end
    input('discard',center(G.buttons:get_UIE_by_ID('discard_button')))
    wait('drawing',function() return G.STATE==G.STATES.DRAW_TO_HAND end)
    local before=releases
    input('queue 4x',1150,445,nil,'quick')
    wait('4x registered',function() return speed.pending==4 end)
    assert(speed.current()==2 and not speed.ready())
    love.graphics.captureScreenshot('pending.png')
    input('disable',1213,413,nil,'quick')
    wait('closed',function() return not pilot.enabled end)
    assert(closedPending and releases==before and not speed.pending and not speed.override)
    wait('disabled and ready',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    assert(G.GAME.current_round.discards_left==discards-1 and not speed.pending and speed.current()==2)
    assert(#requests==count and #G.hand.highlighted==0)
    -- Newly dealt cards are still sliding to their sorted positions at unlock.
    frames(18)
    local card=G.hand.cards[1]
    input('card',center(card))
    frames(24)
    note('manual selection',#G.hand.highlighted,card.highlighted,speed.current(),speed.pending,pilot.enabled)
    assert(releases==before+1 and #G.hand.highlighted==1 and card.highlighted)
    assert(#requests==count)
    assert(not speed.override and not speed.pending and not pilot.enabled)
    shot('disabled-selection')
end
local function shop(req)
    local card=G.hand.cards[1]
    local count=#requests
    card:flip()
    local hidden=nextRequest(count,'hand')
    assert(same(hidden.view.areas.hand.cards[1],{unknown=true,selected=false}))
    wait('face concealed',function() return card.sprite_facing=='back' end)
    frames(6)
    local base=card.base
    card.base=G.hand.cards[2].base
    assert(card.base~=base)
    count=#requests
    input('analyze')
    assert(same(hidden.view,nextRequest(count,'hand').view))
    card.base=base
    count=#requests
    card:flip()
    local shown=nextRequest(count,'hand')
    assert(same(shown.view.areas.hand,req.view.areas.hand))
    note('hidden hand pair equal, face revealed')
    count=#requests
    G.hand:remove_card(card); G.hand:emplace(card,'front')
    local replaced=nextRequest(count,'hand')
    assert(not shown.reply({protocol=1,revision=1}) and replaced~=shown)
    frames(12); input('card',center(G.hand.cards[1]))
    count=#requests; input('analyze')
    local selected=nextRequest(count,'hand')
    assert(selected.view.areas.hand.cards[1].selected)
    count=#requests
    input('play',center(G.buttons:get_UIE_by_ID('play_button')))
    nextRequest(count,'cash'); count=#requests
    press('cash_out')
    local store=nextRequest(count,'shop')
    assert(store.view.areas.shop_jokers.cards[1].cost==G.shop_jokers.cards[1].cost)
    count=#requests
    press('reroll_shop')
    local refresh=nextRequest(count,'shop')
    assert(not store.reply({protocol=1,revision=1}) and refresh.view.dollars==store.view.dollars-store.view.rerollCost)
    assert(not same(refresh.view.areas.shop_jokers,store.view.areas.shop_jokers))
    count=#requests; press('toggle_shop')
    local next=nextRequest(count,'blind')
    assert(next.view.blind=='Big' and not refresh.reply({protocol=1,revision=1}))
    assert(reply(next,'select','Big') and pilot.target()==G.blind_select_opts.big:get_UIE_by_ID('select_blind_button'))
    shot('after-shop')
end
local function bossRules(req,n)
    local first=nextRequest(n,'hand')
    frames(12)
    local resumed=resumeHand(req,first)
    local blind=G.GAME.blind
    note('resumed live blind',blind.config.blind.key,#requests,JSON.encode(resumed.view.activeBlind))
    assert(blind.config.blind.key=='bl_psychic' and resumed.view.blind=='Boss')
    assert(same(resumed.view.activeBlind,{key='bl_psychic',disabled=false}))
    local function play(request,rev)
        return request.reply{protocol=1,revision=rev,action={kind='play',cards={1}}}
    end
    assert(play(resumed,1))
    local count=#requests
    input('card',center(G.hand.cards[1]))
    local button=G.buttons:get_UIE_by_ID('play_button')
    assert(pilot.target()==button)
    shot('one-card')
    input('play',center(button))
    local scored=nextRequest(count,'hand')
    assert(scored.view.score==0 and scored.view.hands==resumed.view.hands-1)
    assert(play(scored,1) and pilot.plan())
    count=#requests
    blind:set_blind(G.P_BLINDS.bl_eye,false,true)
    assert(not play(scored,2) and not pilot.plan())
    local changed=nextRequest(count,'hand')
    assert(same(changed.view.activeBlind,{key='bl_eye',disabled=false}))
    assert(changed.view.required==scored.view.required and changed.view.blind==scored.view.blind)
    assert(play(changed,1) and pilot.plan())
    count=#requests
    blind:disable()
    assert(not play(changed,2) and not pilot.plan())
    local disabled=nextRequest(count,'hand')
    assert(same(disabled.view.activeBlind,{key='bl_eye',disabled=true}))
    assert(play(disabled,1) and pilot.plan())
    shot('disabled-rule')
end
local function ending(req)
    for _,name in ipairs({'Small','Big'}) do
        local skip=G.blind_select_opts[name:lower()]:get_UIE_by_ID('tag_'..name).children[2]
        assert(reply(req,'skip',name) and pilot.target()==skip)
        local count=#requests
        frames(12); input('skip '..name,center(skip))
        local fresh=nextRequest(count,'blind')
        assert(not reply(req,'select',name,2) and fresh.view.blind~=name)
        req=fresh
    end
    assert(same(req.view.actions,{'select'}) and req.view.blind=='Boss')
    local boss=G.blind_select_opts.boss:get_UIE_by_ID('select_blind_button')
    assert(reply(req,'select','Boss') and pilot.target()==boss)
    frames(30); assert(pilot.target()==boss and G.GAME.skips==2 and G.GAME.round==0)
    local n=#requests
    input('boss',center(boss))
    if mode=='HB' then return bossRules(req,n) end
    for i=1,(mode=='V' and 1 or 4) do
        local hand=nextRequest(n,'hand')
        local rule={key=mode=='V' and 'bl_final_vessel' or 'bl_psychic',disabled=false}
        assert(same(hand.view.activeBlind,rule))
        n=#requests
        frames(8); input('card',center(G.hand.cards[1]))
        assert(#G.hand.highlighted==1)
        local selected=nextRequest(n,'hand')
        assert(selected.view.areas.hand.cards[1].selected and same(selected.view.activeBlind,rule))
        n=#requests
        input('play',center(G.buttons:get_UIE_by_ID('play_button')))
    end
    wait('result overlay',function() return G.OVERLAY_MENU and G.SETTINGS.paused and
        (mode=='V' and G.GAME.win_notified or mode=='L' and G.STATE==G.STATES.GAME_OVER) end)
    frames(30)
    assert(G.OVERLAY_MENU and not pilot.target() and not reply(req,'select','Boss',2) and #requests==n)
    shot('result'); note('won',G.GAME.won,'score',G.GAME.chips,'state',G.STATE)
end
local function run()
    assert(pilot,'manual guidance not available')
    wait('menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end)
    G.FPS_CAP=tonumber(os.getenv('PROBE_FPS'))
    note('fps cap',G.FPS_CAP)
    love.window.updateMode(1280,720,{fullscreen=false,vsync=0}); love.resize(1280,720)
    if mode~='N' then pilot.setSource(source) end
    if mode=='L' or mode=='V' or mode=='S' or mode=='HB' or mode=='I' then
        local start=Game.start_run
        function Game:start_run(args)
            start(self,args)
            local r=G.GAME.round_resets
            if mode=='I' then
                r.ante=8; r.blind_ante=8; r.blind_choices.Boss='bl_final_vessel'
                for _,k in ipairs({'j_half','j_hanging_chad','j_bloodstone','j_certificate','j_juggler','c_cryptid','c_sun'}) do
                    add_joker(k,nil,true)
                end
                return
            end
            if mode=='S' then
                G.GAME.dollars=30; level_up_hand(nil,'High Card',true,20)
                return
            end
            r.blind_choices.Boss='bl_psychic'; r.blind_tags.Small='tag_investment'; r.blind_tags.Big='tag_double'
            if mode=='V' then
                r.ante=8; r.blind_ante=8; r.blind_choices.Boss='bl_final_vessel'
                level_up_hand(nil,'High Card',true,999)
            end
        end
    end
    G.FUNCS.start_run(nil,{stake=1,seed=os.getenv('PROBE_SEED')})
    wait('first blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    local select=G.blind_select_opts.small:get_UIE_by_ID('select_blind_button')
    if mode=='N' or mode=='U' then
        frames(12)
        assert(pilot.enabled and not requests[1] and not pilot.target())
        assert(pilot.status==(mode=='N' and '未连接建议源' or '模组未验证'))
        input('select',center(select))
        wait('manual hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
        assert(not pilot.target() and not requests[1] and G.GAME.round_resets.hands==(mode=='N' and 4 or 5))
        return
    end
    if mode=='O' then
        frames(15)
        assert(not pilot.enabled and not requests[1] and not speed.request(4) and speed.current()==2)
        input('enable',1216,355)
    end
    local req=nextRequest(0,'blind')
    assert(req.view.blind=='Small' and pilot.enabled)
    if mode=='A' or mode=='I' or mode=='IR' or mode=='F' then
        return assert(loadfile(os.getenv('HOME')..'/probe/panel.lua'))(mode,requests,nextRequest,input,center,wait,frames,shot,note,select)
    end
    if mode=='P' then return lifecycle(req,select) end
    if mode=='L' or mode=='V' or mode=='HB' then return ending(req) end
    if mode=='G' or mode=='D' or mode=='C' or mode=='S' or mode:sub(1,1)=='H' then
        input('expand')
    end
    if mode=='G' then req=failures(req,select) end
    assert(reply(req,'select','Small'))
    if mode=='C' then
        input('4x speed',1150,445)
        assert(speed.override==4 and pilot.target()==select)
        input('disable',1213,413); frames(12)
        assert(not pilot.enabled and not pilot.target() and not reply(req,'skip','Small',2))
        assert(not speed.request(4) and not speed.request(1) and speed.current()==2 and not speed.pending)
        input('enable',1216,355)
        local fresh=nextRequest(1,'blind')
        assert(not reply(req,'skip','Small',3) and not pilot.target())
        assert(reply(fresh,'select','Small') and pilot.target()==select)
        input('disable',1213,413)
        assert(not pilot.enabled and not pilot.target())
        input('select',center(select))
        wait('disabled hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
        assert(#requests==2 and speed.current()==2)
        return
    end
    assert(pilot.target()==select)
    if mode=='G' then
        req=analyze()
        assert(not reply(req,'select','Small',0) and not pilot.target() and pilot.status=='建议格式错误')
    end
    frames(12)
    input('select',center(select))
    wait('hand',function() return requests[#requests].view.phase=='hand' end)
    assert(#G.hand.cards>0 and not pilot.target() and not reply(req,'skip','Small',2))
    if mode=='S' then shop(requests[#requests]) end
    if mode:sub(1,1)=='H' then
        return assert(loadfile(os.getenv('HOME')..'/probe/hand.lua'))(mode,requests,nextRequest,input,center,wait,frames,shot,same,note)
    end
    if mode=='D' then closeDuringDraw() end
end
if mode=='D' then
    local press,release=love.mousepressed,love.mousereleased
    local native=Controller.L_cursor_release
    function Controller:L_cursor_release(x,y,...)
        releases=releases+1
        note('native release',clicks,x,y,self.locked,self.dragging.target~=nil)
        return native(self,x,y,...)
    end
    function love.mousereleased(x,y,...)
        note('window up',clicks,x,y)
        return release(x,y,...)
    end
    function love.mousepressed(x,y,...)
        note('window down',clicks,x,y,love.mouse.isDown(1),G.CONTROLLER.hovering.target==G.hand.cards[1])
        if x==1216 and y==270 then panelDown=love.mouse.isDown(1) end
        if speed.pending then
            note('pressed while pending',x,y,G.STATE,speed.pending,speed.current(),speed.ready())
            closedPending=speed.pending==4 and not speed.ready() and not love.mouse.isDown(1)
        end
        return press(x,y,...)
    end
end
local task=coroutine.create(run)
local update=love.update
function love.update(dt)
    update(dt)
    if coroutine.status(task)=='dead' then return end
    if closedPending and (speed.current()~=2 or speed.pending) then
        save('result','old speed survived close'); love.event.quit(); return
    end
    local ok,err=coroutine.resume(task)
    if not ok or coroutine.status(task)=='dead' then
        save('result',ok and 'ok' or debug.traceback(task,tostring(err)))
        love.event.quit()
    end
end
