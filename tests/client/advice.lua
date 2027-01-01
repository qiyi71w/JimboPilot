-- Advice from the inference package in the real client. Loaded by the private test profile. Some cases use the
-- real package, the others one that says what this driver writes.
local mode,fps,limit=os.getenv('PROBE_MODE'),tonumber(os.getenv('PROBE_FPS')),tonumber(os.getenv('PROBE_LIMIT'))
local guide,step,speed,service,page=JimboPilot.guidance,JimboPilot.step,JimboPilot.speed,JimboPilot.service,JimboPilot.page
local now,dir=love.timer.getTime,os.getenv('HOME')..'/evidence/'
local log,pages=assert(io.open(dir..'timing','w')),assert(io.open(dir..'pages.jsonl','w'))
local frame,clicks,began=0,0,now()
local function note(...)
    log:write(frame,'\t',now())
    for i=1,select('#',...) do log:write('\t',tostring(select(i,...))) end
    log:write('\n'); log:flush()
end
local function save(name,text)
    local f=assert(io.open(dir..name,'w')); f:write(text); f:close()
end
local function wait(label,test,seconds)
    local t=now()
    while not test() do
        assert(now()-t<(seconds or 40),'timeout '..label..' '..tostring(guide.status)..' '..tostring(service.state))
        coroutine.yield()
    end
    note(label,G.STATE,guide.status,guide.reason,guide.hint,step.status)
end
local function frames(n) for _=1,n do coroutine.yield() end end
local longest,counted,lastFrame
local function shot(label)
    note('capture',label,guide.status,guide.reason,guide.hint)
    local kept=longest; longest=nil
    love.graphics.captureScreenshot(label..'.png'); frames(3)
    longest=kept
end
local center,send=assert(loadfile(os.getenv('HOME')..'/probe/window_input.lua'))(save,wait,frames)
-- A pack's button lies behind its card. Only its lower edge can be hit.
local function edge(node)
    local g=love.graphics
    g.push(); g.origin(); node:translate_container(); prep_draw(node,1)
    local _,y=g.transformPoint(node.VT.w/2,node.VT.h*.9)
    g.pop(); g.pop(); return y
end
-- Cards lie over one another from the right. Aim at the middle of what shows.
local function exposed(node,x)
    local nextCard=node.area and node.area.cards and node.area.cards[(node.rank or 0)+1]
    if not nextCard or node.area.cards[node.rank]~=node then return x end
    local g=love.graphics
    g.push(); g.origin(); node:translate_container(); prep_draw(node,1)
    local left=g.transformPoint(0,node.VT.h/2)
    g.pop(); g.pop()
    local gap=center(nextCard)-x
    return gap>0 and gap<2*(x-left) and left+gap/2 or x
