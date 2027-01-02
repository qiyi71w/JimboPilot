-- Mounted only by tests/launch.py in a disposable client profile. Every page
-- comes from a live table; the suggestions sent back move the game along.
local mode,fps=os.getenv('PROBE_MODE'),tonumber(os.getenv('PROBE_FPS'))
local case,stake=mode:match('^(%a+)([1-8])$')
stake=tonumber(stake)
local guide,speed,step,page=JimboPilot.guidance,JimboPilot.speed,JimboPilot.step,JimboPilot.page
local null=page.null
local dir,now=os.getenv('HOME')..'/evidence/',love.timer.getTime
local log,pages=assert(io.open(dir..'timing','w')),assert(io.open(dir..'pages.jsonl','w'))
local seq,frame,clicks,requests=0,0,0,{}
local function note(...)
    seq=seq+1
    log:write(seq,'\t',frame,'\t',now())
    for i=1,select('#',...) do log:write('\t',tostring(select(i,...))) end
    log:write('\n'); log:flush()
end
local function save(name,text)
    local f=assert(io.open(dir..name,'w')); f:write(text); f:close()
end
local function frames(n) for i=1,n do coroutine.yield() end end
local function wait(label,test)
    local start=now()
    while not test() do
        assert(now()-start<(label=='menu' and 80 or 40),'timeout '..label..' '..tostring(guide.status))
        coroutine.yield()
    end
    note(label,G.STATE,guide.status,step.status,speed.current())
end
local function shot(label)
    note('capture',label); love.graphics.captureScreenshot(label..'.png'); frames(2)
end
local center,windowInput=assert(loadfile(os.getenv('HOME')..'/probe/window_input.lua'))(save,wait,frames)
local function input(target)
    local key,x,y=type(target)=='string',0,0
    if not key then x,y=center(target) end
    clicks=clicks+1
    windowInput(clicks,{choice=key and target or 'click',action=key and 'key' or 'click',x=x,y=y,step=true,hold=.07})
end

-- Names that belong to the game's own bookkeeping or to its random state.
local private={seed=true,hashed_seed=true,pseudorandom=true,rng=true,sort_id=true,ID=true,unique_val=true,
    playing_card=true,played_this_ante=true,wheel_flipped=true,facing=true,times_played=true,hands_played_at_create=true,
    played=true,loyalty_missed=true}
local function inspect(value,inHands)
    if type(value)~='table' then return end
    for k,v in pairs(value) do
        assert(not private[k] or inHands and k=='played','private field '..tostring(k))
        inspect(v,inHands or k=='hands')
    end
end
local function shape(slot,names)
    local count=0
    for k in pairs(slot) do count=count+1; assert(names:find(k,1,true),'extra '..k) end
    assert(count==select(2,names:gsub('%S+','')),'missing field')
