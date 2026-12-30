local step,speed,guide=JimboPilot.step,JimboPilot.speed,JimboPilot.guidance
local cases={}
local now=love.timer.getTime
local function stopped(gate,stale,reply,req)
    gate.hold=nil
    gate.release(stale)
    assert(not reply(req,'play',98))
    assert(step.status=='已停止' and gate.accepted==0)
    assert(G.GAME.current_round.hands_left==4 and G.GAME.current_round.discards_left==4 and G.GAME.chips==0)
end

function cases.Race(gate,authorize,refresh,req,input,click,wait,frames,shot,note,reply,rate)
    local h=G.hand.cards
    local a,b=h[1],h[2]
    note('B3')
    local old=authorize(3)
    assert(a.highlighted and b.highlighted and guide.target())
    input('right',a)
    stopped(gate,old,reply,req)
    assert(#G.hand.highlighted==0 and guide.plan().pick==a)
    shot('right')
    assert(speed.request(rate))
    note('Fwindow')
    local previousGrant=authorize(2)
    gate.window=previousGrant
    input('key','F10')
    assert(not gate.window and step.status=='已停止' and gate.accepted==0)
    assert(a.highlighted and b.highlighted and guide.target())
    shot('stop')
    assert(speed.request(rate))
    note('Fbefore')
    old=authorize(0)
    assert(old.grant~=previousGrant.grant and old.grant.action==previousGrant.grant.action)
    note('same action renewed')
    gate.release(previousGrant)
    assert(step.status=='单步执行' and gate.sent==0)
    gate.before,gate.hold=true,nil
    wait('before hit',function() return not gate.before end)
    stopped(gate,old,reply,req)
    assert(a.highlighted and b.highlighted and guide.target())
    note('Erenew')
    assert(speed.request(rate))
    old=authorize(0)
    input('key','F10')
    local previous=req
    req=refresh()
    assert(speed.request(rate))
    local new=authorize(0)
    assert(new.grant~=old.grant and new.grant.action~=old.grant.action)
    assert(not reply(previous,'play',99))
    gate.release(old)
    assert(step.status=='单步执行' and gate.accepted==0 and guide.target())
    note('temporary lock',new)
    local lock=G.CONTROLLER.lock_input
    G.CONTROLLER.lock_input=true
    gate.hold=nil
    frames(4)
    assert(not guide.target() and gate.sent==0 and step.status=='单步执行')
    G.CONTROLLER.lock_input=lock
    note('unlock / Fafter',new)
    gate.after=true
    wait('after hit',function() return not gate.after end)
    assert(gate.sent==1 and gate.accepted==1)
    gate.release(new)
    return true
end

function cases.Cuts(gate,authorize,refresh,req,input,click,wait,frames,shot,note,reply,rate)
    local h=G.hand.cards
    local a,w,x=h[1],h[5],h[6]
    for n=0,2 do
        note('B'..n)
        assert(speed.request(rate))
        local old=authorize(n)
        if n==0 then input('right',w) else input(n==1 and 'tap' or 'click',x) end
        stopped(gate,old,reply,req)
        if n==1 then assert(gate.tap,'missed same-pump tap') end
        assert(#G.hand.highlighted==n and (n==0 or x.highlighted) and (n~=2 or a.highlighted))
        shot('cut'..n)
        if n>0 then click(x) end
        if n==2 then click(a) end
        click(w)
    end
    note('Bdrag')
    local c=h[4]
    local old=authorize(2)
    input('drag',c,h[7])
    stopped(gate,old,reply,req)
    note('moved',c.ID,c.rank)
    assert(c.rank~=4 and a.highlighted and #G.hand.highlighted==1)
    shot('dragged')
    click(a)
    for _,delay in ipairs({1,5}) do
        note('timer',delay)
        gate.delay=delay
        old=authorize(0,true)
        input('key','F10'); assert(now()<old.due and step.status=='已停止')
        gate.hold=nil
        wait('due',function() return now()>=old.due end)
        gate.release(old)
        assert(not reply(req,'discard',99) and #G.hand.highlighted==0 and gate.accepted==0)
    end
    click(w)
    old=authorize(2)
    input('key','F10'); stopped(gate,old,reply,req)
    assert(#G.hand.highlighted==1 and a.highlighted)
    click(a)
    for _,selected in ipairs({false,true}) do
        if selected then click(w) end
        old=authorize(0)
        note('right takeover',selected and 'room with selection' or 'card without selection')
        if selected then input('right',550,248) else input('right',a) end
        stopped(gate,old,reply,req)
        assert(#G.hand.highlighted==0 and gate.sent==0)
    end
    click(w)
end

function cases.Gestures(gate,authorize,refresh,req,input,click,wait,frames,shot,note,reply)
    local h=G.hand.cards
    local a,b,w=h[1],h[2],h[5]
    for _,kind in ipairs({'click','drag','right'}) do
        for _,n in ipairs(kind=='right' and {2} or {0,3}) do
            local old=authorize(n)
            local moved=h[4]
            note('gesture',kind,n,moved.ID)
            input(kind,moved,h[7])
            stopped(gate,old,reply,req)
            if kind=='right' then assert(#G.hand.highlighted==0)
            else
                assert((n==0 and w.highlighted) or (n==3 and a.highlighted and b.highlighted))
                if kind=='drag' then assert(moved.rank~=4 and not moved.highlighted)
                else assert(moved.highlighted) end
                input('right',a)
            end
            assert(#G.hand.highlighted==0)
            click(w)
        end
    end
    click(w); assert(gate.accepted==0)
end

function cases.Guard(gate,authorize,refresh,req,input,click,wait,frames,shot,note,reply)
    local h=G.hand.cards
    local old=authorize(3)
    local button=assert(guide.target())
    local function invalidate(label,change,restore)
        change()
        note('changed',label)
        gate.hold=nil
        step.wake(old)
        assert(not guide.plan() and step.status=='已停止')
        restore()
        stopped(gate,old,reply,req)
        assert(not guide.plan() and gate.accepted==0)
        req=refresh()
        old=authorize(0)
    end
    button.disable_button=true
    gate.hold=nil
    frames(6)
    assert(not guide.target() and gate.sent==3 and step.status=='单步执行')
    shot('waiting')
    local siblings=button.parent.children
    local key
    for k,v in pairs(siblings) do if v==button then key=k end end
    button.disable_button=nil
    assert(guide.target()==button)
    invalidate('detached',function() siblings[key]=nil end,function() siblings[key]=button end)
    local blind=G.GAME.blind
    local previous=blind.disabled
    invalidate('blind',function() blind.disabled=true end,function() blind.disabled=previous end)
    local dollars=G.GAME.dollars
    invalidate('balance',function() G.GAME.dollars=dollars-1 end,function() G.GAME.dollars=dollars end)
    local a=h[1]
    invalidate('returned',function()
        G.hand:remove_card(a); G.hand:emplace(a,'front')
        assert(h[1]==a)
    end,function() end)
    note('unexpected selection')
    h[6]:click()
    gate.hold=nil; step.wake(old)
    stopped(gate,old,reply,req)
    assert(guide.plan().extra==1)
    click(h[6]); click(h[5])
    assert(h[5].highlighted and guide.plan().extra==1)
    old=authorize(0)
    guide.toggle()
    gate.hold=nil
    frames(6); gate.release(old)
    assert(not guide.enabled and not guide.plan() and not reply(req,'play',99))
    guide.toggle()
    req=refresh()
    assert(gate.accepted==0)
    note('waiting source')
    local delayed
    guide.setSource(function(_,respond) delayed={reply=respond} end)
    wait('silent',function() return delayed end)
    input('key','F9'); input('key','F10')
    assert(guide.status=='已停止' and not reply(delayed,'play',1))
    shot('silent')
    click(h[7]); assert(gate.accepted==0)
end

function cases.Pause(gate,authorize,refresh,req,input,click,wait,frames,shot,note,reply)
    local h=G.hand.cards
    local old=authorize(0)
    input('hover',h[2]); input('click',550,248)
    assert(step.status=='单步执行')
    input('key','Escape'); assert(G.OVERLAY_MENU)
    gate.hold=nil; frames(8)
    assert(gate.sent==0 and not guide.target())
    shot('menu')
    gate.hold=1; input('key','Escape')
    wait('resume',function() return gate.sent==1 and gate.blocked~=old and speed.ready() end)
    assert(#G.hand.highlighted==0)
    local selectedSpeed=assert(speed.override)
    input('right',550,248)
    note('empty right',G.CONTROLLER.hovering.target==G.ROOM,step.status,speed.current())
    assert(G.CONTROLLER.hovering.target==G.ROOM and step.status=='单步执行')
    assert(speed.override==selectedSpeed and not speed.pending)
    local losses=gate.losses
    gate.onLoss=function() gate.hold=2 end
    input('focus')
    assert(gate.losses==losses+1)
    wait('resumed focus',function() return gate.sent==2 and speed.ready() end)
    assert(h[1].highlighted)
    old=gate.blocked
    wait('due',function() return now()>=old.due end)
    gate.onLoss=function()
        note('context change during focus loss')
        gate.hold=nil
        h[6]:click()
    end
    input('focus'); assert(gate.losses==losses+2)
    stopped(gate,old,reply,req)
    assert(h[6].highlighted and gate.sent==2)
    click(h[6])
    old=authorize(0)
    input('key','Escape'); assert(G.OVERLAY_MENU)
    note('context change in menu')
    h[6]:click(); gate.hold=nil
    frames(6); assert(gate.sent==0)
    input('key','Escape')
    wait('menu changed',function() return speed.ready() end)
    gate.release(old); assert(gate.sent==0 and h[6].highlighted)
    click(h[6])
    old=authorize(0)
    input('key','Escape'); assert(G.OVERLAY_MENU)
    input('key','F10'); gate.hold=nil
    input('key','Escape')
    wait('menu stopped',function() return speed.ready() end)
    gate.release(old); assert(gate.sent==0 and h[1].highlighted and not h[2].highlighted)
    click(h[1]); assert(gate.accepted==0)
end

local function find(node,name)
    if node.config.button==name then return node end
    for _,child in pairs(node.children) do
        local target=find(child,name)
        if target then return target end
    end
end
function cases.Exit(gate,authorize,refresh,req,input,click,wait,frames,shot,note,reply)
    local run=G.GAME
    local old=authorize(2)
    input('key','r',1.5)
    wait('new run',function() return G.GAME~=run and G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    gate.release(old)
    assert(not reply(req,'play',99) and not guide.plan() and gate.accepted==0)
    frames(12)
    input('click',G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'))
    wait('same hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    req=refresh()
    old=authorize(1)
    input('key','Escape'); assert(G.OVERLAY_MENU)
    frames(12)
    input('click',assert(find(G.OVERLAY_MENU.UIRoot,'go_to_menu')))
    wait('main menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe end)
    gate.release(old)
    assert(not guide.plan() and not reply(req,'play',99) and gate.sent==1 and gate.accepted==0)
    shot('main')
end

function cases.Reply(gate,authorize,refresh,req,input,click,wait,frames,shot,note,reply)
    local old=authorize(3)
    local button=assert(guide.target())
    local callback=button.config.button
    button.config.button='discard_cards_from_highlighted'
    note('wrong callback at reply')
    assert(not reply(req,'play',2))
    button.config.button=callback
    assert(not guide.plan() and step.status=='已停止')
    stopped(gate,old,reply,req)
    refresh(); authorize()
    return true
end

function cases.Early(gate,authorize,refresh,req,input,click,wait,frames,shot,note,reply)
    local old=authorize(0)
    local button=G.buttons:get_UIE_by_ID('play_button')
    local other=G.buttons:get_UIE_by_ID('discard_button')
    button.config,other.config=other.config,button.config
    note('replacement before correction')
    gate.hold=nil; step.wake(old)
    button.config,other.config=other.config,button.config
    assert(gate.sent==0 and not guide.plan())
    stopped(gate,old,reply,req)
    refresh()
    authorize()
    return true
end

function cases.Menu(gate,authorize,refresh,req,input,click,wait,frames,shot,note,reply)
    local old=authorize(0)
    local target=assert(G.HUD:get_UIE_by_ID('run_info_button'))
    local left=Controller.L_cursor_press
    function Controller:L_cursor_press(...)
        left(self,...)
        if self.cursor_down.target==target then
            note('menu press',old)
            gate.hold=nil
        end
    end
    input('click',target)
    assert(G.OVERLAY_MENU and not gate.hold)
    frames(8)
    assert(gate.sent==0 and step.status=='单步执行')
    input('key','Escape')
    return true
end

local function inflight(gate,authorize)
    authorize()
    return true
end
cases.Draw,cases.Score=inflight,inflight
return cases
