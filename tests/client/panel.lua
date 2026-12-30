-- Window-only panel actions. Capture both native targets and their overlay.
local mode,requests,nextRequest,input,center,wait,frames,shot,note,select = ...
local guide,speed=JimboPilot.guidance,JimboPilot.speed
local req=requests[1]
local function resize(w,h)
    assert(love.window.updateMode(w,h,{fullscreen=false,resizable=true,vsync=0}))
    love.resize(w,h); frames(8)
    assert(love.graphics.getWidth()==w and love.graphics.getHeight()==h)
end
local function hover(node)
    local x,y=center(node)
    input('hover',x,y,nil,'hover')
    note('hover',node.ID,G.CONTROLLER.hovering.target and G.CONTROLLER.hovering.target.ID)
    assert(G.CONTROLLER.hovering.target==node)
end
local function selectBlind()
    assert(req.reply{protocol=1,revision=1,action={kind='select',blind='Small'}})
    assert(guide.target()==select)
    shot('blind')
    input('select',center(select))
    req=nextRequest(1,'hand')
    frames(20)
    shot('dealt')
end
local function hand(kind,slots,revision,details)
    assert(req.reply{protocol=1,revision=revision,action={kind=kind,cards=slots},details=details})
    return assert(guide.plan())
end
local function shortcut(k) input(k,0,0,.12) end
frames(12)
if mode=='IR' then
    assert(guide.enabled and guide.visible and not guide.plan() and speed.current()==2)
    shot('restart')
    resize(1024,768); shot('restart-narrow')
    input('expand',982,600); shot('restart-full')
    input('disable markers',879,620); assert(not guide.visible)
    input('reset',988,704); shot('reset')
    input('show markers',892,401); assert(guide.visible)
    input('compact',986,284); shot('reset-compact')
    selectBlind(); return
