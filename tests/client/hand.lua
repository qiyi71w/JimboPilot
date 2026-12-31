local mode,requests,nextRequest,input,center,wait,frames,shot,same,note = ...
local pilot, speed = JimboPilot.guidance, JimboPilot.speed
local req = requests[#requests]
local function send(request,kind,slots,rev)
    local ok=request.reply{protocol=1,revision=rev or 1,action=kind and {kind=kind,cards=slots}}
    note('hand reply',kind,rev or 1,ok,pilot.status)
    return ok
end
local function analyze()
    local n=#requests
    input('analyze')
    return nextRequest(n,'SELECTING_HAND')
end
local function click(card)
    local was=not not card.highlighted
    input('card',center(card))
    wait('card changed',function() return speed.ready() and was~=not not card.highlighted end)
    frames(6)
    note('manual',card.ID,card.highlighted,#G.hand.highlighted)
end
local function check(label,action,selected,extra,node)
    frames(4)
    local live=pilot.plan()
    assert(live==action and live.selected==selected and live.extra==extra)
    if live.pick then assert(live.marks[live.pick]=='pick') end
    if live.cancel then assert(live.marks[live.cancel]=='cancel') end
    assert(pilot.target()==node and (not node or live.ready))
    note('correction',label,live.kind,live.ready,selected,extra,live.pick and live.pick.ID,live.cancel and live.cancel.ID,
        live.node and live.node.config.id)
    shot(label)
end
local function submit(action,button)
    local n=#requests
    local previous=requests[n]
    assert(pilot.target()==button)
    input(action.kind,center(button))
    local fresh=nextRequest(n,'SELECTING_HAND')
    assert(not pilot.plan() and not send(previous,'play',{1},99))
    assert(pilot.status=='等待建议')
    local v,w=fresh.view,previous.view
    local play=action.kind=='play'
    assert(v.hands_left==w.hands_left-(play and 1 or 0) and v.discards_left==w.discards_left-(play and 0 or 1))
    for _,card in ipairs(action.targets) do assert(card.area==G.discard) end
    note('accepted',action.kind,#action.targets,v.hands_left,v.discards_left,v.chips)
    return fresh
end
-- Whether the page lists this face among the cards known to be discarded.
local function gone(view,rank,suit)
    for _,card in ipairs(view.discard) do if card.rank==rank and card.suit==suit then return true end end
end
frames(10)
local cards=G.hand.cards
if mode=='H' then
    shot('waiting')
    assert(send(req,'play',{1,3}))
    local instant=pilot.plan()
    assert(instant.targets[1]==cards[1] and instant.targets[2]==cards[3])
    check('instant',instant,0,0)
    local slots={2,4}
    assert(send(req,'discard',slots,3))
    slots[1]=1
    local plan=pilot.plan()
    assert(plan~=instant and plan.pick==cards[2] and plan.targets[2]==cards[4])
    assert(not send(req,'play',{1},3) and not send(req,'play',{1},2))
    check('updated',plan,0,0)
    input('details',1143,514); input('F3',0,0,.12)
    assert(not pilot.visible and pilot.plan()==plan and plan.pick==cards[2])
    shot('unmarked-pick')
    click(cards[2]); assert(not send(req,'play',{1},4))
    check('partial',plan,1,0)
    click(cards[5]); assert(not send(req,'discard',{5},5) and pilot.plan().cancel==cards[5])
    check('wrong',plan,1,1)
    input('F3',0,0,.12)
    assert(pilot.visible and pilot.plan()==plan and plan.cancel==cards[5])
    shot('marked-cancel'); input('controls',1090,514)
    click(cards[4]); check('extra',plan,2,1)
    input('hide',1115,381)
    assert(pilot.enabled and not pilot.visible and pilot.plan()==plan)
    shot('hidden')
    input('show',1115,381); assert(pilot.visible and #G.hand.highlighted==3)
    click(cards[5])
    local button=G.buttons:get_UIE_by_ID('discard_button')
    check('corrected',plan,2,0,button)
    input('details',1143,514); shot('discard-details')
    input('compact'); check('compact-ready',plan,2,0,button)
    input('expand')
    local next=analyze()
    assert(not send(req,'play',{1},6) and next.view.hand[2].highlighted and next.view.hand[4].highlighted)
    assert(send(next,'discard',{2,4}))
    local renewed=pilot.plan()
    assert(renewed~=plan and renewed.targets[1]==plan.targets[1])
    check('renewed',renewed,2,0,button)
    local v=submit(renewed,button).view
    assert(v.hands_left==4 and v.discards_left==3 and #v.discard==2)
    for _,slot in ipairs({2,4}) do
        local card=next.view.hand[slot]
        assert(gone(v,card.rank,card.suit))
    end
    shot('drawn')
elseif mode=='HF' then
    assert(not send(req) and pilot.status=='暂无建议')
    shot('empty')
    req=analyze()
    assert(not send(req,'play',{1,1}) and not pilot.plan() and pilot.status=='建议不可用')
    shot('invalid')
    req=analyze()
    assert(not send(req,'discard',{1,2,3,4,5,6}))
    req=analyze()
    assert(send(req,'play',{1,2,3,4,5}))
    local plan=pilot.plan()
    check('five',plan,0,0)
    click(cards[6]); check('five-wrong',plan,0,1)
    click(cards[6])
    for i=1,4 do click(cards[i]); assert(not pilot.target()) end
    check('four',plan,4,0)
    click(cards[5])
    local button=G.buttons:get_UIE_by_ID('play_button')
    check('five-ready',plan,5,0,button)
    button.states.click.can=false
    check('disabled',plan,5,0)
    assert(not plan.ready)
    button.states.click.can=true
    button.disable_button=true
    check('one-press',plan,5,0)
    button.disable_button=nil
    button.states.visible=false
    check('invisible',plan,5,0)
    button.states.visible=true
    G.CONTROLLER.lock_input=true
    check('locked',plan,5,0)
    G.CONTROLLER.lock_input=false
    check('recovered',plan,5,0,button)
    local callback=button.config.button
    button.config.button=nil
    assert(pilot.plan()==plan and not plan.ready and not pilot.target())
    check('callback-restored',plan,5,0,button)
    local siblings=button.parent.children
    local index
    for k,v in pairs(siblings) do if v==button then index=k end end
    assert(index and speed.ready())
    local function invalid(label,reason)
        local stale=pilot.plan()
        note(label,speed.ready(),stale==plan,pilot.status,#G.hand.highlighted,plan.node==nil)
        assert(not stale and not plan.ready and not plan.node and pilot.status==reason)
    end
    local function recover(label)
        assert(not pilot.plan() and not pilot.target() and not send(req,'play',{1,2,3,4,5},2))
        shot(label)
        req=analyze()
        assert(send(req,'play',{1,2,3,4,5}))
        local renewed=pilot.plan()
        assert(renewed~=plan and pilot.target()==button and #G.hand.highlighted==5)
        plan=renewed
    end
    siblings[index]=nil
    invalid('detached','确认按钮已失效')
    siblings[index]=button
    note('restored old target',pilot.target()==button)
    recover('detached')
    button.config.button='discard_cards_from_highlighted'
    invalid('wrong callback','确认按钮已失效')
    button.config.button=callback
    recover('wrong-callback')
    local other=G.buttons:get_UIE_by_ID('discard_button')
    local original=other.config
    other.config=button.config
    invalid('duplicate','目标不唯一')
    other.config=original
    recover('duplicate')
    button.config,other.config=other.config,button.config
    invalid('replacement','确认按钮已失效')
    button.config,other.config=other.config,button.config
    recover('replaced')
    check('fresh-button',plan,5,0,button)
    local fresh=submit(plan,button)
    assert(fresh.view.hands_left==3 and fresh.view.discards_left==4 and fresh.view.chips>0)
    assert(send(fresh,'discard',{1}))
    local before=#requests
    G.GAME.current_round.discards_left=0
    assert(not send(fresh,'play',{2},2) and not pilot.plan())
    local depleted=nextRequest(before,'SELECTING_HAND')
    assert(depleted.view.discards_left==0 and not send(depleted,'discard',{1}))
    shot('depleted')
    click(G.hand.cards[1])
elseif mode=='HT' then
    local a,b=cards[1],cards[2]
    local n=#requests
    b:set_base(a.config.card)
    local twins=nextRequest(n,'SELECTING_HAND')
    assert(a~=b and same(twins.view.hand[1],twins.view.hand[2]))
    assert(not send(req,'play',{2}) and send(twins,'discard',{1}))
    local plan=pilot.plan()
    check('twins',plan,0,0)
    local x,y=center(a)
    local toX,toY=center(b)
    local update,dragged=love.update,false
    function love.update(dt)
        update(dt)
        if not dragged and G.CONTROLLER.dragging.target==a then
            dragged=true
            note('dragging',a.ID, pilot.plan().targets[1].ID)
            love.graphics.captureScreenshot('dragging.png')
        end
    end
    input('swap',x,y,nil,'drag',toX+35,toY)
    love.update=update
    assert(dragged)
    frames(15)
    note('twin IDs',a.ID,b.ID,cards[1].ID,cards[2].ID,plan.targets[1].ID)
    assert(cards[1]==b and cards[2]==a and pilot.plan()==plan and plan.pick==a)
    assert(not send(twins,'play',{1},2))
    check('swapped',plan,0,0)
    click(b); check('replacement',plan,0,1)
    assert(plan.cancel==b and plan.pick==a)
    click(b); click(a)
    local button=G.buttons:get_UIE_by_ID('discard_button')
    check('original',plan,1,0,button)
    click(a)
    local fresh=analyze()
    assert(same(fresh.view,twins.view) and send(fresh,'play',{1}))
    assert(pilot.plan().pick==b)
    n=#requests
    G.hand:remove_card(b); G.hand:emplace(b,'front')
    assert(not pilot.plan() and not send(fresh,'discard',{1},2))
    local returned=nextRequest(n,'SELECTING_HAND')
    note('returned IDs',b.ID,cards[1].ID)
    assert(cards[1]==b and same(returned.view,fresh.view) and not pilot.plan())
    assert(pilot.status=='指引失效，等待建议')
    shot('returned')
    assert(send(returned,'play',{1}) and pilot.plan().pick==b)
    click(b); check('new-target',pilot.plan(),1,0,G.buttons:get_UIE_by_ID('play_button'))
elseif mode=='HV' then
    local a=cards[1]
    -- The game marks a card it deals face down. A flip to the front clears it.
    local function conceal(card) card:flip(); card.ability.wheel_flipped=true end
    -- Trade faces with a card in the deck: the unseen cards stay the same.
    local function trade(card)
        local other=G.deck.cards[1]
        local face=card.config.card
        assert(face~=other.config.card)
        card:set_base(other.config.card); other:set_base(face)
    end
    assert(send(req,'discard',{1}))
    local n=#requests
    conceal(a)
    local hidden=nextRequest(n,'SELECTING_HAND')
    wait('face down',function() return a.sprite_facing=='back' end)
    assert(not send(req,'discard',{2},2) and not pilot.plan())
    assert(same(hidden.view.hand[1],{unknown=true,highlighted=false,forced_selection=false}))
    trade(a)
    local pair=analyze()
    assert(same(pair.view,hidden.view) and send(pair,'play',{1}))
    check('concealed',pilot.plan(),0,0)
    n=#requests
    a:flip()
    local revealed=nextRequest(n,'SELECTING_HAND')
    assert(not send(pair,'play',{1},2) and not pilot.plan())
    assert(revealed.view.hand[1].rank==a.base.id and revealed.view.hand[1].suit==a.base.suit)
    assert(not same(revealed.view.hand[1],req.view.hand[1]))
    assert(a.sprite_facing=='front' and a.VT.w==a.T.w)
    shot('revealed')
    n=#requests
    conceal(a)
    local back=nextRequest(n,'SELECTING_HAND')
    assert(a.sprite_facing=='back' and a.VT.w==a.T.w)
    assert(same(hidden.view,back.view))
    n=#requests
    click(a)
    local first=nextRequest(n,'SELECTING_HAND')
    assert(not send(back,'play',{1}) and same(first.view.hand[1],{unknown=true,highlighted=1,forced_selection=false}))
    assert(send(first,'discard',{1}))
    local fresh=submit(pilot.plan(),G.buttons:get_UIE_by_ID('discard_button'))
    assert(fresh.view.unseen.discarded==1 and #fresh.view.discard==0)
    trade(a)
    local after=analyze()
    assert(same(fresh.view,after.view))
    fresh.view.hand[1].rank=99
    local again=analyze()
    assert(same(again.view,after.view))
    local played=G.hand.cards[2]
    n=#requests
    conceal(played)
    local facedown=nextRequest(n,'SELECTING_HAND')
    assert(facedown.view.hand[2].unknown and send(facedown,'play',{2}))
    local action=pilot.plan()
    click(played)
    local update,seen=love.update,false
    function love.update(dt)
        update(dt)
        if not seen and played.area==G.play and played.sprite_facing=='front' and played.VT.w==played.T.w then
            seen=true
            note('play revealed',played.ID,played.base.value)
            love.graphics.captureScreenshot('played.png')
        end
    end
    local following=submit(action,G.buttons:get_UIE_by_ID('play_button'))
    love.update=update
    assert(seen)
    local v=following.view
    assert(v.unseen.discarded==1 and #v.discard==1 and gone(v,played.base.id,played.base.suit))
    assert(v.hands_left==3 and v.discards_left==3)
    shot('shown')
else error('unknown hand case '..mode) end