end
local function input(action,target,to,low)
    local event={choice=action,action=action,x=0,y=0,step=true,hold=.06}
    if action=='key' then event.choice=target
    elseif type(target)=='table' then
        event.x,event.y=center(target)
        event.x=exposed(target,event.x)
    else event.x,event.y=target,to end
    if low then event.y=edge(target) end
    if action=='taps' then event.points={{event.x,event.y}} end
    if action=='drag' then
        local g=love.graphics
        event.toX,event.toY=center(to)
        event.toX=event.toX+event.x-center(target)
        event.toX=event.toX+(event.toX>event.x and 1 or -1)*g.getWidth()*(to.rank==#to.area.cards and .05 or .022)
    end
    clicks=clicks+1
    note('input',clicks,action,type(target)=='table' and (target.ID or target.config.button) or target,event.x,event.y)
    send(clicks,event)
end
local badge=assert(loadfile(os.getenv('HOME')..'/probe/badge.lua'))(note)
local function resize(w,h) love.window.updateMode(w,h,{fullscreen=false,vsync=0}); love.resize(w,h); frames(8) end

-- The wire, as the client uses it.
local sent,last,shown={},nil,nil
local count={page=0,ask=0}
-- What reading a table and handing it over takes of the frame.
local reading=0
local read=page.read
function page.read(...) reading=now(); return read(...) end
local tell=service.send
function service.send(line)
    local ok=tell(line)
    local took=now()-reading
    local m=JSON.decode(line)
    if m.op=='page' then shown=m.visible.state; pages:write('{"label":"',mode,m.n,'","visible":',service.member(line,'visible'),'}\n'); pages:flush() end
    if count[m.op] then count[m.op]=count[m.op]+1; sent[#sent+1]=m; m.at,m.frame=now(),frame end
    note('sent',m.op,m.game,m.n or m.page,m.id,#line,ok,m.op=='page' and took or nil)
    return ok
end
local decode=JSON.decode
function JSON.decode(text)
    local m=decode(text)
    if type(m)=='table' and m.event then
        if m.event=='immediate' then last=m end
        note('heard',m.event,m.n or m.id,m.code or m.reason,m.action and text:match('"action":(.*)'))
    end
    return m
end
local function newest() return sent[#sent] end

-- Everything that spends something. Counted for the player and for a single step alike.
local submitted,byStep=0,0
local stepping=false
for _,name in ipairs({'play_cards_from_highlighted','discard_cards_from_highlighted','select_blind','skip_blind','cash_out',
    'buy_from_shop','sell_card','reroll_shop','toggle_shop','use_card','skip_booster','reroll_boss'}) do
    local native=G.FUNCS[name]
    G.FUNCS[name]=function(e,hook,...)
        if not hook then
            submitted=submitted+1
            if stepping then byStep=byStep+1 end
            note('native',name,stepping and 'step' or 'player')
        end
        return native(e,hook,...)
    end
end
local held,holding
local wake=step.wake
function step.wake(job)
    if holding then held=job; return end
    stepping=true; wake(job); stepping=false
end
local cancel=step.cancel
function step.cancel()
    local before=step.status
    cancel()
    if step.status~=before then note('grant',before,step.status,frame) end
end
local pressed={}
local key=love.keypressed
function love.keypressed(k,...)
    local before,was=guide.status,step.status
    key(k,...)
    pressed[k]={frame=frame,before=before,status=guide.status,was=was,step=step.status}
    note('key',k,before,guide.status,was,step.status)
end

local function facts()
    local g=G.GAME; local r=g.current_round
    return table.concat({G.STATE,g.round,g.dollars,g.skips or 0,r.hands_left,r.discards_left,g.round_scores.cards_played.amt,
        g.round_scores.cards_purchased.amt,g.round_scores.times_rerolled.amt,#G.jokers.cards,#G.consumeables.cards,g.pack_choices or 0},' ')
end
local function connected() return service.state=='ready' end
local function menu() wait('menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end,90); frames(5) end
local fixture
local start=Game.start_run
function Game:start_run(args)
    start(self,args)
    if fixture then fixture(G.GAME,G.GAME.round_resets); fixture=nil end
end
-- The assistant takes no part in a challenge, so it does not say when the table is ready either.
local function calm()
    return speed.ready() or G.GAME.challenge and G.STATE_COMPLETE and not G.CONTROLLER.locked and (G.GAME.STOP_USE or 0)==0
end
local function run(stake,change,challenge)
    fixture=change
    G.FUNCS.start_run(nil,{stake=stake,seed=os.getenv('PROBE_SEED'),challenge=challenge})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and G.blind_select and calm() end); frames(5)
end
local function answered() return guide.manual or guide.reason or guide.plan() and guide.plan().ready end
local function advised() wait('advice',answered,60); return guide.plan() end
local function over() return G.STATE==G.STATES.GAME_OVER or G.GAME.win_notified end
local function onward(n)
    wait('next page',function() return count.page>n or over() end,60)
end

-- The window as the player's hands. A raised card carries its button along. A long game is played with `quick` taps.
local quick
local function still(node)
    local x,y,same=0,0,0
    for _=1,60 do
        local a,b=center(node)
        same=math.abs(a-x)+math.abs(b-y)<1 and same+1 or 0
        if same>3 then return end
        x,y=a,b; coroutine.yield()
    end
end
local function press(node,test,low)
    for _=1,2 do
        still(node)
        if test() then return end
        input(quick and 'taps' or 'click',node,nil,low)
        local t=now()
        while now()-t<3 do if test() then return end; coroutine.yield() end
    end
    local hit=G.CONTROLLER.hovering.target
    shot('missed')
    error('the click changed nothing: '..tostring(node.config and node.config.button or node.ID)..', but hit '..tostring(hit and hit.ID))
end
local function toggle(card)
    local was=not not card.highlighted
    press(card,function() return was~=not not card.highlighted end)
end
local function button(box,name,id)
    if not box then return end
    local function scan(node)
        if node.config.button==name and (not id or node.config.id==id) then return node end
        for _,child in pairs(node.children) do local found=scan(child); if found then return found end end
    end
    return scan(box.UIRoot)
end
local function anywhere(name)
    for _,box in ipairs(G.I.UIBOX) do
        local node=not box.REMOVED and box.states.visible and button(box,name)
        if node then return node end
    end
end
local function drag(card,to)
    local area=card.area
    for _=1,3 do
        still(card); input('drag',card,area.cards[to]); wait('dropped',function() return not G.CONTROLLER.dragging.target end); frames(6)
        if area.cards[to]==card then return end
    end
    error('the card did not reach its place')
end
local function byHand()
    for _=1,20 do
        local plan=guide.plan()
        if not plan then return end
        if plan.ready then
            local card=plan.cancel or plan.pick
            if plan.kind=='reorder' then drag(plan.card,plan.to)
            elseif card then toggle(card)
            else return press(plan.node,function() return guide.plan()~=plan end,plan.pack and plan.item and plan.kind=='pick') end
        end
        frames(2)
    end
    error('the guide did not end')
end
local function byKey()
    local before=byStep
    input('key','F9')
    wait('step',function() return byStep>before or guide.status=='已到位' or step.status=='已停止' end)
    assert(step.status~='已停止','the step ended early')
end
local zones={jokers='jokers',consumables='consumeables',hand='hand',shop_jokers='shop_jokers',shop_vouchers='shop_vouchers',pack_cards='pack_cards'}
local function at(ref,row)
    local zone,i=ref:match('^(.-):(%d+)$')
    return G[zones[zone]].cards[tonumber(i)],zone
end
-- What the advice says in words, done with the same window.
local function byWords()
    local s=last.action.steps[1]
    local card=s.ref and at(s.ref)
    if s.op=='move' then
        local _,to=at(s.anchor)
        for i,c in ipairs(card.area.cards) do if c==at(s.anchor) then to=i end end
        return drag(card,to)
    end
    if s.op=='reroll_boss' then local n=count.page; return press(anywhere('reroll_boss'),function() return G.CONTROLLER.locks.boss_reroll or count.page>n end) end
    if not card.highlighted then toggle(card) end
    frames(4)
    local boxes={redeem={'buy_button','use_card'},buy_use={'buy_and_use_button','buy_from_shop'},sell_joker={'use_button','sell_card'},
        sell_consumable={'use_button','sell_card'}}
    local where=assert(boxes[s.op],s.op)
    local before=submitted
    press(assert(button(card.children[where[1]],where[2])),function() return submitted>before end)
end

-- A tab of the full panel, which stands where it does before the player moves it.
local function tab(x)
    local w,h=love.graphics.getDimensions()
    local u=math.min(w/1280,h/720)
    input('click',w-222*u+x*u,math.min(h-338*u,h/2-148*u)+302*u)
end
local function detailed(label)
    input('key','F1'); tab(83); frames(3); shot(label); input('key','F1')
end

-- The scripted package says only what stands here.
local folder='JimboPilot/packages/'..love.filesystem.getDirectoryItems('JimboPilot/packages')[1]..'/'
local function line(text) assert(love.filesystem.append(folder..'say',text..'\n')) end
local function say(event,m)
    m.v,m.event=1,event
    line(page.encode(m))
end
local function about(ask,m) m.game,m.point,m.id=ask.game,ask.point,ask.id; return m end
local function pageSent(n) wait('page sent',function() return count.page>n and newest().op=='page' end); return newest() end
local function accept(p) say('page',{game=p.game,n=p.n,counts={kept=true}}) end
local function askSent(p)
    wait('asked',function() return newest().op=='ask' and newest().page==p.n end)
    return newest()
end
local function advice(ask,steps,sale)
    local action={steps=steps,reread=true,sale_prefix=sale or false}
    say('immediate',about(ask,{action=action}))
    say('end',about(ask,{action=action,reason='off',stage=0,triggered=false}))
end
-- The newest page, registered and asked about.
local function asked(n)
    local p=newest()
    if not p or p.op~='page' or p.n<=(n or 0) then p=pageSent(count.page) end
    accept(p)
    return askSent(p)
end
local function ref(ask,zone,i) return assert(ask.targets[zone][i]) end
local function refs(ask,...)
    local list={}
    for i,slot in ipairs({...}) do list[i]=ref(ask,'hand',slot) end
    return list
end
-- F4 is the player's own way to ask again.
local function again()
    local n=count.page
    input('key','F4')
    return pageSent(n)
end
local function untouched(before,spent,label)
    assert(facts()==before and submitted==spent,'something was submitted: '..label)
end
local function driven(change)
    run(8,change)
    wait('connected',connected,60)
    if not newest() then wait('first page',newest) end
end

local cases={}

-- Every way to say no, and answers that make no sense. The table stays as it is and is not asked about again.
local function refuse(label,reason,answer)
    local p=again()
    local before,spent=facts(),submitted
    local ask=answer(p)
    wait('refused '..label,function() return guide.status~='等待建议' and guide.status~='等待就绪' end)
    note('refusal',label,guide.status,guide.reason,guide.hint)
    if reason then assert(guide.status=='当前局面没有建议' and guide.reason==reason,'wrong text for '..label)
    else assert(guide.status=='建议不可用') end
    local pagesSent,asksSent=count.page,count.ask
    -- What comes after the refusal is late, even good advice.
    if ask then advice(ask,{{op=G.STATE==G.STATES.BLIND_SELECT and 'select' or 'play',cards=ask.targets.hand[1] and refs(ask,1)}}) end
    input('key','F9'); frames(8)
    assert(not guide.plan() and not guide.target() and step.status==nil)
    if G.STATE==G.STATES.SELECTING_HAND then toggle(G.hand.cards[3]); frames(8); toggle(G.hand.cards[3]) end
    frames(10)
    assert(count.page==pagesSent and count.ask==asksSent,'asked again about the same table')
    untouched(before,spent,label)
end
function cases.Refuse()
    driven()
    local function unread(code) return code and '推理包未能分析（'..code..'）' or '推理包未能分析' end
    local unknown,nothing='推理包不支持这个局面','推理包没有找到可选动作'
    local function registering(code) return function(p) say('page-error',{game=p.game,n=p.n,code=code}) end end
    local function asking(event,m)
        return function(p)
            accept(p); local a=askSent(p); local copy={}
            for k,v in pairs(type(m)=='function' and m(a) or m) do copy[k]=v end
            say(event,about(a,copy)); return a
        end
    end
    local function acting(steps) return asking('immediate',function(a) return {action={steps=steps(a),reread=true,sale_prefix=false}} end) end
    for _,code in ipairs({'counts','order','turned','invalid'}) do refuse('page-error '..code,unread(code),registering(code)) end
    refuse('page-error page',unknown,registering('page'))
    refuse('page-error odd',unread(),registering('<b>a b</b>'))
    shot('refused')
    refuse('page rejected',unread('invalid'),function() say('reject',{code='invalid'}) end)
    refuse('error at the blind',unread('invalid'),asking('error',{code='invalid'}))
    press(G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'),function() return G.GAME.round==1 end)
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and newest().op=='page' and speed.ready() end)
    for _,code in ipairs({'not_ready','missing','stale_target','unsupported_action','no_action','invalid'}) do
        refuse('error '..code,unread(code),asking('error',{code=code}))
    end
    refuse('error unsupported',unknown,asking('error',{code='unsupported'}))
    refuse('error terminal',nothing,asking('error',{code='terminal'}))
    refuse('error without code',unread(),asking('error',{}))
    for _,code in ipairs({'stale','invalid'}) do refuse('reject '..code,unread(code),asking('reject',{code=code})) end
    for _,code in ipairs({'cancelled','superseded','shutdown','off'}) do refuse('end '..code,unread(code),asking('end',{reason=code})) end
    local odd='推理包的动作无法识别'
    refuse('no action',odd,asking('immediate',{}))
    refuse('no steps',odd,acting(function() return {} end))
    refuse('unknown command',odd,acting(function() return {{op='dance'}} end))
    refuse('unknown card',odd,acting(function() return {{op='play',cards={'hand:99'}}} end))
    refuse('card of another place',odd,acting(function(a) return {{op='buy',zone='shop_jokers',ref=ref(a,'hand',1)}} end))
    refuse('move to the wrong side',odd,acting(function(a) return {{op='move',zone='hand',ref=ref(a,'hand',1),anchor=ref(a,'hand',3),side='before'}} end))
    refuse('nothing chosen',nil,acting(function() return {{op='play',cards={}}} end))
    refuse('out of place',nil,acting(function() return {{op='cash_out'}} end))
    -- Another order of the hand is another table.
    local n=count.page
    press(anywhere('sort_hand_suit'),function() return count.page>n end)
    advice(asked(n),{{op='discard',cards={'hand:1'}}})
    assert(advised().kind=='discard')
    shot('recovered')
    local left=G.GAME.current_round.discards_left
    byKey(); onward(count.page)
    assert(G.GAME.current_round.discards_left==left-1 and byStep==1)
end

-- Out of order, twice, for somebody else and too late.
function cases.Order()
    driven()
    local p=newest()
    local before,spent=facts(),submitted
    local function quiet(label)
        frames(10); assert(guide.status=='等待建议' and not guide.plan(),label..': '..guide.status); untouched(before,spent,label)
    end
    local select={{op='select'}}
    local early={game=p.game,point=tostring(p.n),id=1}
    advice(early,select); quiet('advice before the page is registered')
    say('error',about(early,{code='terminal'})); quiet('error before the page is registered')
    for _,wrong in ipairs({{game='other',n=p.n},{game=p.game,n=p.n+1},{game=p.game,n=p.n-1},{game=p.game}}) do
        wrong.counts={kept=true}; say('page',wrong); say('page-error',{game=wrong.game,n=wrong.n,code='order'})
    end
    quiet('somebody else\'s page'); assert(count.ask==0)
    accept(p); accept(p)
    local a=askSent(p); accept(p)
    for _,wrong in ipairs({{game='other',point=a.point,id=a.id},{game=a.game,point='x',id=a.id},{game=a.game,point=a.point,id=a.id+1},{game=a.game,point=a.point}}) do
        advice(wrong,select); say('error',about(wrong,{code='terminal'})); say('reject',about(wrong,{code='stale'}))
    end
    quiet('somebody else\'s advice'); assert(count.ask==1)
    -- The first answer stands.
    advice(a,select); advice(a,{{op='skip'}}); say('immediate',about(a,{action={steps={{op='skip'}},reread=true,sale_prefix=false}}))
    assert(advised().kind=='select'); frames(10); assert(guide.plan().kind=='select'); untouched(before,spent,'twice')

    -- Withdrawn between the grant and the click.
    p=again(); accept(p); a=askSent(p)
    say('immediate',about(a,{action={steps=select,reread=true,sale_prefix=false}}))
    advised(); holding=true; input('key','F9'); wait('held',function() return held end); assert(step.status=='单步执行')
    say('error',about(a,{code='invalid'}))
    wait('withdrawn',function() return guide.reason end); assert(step.status=='已停止' and not guide.plan())
    holding=false; held.due=0; step.wake(held); held=nil; frames(20); untouched(before,spent,'withdrawn')

    -- The player acts first; the answer to the old table arrives in the middle of it.
    p=again(); accept(p); a=askSent(p)
    press(G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'),function() return G.GAME.round==1 end)
    advice(a,select); spent=submitted
    local n=count.page
    p=pageSent(n)
    assert(not guide.plan() and submitted==spent and G.GAME.round==1)
    before=facts(); advice(a,select); say('page',{game=p.game,n=a.page,counts={kept=true}}); quiet('advice for the last table')
    accept(p); a=askSent(p)
    -- Choosing a card is a new page while an answer is due.
    n=count.page; toggle(G.hand.cards[1]); local q=pageSent(n)
    advice(a,{{op='play',cards=refs(a,1,2)}}); quiet('advice for the last choice')
    accept(p); quiet('registration of the last choice'); assert(newest()==q)
    accept(q); a=askSent(q)
    advice(a,{{op='discard',cards=refs(a,1,2)}}); assert(advised().kind=='discard' and G.GAME.current_round.discards_left==3)
    -- The player plays something else; the old advice must neither return nor act.
    toggle(G.hand.cards[4]); n=count.page
    press(G.buttons:get_UIE_by_ID('play_button'),function() return G.STATE~=G.STATES.SELECTING_HAND end)
    advice(a,{{op='discard',cards=refs(a,1,2)}}); spent=submitted
    q=pageSent(n); before=facts(); advice(a,{{op='discard',cards=refs(a,1,2)}}); quiet('advice after the player\'s own play')
    assert(byStep==0 and submitted==spent and G.GAME.current_round.discards_left==3)
    note('requests',count.page,count.ask)
end

-- The stream ends at each stage. A grant ends with it, before the package is replaced.
local broken
local function noteFault(reason)
    broken={reason=reason,step=step.status,plan=guide.plan(),frame=frame}; note('fault',reason,step.status)
end
local function breaks(label,real)
    local n=count.page
    broken=nil
    if real then assert(service.send('{"v":1,"op":"quit"}')) else line('exit') end
    wait('broken '..label,function() return broken end)
    assert(broken.reason=='推理包意外退出' and broken.step~='单步执行' and not broken.plan)
    return n
end
function cases.Break()
    service.onFault(noteFault)
    driven()
    local a=asked()
    advice(a,{{op='select'}}); advised()
    local before,spent=facts(),submitted
    holding=true; input('key','F9'); wait('held',function() return held end); assert(step.status=='单步执行' and newest()==a)
    local n=breaks('with a grant')
    assert(broken.step=='已停止' and not guide.plan())
    shot('restarting')
    holding=false; held.due=0; step.wake(held); held=nil
    frames(20); untouched(before,spent,'broken grant'); assert(byStep==0)
    wait('restarted',connected,60)
    local p=pageSent(n); frames(20); untouched(before,spent,'after the restart'); assert(not guide.plan() and not step.status)
    n=breaks('while registering')
    wait('restarted',connected,60); p=pageSent(n); accept(p); askSent(p)
    breaks('while asked')
    frames(5); assert(service.stopped and guide.status=='推理包意外退出' and guide.hint=='按 F4 重试')
    shot('stopped'); input('key','F9'); frames(30); untouched(before,spent,'stopped')
    n=count.page; input('key','F4'); wait('retried',connected,60)
    advice(asked(n),{{op='select'}}); advised()
    -- Accepted by the game and not yet confirmed: the end of the stream takes nothing back and repeats nothing.
    input('key','F9'); wait('dispatched',function() return byStep==1 end); breaks('after the click')
    wait('settled',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() and not step.pending end)
    assert(G.GAME.round==1 and submitted==spent+1)
    wait('restarted',connected,60); advice(asked(count.page-1),{{op='play',cards={'hand:1'}}}); advised()
    frames(30); assert(submitted==spent+1)
end

-- The same with the real package, which leaves when it is told to: taken over or cut off before the click nothing is
-- submitted, cut off after it the hand counts once.
function cases.Cut()
    service.onFault(noteFault)
    run(8); wait('connected',connected,95); advised()
    local n=count.page
    press(G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'),function() return G.GAME.round==1 end); onward(n)
    local round=G.GAME.current_round
    local before,spent
    local function grant()
        assert(advised()); before,spent=facts(),submitted
        holding=true; input('key','F9'); wait('held',function() return held end); assert(step.status=='单步执行')
    end
    local function late(label)
        assert(step.status=='已停止')
        holding=false; held.due=0; step.wake(held); held=nil; frames(20); untouched(before,spent,label); assert(byStep==0)
    end
    grant(); toggle(G.hand.cards[1]); late('taken over by a card'); toggle(G.hand.cards[1])
    grant(); input('key','F10'); late('stopped')
    grant(); n=breaks('with a grant',true); assert(broken.step=='已停止' and not guide.plan()); late('broken grant')
    wait('restarted',connected,60); onward(n); advised(); untouched(before,spent,'after the restart'); assert(not step.status)
    local turns=round.hands_left+round.discards_left
    input('key','F9'); wait('dispatched',function() return byStep==1 end); n=breaks('after the click',true)
    wait('restarted',connected,60); onward(n); advised(); frames(60)
    assert(submitted==spent+1 and byStep==1 and not step.pending and round.hands_left+round.discards_left==turns-1)
    shot('recovered')
end

local function hang(asking)
    driven()
    local p=newest()
    if asking then accept(p); p=askSent(p) end
    local before,spent=facts(),submitted
    longest,counted=0,0
    frames(20); shot('waiting')
    input('key','F10')
    assert(pressed.f10.before=='等待建议' and pressed.f10.status=='已停止','F10 waited for the package')
    input('key','F9'); frames(10)
    assert(not guide.plan() and count.page==1)
    if not asking then
        -- Playing on does not give a package that hangs any more time.
        wait('some time',function() return now()-p.at>8 end)
        press(G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'),function() return G.GAME.round==1 end)
        pageSent(1); before,spent=facts(),submitted
    end
    local stopped,shownThen=now(),counted
    wait('expired',function() return service.reason end,25)
    local waited=now()-p.at
    note('waited',waited,'frames',counted,'longest',longest,'per second',(counted-shownThen)/(now()-stopped))
    assert(service.reason==(asking and '推理包给出建议超时' or '推理包读取局面超时') and waited>=20 and waited<20.5)
    assert(longest<.5 and counted>200)
    longest=nil
    frames(2); assert(guide.status==service.reason and guide.hint=='正在重新启动'); shot('expired')
    untouched(before,spent,'hanging')
    wait('restarted',connected,60)
    advice(asked(count.page-(newest().op=='page' and 1 or 0)),{asking and {op='select'} or {op='discard',cards={'hand:1'}}})
    advised(); untouched(before,spent,'restarted')
    byKey(); assert(byStep==1 and submitted==spent+1)
end
function cases.HangPage() hang(false) end
function cases.HangAsk() hang(true) end

-- One package advises on every stake. What it was not trained on is called experimental, once, wherever advice is shown.
function cases.Stakes()
    for stake=1,8 do
        run(stake); wait('connected',connected,95)
        advised(); assert(not guide.reason and service.experimental==(stake<8))
        local n=count.page
        press(G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'),function() return G.GAME.round==1 end)
        onward(n); advised()
        local plan=guide.plan()
        note('stake',stake,plan and plan.label or guide.manual and guide.manual.label,guide.elapsed)
        assert((plan or guide.manual) and newest().op=='ask' and sent[#sent-1].visible.stake==stake)
        local name='stake'..stake
        local function look(suffix,view) badge.look(name..suffix,view,stake<8 and 1 or 0); shot(name..suffix) end
        look('','compact')
        input('key','F1'); look('-full','full'); input('key','F1')
        input('key','F2'); look('-hidden','hidden')
        resize(1024,768); look('-narrow-hidden','hidden'); input('key','F2'); look('-narrow','compact')
        resize(640,360); look('-small','compact'); resize(960,540)
        n=count.page
        if plan then byKey() else byWords() end
        onward(n); advised(); assert(not guide.reason)
        G.FUNCS.go_to_menu(); menu()
    end
    assert(byStep>0); badge.check()
end

-- Tables that are never asked about. The player plays on alone.
local function alone()
    press(G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'),function() return G.GAME.round==1 end)
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and G.hand.cards[1] and calm() end); frames(20)
    local hands=G.GAME.current_round.hands_left
    toggle(G.hand.cards[1])
    press(G.buttons:get_UIE_by_ID('play_button'),function() return G.GAME.current_round.hands_left<hands end)
    wait('played',calm); frames(20)
    input('key','F9'); frames(10)
    assert(byStep==0 and not guide.plan())
end
function cases.Challenge()
    run(1,nil,G.CHALLENGES[1]); alone()
    assert(G.GAME.challenge and #sent==0 and not service.state); shot('challenge')
end
function cases.Endless()
    run(8,function(g,r)
        r.ante,r.blind_ante,g.dollars=8,8,40
        r.blind_states={Small='Skipped',Big='Skipped',Boss='Select'}
        r.blind_choices.Boss='bl_final_leaf'
        level_up_hand(nil,'High Card',true,999)
        add_joker('j_joker',nil,true)
    end)
    assert(speed.request(4))
    wait('connected',connected,95)
    advised(); shot('boss'); byKey()
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND end); advised(); shot('leaf')
    note('leaf',guide.manual and guide.manual.label or guide.plan() and guide.plan().label)
    if guide.manual and last.action.steps[1].op=='sell_joker' then
        local n=count.page; byWords(); onward(n); advised()
    end
    toggle(G.hand.cards[1])
    press(G.buttons:get_UIE_by_ID('play_button'),function() return G.STATE~=G.STATES.SELECTING_HAND end)
    wait('won',function() return G.GAME.win_notified and G.OVERLAY_MENU and G.OVERLAY_MENU:get_UIE_by_ID('you_win_UI') end,60)
    local n=#sent
    frames(120); shot('won')
    press(button(G.OVERLAY_MENU,'exit_overlay_menu'),function() return not G.OVERLAY_MENU end)
    wait('settled',function() return anywhere('cash_out') and not G.CONTROLLER.locked end); frames(10)
    press(anywhere('cash_out'),function() return G.STATE==G.STATES.SHOP end)
    wait('shop',function() return anywhere('toggle_shop') and G.STATE_COMPLETE and not G.CONTROLLER.locked end); frames(60)
    shot('endless')
    press(anywhere('toggle_shop'),function() return G.STATE==G.STATES.BLIND_SELECT end)
    frames(60)
    assert(#sent==n and G.GAME.round_resets.ante==9 and connected() and not guide.plan(),'asked in endless mode')
end

local function shelf(...) G.SETTINGS.tutorial_progress=G.SETTINGS.tutorial_progress or {completed_parts={}}; G.SETTINGS.tutorial_progress.forced_shop={...} end
-- From the first blind to the shop by the player's own hands.
local function toShop(stock)
    press(G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'),function() return G.GAME.round==1 end)
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    toggle(G.hand.cards[1])
    press(G.buttons:get_UIE_by_ID('play_button'),function() return G.STATE~=G.STATES.SELECTING_HAND end)
    wait('cash',function() return G.STATE==G.STATES.ROUND_EVAL and speed.ready() end)
    if stock then stock() end
    press(anywhere('cash_out'),function() return G.STATE==G.STATES.SHOP end)
    wait('shop page',function() return shown=='SHOP' end,60)
end
local function rich(g) g.dollars=60; level_up_hand(nil,'High Card',true,199) end
local function spot() local n=button(G.booster_pack,'skip_booster'); if n then local x,y=center(n); return math.floor(x),math.floor(y) end end

-- The hand is empty and every card left needs one. The package takes this for the end of the run.
function cases.Empty()
    run(8,function(g)
        rich(g); G.hand:change_size(-3)
        for key in ('familiar grim incantation aura wraith sigil ouija ectoplasm ankh hex cryptid medium soul black_hole'):gmatch('%S+') do
            g.banned_keys['c_'..key]=true
        end
    end)
    wait('connected',connected,95); assert(speed.request(4))
    toShop(function() G.GAME.current_round.used_packs={'p_spectral_mega_1','p_buffoon_normal_1'} end)
    local n=count.page
    local pack=G.shop_booster.cards[1]
    toggle(pack); press(button(pack.children.buy_button,'use_card'),function() return pack.area~=G.shop_booster end); onward(n)
    assert(#G.hand.cards<=5 and G.GAME.pack_choices==2); advised(); shot('pack')
    local card
    for _,c in ipairs(G.pack_cards.cards) do if c.config.center.key=='c_immolate' then card=c end end
    n=count.page
    toggle(assert(card)); press(button(card.children.use_button,'use_card'),function() return card.area~=G.pack_cards end,true); onward(n)
    wait('refused',function() return guide.reason end)
    assert(#G.hand.cards==0 and guide.status=='当前局面没有建议' and guide.reason=='推理包没有找到可选动作')
    note('skip button',guide.hint,spot()); shot('empty-first')
    wait('may skip',function() return guide.hint=='可以跳过卡包' end,10)
    note('skip button',guide.hint,spot()); shot('empty'); detailed('empty-full')
    input('key','F2'); shot('empty-hidden'); input('key','F2')
    resize(640,360); shot('empty-small'); resize(1024,768); shot('empty-narrow'); resize(960,540)
    local spent,asksSent=submitted,count.page
    assert(not guide.plan() and not guide.target()); input('key','F9'); frames(60)
    assert(submitted==spent and count.page==asksSent and G.booster_pack,'a skip was made up')
    press(button(G.booster_pack,'skip_booster'),function() return submitted>spent end); onward(asksSent)
    assert(G.STATE==G.STATES.SHOP); advised(); assert(guide.plan() or guide.manual); shot('back')
end

-- The real package makes room for a better joker: one sale, then the new table.
function cases.Sale()
    run(8,function(g) rich(g); for _,k in ipairs({'j_joker','j_jolly','j_zany','j_crazy','j_droll'}) do add_joker(k,nil,true) end end)
    wait('connected',connected,95); assert(speed.request(4))
    shelf('j_blueprint','j_cavendish')
    toShop()
    for _=1,12 do
        local plan=advised()
        note('decision',plan and plan.label or guide.status,last.action.sale_prefix)
        local n,spent=count.page,submitted
        if last.action.sale_prefix then
            assert(plan.kind=='sell'); shot('sale-first')
            local gone,held,stock=plan.card,#G.jokers.cards,#G.shop_jokers.cards
            byKey(); onward(n); frames(30)
            assert(#G.jokers.cards==held-1 and gone.area~=G.jokers and #G.shop_jokers.cards==stock)
            assert(submitted==spent+1 and count.page==n+1,'more than the sale was done')
            advised(); note('then',guide.status); shot('sale-then')
            return
        end
        if plan then byKey() else byWords() end
        onward(n)
    end
    error('the package never sold to make room')
end

-- Right after a consumable the skip button works before it can be seen.
function cases.Pass()
    driven(rich); assert(speed.request(4))
    toShop(function()
        G.GAME.current_round.used_packs={'p_arcana_mega_1','p_buffoon_normal_1'}
        local kind=G.P_CENTERS.p_arcana_mega_1
        local spawn=kind.create_card
        function kind:create_card(card,i)
            if i==1 then return {set='Tarot',area=G.pack_cards,key='c_hermit',skip_materialize=true} end
            return spawn(self,card,i)
        end
    end)
    local n=count.page
    local a=asked(n-1); advice(a,{{op='open',zone='shop_booster',ref=ref(a,'shop_booster',1)}}); advised()
    shot('open'); detailed('open-details'); resize(640,360); shot('open-small'); resize(1024,768); shot('open-narrow'); resize(960,540)
    input('key','F3'); detailed('open-unmarked-details'); input('key','F3')
    byKey(); onward(n)
    n=count.page
    a=asked(n-1); advice(a,{{op='pick',zone='pack_cards',ref=ref(a,'pack_cards',1),cards={}}}); advised(); byKey()
    local early,first
    wait('next page',function() return count.page>n end)
    a=asked(n); advice(a,{{op='skip_pack'}})
    local x,y
    wait('guided',function()
        local plan=guide.plan()
        local bx,by=spot()
        if plan and not plan.ready and by then
            early=early or by
            assert(not plan.node and not guide.target(),'guided to a moving button')
            if not first then first=true; shot('sliding') end
        end
        if plan and plan.ready then x,y=bx,by; return true end
    end)
    shot('settled')
    note('skip button','first seen at',early,'guided at',x,y,'window',love.graphics.getHeight())
    frames(30); local _,later=spot()
    note('skip button','half a second later',later)
    assert(math.abs(y-later)<=2 and y<love.graphics.getHeight(),'the button still moved')
    if early then assert(early>y) end
    n=count.page; byHand(); onward(n); assert(G.STATE==G.STATES.SHOP)
end

-- What only the player can carry out yet, in words, at every size of the panel.
local function worded(label,steps,shots,sale)
    local a=asked(count.page-1)
    advice(a,steps(a),sale)
    wait('words',function() return guide.manual end)
    note('words',guide.status,guide.reason,guide.hint,table.concat(guide.manual.lines,' / '))
    local spent,n=submitted,count.page
    input('key','F9'); frames(8); assert(not guide.plan() and submitted==spent)
    shot(label)
    if shots then
        detailed(label..'-details')
        input('key','F2'); shot(label..'-hidden'); input('key','F2')
        resize(640,360); shot(label..'-small'); detailed(label..'-small-details')
        resize(1024,768); shot(label..'-narrow'); resize(960,540)
    end
    assert(count.page==n)
    return n
end
function cases.Words()
    local make=create_UIBox_blind_select
    function create_UIBox_blind_select(...)
        create_UIBox_blind_select=make
        G.GAME.used_vouchers.v_directors_cut=true; G.GAME.dollars=60
        return make(...)
    end
    driven(function(g) rich(g); for _,k in ipairs({'j_joker','j_jolly','j_zany'}) do add_joker(k,nil,true) end end)
    assert(speed.request(4))
    local n=worded('boss',function() return {{op='reroll_boss'}} end,true)
    last={action={steps={{op='reroll_boss'}}}}; byWords(); onward(n); assert(G.GAME.round_resets.boss_rerolled)
    local a=asked(n); advice(a,{{op='select'}}); advised(); n=count.page; byKey(); onward(n)
    -- Moves come first: the text holds until the first card is moved.
    n=worded('moves',function(q)
        return {{op='move',zone='jokers',ref=ref(q,'jokers',3),anchor=ref(q,'jokers',1),side='before'},
            {op='move',zone='hand',ref=ref(q,'hand',1),anchor=ref(q,'hand',5),side='after'},
            {op='move',zone='hand',ref=ref(q,'hand',8),anchor=ref(q,'hand',3),side='before'},
            {op='play',cards=refs(q,1,8,4)}}
    end,true)
    assert(guide.manual.label=='先移 3 张牌，再出牌' and guide.manual.lines[4]=='4. 出牌：第 2、4、6 张',guide.manual.lines[4])
    toggle(G.hand.cards[2]); frames(10); assert(guide.manual and count.page==n,'choosing cards ended the advice'); toggle(G.hand.cards[2])
    input('key','F1'); tab(133); frames(3); shot('fields')
    resize(1024,768); shot('fields-narrow'); resize(960,540); input('key','F1')
    drag(G.jokers.cards[3],1); onward(n); assert(not guide.manual)
    n=worded('leaf',function(q) return {{op='sell_joker',zone='jokers',ref=ref(q,'jokers',1)}} end)
    last={action={steps={{op='sell_joker',ref='jokers:1'}}}}; byWords(); onward(n); assert(#G.jokers.cards==2)
    shelf('j_blueprint','c_hermit')
    a=asked(n); advice(a,{{op='play',cards=refs(a,1)}}); advised(); byKey()
    wait('cash',function() return G.STATE==G.STATES.ROUND_EVAL and newest().op=='page' end)
    a=asked(count.page-1); advice(a,{{op='cash_out'}}); advised(); n=count.page; byKey(); onward(n)
    n=worded('voucher',function(q) return {{op='redeem',zone='shop_vouchers',ref=ref(q,'shop_vouchers',1)}} end,true)
    last={action={steps={{op='redeem',ref='shop_vouchers:1'}}}}; byWords(); onward(n); assert(#G.shop_vouchers.cards==0)
    local slot=G.shop_jokers.cards[1].config.center.key=='c_hermit' and 1 or 2
    n=worded('buy-use',function(q) return {{op='buy_use',zone='shop_jokers',ref=ref(q,'shop_jokers',slot),cards={}}} end)
    last={action={steps={{op='buy_use',ref='shop_jokers:'..slot}}}}; byWords(); onward(n); assert(#G.shop_jokers.cards==1)
    -- A sale that makes room for something: only the sale, then a new page.
    a=asked(n); advice(a,{{op='sell_joker',zone='jokers',ref=ref(a,'jokers',2)}},true)
    assert(advised().kind=='sell'); shot('sale'); detailed('sale-details')
    resize(640,360); shot('sale-small'); resize(1024,768); shot('sale-narrow'); resize(960,540)
    input('key','F3'); assert(not guide.visible); shot('sale-unmarked'); detailed('sale-unmarked-details')
    toggle(G.jokers.cards[2]); wait('confirm',function() return guide.target() end)
    shot('sale-confirm-unmarked'); detailed('sale-confirm-unmarked-details'); input('key','F3'); shot('sale-confirm')
    toggle(G.jokers.cards[1]); wait('wrong',function() return guide.plan() and guide.plan().cancel or guide.plan() and guide.plan().pick end)
    shot('sale-wrong')
    local keep,sold,stock,spent=G.jokers.cards[1],G.jokers.cards[2],G.shop_jokers.cards[1],submitted
    n=count.page; byKey(); onward(n); frames(30)
    assert(#G.jokers.cards==1 and G.jokers.cards[1]==keep and sold.area~=G.jokers and G.shop_jokers.cards[1]==stock)
    assert(submitted==spent+1 and count.page==n+1,'more than the sale was done')
end

-- Moves alone are an action of their own.
function cases.Move()
    driven(function(g) rich(g); for _,k in ipairs({'j_joker','j_jolly','j_zany'}) do add_joker(k,nil,true) end end)
    local a=asked(); advice(a,{{op='select'}}); advised(); local n=count.page; byHand(); onward(n)
    a=asked(n); local first=G.hand.cards[1]
    advice(a,{{op='move',zone='hand',ref=ref(a,'hand',1),anchor=ref(a,'hand',4),side='after'}})
    assert(advised().kind=='reorder'); shot('move'); n=count.page; byHand(); onward(n); assert(G.hand.cards[4]==first)
    a=asked(n); local c,b=G.jokers.cards[3],G.jokers.cards[2]
    advice(a,{{op='move',zone='jokers',ref=ref(a,'jokers',3),anchor=ref(a,'jokers',1),side='before'},
        {op='move',zone='jokers',ref=ref(a,'jokers',2),anchor=ref(a,'jokers',1),side='before'}})
    -- One grant for both moves. Each has its own page, and only the last one is asked about.
    assert(advised().kind=='reorder'); n=count.page; local asks=count.ask; input('key','F9'); onward(n)
    assert(newest().command=='move_joker 2 0' and count.ask==asks)
    a=asked(n+1)
    assert(a.page==n+2 and count.page==n+2 and count.ask==asks+1 and JimboPilot.record.made.step==2)
    assert(sent[#sent-1].command=='move_joker 2 1' and G.jokers.cards[1]==c and G.jokers.cards[2]==b)
end

-- One grant and one turn by hand with the real package, on either platform.
function cases.Step()
    run(8); wait('connected',connected,95)
    local plan=advised(); shot('advised'); note('elapsed',guide.elapsed)
    local round=G.GAME.round+(plan.kind=='select' and 1 or 0)
    local n=count.page; byKey(); onward(n)
    assert(byStep==1 and G.GAME.round==round)
    advised(); shot('second'); detailed('second-details'); note('elapsed',guide.elapsed)
    n=count.page
    if guide.manual then byWords() else byHand() end
    onward(n); advised(); shot('third')
    assert(byStep==1)
end

-- Play on by the advice, turn by turn with the window and with single steps.
local wanted={'select','play','discard','cash','buy','sell','reroll','leave','open','pick','use','move'}
function cases.Walk()
    local tally,seen={},{}
    run(8)
    assert(speed.request(4))
    wait('connected',connected,95)
    local function covered()
        for _,k in ipairs(wanted) do if not tally[k] then return false end end
        return true
    end
    while not covered() and not over() and now()-began<limit-40 do
        wait('advice',function() return over() or answered() end,60)
        if over() then break end
        local n=count.page
        local plan=guide.plan()
        local kind=plan and plan.kind or guide.manual and last.action.steps[1].op or 'none'
        local t=tally[kind] or {hand=0,step=0,words=0}
        tally[kind]=t
        assert(guide.elapsed or kind=='none')
        note('decision',kind,plan and plan.label or guide.manual and guide.manual.label,guide.elapsed)
        local how=not plan and 'words' or t.hand<=t.step and 'hand' or 'step'
        if not seen[kind..how] then
            seen[kind..how]=true
            shot(kind..'-'..how)
            if how=='words' then detailed(kind..'-details') end
        end
        if kind=='none' then
            note('no advice',guide.reason,guide.hint)
            press(assert(G.booster_pack and button(G.booster_pack,'skip_booster')),function() return guide.reason==nil end)
        elseif how=='words' then byWords()
        elseif how=='hand' then byHand()
        else byKey() end
        t[how]=t[how]+1
        onward(n)
    end
    local lines={}
    for k,t in pairs(tally) do lines[#lines+1]=k..' hand '..t.hand..' step '..t.step..' words '..t.words end
    table.sort(lines)
    save('coverage',table.concat(lines,'\n')..'\n'..(over() and 'over' or 'stopped')..' ante '..G.GAME.round_resets.ante..'\n')
    note('covered',covered(),count.page,count.ask)
end

-- Route H plays by itself and looks at what the record makes of it. Route R breaks that off and goes on.
local route=os.getenv('PROBE_ROUTE')
if route=='H' or route=='R' then
    local kit={note=note,save=save,wait=wait,frames=frames,shot=shot,
        input=input,send=function(event) clicks=clicks+1; send(clicks,event) end,center=center,still=still,press=press,toggle=toggle,
        button=button,anywhere=anywhere,drag=drag,byHand=byHand,byKey=byKey,byWords=byWords,answered=answered,
        advised=advised,over=over,onward=onward,run=run,menu=menu,connected=connected,shelf=shelf,rich=rich,
        driven=driven,asked=asked,advice=advice,line=line,pageSent=pageSent,askSent=askSent,say=say,ref=ref,
        count=count,limit=limit,began=began,last=function() return last end,newest=newest,
        quick=function(on) quick=on end,hold=function(on) holding=on; if on then held=nil end end,
        held=function() return held end,accept=accept,facts=facts,
        -- Ends the package's process from outside.
        kill=function() clicks=clicks+1; send(clicks,{watch='package'}) end}
    local hands=assert(loadfile(os.getenv('HOME')..'/probe/record.lua'))(cases,kit)
    if route=='R' then assert(loadfile(os.getenv('HOME')..'/probe/saved.lua'))(cases,kit,hands) end
end

local co=coroutine.create(function()
    menu()
    G.FPS_CAP=fps
    resize(960,540)
    note('client',jit.os,G.VERSION)
    cases[mode]()
end)
local update=love.update
function love.update(dt)
    local t=now()
    if longest and lastFrame then longest,counted=math.max(longest,t-lastFrame),counted+1 end
    lastFrame=t
    update(dt)
    local ok,err=coroutine.resume(co)
    frame=frame+1
    if not ok or coroutine.status(co)=='dead' then
        save('result',ok and 'ok' or debug.traceback(co,tostring(err)))
        love.event.quit()
    end
end
