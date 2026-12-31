-- Only loaded in isolated clients. The route is fixed before any game state exists.
local mode,route=os.getenv('PROBE_MODE'),os.getenv('PROBE_ROUTE')
local probe=os.getenv('HOME')..'/probe/'
if route=='W' then return dofile(probe..'window.lua') end
local dir=os.getenv('HOME')..'/evidence/'
local obs=assert(loadfile(probe..'observe.lua'))(dir)
local now=love.timer.getTime
local log=assert(io.open(dir..'timing','w'))
local function note(...)
    log:write(('%.6f'):format(now()))
    for i=1,select('#',...) do log:write('\t',tostring(select(i,...))) end
    log:write('\n'); log:flush()
end
local done=false
local function finish(reason)
    if done then return end
    done=true
    obs.finish()
    local f=assert(io.open(dir..'result','w')); f:write(reason or 'ok'); f:close()
    love.event.quit()
end
local fps=tonumber(os.getenv('PROBE_FPS'))
local native=tonumber(os.getenv('PROBE_NATIVE'))
local F=G.FUNCS
local function fixture()
    local g=G.GAME; local r=g.round_resets
    if route=='M' then
        r.ante=8; r.blind_ante=8; r.blind_choices.Boss='bl_final_vessel'; r.blind_tags.Big='tag_investment'
        g.dollars=40
        level_up_hand(nil,'High Card',true,199)
        add_joker('j_half','polychrome',true)
        for _,k in ipairs({'j_hanging_chad','j_bloodstone','j_certificate','j_juggler','c_cryptid','c_sun'}) do add_joker(k,nil,true) end
    elseif route=='L' then
        r.blind_choices.Boss='bl_psychic'; r.blind_tags.Small='tag_investment'; r.blind_tags.Big='tag_double'
    end
end
local paths={
    M={'select','copy','move','discard','sun','jmove','play','cash','sell','sell2','buy','reroll','open','pick','open2','pass','leave','skip','boss','win'},
    L={'skip','skip','boss','single','single','single','lose'},
    U={}, T={'select','discard','single'}, X={'select','discard','single','discard','single','restart','select','discard'}
}
local path=paths[route]
local index,ready,issued,frame,frames,peak,started,startedRun=0,nil,now(),0,0,0,false,false
local target,last,oldN,slot
local stable=0
local function blindbox()
    local n=G.GAME.blind_on_deck
    return n and G.blind_select_opts and G.blind_select_opts[n:lower()]
end
local function gate(k,c)
    local e={config={ref_table=c}}
    if k=='can_buy_and_use' then e.UIBox={states={}} end
    F[k](e)
    return e.config.button and e
end
local function cash()
    if G.round_eval then for _,box in ipairs(G.I.UIBOX) do
        local e=box:get_UIE_by_ID('cash_out_button'); if e and e.config.button then return e end
    end end
end
local function state()
    for k,v in pairs(G.STATES) do if v==G.STATE then return k end end
