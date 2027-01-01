-- Route Z: the real package plays whole runs and nobody helps. Loaded by advice.lua after record.lua and auto.lua, which
-- lend the judge's files and what they know of full auto. What happens goes into `events.jsonl` as the game shows it, to be
-- compared with the results and the plan by tests/whole.py. `progress.txt` tells where it stands.
local cases,kit,full=...
local note,wait,frames,shot,input,press,anywhere=kit.note,kit.wait,kit.frames,kit.shot,kit.input,kit.press,kit.anywhere
local guide,step,speed,service,record,auto,results,series=JimboPilot.guidance,JimboPilot.step,JimboPilot.speed,JimboPilot.service,
    JimboPilot.record,JimboPilot.auto,JimboPilot.results,JimboPilot.series
local now,modes=love.timer.getTime,full.modes
local tally=assert(SMODS.load_file('tally.lua','JimboPilot'))()
local planFile='JimboPilot/plan-1.jsonl'
local out=assert(io.open(os.getenv('HOME')..'/evidence/events.jsonl','w'))
local function event(name,row)
    row=row or {}; row.e,row.at=name,now()
    out:write(JSON.encode(row),'\n'); out:flush()
end
local function best() return math.min(G.GAME.round_scores.hand.amt,1e308) end

-- Every run that begins, whoever began it. `change` prepares the next ones.
local runs,change={},nil
local begin=Game.start_run
function Game:start_run(args,...)
    local was=G.GAME
    begin(self,args,...)
    if G.GAME==was then return end
    if change and not (args and args.savetext) then change(G.GAME,G.GAME.round_resets) end
    local one={time=os.time(),id=G.GAME.jimbopilot,deck=G.GAME.selected_back.effect.center.key,stake=G.GAME.stake,seed=G.GAME.pseudorandom.seed,
        seeded=not not G.GAME.seeded,loaded=args and args.savetext~=nil or false}
    runs[#runs+1]={id=one.id,deck=one.deck,at=now(),commands=0,thought=0,late=0}
    event('run',one)
end

-- What the game itself was told to do by a button. It opens some packs and rerolls some Bosses without one.
for _,name in ipairs({'play_cards_from_highlighted','discard_cards_from_highlighted','select_blind','skip_blind','cash_out',
    'buy_from_shop','sell_card','reroll_shop','toggle_shop','use_card','skip_booster','reroll_boss'}) do
    local native=G.FUNCS[name]
    G.FUNCS[name]=function(node,hook,...)
        if not hook and node and node.UIBox and G.STAGE==G.STAGES.RUN then event('native',{run=G.GAME.jimbopilot,name=name,speed=speed.current()}) end
        return native(node,hook,...)
    end
end

-- The hands at the window. The driver's own clicks come this way too.
for _,name in ipairs({'keypressed','mousepressed','wheelmoved','gamepadpressed'}) do
    local native=love[name]
    love[name]=function(...) event('input',{what=name}); if native then return native(...) end end
end

-- How each question ended, and what the package refused.
local decode=JSON.decode
function JSON.decode(text)
    local m=decode(text)
    if type(m)=='table' and m.v and (m.event=='end' or m.event=='thinking' or m.event=='error' or m.event=='reject' or m.event=='page-error') then
        event(m.event,{run=m.game,id=m.id,reason=m.reason,code=m.code,ms=m.ms,triggered=m.triggered})
        local one=runs[#runs]
        if one and m.event=='thinking' then one.thought=one.thought+1 elseif one and m.reason=='deadline' then one.late=one.late+1 end
    end
    return m
end
service.onFault(function(reason) event('fault',{reason=reason}) end)

-- Every command is looked for before the record lets go of it.
local seen=setmetatable({},{__mode='k'})
local function commands()
    for _,one in ipairs(record.commands) do
        if not seen[one] then
            seen[one]=true
            event('command',{run=G.GAME.jimbopilot,command=one.command or '?',by=one.by or 'saved'})
            if runs[#runs] then runs[#runs].commands=runs[#runs].commands+1 end
        end
    end
end
local read=record.read
function record.read(...) commands(); return read(...) end

local function planned()
    local plan,text=series.plan(),love.filesystem.read(planFile)
    if not plan then event('plan',{file=text}); return end
    local sum=series.sum()
    event('plan',{plan=plan.id,run=plan.run,goal=plan.goal,last=plan.last,won=sum.won,lost=sum.lost,broken=sum.broken,file=text and text:match('([^\n]*)\n*$')})
end
-- What it came to in the end, before it goes.
local drop=series.drop
function series.drop() planned(); return drop() end

-- The result page, the plan, the settings and the game's own notices, each when it changes.
local last,handed={},nil
local function differs(name,value) if last[name]==value then return false end; last[name]=value; return true end
local function look()
    if G.STAGE==G.STAGES.RUN then commands() end
    local result,g=speed.result(),G.GAME
    if differs('result',result) and result then
        runs[#runs].result,runs[#runs].over=result,now()
        event('result',{run=g.jimbopilot,result=result,ante=g.round_resets.ante,round=g.round,best=best(),win_ante=g.win_ante,
            blind=g.blind.config.blind.key or 'none'})
        love.graphics.captureScreenshot('result-'..#runs..'.png')
    end
    local plan=series.plan()
    local sum=plan and series.sum()
    local state=plan and table.concat({plan.id,plan.run,plan.goal,tostring(plan.last),sum.won,sum.lost,sum.broken},' ') or 'none'
    if differs('plan',state) then planned() end
    local notices=G.achievement_notification~=nil or G.E_MANAGER.queues.achievement[1]~=nil
    if differs('notices',notices) then event('notices',{on=notices}) end
    local mode=auto.mode()
    local own=modes[mode]
    local set=table.concat({mode,tostring(auto.kind()),tostring(speed.override),own.gap or '',own.strategy,JimboPilot.advice.strategy,tostring(results.failed)},' ')
    if differs('set',set) then
        event('set',{run=g.jimbopilot,mode=mode,kind=auto.kind(),speed=speed.override or 0,gap=own.gap,strategy=JimboPilot.advice.strategy,unsaved=results.failed})
    end
end

local function clock(s) return ('%d:%02d:%02d'):format(s/3600,s/60%60,s%60) end
local told=0
local function progress(state)
    told=now()
    local lines={os.date('%H:%M:%S')..'  '..state}
    for i,one in ipairs(runs) do
        lines[#lines+1]=('%d  %-12s %-5s %s  %d commands, %d rollouts, %d cut at the limit%s'):format(i,one.deck,one.result or 'plays',clock((one.over or now())-one.at),
            one.commands,one.thought,one.late,i==#runs and not one.result and (', ante %d round %d'):format(G.GAME.round_resets.ante,G.GAME.round) or '')
    end
    kit.save('progress.txt',table.concat(lines,'\n')..'\n')
end

-- Everything that is needed to see why it does not go on. The saved game stays in the profile.
local function stopped(why)
    local p,plan=record.page,guide.plan()
    local lines={why,'lines '..tostring((auto.lines()))..' / '..tostring(select(2,auto.lines())),
        'guidance '..tostring(guide.status)..' / '..tostring(guide.reason)..' / '..tostring(guide.hint),
        'package '..tostring(service.state)..' / '..tostring(service.reason),'step '..tostring(step.status)..' pending '..tostring(step.pending),
        'state '..tostring(G.STATE)..' ante '..G.GAME.round_resets.ante..' round '..G.GAME.round..' seed '..G.GAME.pseudorandom.seed
            ..' deck '..G.GAME.selected_back.effect.center.key,
        'page '..tostring(p and p.n)..' command '..tostring(p and p.command)..' reason '..tostring(p and p.reason)..' counts '..tostring(p and p.counts),
        'plan '..tostring(plan and plan.label)..' ready '..tostring(plan and plan.ready)}
    kit.save('stop.txt',table.concat(lines,'\n')..'\n'); event('stop',{why=why})
    progress('STOPPED '..why); shot('stop')
    error(why)
end

-- It plays until it says itself that it is over. Nobody touches anything.
local function alone(goal)
    handed=now(); event('handed',{kind=auto.kind()}); note('handed over')
    while auto.on() do
        if not auto.running() then stopped('waits for the player: '..tostring((auto.lines()))) end
        if #runs>goal then stopped('one run too many') end
        if now()-kit.began>kit.limit-60 then stopped('out of time') end
        if now()-told>15 then progress('run '..#runs..' of '..goal) end
        coroutine.yield()
    end
    if not speed.result() or #runs~=goal then stopped('ended by itself: '..tostring((auto.lines()))) end
    event('over',{lines=(auto.lines())}); frames(5); shot('over')
    local n,t=#runs,now()
    while now()-t<10 do coroutine.yield(); assert(#runs==n and not auto.on() and speed.result(),'something went on after the end') end
    event('quiet'); progress('over')
end

-- A profile with everything unlocked, by the game's own button.
local function unlocked()
    press(anywhere('profile_select'),function() return anywhere('unlock_all') end); frames(20)
    local own=G.PROFILES[G.SETTINGS.profile]
    for _=1,3 do
        if own.all_unlocked then break end
        input('click',anywhere('unlock_all')); frames(30)
    end
    assert(own.all_unlocked); frames(20)
    press(anywhere('exit_overlay_menu'),function() return not G.OVERLAY_MENU end); frames(20)
    for _,deck in ipairs(G.P_CENTER_POOLS.Back) do assert(deck.unlocked,deck.key) end
end
-- As the player begins one from the menu, on Gold Stake and without a seed.
local function deal(deck)
    G.GAME.viewed_back=Back(assert(G.P_CENTERS[deck],deck))
    G.FUNCS.start_run(nil,{stake=8})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and G.blind_select and speed.ready() end); frames(5)
    wait('connected',kit.connected,95); kit.advised()
end

-- One run in full auto with what it comes with: balanced, 4x and half a second.
function cases.Gold()
    unlocked(); deal('b_red')
    assert(modes.auto.strategy=='balanced' and modes.auto.speed==4 and modes.auto.gap==.5)
    full.on(); alone(1); full.told('本局已打完，自动停止','下一步由你选择')
end

-- One grant for as many runs as there are decks in PROBE_DECKS, in that order. The click that gives it is the last input of
-- all, so the panel stays as large as it is.
function cases.Long()
    local order,n={},1
    for deck in os.getenv('PROBE_DECKS'):gmatch('[%w_]+') do order[#order+1]=deck end
    unlocked()
    function series.draw(list)
        n=n+1; event('draw',{deck=order[n],offered=#list})
        for _,deck in ipairs(list) do if deck.key==order[n] then return deck end end
        error('not on offer: '..tostring(order[n]))
    end
    deal(order[1])
    local click=kit.inPanel
    input('key','F1'); kit.tab(60); frames(2); click(106,169); frames(2)
    while modes.plan.goal~=#order do click(modes.plan.goal>#order and 53 or 119,201); frames(2) end
    click(155,233); frames(2); assert(modes.plan.deck=='random' and modes.plan.rest==3 and modes.series.strategy=='balanced'); shot('plan')
    click(43,169); frames(2); click(141,265); wait('series',function() return auto.kind()=='series' end,5)
    alone(#order); full.told('持续运行结束，已完成 '..#order..'/'..#order..' 局','下一步由你选择')
end
-- The same with a single hand and no discards for every blind, so that it is over in minutes.
function cases.Quick()
    change=function(g,r) r.hands,g.current_round.hands_left,r.discards,g.current_round.discards_left=1,1,0,0 end
    cases.Long()
end

-- One run near its end: by hand, by a single step, in full auto, taken over, left and gone on with in the next client, and
-- full auto to the end.
local part='jimbopilot-part'
local before=love.filesystem.read(part)
before=before and JSON.decode(before)
-- To go on with a saved run unlocks this joker the first time.
G.P_CENTERS.j_throwback.unlocked=true
local function entry()
    local rows=results.entries(); assert(#rows==1,'there are '..#rows..' results'); return rows[1]
end
function cases.Joint()
    local made=record.made
    if not before then
        change=function(g,r)
            r.ante,r.blind_ante,g.dollars=8,8,40
            r.blind_choices.Boss='bl_final_vessel'
            level_up_hand(nil,'High Card',true,999)
        end
        kit.run(8); change=nil; wait('connected',kit.connected,95); kit.advised(); shot('by-hand')
        local function once(how)
            -- While the package thinks, what it advises can still be replaced under the hand.
            wait('final',function() return guide.plan() and guide.plan().ready and not guide.more() end,20)
            local n=kit.count.page; how(); kit.onward(n); kit.advised(); full.calm(); assert(not kit.over(),'over too early')
        end
        once(kit.byHand); assert(record.made.player>0 and record.made.step==0)
        once(kit.byKey); assert(record.made.step>0 and record.made.auto==0)
        full.setting(2,4); full.on(); shot('full-auto')
        local function card() return G.STATE==G.STATES.SELECTING_HAND and G.hand.cards[1] or G.STATE==G.STATES.SHOP and G.shop_jokers and G.shop_jokers.cards[1] end
        wait('between two actions',function() assert(not kit.over(),'over too early'); return record.made.auto>1 and not step.busy() and card() and guide.plan() and guide.plan().ready end,180)
        kit.toggle(card()); assert(not auto.on()); full.told('你已接管，自动停止','按 F6 重新开启'); shot('taken-over')
        local player=record.made.player
        full.quiet(3,'taken over'); once(kit.byHand); assert(record.made.player>player)
        made=record.made; local one=entry()
        assert(tally.kind(one)=='mixed' and not one.result)
        for by,n in pairs(made) do assert((one.made[by] or 0)==n,by) end
        wait('saved',function() local text=not G.FILE_HANDLER.run and get_compressed('1/save.jkr'); return text and text:find(one.id,1,true) end,60)
        love.filesystem.write(part,JSON.encode{id=one.id,made=one.made}); kit.save('again','2'); event('left'); return
    end
    local one=entry(); assert(one.id==before.id and not one.result)
    press(anywhere('setup_run'),function() return anywhere('start_setup_run') end); frames(20)
    local node=G.OVERLAY_MENU:get_UIE_by_ID('tab_but_'..localize('b_continue'))
    if node and not node.config.chosen then press(node,function() return node.config.chosen end); frames(20) end
    local was=G.GAME
    press(anywhere('start_setup_run'),function() return G.screenwipe or G.GAME~=was end)
    wait('goes on',function() return G.GAME~=was and G.STAGE==G.STAGES.RUN and not G.screenwipe and speed.ready() end,60)
    assert(G.GAME.jimbopilot==before.id and not auto.on()); wait('connected',kit.connected,95); kit.advised()
    assert(record.page.counts and not record.page.reason,'the counts were lost: '..tostring(record.page.reason)); full.quiet(3,'after the restart')
    full.setting(.5,4); full.on(); alone(1); full.told('本局已打完，自动停止','下一步由你选择')
    one=entry(); assert(one.id==before.id and one.result=='win' and tally.kind(one)=='mixed'); note('entry',JSON.encode(one.made),one.decisions)
    love.filesystem.remove(part)
end

local update=love.update
function love.update(dt) update(dt); look() end
