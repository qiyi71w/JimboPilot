-- Route N: one run after the other. Loaded by advice.lua after auto.lua, which lends what it knows of full auto. Runs are
-- won or lost at once by what the driver puts on the table as each one begins. Nobody touches the window unless a case
-- says so. `Kill` goes on in the next client with the data of this one; `again` tells the next part.
local cases,kit,full=...
local note,wait,frames,shot,input,press,anywhere=kit.note,kit.wait,kit.frames,kit.shot,kit.input,kit.press,kit.anywhere
local guide,step,speed,service,record,auto,results,series=JimboPilot.guidance,JimboPilot.step,JimboPilot.speed,JimboPilot.service,
    JimboPilot.record,JimboPilot.auto,JimboPilot.results,JimboPilot.series
local now=love.timer.getTime
local modes,told,quiet,made=full.modes,full.told,full.quiet,full.made
local tally=assert(SMODS.load_file('tally.lua','JimboPilot'))()
local windows=jit.os=='Windows'
local planFile='JimboPilot/plan-1.jsonl'
G.P_CENTERS.j_throwback.unlocked=true

-- How the runs to come are to end. A run without an entry is left as the game deals it.
local fates,runs={},{}
local function fix(g,r,fate)
    if fate=='win' then
        r.ante,r.blind_ante=8,8
        r.blind_states={Small='Skipped',Big='Skipped',Boss='Select'}
        r.blind_choices.Boss='bl_final_vessel'
        level_up_hand(nil,'High Card',true,999)
    elseif fate=='loss' then r.hands,g.current_round.hands_left=1,1
    -- The next blind is beaten with one hand, and the one after it is not. That gives the game time to save.
    elseif fate=='slow' then r.hands,g.current_round.hands_left=9,9 end