end
local function available()
    local a={}
    local function add(k,v) if v then a[#a+1]=k end end
    local b=G.blind_select and blindbox()
    if b then
        add('select',b:get_UIE_by_ID('select_blind_button').config.button)
        local tag=b:get_UIE_by_ID('tag_'..G.GAME.blind_on_deck)
        add('skip',tag and tag.children[2].config.button)
    end
    if G.OVERLAY_MENU then return '' end
    -- Area snapshots bind every slot to its actual card identity. Keep choice
    -- availability separate from the button enabled for the current selection.
    local h=G.hand
    if G.STATE==G.STATES.SELECTING_HAND then
        add('play',G.GAME.current_round.hands_left>0 and not G.GAME.blind.block_play)
        add('discard',G.GAME.current_round.discards_left>0)
        if G.buttons and G.buttons.states.visible then
            add('submit_play',G.buttons:get_UIE_by_ID('play_button').config.button)
            add('submit_discard',G.buttons:get_UIE_by_ID('discard_button').config.button)
        end
    end
    if h and h.cards then
        for i,c in ipairs(h.cards) do
            add('move_hand'..i,#h.cards>1 and c.states.drag.can)
            add('unmark'..i,c.highlighted and not c.ability.forced_selection)
            add('mark'..i,not c.highlighted and h:can_highlight(c) and #h.highlighted<h.config.highlighted_limit)
        end
    end
    for i,c in ipairs(G.jokers.cards) do
        add('move_joker'..i,#G.jokers.cards>1 and c.states.drag.can)
        add('sell'..i,gate('can_sell_card',c))
    end
    for i,c in ipairs(G.consumeables.cards) do
        add('sell_item'..i,gate('can_sell_card',c))
        add('use_item'..i,gate('can_use_consumeable',c))
    end
    add('cash',cash())
    if G.STATE==G.STATES.SHOP then
        add('reroll',gate('can_reroll'))
        add('leave',G.shop:get_UIE_by_ID('next_round_button').config.button)
        for i,c in ipairs(G.shop_jokers.cards) do
            -- check_for_buy_space itself queues an alert on failure. Read its
            -- capacity condition without adding presentation events to the run.
            local area=c.ability.set=='Joker' and G.jokers or c.ability.consumeable and G.consumeables
            local space=not area or #area.cards+1+c.ability.extra_slots_used<=area.config.card_limit+c.ability.card_limit
            add('buy'..i,space and gate('can_buy',c))
            if c.ability.consumeable then add('buy_use'..i,gate('can_buy_and_use',c)) end
        end
        for i,c in ipairs(G.shop_vouchers.cards) do
            local e=gate('can_redeem',c)
            note('voucher',index,i,c.config.center.key,c.cost,G.GAME.dollars,e and e.config.button)
            add('redeem'..i,e)
        end
        for i,c in ipairs(G.shop_booster.cards) do add('open'..i,gate('can_open',c)) end
    end
    if G.pack_cards and G.pack_cards.cards then
        add('skip_pack',gate('can_skip_booster'))
        for i,c in ipairs(G.pack_cards.cards) do
            add('pick'..i,gate(c.ability.consumeable and 'can_use_consumeable' or 'can_select_card',c))
        end
    end
    return table.concat(a,',')
end
local function submit(name)
    local g=G.GAME; local h=G.hand; local j=G.jokers
    oldN=g.current_round.hands_left
    target=nil; slot=nil
    local function mark(c)
        h:add_to_highlighted(c,true); assert(c.highlighted); obs.emit('highlight',c)
    end
    local function click(k,c)
        target=c; local e=assert(gate(k,c),'disabled '..k)
        obs.emit('action',index,name,c,obs.ids(h.highlighted),e.config.button)
        assert(F[e.config.button](e)~=false,'refused '..k)
    end
    if name=='select' or name=='boss' or name=='skip' then
        local box=assert(blindbox()); local n=g.blind_on_deck
        if name=='boss' then assert(n=='Boss') end
        local e=name=='skip' and box:get_UIE_by_ID('tag_'..n).children[2] or box:get_UIE_by_ID('select_blind_button')
        assert(e.config.button==(name=='skip' and 'skip_blind' or 'select_blind'))
        target=n; obs.emit('action',index,name,n,e.config.button); F[e.config.button](e)
    elseif name=='move' or name=='jmove' then
        local a=name=='move' and h or j; local from=1
        if a==h then
            from=nil
            for i,x in ipairs(a.cards) do for n,y in ipairs(a.cards) do
                if i<n and x.base.value==y.base.value and x.base.suit==y.base.suit then from=i; break end
            end; if from then break end end
        end
        if #a.highlighted>0 then obs.emit('clear',obs.ids(a.highlighted)); a:unhighlight_all() end
        target=table.remove(a.cards,assert(from)); slot=a; table.insert(a.cards,target); a:set_ranks(); a:align_cards()
        obs.emit('action',index,name,target,from,#a.cards)
    elseif name=='copy' or name=='sun' then
        mark(h.cards[1]); if name=='sun' then mark(h.cards[2]); mark(h.cards[3]) end
        local c=G.consumeables.cards[1]; assert(c.config.center.key==(name=='copy' and 'c_cryptid' or 'c_sun')); click('can_use_consumeable',c)
    elseif name=='discard' then
        oldN=g.current_round.discards_left; mark(h.cards[#h.cards]); mark(h.cards[#h.cards-1]); mark(h.cards[#h.cards-2]); click('can_discard')
    elseif name=='single' or name=='play' or name=='lose' or name=='win' then
        mark(h.cards[1]); click('can_play')
    elseif name=='cash' then
        local e=assert(cash()); assert(e.config.button=='cash_out'); obs.emit('action',index,name,g.current_round.dollars); F.cash_out(e)
    elseif name=='sell' or name=='sell2' then
        local key=name=='sell' and 'j_juggler' or 'j_certificate'
        for _,c in ipairs(j.cards) do if c.config.center.key==key then click('can_sell_card',c); break end end; assert(target)
    elseif name=='buy' then click('can_buy',G.shop_jokers.cards[1])
    elseif name=='reroll' then slot=G.shop_jokers.cards[1]; click('can_reroll')
    elseif name=='open' or name=='open2' then click('can_open',G.shop_booster.cards[1])
    elseif name=='pick' then
        local c=G.pack_cards.cards[1]; assert(c.ability.set=='Joker'); click('can_select_card',c)
    elseif name=='pass' then click('can_skip_booster')
    elseif name=='leave' then obs.emit('action',index,name); F.toggle_shop()
    elseif name=='restart' then obs.emit('action',index,name); F.start_run(nil,{stake=1,seed=os.getenv('PROBE_SEED')})
    else error(name) end
end
local function settled()
    local g=G.GAME; local s=G.STATES; local t=G.STATE; local a=last
    if a=='win' or a=='lose' then
        -- The overlay pauses run events but unlocks its own controls on UPTIME.
        return G.OVERLAY_MENU and G.SETTINGS.paused and not G.CONTROLLER.locked and not G.CONTROLLER.lock_input
            and not G.CONTROLLER.locks.frame_set and not G.CONTROLLER.locks.frame
            and (a=='win' and g.won and g.win_notified or a=='lose' and t==s.GAME_OVER)
    end
    if G.SETTINGS.paused or G.OVERLAY_MENU or G.screenwipe or G.CONTROLLER.locked or G.CONTROLLER.lock_input or (g.STOP_USE or 0)>0 or not G.STATE_COMPLETE then return false end
    -- This build keeps the background spin interpolator alive for the entire run.
    for _,q in pairs(G.E_MANAGER.queues) do for _,e in ipairs(q) do
        local src=debug.getinfo(e.func,'S')
        if e.blocking or src.linedefined~=2360 or not src.short_src:match('game.lua$') then return false end
    end end
    if not a or a=='leave' or a=='restart' or a=='skip' then return t==s.BLIND_SELECT and G.blind_select and blindbox() and (a~='skip' or g.blind_on_deck~=target) end
    if a=='play' then return t==s.ROUND_EVAL and cash() and cash().config.button end
    if a=='open' or a=='open2' then return G.pack_cards and G.pack_cards.cards and #G.pack_cards.cards>0 and gate('can_skip_booster') end
    if a=='move' or a=='jmove' then return slot.cards[#slot.cards]==target end
    if a=='select' or a=='boss' or a=='copy' or a=='sun' or a=='discard' or a=='single' then
        if t~=s.SELECTING_HAND or #G.hand.cards==0 or (a~='copy' and #G.hand.highlighted~=0) then return false end
        if a=='discard' then return g.current_round.discards_left==oldN-1 end
        if a=='single' then return g.current_round.hands_left==oldN-1 end
        if target and type(target)=='table' then return target.area~=G.consumeables end
        return true
    end
    if t~=s.SHOP or not G.shop or not G.shop_jokers then return false end
    if a=='sell' or a=='sell2' then return target.area~=G.jokers end
    if a=='buy' then return target.area==G.jokers or target.area==G.consumeables end
    if a=='pick' or a=='pass' then return not G.booster_pack and (not G.pack_cards or not G.pack_cards.cards) and (a=='pass' or target.area==G.jokers) end
    if a=='reroll' then return G.shop_jokers.cards[1]~=slot end
    return true
end
local speed, sequence, cursor, changed, pending, expected
local nextClick, clickedAt = 0
local function clickSpeed(choice)
    local selected = choice == 'native' and not speed.override or speed.override == choice
    if selected and not speed.pending then
        if clickedAt and now()-clickedAt < .35 then return false end
        note('selected',choice,speed.current(),G.SETTINGS.GAMESPEED)
        assert(speed.current()==(choice=='native' and native or choice))
        clickedAt=nil
        return true
    end
    if not clickedAt then
        nextClick=nextClick+1
        local file=assert(io.open(dir..'click'..nextClick,'w'))
        file:write(JSON.encode({choice=choice,DISPLAY=os.getenv('DISPLAY'),XAUTHORITY=os.getenv('XAUTHORITY')}))
        file:close()
        clickedAt=now()
    end
    return false
end
local function invalid()
    local override,waiting=speed.override,speed.pending
    for _,v in ipairs({0,-1,0.5,1.5,2,3,8,16,32,'bad','4',false,math.huge,-math.huge,0/0}) do
        assert(not speed.request(v) and override==speed.override and waiting==speed.pending)
        note('rejected',v,speed.current(),speed.pending)
    end
    assert(not speed.request(nil) and override==speed.override and waiting==speed.pending)
end
local callbackAt, stalled, restart
local menuStage = 'playing'
local function victoryMenu(dt)
    if not G.GAME.win_notified or G.STATE~=G.STATES.ROUND_EVAL then return end
    local overlay,controller=G.OVERLAY_MENU,G.CONTROLLER
    if menuStage=='playing' then
        assert(not overlay and not G.SETTINGS.paused and speed.current()==4)
        note('before-menu',speed.current())
        controller:key_press_update('escape',dt)
        menuStage='paused'
    elseif menuStage=='paused' then
        assert(overlay and G.SETTINGS.paused and not overlay.config.no_esc and speed.current()==4)
        if not controller.locked and not controller.lock_input and not controller.locks.frame then
            note('ordinary-menu',speed.current(),overlay.config.no_esc)
            controller:key_press_update('escape',dt)
            assert(not G.SETTINGS.paused and not G.OVERLAY_MENU and speed.current()==4)
            note('resumed',speed.current())
            menuStage='resumed'
        end
    elseif not overlay then
        assert(speed.current()==4)
    end
end
local function verifySwitch()
    local want
    if mode=='X' and index==2 and G.STATE==G.STATES.DRAW_TO_HAND then want=4
    elseif mode=='X' and index==3 and G.STATE==G.STATES.HAND_PLAYED then want='native'
    elseif mode=='X' and index==4 and G.STATE==G.STATES.DRAW_TO_HAND then want=4
    elseif mode=='Q' and index==7 and G.STATE==G.STATES.ROUND_EVAL then want='native' end
    if want and changed~=index then
        changed=index
        pending=speed.current()
        assert(speed.request(want) and speed.pending==want and speed.current()==pending)
        invalid()
        if index==4 then
            speed.restore()
            assert(not speed.pending and not speed.override)
            note('cancel',index,state(),speed.current())
            pending=nil
        else
            expected=want=='native' and native or want
            note('queued',index,state(),pending,want,G.CONTROLLER.locked,not not cash())
            love.graphics.captureScreenshot('queued'..index..'.png')
        end
    end
    if pending then
        local safe=not not settled()
        note('gate',index,state(),G.CONTROLLER.locked,G.CONTROLLER.lock_input,not not cash(),safe,speed.current(),speed.pending)
        if speed.pending then assert(speed.current()==pending)
        else
            assert(safe and speed.current()==expected,'early speed switch')
            note('applied',index,expected,state(),not not cash())
            pending=nil
        end
    end
end
local function step(dt)
    frame=frame+1
    if not started then
        if G.STATE~=G.STATES.MENU or G.screenwipe or not G.MAIN_MENU_UI then return end
        started=true; G.FPS_CAP=fps; love.window.updateMode(640,360,{fullscreen=false,vsync=0}); love.resize(640,360)
        local major,minor=love.getVersion()
        note('environment',G.VERSION,SMODS.version,major..'.'..minor,G.SETTINGS.GAMESPEED,G.FPS_CAP)
        assert(G.SETTINGS.GAMESPEED==native)
        if mode~='R' then
            speed=assert(JimboPilot.speed)
            note('runtime',SMODS.Mods.Lovely.version,love.system.getOS(),jit.arch,speed.supported)
            assert(speed.supported==(route~='U') and not speed.override and not speed.pending)
            sequence=mode=='X' and {1,'native',4,1} or {tonumber(mode) or 4}
            cursor=1
        end
        local start=Game.start_run
        function Game:start_run(args) start(self,args); fixture() end
        obs.setup(); F.start_run(nil,{stake=1,seed=os.getenv('PROBE_SEED')}); issued=now(); return
    end
    if G.STAGE~=G.STAGES.RUN then return end
    if now()-issued>80 then return finish('timeout '..index..' '..tostring(last)..' '..tostring(state())..' '..obs.pending()) end
    if frame%fps==0 then note('watch',index,last,state(),G.CONTROLLER.locked,G.CONTROLLER.lock_input,G.GAME.STOP_USE,G.STATE_COMPLETE,obs.pending()) end
    if mode=='X' or mode=='Q' then verifySwitch() end
    if mode=='E' then victoryMenu(dt) end
    if index>0 and not ready then
        note('frame',index,love.timer.getDelta(),dt,G.SPEEDFACTOR)
        if mode=='1' or mode=='4' then
            assert(G.SETTINGS.GAMESPEED==native)
            if not G.SETTINGS.paused then assert(speed.override==tonumber(mode)) end
            if not G.SETTINGS.paused and not G.screenwipe then
                assert(G.SPEEDFACTOR==tonumber(mode)+math.max(0,math.abs(G.ACC)-2), 'unexpected game clock')
            end
        end
        if route=='T' and index==2 and not stalled and G.STATE==G.STATES.DRAW_TO_HAND then
            stalled=true; love.timer.sleep(.26); note('stall',index)
        end
    end
    if not settled() then stable=0; return end
    stable=stable+1; if stable<3 then return end
    if not ready then
        ready=now()
        if not startedRun then obs.start(); startedRun=true end
        note('ready',index,last or 'init',state(),ready-issued,frame-frames,G.SETTINGS.GAMESPEED,speed and speed.current() or native,peak,G.GAME.chips,G.GAME.dollars)
        if mode=='V' and index==8 then
            -- Single-variable comparator control: deny just the voucher on
            -- the private gate query, without changing inventory or balance.
            local voucher=assert(G.shop_vouchers.cards[1])
            assert(voucher.config.center.key=='v_blank' and gate('can_redeem',voucher))
            local redeem=F.can_redeem
            F.can_redeem=function(e)
                redeem(e)
                if e.config.ref_table==voucher then e.config.button=nil end
            end
            local targets=available()
            F.can_redeem=redeem
            obs.snapshot(index,last,targets)
        else
            obs.snapshot(index,last or 'init',available())
        end
        if (mode=='X' or mode=='Q') and index>0 then
            local wanted=mode=='Q' and (index<7 and 4 or 2) or ({1,4,2,2,2,2,2,2})[index]
            assert(speed.current()==wanted and not speed.pending and G.SETTINGS.GAMESPEED==2)
            if mode=='X' and index==5 then assert(changed==4 and not speed.override) end
        end
        if route=='U' then
            assert(G.GAME.round_resets.hands==5 and JimboPilot.guidance.status=='模组未验证')
            for _,v in ipairs({1,4}) do
                local accepted=speed.request(v)
                note('extra-rule',G.GAME.round_resets.hands,JimboPilot.guidance.status,v,accepted,speed.current(),speed.pending)
                assert(not accepted and not speed.override and not speed.pending and speed.current()==native)
            end
            love.graphics.captureScreenshot('unsupported.png')
            return
        end
        if not path[index+1] then
            if route=='T' then assert(stalled and callbackAt) end
            if mode=='E' then
                assert(menuStage=='resumed' and G.OVERLAY_MENU.config.no_esc and G.GAME.won)
                note('victory',speed.current(),G.OVERLAY_MENU.config.no_esc)
            end
            if speed and (last=='win' or last=='lose') then assert(not speed.override and not speed.pending) end
            if mode=='Q' then assert(changed==7) end
            if mode~='X' then return finish() end
        end
        if mode=='X' and index==0 then invalid() end
    end
    if route=='U' then return finish() end
    if index==0 and sequence and sequence[cursor] then
        if clickSpeed(sequence[cursor]) then cursor=cursor+1 end
        return
    end
    if not path[index+1] then
        if not restart then
            if not clickSpeed(4) then return end
            G:save_settings(); G:save_progress(); restart=now(); return
        end
        if now()-restart>1 then return finish() end
        return
    end
    index=index+1; last=path[index]; stable=0; frames=frame; peak=0
    note('submit',index,last,now()-ready,G.SETTINGS.GAMESPEED,speed and speed.current() or native)
    ready=nil; issued=now(); submit(last)
    if route=='T' and index==2 then
        G.E_MANAGER:add_event(Event({trigger='after',timer='REAL',delay=.25,func=function()
            callbackAt=now(); note('delayed',index,callbackAt-issued); obs.emit('delayed',index,state()); return true
        end}))
    end
end
local update=love.update
function love.update(dt)
    update(dt)
    if not done then
        peak=math.max(peak,dt)
        local ok,reason=xpcall(function() step(dt) end,debug.traceback)
        if not ok then finish(reason) end
    end
end