end
local function source(view,reply)
    local text=page.encode(view)
    requests[#requests+1]={view=view,reply=reply,text=text}
    note('request',#requests,view.state,view.blind_on_deck,view.round)
    pages:write('{"label":',JSON.encode(case..#requests),',"visible":',text,'}\n'); pages:flush()
    inspect(view)
    local down={hand=0,jokers=0}
    for _,card in ipairs(view.hand) do
        if card.unknown then shape(card,'unknown highlighted forced_selection'); down.hand=down.hand+1 end
    end
    for _,card in ipairs(view.jokers) do if card.unknown then shape(card,'unknown'); down.jokers=down.jokers+1 end end
    assert(#view.unseen.cards==view.unseen.draw+view.unseen.discarded+down.hand and #view.hidden_jokers==down.jokers)
    assert((view.pack_choices==null)==(not view.state:match('_PACK$')))
end
local function latest() return requests[#requests] end
local function refresh()
    local count=#requests
    guide.analyze()
    wait('fresh',function() return #requests>count end)
    return latest()
end
local function go(action,state)
    local req=latest()
    if action.kind=='select' or action.kind=='skip' then action.blind=req.view.blind_on_deck end
    assert(req.reply{protocol=1,revision=1,action=action},action.kind..' refused: '..tostring(guide.status))
    note('suggest',action.kind,guide.plan() and guide.plan().label)
    frames(4)
    input('F9')
    wait(state,function() return latest()~=req and speed.ready() end)
    assert(latest().view.state==state,'arrived at '..latest().view.state)
    return latest().view
end

local decks={'b_plasma','b_abandoned','b_green','b_erratic','b_painted','b_black','b_zodiac','b_red'}
local function begin(fixture)
    local start=Game.start_run
    function Game:start_run(args)
        start(self,args)
        local g=G.GAME
        g.dollars=200; level_up_hand(nil,'High Card',true,199)
        if fixture then fixture(g,g.round_resets) end
    end
    G.GAME.viewed_back=Back(G.P_CENTERS[case=='Route' and decks[stake] or 'b_red'])
    G.FUNCS.start_run(nil,{stake=stake,seed=os.getenv('PROBE_SEED')})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and speed.ready() end)
    assert(speed.request(4))
    guide.setSource(source)
    wait('first request',function() return requests[1] end)
    return requests[1].view
end
local function toBoss(key)
    return function(_,r)
        r.blind_choices.Boss=key
        r.blind_states={Small='Skipped',Big='Skipped',Boss='Select'}
    end
end
local function win(play)
    local v=go({kind='play',cards=play or {1}},'ROUND_EVAL')
    assert(#v.hand==0 and v.round_dollars==G.GAME.current_round.dollars)
    return v
end

local function route()
    local stock={{'p_arcana_normal_1','p_celestial_jumbo_1'},{'p_spectral_normal_1','p_standard_mega_1'},
        {'p_buffoon_normal_1','p_arcana_mega_2'}}
    local names={arcana='TAROT_PACK',celestial='PLANET_PACK',spectral='SPECTRAL_PACK',standard='STANDARD_PACK',
        buffoon='BUFFOON_PACK'}
    local v=begin(function(_,r) r.blind_choices.Boss='bl_manacle' end)
    local rules=v.modifiers
    assert(v.stake==stake and v.back==decks[stake] and v.voucher==null and v.blind_tags.Small~=null)
    assert((rules['no_blind_reward.Small'] or false)==(stake>=2) and (rules.scaling or 1)==(stake>=6 and 3 or stake>=3 and 2 or 1))
    for field,least in pairs({enable_eternals_in_shop=4,enable_perishables_in_shop=7,enable_rentals_in_shop=8}) do
        assert((rules[field] or false)==(stake>=least),field)
    end
    assert(stake>1 or requests[1].text:find('"modifiers":{}',1,true),'White Stake has no modifiers')
    assert(#v.locked>0,'a fresh profile has locked cards')
    for i,slot in ipairs({'Small','Big','Boss'}) do
        v=go({kind='select'},'SELECTING_HAND')
        assert(v.blind_on_deck==slot and v.blind_states[slot]=='Current' and v.blind.chips==G.GAME.blind.chips)
        assert(v.last_blind_boss==(slot=='Boss') and (v.voucher==null)==(i==1),'voucher before the first shop')
        v=go({kind='discard',cards={2,1}},'SELECTING_HAND')
        assert(#v.discard==2 and v.unseen.discarded==0 and v.unseen.draw==#G.deck.cards)
        v=win()
        assert(v.blind_states[slot]=='Defeated' and (v.voucher==null)==(slot~='Big'))
        G.GAME.current_round.used_packs={stock[i][1],stock[i][2]}
        v=go({kind='cash'},'SHOP')
        assert(#v.shop_booster==2 and v.used_packs[1]==stock[i][1] and v.used_packs[2]==stock[i][2])
        assert(#v.shop_vouchers==1 and v.voucher==v.shop_vouchers[1].key)
        for j=1,2 do
            local kind=stock[i][j]:match('^p_(%l+)_')
            v=go({kind='open',slot=1},names[kind])
            assert(v.pack_interrupt=='SHOP' and v.pack_choices==(stock[i][j]:find('mega') and 2 or 1) and v.pack_size==#v.pack_cards)
            assert((#v.hand>0)==(kind=='arcana' or kind=='spectral'))
            if kind=='standard' then
                v=go({kind='pick',slot=1},'STANDARD_PACK')
                assert(v.pack_choices==1 and #v.pack_cards==v.pack_size-1)
            end
            shot(kind)
            v=go({kind='pass'},'SHOP')
            assert(v.pack_choices==null and v.used_packs[j]=='USED' and #v.shop_booster==2-j)
        end
        v=go({kind='leave'},'BLIND_SELECT')
    end
    assert(v.ante==2 and v.blind_on_deck=='Small' and v.voucher~=null)
end

-- Deal what is hidden anew, with the game's own marks and numbers scrambled.
-- The places keep what the player sees of them.
local function disturbed()
    local world,moved={},0
    local function twin(card,place)
        local a=setmetatable({played_this_ante=math.random(2)==1,wheel_flipped=place.ability.wheel_flipped or false,
            forced_selection=place.ability.forced_selection or false},{__index=function(_,k)
                if k~='wheel_flipped' and k~='forced_selection' then return card.ability[k] end
            end})
        return setmetatable({ability=a,facing=place.facing,sprite_facing=place.sprite_facing,sort_id=-math.random(1e6),
            ID=-math.random(1e6),unique_val=math.random(),playing_card=math.random(1e6)},{__index=card})
    end
    local function deal(names,hidden)
        local pool={}
        for _,name in ipairs(names) do
            for _,card in ipairs(G[name].cards) do if hidden(name,card) then pool[#pool+1]=card end end
        end
        for i=#pool,2,-1 do local j=math.random(i); pool[i],pool[j]=pool[j],pool[i] end
        for _,name in ipairs(names) do
            local area,places={cards={},highlighted={},config=G[name].config},{}
            for i,place in ipairs(G[name].cards) do
                local card=hidden(name,place) and table.remove(pool) or place
                if card~=place then moved=moved+1 end
                area.cards[i]=twin(card,place); places[place]=area.cards[i]
            end
            for i,card in ipairs(G[name].highlighted or {}) do area.highlighted[i]=places[card] end
            world[name]=area
        end
    end
    deal({'deck','hand','discard'},function(name,card)
        return name=='deck' or name=='hand' and card.facing=='back' or name=='discard' and card.ability.wheel_flipped
    end)
    deal({'jokers'},function(_,card) return card.facing=='back' end)
    return world,moved
end
local phases={SELECTING_HAND='hand',TAROT_PACK='pack',SPECTRAL_PACK='pack'}
local function reread(world)
    local own={}
    for name,area in pairs(world) do own[name],G[name]=G[name],area end
    local ok,view=pcall(page.read,phases[latest().view.state])
    for name,area in pairs(own) do G[name]=area end
    assert(ok,view)
    return page.encode(view)
end
local total=0
local function masked(label)
    local text,all=refresh().text,0
    for i=1,40 do
        local world,moved=disturbed()
        all=all+moved
        assert(reread(world)==text,'the page tells what is hidden: '..label)
    end
    assert(all>40)
    total=total+40
    note('masked',label,40,all,#text)
end
local function house()
    begin(toBoss('bl_house'))
    local v=go({kind='select'},'SELECTING_HAND')
    for _,card in ipairs(v.hand) do assert(card.unknown and card.highlighted==false and card.forced_selection==false) end
    assert(#v.unseen.cards==52 and v.unseen.draw==44 and v.unseen.discarded==0)
    shot('house'); masked('all face down')
    local a,b=G.hand.cards[1],G.hand.cards[2]
    v=go({kind='discard',cards={1,2}},'SELECTING_HAND')
    assert(a.area==G.discard and b.area==G.discard and v.unseen.discarded==2 and #v.discard==0 and v.unseen.draw==42)
    masked('discarded face down')
    level_up_hand(nil,'High Card',true,-199)
    input(G.hand.cards[1]); wait('selected',function() return latest().view.hand[1].highlighted==1 end)
    assert(latest().view.hand[1].unknown)
    v=go({kind='play',cards={1}},'SELECTING_HAND')
    assert(#v.discard==1 and v.unseen.discarded==2,'a played card was turned over')
    masked('one shown'); shot('house-later')
    -- The same comparison must notice a card the player has seen.
    local world=disturbed()
    for _,card in ipairs(world.discard.cards) do
        if not card.ability.wheel_flipped then card.config={center=G.P_CENTERS.m_gold} end
    end
    assert(reread(world)~=latest().text)
end
local function acorn()
    begin(function(g,r)
        toBoss('bl_final_acorn')(g,r)
        for _,key in ipairs({'j_joker','j_loyalty_card','j_idol','j_todo_list'}) do add_joker(key,nil,true) end
    end)
    local v=go({kind='select'},'SELECTING_HAND')
    assert(#v.jokers==4 and #v.hidden_jokers==4 and v.idol_card and not v.mail_card)
    for _,card in ipairs(v.hidden_jokers) do assert(card.key and card.ability.set=='Joker') end
    shot('acorn'); masked('jokers face down')
end
local function bell()
    begin(toBoss('bl_final_bell'))
    local v=go({kind='select'},'SELECTING_HAND')
    local forced
    for i,card in ipairs(v.hand) do
        assert(card.ability.forced_selection==(card.highlighted==1))
        if card.ability.forced_selection then assert(not forced); forced=i end
    end
    assert(forced); shot('bell')
    local other=forced==1 and 2 or 1
    input(G.hand.cards[other]); wait('second',function() return latest().view.hand[other].highlighted==2 end)
    v=latest().view
    assert(v.hand[forced].highlighted==1 and not v.hand[other].ability.forced_selection)
end
-- The tag's own card is a second one beside this ante's offer.
local function vouchers()
    local v=begin(function(_,r) r.blind_tags.Small='tag_voucher'; r.blind_choices.Boss='bl_manacle' end)
    assert(v.blind_tags.Small=='tag_voucher')
    v=go({kind='skip'},'BLIND_SELECT')
    assert(v.tag_info[1].key=='tag_voucher' and not v.tag_info[1].triggered)
    go({kind='select'},'SELECTING_HAND'); win()
    v=go({kind='cash'},'SHOP')
    local own=G.GAME.current_round.voucher[1]
    assert(#v.shop_vouchers==2 and v.shop_vouchers[1].key~=v.shop_vouchers[2].key and v.voucher==own)
    shot('vouchers')
    if case~='VoucherBoth' then
        local target
        for _,card in ipairs(G.shop_vouchers.cards) do
            if (card.config.center.key==own)==(case=='VoucherOwn') then target=card end
        end
        local count=#requests
        G.FUNCS.use_card({config={ref_table=target}})
        wait('redeemed',function() return #requests>count and speed.ready() end)
        v=latest().view
        assert(#v.shop_vouchers==1 and #v.used_vouchers==1 and v.used_vouchers[1]==target.config.center.key)
        assert(v.voucher==null and (v.shop_vouchers[1].key==own)==(case=='VoucherTag'))
        shot('redeemed')
    end
    v=go({kind='leave'},'BLIND_SELECT')
    assert(v.voucher==(case=='VoucherBoth' and own or null))
    go({kind='select'},'SELECTING_HAND'); win()
    v=go({kind='cash'},'SHOP')
    assert(#v.shop_vouchers==1 and v.ante==2 and v.voucher==v.shop_vouchers[1].key)
end
-- A Joker that hints at its effect keeps pulsing until the hand is played.
local function pulse()
    begin(function() add_joker('j_dna',nil,true) end)
    local v=go({kind='select'},'SELECTING_HAND')
    assert(v.jokers[1].key=='j_dna')
    local events=0
    for _,queue in pairs(G.E_MANAGER.queues) do
        for _,event in ipairs(queue) do
            local src=debug.getinfo(event.func,'S')
            note('perpetual',src.short_src,src.linedefined,event.blocking,event.blockable); events=events+1
        end
    end
    assert(events>=2,'the hint is not pulsing')
    refresh()
    -- One quiet frame between busy ones is not enough.
    local count,update,odd=#requests,love.update,false
    function love.update(dt)
        odd=not odd
        G.CONTROLLER.locks.test=odd or nil
        update(dt)
    end
    guide.analyze(); frames(30)
    assert(#requests==count,'a single quiet frame was trusted')
    love.update=update; G.CONTROLLER.locks.test=nil
    wait('two quiet frames',function() return #requests==count+1 end)
    local card=G.hand.cards[1]
    card.sprite_facing='back'; guide.analyze(); frames(10)
    assert(#requests==count+1,'face and picture disagree')
    card.sprite_facing='front'
    wait('picture agrees',function() return #requests==count+2 end)
    assert(latest().text==requests[count].text)
end
local function rules()
    begin()
    local g=G.GAME
    local function refuse(label,reason,owner,key,value)
        local count,old=#requests,owner[key]
        owner[key]=value; guide.analyze(); frames(12)
        note('refused',label,guide.status)
        assert(#requests==count and guide.status==reason and not guide.plan() and not step.start())
        shot('refused-'..label)
        owner[key]=old
        refresh()
    end
    refuse('modifier','不支持改动过的规则',g.modifiers,'discard_cost',1)
    refuse('reward','不支持改动过的规则',g.modifiers,'no_blind_reward',{Big=true})
    refuse('selection','不支持改动过的选牌上限',g.starting_params,'play_limit',6)
    refuse('shop','不支持改动过的商店',g.starting_params,'boosters_in_shop',3)
    refuse('ante','仅支持普通模式底注 1～8',g.round_resets,'ante',9)
    refuse('goal','仅支持普通模式底注 1～8',g,'win_ante',12)
    input(G.blind_select_opts.small:get_UIE_by_ID('select_blind_button'))
    wait('player',function() return latest().view.state=='SELECTING_HAND' end)
end
local function unlocked()
    for _,pool in ipairs({G.P_CENTERS,G.P_TAGS,G.P_BLINDS}) do
        for _,item in pairs(pool) do item.unlocked,item.discovered=true,true end
    end
    local v=begin()
    assert(#v.locked==0 and #v.tags_locked==0)
end

local cases={Route=route,House=house,Acorn=acorn,Bell=bell,VoucherOwn=vouchers,VoucherTag=vouchers,VoucherBoth=vouchers,
    Pulse=pulse,Rules=rules,Unlocked=unlocked}
local function run()
    assert(cases[case],'unknown page scenario: '..mode)
    wait('menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end)
    G.FPS_CAP=fps
    love.window.updateMode(960,540,{fullscreen=false,vsync=0}); love.resize(960,540)
    cases[case]()
    if case=='House' then assert(total>=100) end
    note('final',#requests,total)
end
local co,update=coroutine.create(run),love.update
function love.update(dt)
    update(dt)
    local ok,err=coroutine.resume(co)
    frame=frame+1
    if not ok or coroutine.status(co)=='dead' then
        save('result',ok and 'ok' or debug.traceback(co,tostring(err)))
        love.event.quit()
    end
end