end
shot('waiting')
selectBlind()
local cards=G.hand.cards
if mode=='F' then
    local plan=hand('play',{1,2},1)
    local presses,releases,clicks,loss,back=0,0,0,false,false
    local press,release,click,focus=Controller.L_cursor_press,Controller.L_cursor_release,Card.click,love.focus
    function Controller:L_cursor_press(...)
        presses=presses+1
        return press(self,...)
    end
    function Controller:L_cursor_release(...)
        releases=releases+1
        return release(self,...)
    end
    function Card:click(...)
        if self.area==G.hand then clicks=clicks+1 end
        return click(self,...)
    end
    function love.focus(inGame,...)
        note('focus',inGame,love.mouse.isDown(1))
        if not inGame then loss=true elseif loss then back=true end
        if focus then return focus(inGame,...) end
    end
    for i,event in ipairs({'menu','blur'}) do
        input(event,1110,234,nil,event)
        if event=='menu' then
            assert(G.OVERLAY_MENU and G.SETTINGS.paused); shot('menu')
            shortcut('Escape')
        else assert(loss and back and love.window.hasFocus()) end
        wait('resume '..event,function() return speed.ready() end)
        frames(8)
        note('resumed',event,presses,releases,clicks,#G.hand.highlighted)
        assert(guide.plan()==plan and not G.CONTROLLER.dragging.target and not G.CONTROLLER.is_cursor_down)
        assert(presses==i-1 and releases==i-1 and clicks==i-1 and #G.hand.highlighted==i-1)
        hover(cards[i]); shot(event..'-returned')
        input('card',center(cards[i])); frames(8)
        note('after '..event,presses,releases,clicks,#G.hand.highlighted)
        assert(presses==i and releases==i and clicks==i and cards[i].highlighted and #G.hand.highlighted==i)
        shot(event..'-selected')
    end
    assert(guide.target()==G.buttons:get_UIE_by_ID('play_button') and #requests==2)
    return
end
if mode=='I' then
    assert(#G.jokers.cards==5 and #G.consumeables.cards==2 and G.GAME.round_resets.ante==8)
    local plan=hand('play',{1,2,3,4,5},1)
    hover(G.jokers.cards[3]); shot('inventory')
    hover(G.consumeables.cards[2]); shot('consumable')
    input('expand',1232,234)
    input('fields',1190,514)
    input('toggle compact clock',1112,381+32)
    shot('compact-fields')
    input('view',1112,381)
    input('toggle full record',1112,381+64)
    shot('full-fields')
    input('controls',1091,514)
    input('zoom',1130,316,nil,'larger'); shot('zoom')
    input('snap',1090,236,nil,'drag',1270,700)
    input('tooltip',1236,681,nil,'hover'); shot('tooltip')
    input('lock',1236,681)
    input('locked drag',1122,374,nil,'drag',400,390)
    input('locked zoom',1122,410,nil,'larger'); shot('locked')
    hover(G.consumeables.cards[2]); shot('uncovered')
    resize(1024,768); shot('narrow')
    input('hide panel',880,649); shot('hidden-narrow')
    input('restore',978,381); shot('restored-narrow')
    resize(1600,900); shot('large')
    resize(1280,720); shot('returned')
    input('hide guide',1099,535); assert(not guide.visible)
    input('show guide',1099,535); assert(guide.visible)
    assert(guide.plan()==plan and #G.hand.highlighted==0 and not speed.override)
    return
end

local data={score=2.25,simulations=12,seconds=0.41,change='改为出牌',candidates={
    {name='第一张手牌与第二张手牌组成的对子',score=0.125},
    {name='坏\n字段',score=2},{name='高牌',score=0/0}}}
local plan=hand('play',{1,2},1,data)
data.candidates[1].name='改写'; data.score=99
shot('initial')
input('expand',1232,234)
input('details',1141,514); shot('details')
input('next',1228,478); shot('candidates')
local updated=hand('discard',{2,4},2,data)
assert(updated~=plan)
shot('revised')
input('controls',1091,514)
input('compact',1232,234)
input('card',center(cards[2])); shot('partial')
input('card',center(cards[5])); shot('wrong')
assert(guide.plan()==updated and updated.extra==1 and updated.selected==1)
hover(cards[4]); shot('hover')
input('blank',740,330)
assert(G.CONTROLLER.cursor_down.target==G.ROOM)
local lastPress=G.CONTROLLER.cursor_down.time
note('blank room',lastPress,#G.hand.highlighted)
input('right panel',1112,300,nil,'right')
input('panel body',1112,300)
shortcut('F1')
input('4x',1150,445); assert(speed.override==4)
local x,y=center(cards[1])
input('drag over cards',1090,234,nil,'drag',x,y)
input('hover panel',x,y,nil,'hover')
assert(G.CONTROLLER.hovering.target~=cards[1])
shot('covered')
input('body over hand',x,475)
input('right over hand',x,475,nil,'right')
input('hide panel',x+25,583); shot('hidden')
assert(guide.plan()==updated and #G.hand.highlighted==2 and cards[2].highlighted and cards[5].highlighted)
input('restore',1215,356); shot('restored')
input('reset',x+147,647); shot('home')
input('restore speed',1216,445); assert(not speed.override and speed.current()==2)
shortcut('F3'); assert(not guide.visible); shot('no-markers')
shortcut('F3'); assert(guide.visible)
shortcut('F2'); shot('compact')
shortcut('F2'); shot('hidden-compact')
input('restore',1215,356); shot('restored-compact')
assert(guide.plan()==updated and updated.extra==1 and updated.selected==1 and #requests==2)
assert(lastPress==G.CONTROLLER.cursor_down.time)
note('panel isolated',lastPress,#G.hand.highlighted)
input('table right',x,y,nil,'right'); frames(6)
assert(#G.hand.highlighted==0 and guide.plan()==updated)
shot('cancelled')
input('card',center(cards[2])); input('card',center(cards[4]))
assert(guide.target()==G.buttons:get_UIE_by_ID('discard_button'))
shot('ready')
shortcut('F4'); nextRequest(2,'hand')
assert(not guide.plan() and #G.hand.highlighted==2); shot('reanalyzed')