end
-- What the first wins achieve and unlock takes the game a minute to tell, and so it is all there already.
local achieved=true
local begin=Game.start_run
function Game:start_run(args,...)
    local was=G.GAME
    if achieved then
        if not G.ACHIEVEMENTS then fetch_achievements() end
        for _,one in pairs(G.ACHIEVEMENTS) do one.earned=true end
        for _,one in pairs(G.P_CENTERS) do if one.unlocked==false then one.unlocked=true end end
    end
    begin(self,args,...)
    if G.GAME==was then note('run','not dealt'); return end
    local one={id=G.GAME.jimbopilot,at=now(),seed=G.GAME.pseudorandom.seed,seeded=G.GAME.seeded,deck=G.GAME.selected_back.effect.center.key,
        stake=G.GAME.stake,loaded=args and args.savetext~=nil,mode=auto.mode()}
    runs[#runs+1]=one
    if not one.loaded then one.fate=table.remove(fates,1); fix(G.GAME,G.GAME.round_resets,one.fate) end
    note('run',#runs,one.id,one.seed,one.seeded,one.deck,one.stake,one.fate,one.loaded,one.mode)
end
-- How often the game was told to begin one, by whoever it was.
local orders=0
local starting=G.FUNCS.start_run
function G.FUNCS.start_run(...) orders=orders+1; note('told to begin',orders,now()); return starting(...) end

local function rows() return (results.entries()) end
local function mine() return series.plan() and series.sum() end
local function sums() local s=tally.sum(rows()); return ('%d %d %d %d'):format(s.won,s.lost,s.broken,s.started-s.won-s.lost-s.broken) end
local function expect(label,wanted) frames(3); note('results',label,sums()); assert(sums()==wanted,label..': '..sums()..', not '..wanted) end
-- Each run stands in the list once, with the result that it had.
local function listed()
    local seen,n={},0
    for line in (love.filesystem.read('JimboPilot/records/1.jsonl') or ''):gmatch('[^\n]+') do
        local ok,one=pcall(JSON.decode,line)
        if ok and one.id then assert(not seen[one.id],'twice in the list'); seen[one.id]=one.result; n=n+1 end
    end
    return n,seen
end
local function ended(result) wait('the page that ends the run',function() return speed.result() and (not result or speed.result()==result) end,120); note('ended',speed.result(),now()) end
local function dealt(n,seconds) wait('run '..n,function() return #runs>=n end,seconds or 30); return runs[n] end
-- No other run comes for this long, and none was asked for.
local function none(seconds,label)
    local n,asked,t=#runs,orders,now()
    while now()-t<seconds do coroutine.yield(); assert(#runs==n and orders==asked,'another run '..label) end
    note('no other run',seconds,label)
end
local function words()
    local native,lines=love.graphics.print,{}
    function love.graphics.print(text,...) lines[#lines+1]=tostring(text); return native(text,...) end
    frames(1); love.graphics.print=native
    return table.concat(lines,'|')
end
local function says(text) local all=words(); assert(all:find(text,1,true),text..' is not in '..all) end
local function silent(text) local all=words(); assert(not all:find(text,1,true),text..' is in '..all) end

-- The buttons beside the page that ends a run, and those of the compact panel.
local function beside(x)
    local w,h=love.graphics.getDimensions()
    local u=math.min(w/1280,h/720)
    input('click',w-118*u+x*u,h/2-18*u+11*u)
end
local function cancel() beside(59) end
local function pause() beside(-39) end
local function compact(x) kit.inPanel(x,178) end
local click=kit.inPanel
local function open() input('key','F1'); kit.tab(60); frames(2) end
-- From the panel, as the player does it, with so many runs.
local function start(goal,more)
    full.answers(full.through)
    kit.run(8); wait('connected',kit.connected,95); kit.advised()
    modes.set('plan','goal',goal or 5); modes.set('plan','endless',not goal); modes.set('plan','warned',true)
    for key,value in pairs(more or {}) do modes.set('plan',key,value) end
    open(); click(106,169); frames(2); says('开始持续'); click(43,169)
    wait('series',function() return auto.mode()=='series' end,5)
    input('key','F1')
end
local function plan() return love.filesystem.read(planFile) end

-- Three runs with a win and a loss among them. The player begins with the panel and then does nothing at all.
function cases.Count()
    fates={'win','loss','win'}
    full.answers(full.through)
    assert(not modes.plan.warned and modes.plan.goal==5 and modes.plan.rest==3 and modes.series.speed==4 and modes.series.gap==0)
    kit.run(8); wait('connected',kit.connected,95); kit.advised()
    open(); shot('auto-page'); click(106,169); frames(2); shot('plan-page'); says('5 局')
    click(53,201); frames(2); click(53,201); frames(2); says('3 局'); assert(modes.plan.goal==3)
    click(43,169); frames(2); says('会用当前档案'); shot('warning'); assert(not auto.on() and not plan())
    click(43,265); frames(2); assert(not auto.on() and not modes.plan.warned); says('开始持续')
    click(43,169); frames(2); click(141,265); wait('series',function() return auto.mode()=='series' end,5)
    local began=now()
    assert(modes.plan.warned); input('key','F1'); frames(3); shot('first'); says('已完成 0/3 局')
    local times={}
    for i=1,2 do
        ended(); local t=now(); frames(4); assert(auto.lines():find('^%d 秒后开下一局$')); shot('page-'..i)
        local one=dealt(i+1); note('waited',i,one.at-t); times[i]=one.at-t
        -- The wipe of the game itself takes another second.
        assert(one.at-t>=3 and one.at-t<6,'waited '..one.at-t)
        assert(one.mode=='series' and one.deck==runs[1].deck and one.stake==8 and not one.seeded and one.seed~=runs[i].seed and one.id~=runs[i].id)
        wait('plays',function() return made()>0 end,60); assert(speed.override==4 and JimboPilot.advice.point.strategy=='balanced')
        frames(3); says('已完成 '..i..'/3 局'); says('每小时'); says('本次 '); shot('run-'..i+1)
        assert(series.plan().run==one.id)
    end
    local clock=series.plan().seconds; note('clock',clock,now()-began); assert(math.abs(clock-(now()-began))<1)
    ended('won'); frames(5); none(8,'after the last'); assert(not auto.on() and not plan() and speed.result()=='won')
    told('持续运行结束，已完成 3/3 局','下一步由你选择'); shot('over')
    expect('all','2 1 0 0'); local n,list=listed(); assert(n==3)
    for i,one in ipairs(runs) do assert(list[one.id]==(one.fate=='win' and 'win' or 'loss')) end
    local all=rows(); assert(all[1].plan and all[1].plan==all[2].plan and all[2].plan==all[3].plan and #all==3)
    for _,one in ipairs(all) do assert(tally.kind(one)=='auto' and not one.made.player and not one.made.step) end
    -- The filter finds them, and not the run after.
    G.FUNCS.go_to_menu(); kit.menu(); kit.run(8); kit.advised(); frames(3); assert(not auto.on() and not auto.asking())
    assert(#tally.select(rows(),{range='series'})==3 and #rows()==4)
    input('key','F1'); kit.tab(124); click(71,169); frames(2); click(57,169); frames(2); shot('ranges'); click(155,169); frames(2)
    says('本次持续运行'); click(32,265); frames(2); says('2 胜 1 负'); shot('filtered')
end

-- Without an end. It goes on until the player lets it stop after the run at hand.
function cases.Last()
    fates={'loss','loss','win','loss'}
    start(nil,{rest=1}); says('已完成 0 局')
    dealt(3,90); wait('plays',function() return G.GAME==G.GAME and made()>0 end,60)
    open(); frames(2); shot('running-page'); click(156,169); frames(2); assert(series.plan().last); shot('last'); click(156,169); frames(2); assert(not series.plan().last)
    click(156,169); frames(2); assert(series.plan().last and auto.running()); input('key','F1')
    ended('won'); none(8,'after the last'); assert(#runs==3 and not auto.on() and not plan()); expect('all','1 2 0 0')
end

-- The page that ends a run: how long it stays and everything that keeps the next run from coming.
function cases.Page()
    fates={'loss','win','loss','loss','loss','win','loss','loss','loss','loss','loss'}
    local function waited(n,low,high,label)
        ended(); local t=now(); local one=dealt(n)
        note('waited',label,one.at-t); assert(one.at-t>=low and one.at-t<high,label..' waited '..one.at-t)
    end
    start(nil,{rest=0,extra=0})
    waited(2,0,2.5,'at once')
    modes.set('plan','extra',4); waited(3,4,7,'longer after a win')
    modes.set('plan','rest',6); waited(4,6,9,'of its own')
    -- Held and let go on. The time begins anew.
    modes.set('plan','rest',3); ended(); wait('half',function() return (auto.lines() or ''):find('^2 秒') end,5); pause(); frames(3)
    assert(auto.on() and not auto.running()); told('已暂停','按 F7 继续'); shot('paused'); none(5,'paused')
    local t=now(); input('key','F7'); local one=dealt(5); note('after the pause',one.at-t); assert(one.at-t>=3)
    ended(); input('key','F7'); assert(auto.on() and not auto.running()); none(4,'paused by the key'); pause(); dealt(6)
    -- Ended, in each way.
    local function off(label,f,why)
        ended(); frames(20); assert(auto.between()); local n=#runs
        f(); frames(2); assert(not auto.on() and not plan(),label..' did not end it')
        if why then told(why,'不再开下一局'); shot('ended-'..label) end
        none(7,label); note('ended by',label); assert(#runs==n)
    end
    local function again()
        if G.STAGE==G.STAGES.RUN then G.FUNCS.go_to_menu() end
        kit.menu(); start(nil)
    end
    off('cancel',cancel,'自动已停止'); assert(speed.result()=='won')
    again(); off('F10',function() input('key','F10') end,'自动已停止')
    again(); off('F6',function() input('key','F6') end,'自动已停止')
    again(); off('F8',function() input('key','F8') end); guide.toggle()
    -- A button of that page. It does for the player what it always does.
    again(); off('seed',function() press(anywhere('copy_seed'),function() return not auto.on() end) end,'你已接管，自动停止')
    again(); off('new run',function() press(anywhere('notify_then_setup_run'),function() return anywhere('start_setup_run') end) end)
    again(); off('menu',function() press(anywhere('go_to_menu'),function() return G.screenwipe end) end)
    wait('main menu',function() return G.STAGE==G.STAGES.MAIN_MENU end,20); none(3,'in the menu')
end

-- The screen is being wiped for the next run. Until it is there, everything still keeps it from coming, and the page is
-- as it was. Nothing is dealt twice.
function cases.Wipe()
    fates={'win','win','loss','loss','loss','loss','loss'}
    local function wiping(label)
        ended(); local asked=orders
        wait('told to begin',function() return orders>asked end,20); frames(3); assert(G.screenwipe and auto.between() and #runs>0,label)
        return #runs,G.GAME
    end
    start(nil,{rest=1})
    local n,game=wiping('pause'); input('key','F7'); wait('wiped',function() return not G.screenwipe end,20)
    assert(G.GAME==game and #runs==n and auto.on() and not auto.running() and speed.result()=='won'); none(3,'paused in the wipe'); shot('back')
    input('key','F7'); dealt(n+1); frames(200); assert(#runs==n+1)
    n,game=wiping('F10'); input('key','F10'); assert(not auto.on()); wait('wiped',function() return not G.screenwipe end,20); none(5,'after F10 in the wipe')
    assert(G.GAME==game and speed.result()=='won' and not plan()); told('自动已停止','不再开下一局'); shot('back-F10')
    -- The win can still be gone on with: the payout comes, and the shop after it.
    press(kit.button(G.OVERLAY_MENU,'exit_overlay_menu'),function() return not G.OVERLAY_MENU end)
    wait('payout',function() return anywhere('cash_out') and not G.CONTROLLER.locked end,30); frames(10)
    press(anywhere('cash_out'),function() return G.STATE==G.STATES.SHOP end); wait('shop',function() return anywhere('toggle_shop') end,30); note('endless is as before')
    G.FUNCS.go_to_menu(); kit.menu(); start(nil,{rest=1})
    n=wiping('click'); local w,h=love.graphics.getDimensions(); input('tap',w*.4,h*.5); frames(3); assert(not auto.on()); none(5,'after a click in the wipe'); assert(#runs==n)
    told('你已接管，自动停止','不再开下一局')
    G.FUNCS.go_to_menu(); kit.menu(); start(nil,{rest=1})
    n=wiping('cancel'); cancel(); frames(3); assert(not auto.on()); none(5,'after the button in the wipe'); assert(#runs==n)
    G.FUNCS.go_to_menu(); kit.menu(); start(nil,{rest=1})
    n=wiping('F8'); input('key','F8'); assert(not auto.on() and not guide.enabled); none(5,'after F8 in the wipe'); assert(#runs==n)
end

-- The next run is there, but nothing has been advised in it yet.
function cases.Early()
    fates={'loss','loss','loss','loss','loss','loss','loss','loss','loss'}
    local function early(label,f)
        ended(); local n=#runs+1; dealt(n); full.answers(nil); f(); frames(3)
        assert(not auto.on() and not plan(),label..' did not end it'); note('ended by',label,G.STATE,guide.status)
        full.answers(full.through); wait('advice',kit.answered,60); quiet(4,label); none(1,label); assert(made()==0 and #runs==n)
    end
    local function again() G.FUNCS.go_to_menu(); kit.menu(); start(nil,{rest=1}) end
    start(nil,{rest=1}); early('F10 at once',function() assert(G.CONTROLLER.locked); input('key','F10') end)
    again(); early('a click while it is dealt',function()
        local function button() return G.blind_select and G.blind_select_opts and G.blind_select_opts.small and G.blind_select_opts.small:get_UIE_by_ID('select_blind_button') end
        wait('button',function() return button() and not G.screenwipe and select(2,kit.center(button()))<love.graphics.getHeight()*.8 end,20); kit.still(button())
        assert(G.CONTROLLER.locked,'too late'); local round=G.GAME.round; input('tap',button()); note('locked',G.CONTROLLER.locked); assert(G.GAME.round==round)
    end)
    again(); early('a click before the advice',function()
        wait('asked',function() return full.current() end,60); assert(speed.ready()); local game=G.GAME
        press(G.blind_select_opts.small:get_UIE_by_ID('tag_Small').children[2],function() return game.skips==1 or not auto.on() end)
    end)
    -- Paused, it is the same permission that goes on.
    again(); ended(); local n=#runs+1; dealt(n); input('key','F7'); assert(auto.on() and not auto.running() and plan()); quiet(4,'paused as it began')
    wait('advice',kit.answered,60); quiet(2,'with advice'); input('key','F7'); wait('plays',function() return made()>0 end,60); input('key','F10')
end

-- Which deck comes, and what the package does not play. `draw` is where the tools for acceptance fix the order of the decks.
function cases.Decks()
    fates={'loss','loss','loss','loss','loss','loss','loss'}
    local stakes
    for i=1,60 do local name,value=debug.getupvalue(service.update,i); if name=='record' then stakes=value.stakes end end
    local own=G.PROFILES[G.SETTINGS.profile]
    local function back(key) G.GAME.viewed_back=Back(G.P_CENTERS[key]) end
    back('b_blue'); start(nil,{rest=1}); assert(runs[1].deck=='b_blue')
    dealt(2); assert(runs[2].deck=='b_blue' and runs[2].stake==8)
    -- The same one again, which the package no longer plays.
    ended(); stakes[8]=nil; frames(3)
    wait('refused',function() return not auto.on() end,10); frames(3); told('蓝色牌组 金注还不能自动打','没有开下一局。你另开一局后可以继续'); shot('refused'); none(6,'refused'); assert(#runs==2 and plan())
    -- Begun by hand it is asked about, and goes on from there.
    G.FUNCS.go_to_menu(); kit.menu(); kit.run(8); frames(20); assert(auto.asking()); quiet(2,'asked')
    compact(50); frames(3); assert(not auto.on() and plan()); told('现在不能开启自动','当前推理包不支持此难度'); wait('asked again',function() return (auto.lines() or ''):find('上次的持续运行') end,10)
    stakes[8]='supported'; wait('connected',kit.connected,60); kit.advised(); assert(made()==0)
    compact(50); wait('series',function() return auto.mode()=='series' end,5); dealt(4); assert(mine().lost==3)
    -- A deck by chance, with the highest difficulty that it was won with and one more.
    own.deck_usage.b_green={count=1,order=4,wins={1,1,1},losses={},wins_by_key={stake_white=1,stake_red=1,stake_green=1},losses_by_key={}}
    own.all_unlocked=false
    local order,drawn={'b_green','b_plasma','b_black'},0
    function series.draw(list) drawn=drawn+1; for _,deck in ipairs(list) do if deck.key==order[drawn] then return deck end end error('not on offer') end
    wait('visible',speed.visible,20); input('key','F7'); open(); click(155,233); frames(2); shot('random'); assert(modes.plan.deck=='random',modes.plan.deck); assert(plan(),'no plan'); input('key','F1'); input('key','F7')
    dealt(5); assert(runs[5].deck=='b_green' and runs[5].stake==4,runs[5].deck..runs[5].stake)
    dealt(6); assert(runs[6].deck=='b_plasma' and runs[6].stake==1); assert(not runs[6].seeded and runs[6].seed~=runs[5].seed)
    stakes[1]=nil; wait('unsupported',function() return not auto.on() or auto.between() or made()>0 or guide.trouble() end,60); stakes[1]='experimental'
    ended(); stakes[1]=nil
    wait('refused',function() return not auto.on() end,10); frames(3); told('黑色牌组 白注还不能自动打'); shot('refused-random'); none(6,'refused'); assert(#runs==6 and drawn==3,'drawn '..drawn)
    G.FUNCS.go_to_menu(); kit.menu()
    -- Chosen in the panel, those that cannot be played are told. They stay in, and it can begin.
    stakes[8]='supported'; kit.run(8); frames(20); assert(auto.asking()); compact(133); frames(3); assert(not auto.asking() and not plan())
    wait('connected',kit.connected,60); kit.advised(); open(); click(106,169); click(57,233); click(155,233); frames(3); says('抽到这些牌组会停下'); says('红色牌组'); silent('绿色牌组'); shot('missing')
    click(169,265); frames(2); assert(modes.plan.deck=='random'); click(43,169); wait('series',function() return auto.mode()=='series' end,5); input('key','F10')
    stakes[8]=nil; G.FUNCS.go_to_menu(); kit.menu(); kit.run(8); frames(20); kit.tab(60); frames(2); click(106,169); click(43,169); frames(3)
    assert(not auto.on() and not plan()); told('现在不能开启自动','当前推理包不支持此难度'); stakes[8]='supported'
end

-- The client is ended by force at every stage. The next one asks and does nothing, and every run has one result.
local part='jimbopilot-part'
local before=love.filesystem.read(part)
before=before and JSON.decode(before) or {part=1}
local function again(n,more) more=more or {}; more.part=n; love.filesystem.write(part,JSON.encode(more)); kit.save('again',tostring(n)) end
local function kill() kit.save('result','ok'); kit.ending(); while true do coroutine.yield() end end
local function resume()
    press(anywhere('setup_run'),function() return anywhere('start_setup_run') end); frames(20)
    local node=G.OVERLAY_MENU:get_UIE_by_ID('tab_but_'..localize('b_continue'))
    if node and not node.config.chosen then press(node,function() return node.config.chosen end); frames(20) end
    local was=G.GAME
    press(anywhere('start_setup_run'),function() return G.screenwipe or G.GAME~=was end)
    wait('run',function() return G.GAME~=was and G.STAGE==G.STAGES.RUN and not G.screenwipe and (speed.ready() or G.GAME.win_notified) end,60)
    note('goes on',G.GAME.jimbopilot,G.STATE,G.GAME.win_notified)
end
-- Asks, and does nothing else for a while.
local function asks(label,what)
    full.answers(full.through); wait('asks',auto.asking,30); wait('connected',kit.connected,95); kit.advised()
    told('上次的持续运行还没打完',what); says('继续运行'); says('放弃'); shot('asks-'..label)
    quiet(5,'asked'); none(1,'asked'); assert(made()==0 and not auto.on() and plan())
    -- The keys of full auto do not answer. F6 is for this run alone, and is let go before it does anything.
    local file=plan(); love.keypressed('f6'); love.keyreleased('f6'); assert(auto.kind()=='auto' and auto.running() and not auto.asking())
    love.keypressed('f6'); love.keyreleased('f6'); assert(not auto.on()); told('自动已停止'); assert(plan()==file)
    input('key','F7'); assert(not auto.on()); quiet(1,'keys')
    wait('asks again',function() return select(2,auto.lines())==what end,10)
end
local parts={}
function parts.Kill1()
    fates={'loss','slow'}; start(3,{rest=2}); dealt(2)
    -- In the middle of a run, after the game has saved.
    wait('two hands',function() return G.STATE==G.STATES.SELECTING_HAND and made()>=3 end,90)
    wait('saved',function() local text=not G.FILE_HANDLER.run and get_compressed('1/save.jkr'); return text and text:find(runs[2].id,1,true) end,60)
    expect('before the end','0 1 0 1'); again(2,{id=runs[2].id,plan=series.plan().id}); kill()
end
function parts.Kill2()
    expect('after the end','0 1 0 1'); assert(not auto.on()); none(3,'in the menu')
    resume(); assert(G.GAME.jimbopilot==before.id); asks('same','已完成 1/3 局，接着打这局')
    compact(50); wait('series',function() return auto.mode()=='series' end,5); assert(series.plan().id==before.plan)
    fates={'slow'}; G.GAME.current_round.hands_left=1; G.GAME.blind.chips=1e9
    ended('lost'); wait('counts',function() return (auto.lines() or ''):find('秒后') end,5); expect('lost','0 2 0 0')
    -- On the page that ends a run, while it counts down.
    assert(auto.between() and #runs==1); again(3,{id=before.id,plan=before.plan}); kill()
end
function parts.Kill3()
    expect('after the page','0 2 0 0'); assert(not love.filesystem.getInfo('1/save.jkr')); none(3,'in the menu')
    fates={'loss'}; full.answers(full.through); kit.run(8); assert(G.GAME.jimbopilot~=before.id)
    asks('other','已完成 2/3 局，从这局接着计')
    modes.set('plan','rest',1); compact(50); wait('series',function() return auto.mode()=='series' end,5)
    ended('lost'); wait('over',function() return not auto.on() end,5); none(4,'after the third'); expect('three','0 3 0 0'); assert(not plan())
    -- As soon as the next run is there.
    G.FUNCS.go_to_menu(); kit.menu(); fates={'win'}; start(nil,{rest=1}); local n=#runs+1
    local plans=series.plan().id
    wait('told',function() return #runs>=n end,90); local id=runs[n].id; coroutine.yield(); assert(series.plan().run==id)
    again(4,{id=id,plan=plans}); kill()
end
function parts.Kill4()
    -- The run that had just begun is gone, or was saved already.
    local there=love.filesystem.getInfo('1/save.jkr') and (get_compressed('1/save.jkr') or ''):find(before.id,1,true)
    note('saved',there); expect('after the deal',there and '1 3 0 1' or '1 3 1 0')
    if love.filesystem.getInfo('1/save.jkr') then resume() else kit.run(8) end
    -- What was saved can also be the payout of the run that was won. That is endless play, where nobody asks.
    if G.GAME.win_notified then
        quiet(3,'the won run'); assert(not auto.asking() and not auto.on() and plan()); told(nil); shot('won-again')
        input('key','F6'); assert(not auto.on() and plan()); G.FUNCS.go_to_menu(); kit.menu(); kit.run(8)
    end
    local same=G.GAME.jimbopilot==before.id; note('same run',same)
    asks('deal','已完成 1 局，'..(same and '接着打这局' or '从这局接着计'))
    -- Another run is not the one of the plan, whatever was asked before.
    G.FUNCS.go_to_menu(); kit.menu(); kit.run(8); frames(10); asks('another','已完成 1 局，从这局接着计')
    compact(133); frames(3); assert(not auto.asking() and not plan()); told(nil); quiet(3,'given up')
    G.FUNCS.go_to_menu(); kit.menu(); kit.run(8); frames(20); assert(not auto.asking())
    again(5,{sums=sums()}); frames(20)
end
function parts.Kill5()
    -- The run left at its very start was not saved by the game, and so it has no result.
    frames(3); note('results','at last',sums()); assert(sums():match('^%d+ %d+')==before.sums:match('^%d+ %d+')); kit.run(8); frames(60); assert(not auto.asking() and not plan()); listed()
    -- Left in the ordinary way, it is asked about too.
    G.FUNCS.go_to_menu(); kit.menu(); start(7); wait('plays',function() return made()>0 end,60); again(6); frames(3)
end
function parts.Kill6()
    -- Another run over the saved one gives that up, which is a loss. If the game had not saved it yet, it has no winner.
    local there=love.filesystem.getInfo('1/save.jkr') and (get_compressed('1/save.jkr') or ''):find(series.plan().run,1,true); note('saved',there)
    kit.run(8); asks('closed','已完成 '..(there and 1 or 0)..'/7 局，从这局接着计')
end
function cases.Kill() parts['Kill'..before.part]() end

-- Nobody answers, and the run is ended by hand or by full auto for this run alone.
local function begun(goal)
    fates={'slow'}; start(goal); local id=runs[#runs].id
    wait('two hands',function() return G.STATE==G.STATES.SELECTING_HAND and made()>=3 end,90)
    wait('saved',function() local text=not G.FILE_HANDLER.run and get_compressed('1/save.jkr'); return text and text:find(id,1,true) end,60)
    again(before.part+1,{id=id}); kill()
end
-- The run that was saved, with one hand left that cannot win.
local function doomed(what)
    resume(); assert(G.GAME.jimbopilot==before.id and G.STATE==G.STATES.SELECTING_HAND); G.GAME.current_round.hands_left=1; G.GAME.blind.chips=1e9
    asks('unanswered-'..before.part,what)
end
function parts.Ask1() begun(1) end
function parts.Ask2()
    doomed('已完成 0/1 局，接着打这局')
    kit.toggle(G.hand.cards[1]); press(G.buttons:get_UIE_by_ID('play_button'),function() return G.STATE~=G.STATES.SELECTING_HAND end)
    ended('lost'); expect('by hand','0 1 0 0'); none(3,'lost by hand')
    -- It is full, so the next run is not asked about.
    G.FUNCS.go_to_menu(); kit.menu(); kit.run(8); wait('connected',kit.connected,95); kit.advised(); frames(60)
    assert(not auto.asking() and not auto.on() and not plan()); told(nil); silent('放弃'); shot('full'); quiet(3,'full')
    G.FUNCS.go_to_menu(); kit.menu(); begun(3)
end
function parts.Ask3()
    doomed('已完成 0/3 局，接着打这局'); local file=plan()
    input('key','F6'); assert(auto.kind()=='auto'); ended('lost'); wait('over',function() return not auto.on() end,5)
    told('本局已打完，自动停止','下一步由你选择'); none(5,'after a single run'); assert(plan()==file and made()>0)
    -- It counted, and the plan is open. The page of the panel begins a single run too.
    fates={'slow'}; G.FUNCS.go_to_menu(); kit.menu(); kit.run(8); asks('next','已完成 1/3 局，从这局接着计')
    open(); frames(2); says('继续运行'); says('放弃'); shot('asked-plan'); click(106,169); frames(2); says('开始自动'); says('持续运行'); shot('asked-auto')
    click(43,169); assert(auto.kind()=='auto'); frames(2); shot('asked-single'); input('key','F10'); assert(not auto.on() and plan()==file)
    wait('asks again',function() return auto.lines()=='上次的持续运行还没打完' end,10)
    kit.tab(60); frames(2); click(43,169); wait('series',function() return auto.mode()=='series' end,5); says('已完成 1/3 局'); input('key','F10'); frames(2); assert(not plan())
end
function cases.Ask() parts['Ask'..before.part]() end

-- Without the focus nothing is dealt, and back at it the time begins anew. With the option it goes on.
function cases.Away()
    fates={'loss','loss','loss'}
    local way=full.ways.blur or full.ways.minimized
    start(nil,{rest=3}); ended(); frames(10); way[1](); frames(20); local clock=series.plan().seconds; none(6,'away'); assert(series.plan().seconds==clock,'the clock ran away'); told('窗口失焦，自动已暂停','切回窗口后继续')
    if not windows then shot('blurred') end
    local t=now(); way[2](); local one=dealt(2); note('after the return',one.at-t); assert(one.at-t>=3)
    -- A menu of the player stops it and its clock as well.
    wait('the table',speed.visible,20); frames(10); input('key','Escape'); wait('menu',function() return G.OVERLAY_MENU end,5); frames(20)
    clock=series.plan().seconds; quiet(3,'menu'); assert(series.plan().seconds==clock and auto.on()); input('key','Escape'); wait('closed',speed.visible,5)
    modes.set('series','unfocused',true); ended(); way[1](); dealt(3,20); wait('plays away',function() return made()>0 end,60); way[2]()
end

-- The package leaves during a run, on the page that ends one and three times over. The plan stays, and the player goes on.
function cases.Fault()
    fates={'slow','loss','loss','loss'}
    start(nil,{rest=3}); wait('plays',function() return made()>1 end,60)
    full.answers(nil); wait('asked',function() return not step.busy() and full.current() end,60); kit.line('exit')
    wait('held',function() return auto.on() and not auto.running() end,20); told('推理包意外退出'); assert(plan())
    full.answers(full.through); wait('advice',kit.answered,60); local n=made(); quiet(3,'after the restart'); assert(made()==n); told('推理包意外退出','按 F7 继续'); shot('fault')
    G.GAME.current_round.hands_left=1; G.GAME.blind.chips=1e9; input('key','F7'); ended('lost'); frames(5)
    kit.line('exit'); wait('held',function() return auto.on() and not auto.running() end,20); shot('fault-page')
    wait('ready',kit.connected,60); told('推理包意外退出','按 F7 继续'); none(5,'after a fault on the page')
    pause(); dealt(2); wait('plays',function() return made()>0 end,60); ended()
    -- The third one in ten minutes: it is not started anew until the player says so.
    kit.line('exit'); wait('held',function() return auto.on() and not auto.running() end,20); frames(20); told('推理包意外退出','按 F4 重试'); none(4,'no package')
    input('key','F7'); assert(not auto.running()); input('key','F4'); wait('ready',kit.connected,60); none(2,'connected'); input('key','F7'); dealt(3); wait('plays',function() return made()>0 end,60)
    assert(mine().lost==2)
end

-- The file of the plan is damaged, cannot be written and cannot be removed. The game goes on, and nothing is dealt unasked.
function cases.Files()
    love.filesystem.createDirectory('JimboPilot')
    love.filesystem.write(planFile,'\n{"v":1,"id":"00000000'); fates={'slow','loss','loss'}
    full.answers(full.through); kit.run(8); wait('connected',kit.connected,95); kit.advised(); frames(3); assert(not auto.on() and not auto.asking()); says('持续计划读不出'); shot('damaged'); quiet(3,'damaged')
    local append=love.filesystem.append
    love.filesystem.append=function(path,...) return path~=planFile and append(path,...) end
    G.FUNCS.go_to_menu(); kit.menu(); start(2,{rest=1}); wait('plays',function() return made()>0 end,60); wait('silent',function() return (auto.lines() or '')=='' or not auto.lines() end,10); frames(3); says('持续计划未保存'); shot('unwritten')
    dealt(3); wait('plays',function() return made()>0 end,60); love.filesystem.append=append; wait('written',function() return plan() and plan():find(runs[3].id,1,true) end,20); frames(3)
    ended(); none(5,'the second'); assert(not plan() and not auto.on()); expect('all','0 3 0 0')
end

-- The first win of a profile without a seed: the game tells of what was achieved and unlocked, and the next run waits for
-- that. What it shows over the new run is closed by itself.
function cases.Notices()
    achieved=false; fates={'loss','win','loss','loss'}
    start(nil,{rest=0}); dealt(2); ended('won'); local t=now()
    wait('told of it',function() return G.achievement_notification end,10); frames(8); told('解锁提示显示完后开下一局','已完成 2 局'); shot('achievement')
    local last=t
    while #runs==2 do if G.achievement_notification or G.E_MANAGER.queues.achievement[1] then last=now() end; assert(now()-t<180); coroutine.yield() end
    note('waited for it',last-t,'then',runs[3].at-last); assert(last-t>3 and runs[3].at>last)
    -- All that was unlocked is laid over the new run, one after the other, while the game still holds its controls.
    local shown,create=0,create_UIBox_card_unlock
    function create_UIBox_card_unlock(...) shown=shown+1; return create(...) end
    wait('unlocked',function() return G.OVERLAY_MENU and G.OVERLAY_MENU:get_UIE_by_ID('overlay_menu_back_button') end,30); frames(8); shot('unlocked')
    wait('plays',function() return made()>0 end,240); note('closed',shown); assert(shown>1 and auto.running() and #runs==3 and not love.filesystem.getInfo('1/unlock_notify.jkr'))
    dealt(4)
end

-- Every state in every shape of the window.
function cases.Look()
    fates={'win','loss','slow'}
    local function all(label)
        shot(label)
        for name,size in pairs({narrow={1024,768},small={640,360}}) do kit.resize(size[1],size[2]); frames(6); shot(label..'-'..name) end
        kit.resize(960,540)
    end
    full.answers(full.through); modes.set('plan','rest',60); modes.set('plan','goal',12)
    kit.run(8); wait('connected',kit.connected,95); kit.advised(); open(); all('auto'); click(106,169); frames(2); all('plan'); click(173,265); frames(2); all('pace')
    click(190,169); click(190,169); frames(2); assert(modes.plan.extra==2); click(32,169); frames(2)
    click(129,265); assert(modes.plan.rest==60); click(69,265); frames(2); assert(modes.plan.rest==59); click(183,201); frames(2); assert(modes.plan.endless); shot('endless'); click(183,201)
    click(147,201); frames(2); assert(modes.plan.goal==22); click(119,201); frames(2); assert(modes.plan.goal==23); click(25,201); click(53,201); frames(2); assert(modes.plan.goal==12)
    kit.tab(157); for _=1,3 do click(57,169) end; frames(2); says('持续精简'); all('fields'); kit.tab(60); click(106,169); frames(2)
    full.answers(nil); click(43,169); frames(2); all('warning'); click(141,265); wait('series',function() return auto.mode()=='series' end,5); frames(2); all('running-page')
    input('key','F1'); wait('silent',function() return not auto.lines() end,10); all('running'); input('key','F2'); frames(2); all('running-hidden'); input('key','F2')
    input('key','F7'); frames(2); all('paused'); input('key','F7'); full.answers(full.through)
    ended('won'); frames(60); all('countdown'); pause(); frames(3); all('countdown-paused'); modes.set('plan','rest',1); modes.set('plan','extra',0); pause()
    dealt(2); wait('plays',function() return made()>0 end,60); frames(5); all('second'); dealt(3); modes.set('plan','rest',60)
    ended('lost'); frames(60); all('lost'); cancel(); frames(3); all('cancelled')
    -- Found again.
    love.filesystem.write(planFile,'\n'..JSON.encode{v=1,id='00000000000000aa',run='00000000000000ab',goal=12,seconds=4000,last=false})
end

-- The real package plays two runs. The second one is stopped after a while.
function cases.Play()
    kit.run(8); wait('connected',kit.connected,95); kit.advised()
    open(); click(106,169); click(53,201); click(53,201); click(53,201); frames(2); assert(modes.plan.goal==2); click(43,169); click(141,265)
    wait('series',function() return auto.mode()=='series' end,5); input('key','F1')
    local function over() return #runs==2 and made()>=25 or not auto.running() end
    while not over() do assert(now()-kit.began<kit.limit-60,'out of time'); coroutine.yield() end
    note('stopped',auto.lines()); assert(#runs==2 and auto.running(),'it stopped: '..tostring((auto.lines())))
    frames(5); shot('second-run'); local all=rows()
    assert(#all==2 and all[1].result and not all[2].result and all[1].plan==all[2].plan and mine().won+mine().lost==1)
    for i,one in ipairs(all) do note('entry',i,one.id,one.result,one.ante,one.round,tally.kind(one),JSON.encode(one.made),one.decisions,one.rollouts,JSON.encode(one.strategies),one.seconds,one.seed,one.deck,one.stake) end
    assert(all[2].seed~=all[1].seed and all[2].stake==8 and all[2].deck==all[1].deck and speed.override==4 and tally.kind(all[1])=='auto')
    note('clock',series.plan().seconds,series.rate())
    input('key','F10'); frames(3); assert(not auto.on() and not plan()); quiet(5,'stopped'); none(3,'stopped')
end
