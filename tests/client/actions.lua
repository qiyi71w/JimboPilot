-- Route E: redeeming, buying to use at once, drawing the Boss again, sales outside the shop, and moves before an action.
-- Loaded by advice.lua, which lends its window and its wire. The scripted package gives the advice.
local cases,kit=...
local note,wait,frames,shot,input,press,toggle=kit.note,kit.wait,kit.frames,kit.shot,kit.input,kit.press,kit.toggle
local advised,ref,newest,resize=kit.advised,kit.ref,kit.newest,kit.resize
local guide,step,speed,service,page,record=JimboPilot.guidance,JimboPilot.step,JimboPilot.speed,JimboPilot.service,
    JimboPilot.page,JimboPilot.record
local now=love.timer.getTime

-- Every page is registered at once. Advice is given by the case.
local send=service.send
function service.send(line)
    local ok,m=send(line),JSON.decode(line)
    if m.op=='page' then kit.say('page',{game=m.game,n=m.n,counts={kept=true}}) end
    return ok
end
local given={}
local function question()
    wait('question',function() local m=newest(); return m and m.op=='ask' and not given[m.id] and speed.ready() end,60)
    local a=newest(); given[a.id]=true
    return a
end
-- After the driver has changed the table.
local function fresh()
    frames(12); wait('ready',speed.ready); frames(6)
    wait('an ask',function() return newest().op=='ask' or guide.plan() end)
    if newest().op=='ask' then given[newest().id]=true end
    input('key','F4')
    return question()
end
local function offer(a,steps,sale)
    kit.advice(a,steps,sale)
    local plan=assert(advised(),guide.reason)
    note('offered',plan.kind,plan.label,plan.terms,plan.warning)
    return plan
end

-- What was done, as the record has it.
local done={}
local read=record.read
function record.read(...)
    for _,entry in ipairs(record.commands) do done[#done+1]=entry.command; note('command',entry.command,entry.by,entry.settled) end
    return read(...)
end

-- Where a single step can be held or stopped. `at` holds the work that is due, `cut` stops in the middle of a call.
local gate={stops=0}
local wake,recheck,cancel,moved=step.wake,step.recheck,step.cancel,record.moved
function step.wake(job)
    -- Held before it is due: it could become due in the middle of the call.
    if gate.at and gate.at() then gate.job,gate.blocked=job,now()>=job.due; return end
    gate.job,gate.inside,gate.checks=job,true,0
    wake(job)
    gate.inside=false
end
function step.recheck()
    local ok=recheck()
    if gate.inside then
        gate.checks=gate.checks+1
        if ok and gate.checks==2 and gate.cut=='last' and guide.target() then gate.cut=nil; note('stopped after the last check'); step.stop() end
    end
    return ok
end
function step.cancel()
    local active=step.status=='单步执行'
    cancel()
    if active and step.status=='已停止' then gate.stops=gate.stops+1; note('revoked',gate.stops) end
end
function record.moved(...)
    local confirm=moved(...)
    if gate.cut=='moved' then gate.cut=nil; note('stopped in the move'); step.stop() end
    return confirm
end
for _,name in ipairs({'play_cards_from_highlighted','buy_from_shop','sell_card','use_card','reroll_boss'}) do
    local native=G.FUNCS[name]
    G.FUNCS[name]=function(...)
        local result=native(...)
        if gate.cut=='return' then gate.cut=nil; note('stopped as the game returns'); step.stop() end
        return result
    end
end
-- What is left of a grant that has ended must do nothing.
local function stale(job)
    local spent,made=kit.spent(),record.made.step
    job.due=0; wake(job)
    assert(kit.spent()==spent and record.made.step==made,'a dead grant acted')
end
local function committing() return guide.target()~=nil end
local function hold(at)
    gate.at,gate.blocked=at,nil
    local stops=gate.stops
    input('key','F9')
    wait('held',function() return gate.blocked end)
    input('key','F9')
    assert(gate.stops==stops and step.status=='单步执行')
    return gate.job
end

local function state()
    local g=G.GAME
    local usage,vouchers=g.consumeable_usage_total,0
    for _ in pairs(g.used_vouchers) do vouchers=vouchers+1 end
    return {dollars=g.dollars,bought=g.round_scores.cards_purchased.amt,played=g.round_scores.cards_played.amt,
        jokers=#G.jokers.cards,items=#G.consumeables.cards,hands=g.current_round.hands_left,used=usage and usage.all or 0,
        vouchers=vouchers,boss=g.round_resets.blind_choices.Boss,stock=G.shop_jokers and G.shop_jokers.cards and #G.shop_jokers.cards or 0,
        shelf=G.shop_vouchers and G.shop_vouchers.cards and #G.shop_vouchers.cards or 0,phase=G.STATE}
end
local function text(t) return page.encode(t) end
local function differs(was,change)
    for k,v in pairs(change) do was[k]=type(v)=='number' and was[k]+v or v end
    assert(text(state())==text(was),'left '..text(state())..', not '..text(was))
end
local rate
local function pace() wait('ready',speed.ready); assert(speed.request(rate) and speed.current()==rate) end
local function settled(asks)
    wait('settled',function() return not step.pending and speed.ready() and kit.count.ask>asks and newest().op=='ask' end,60)
end

-- One action in every way it can be taken or stopped: before it is given to the game, and after.
local function through(what)
    local job
    for _,how in ipairs({'key','table','last','return','pending','step','hand'}) do
        what.fill()
        local a=fresh()
        pace()
        local plan=offer(a,what.steps(a))
        local was,spent,sent,asks,stops=state(),kit.spent(),record.sent,kit.count.ask,gate.stops
        local t,f=now(),gate.frames
        note('case',how,text(was))
        if how=='key' or how=='table' or how=='last' then
            if how=='last' then gate.cut='last'; input('key','F9')
            else
                hold(committing)
                if how=='key' then input('key','F10') else toggle(what.aside()) end
            end
            wait('stopped',function() return gate.stops==stops+1 end)
            job=gate.job; gate.at=nil
            frames(8); stale(job); frames(12)
            assert(kit.spent()==spent and record.sent==sent and not step.pending)
            differs(was,{})
            note('nothing spent',how)
        else
            if how=='hand' then kit.byHand()
            else
                if how=='return' then gate.cut='return' end
                input('key','F9'); input('key','F9')
                wait('given',function() return record.sent>sent end)
                job=gate.job
                if how=='pending' then input('key','F10') end
            end
            settled(asks)
            stale(job); input('key','F9'); frames(20)
            assert(kit.spent()==spent+1 and record.sent==sent+1 and not gate.cut and not step.pending,'not exactly once')
            assert(record.page.command==what.command(plan),'taken down as '..tostring(record.page.command))
            differs(was,what.change(was,plan))
            note('settled once',how,text(state()))
        end
        note('fps',how,(gate.frames-f)/(now()-t))
    end
end

local function shop(change,stock)
    local function rich(g) kit.rich(g); add_joker('j_joker',nil,true); add_joker('j_jolly',nil,true); if change then change(g) end end
    kit.driven(rich)
    assert(speed.request(4))
    local a=question(); offer(a,{{op='select'}})
    kit.toShop(stock)
end
local function clear(area) for i=#area.cards,1,-1 do area:remove_card(area.cards[i]):remove() end end
local function put(key)
    local card=SMODS.create_card{key=key,area=G.shop_jokers,skip_materialize=true}
    create_shop_card_ui(card,card.ability.set,G.shop_jokers)
    G.shop_jokers:emplace(card)
    return card
end
local function first(zone,op) return function(a) return {{op=op,zone=zone,ref=ref(a,zone,1),cards=op=='buy_use' and {} or nil}} end end

function cases.Redeem()
    shop()
    -- The last one puts up another offer by itself.
    local keys={'v_hone','v_tarot_merchant','v_overstock_norm'}
    through{steps=first('shop_vouchers','redeem'),aside=function() return G.jokers.cards[1] end,
        fill=function()
            G.GAME.dollars=60
            if not G.shop_vouchers.cards[1] or G.GAME.used_vouchers[G.shop_vouchers.cards[1].config.center.key] then
                clear(G.shop_vouchers); SMODS.add_voucher_to_shop(table.remove(keys,1))
            end
        end,
        command=function() return 'redeem 0' end,
        change=function(_,plan)
            return {dollars=-plan.price,bought=1,vouchers=1,shelf=-1,stock=plan.card.config.center.key=='v_overstock_norm' and 1 or 0}
        end}
end

-- There is no room among the consumables, and none is needed.
function cases.Use()
    shop(function() add_joker('c_sun',nil,true); add_joker('c_moon',nil,true) end)
    assert(#G.consumeables.cards==G.consumeables.config.card_limit)
    through{steps=first('shop_jokers','buy_use'),aside=function() return G.jokers.cards[1] end,
        fill=function() G.GAME.dollars=17; clear(G.shop_jokers); put('c_hermit'); put('c_hermit') end,
        command=function() return 'buy_use 0 0' end,
        change=function(was,plan) return {dollars=was.dollars-2*plan.price,bought=1,used=1,stock=-1} end}
end

-- The button for it is made together with the blinds.
local function director(voucher)
    local make=create_UIBox_blind_select
    function create_UIBox_blind_select(...)
        create_UIBox_blind_select=make
        G.GAME.used_vouchers[voucher]=true
        return make(...)
    end
end
function cases.Boss()
    director('v_retcon')
    kit.driven(function(g) g.dollars=60; add_joker('j_joker',nil,true) end)
    question()
    through{steps=function() return {{op='reroll_boss'}} end,aside=function() return G.jokers.cards[1] end,
        fill=function() G.GAME.dollars=60 end,
        command=function() return 'reroll_boss' end,
        change=function(was)
            local boss=G.GAME.round_resets.blind_choices.Boss
            assert(boss~=was.boss and G.GAME.round_resets.boss_rerolled)
            return {dollars=-10,boss=boss}
        end}
end

-- In the middle of a round, where no shop is open.
local function inHand(change,key)
    kit.driven(function(g,r)
        r.hands,g.current_round.hands_left=20,20
        if key then
            r.ante,r.blind_ante=8,8
            r.blind_states={Small='Skipped',Big='Skipped',Boss='Select'}; r.blind_choices.Boss=key
        end
        change(g)
    end)
    assert(speed.request(4))
    local a=question(); offer(a,{{op='select'}}); kit.byKey()
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    G.GAME.blind.chips=1e9
end
for name,zone in pairs({Sell='jokers',Item='consumables'}) do
    cases[name]=function()
        inHand(function() for _,k in ipairs({'j_joker','j_jolly','j_zany','j_mad'}) do add_joker(k,nil,true) end; add_joker('c_sun',nil,true); add_joker('c_moon',nil,true) end)
        local area=zone=='jokers' and G.jokers or G.consumeables
        through{steps=first(zone,zone=='jokers' and 'sell_joker' or 'sell_consumable'),aside=function() return area.cards[2] end,
            fill=function() while #area.cards<2 do add_joker(zone=='jokers' and 'j_joker' or 'c_star',nil,true) end end,
            command=function() return (zone=='jokers' and 'sell_joker' or 'sell_consumable')..' 0' end,
            change=function(_,plan) return {dollars=plan.price,[zone=='jokers' and 'jokers' or 'items']=-1} end}
    end
end

-- The third joker goes first, the first card fifth, the eighth before what was third. Then the old 1, 4 and 8 are played.
local function moves(a,last)
    return {{op='move',zone='jokers',ref=ref(a,'jokers',3),anchor=ref(a,'jokers',1),side='before'},
        {op='move',zone='hand',ref=ref(a,'hand',1),anchor=ref(a,'hand',5),side='after'},
        {op='move',zone='hand',ref=ref(a,'hand',8),anchor=ref(a,'hand',3),side='before'},last}
end
local commands={'move_joker 2 0','move_hand 0 4','move_hand 7 1'}
local orders={jokers={[0]={1,2,3},{3,1,2},{3,1,2},{3,1,2}},
    hand={[0]={1,2,3,4,5,6,7,8},{1,2,3,4,5,6,7,8},{2,3,4,5,1,6,7,8},{2,8,3,4,5,1,6,7}}}
local function rows() return {jokers={unpack(G.jokers.cards)},hand={unpack(G.hand.cards)}} end
local function lie(was,n)
    for name,order in pairs(orders) do
        for i,k in ipairs(order[n]) do assert(G[name].cards[i]==was[name][k],name..' '..i..' after '..n..' moves') end
    end
end
local function since(n,...)
    for i,want in ipairs({...}) do assert(done[n+i]==want,'did '..tostring(done[n+i])..', not '..want) end
    assert(#done==n+select('#',...),'did '..#done-n..' commands')
end
local function playing(a) return moves(a,{op='play',cards={ref(a,'hand',1),ref(a,'hand',8),ref(a,'hand',4)}}) end
local function three() for _,k in ipairs({'j_joker','j_jolly','j_zany'}) do add_joker(k,nil,true) end end

function cases.Moves()
    inHand(three)
    local job
    -- Where the player takes over, how many moves are kept by then, and how.
    local cuts={{'before',0,'key'},{'between',1,'key'},{'between',1,'table'},{'moved',1},{'between',2,'table'},{'between',2,'key'},
        {'between',3,'key'},{'picked',3,'key'},{'commit',3,'table'},{'last',3}}
    for _,cut in ipairs(cuts) do
        local where,kept,how=unpack(cut)
        local a=fresh(); pace()
        offer(a,playing(a))
        local was,lay,spent,base,n,stops,asks=state(),rows(),kit.spent(),record.made.step,#done,gate.stops,kit.count.ask
        local t,f=now(),gate.frames
        note('case',where,kept,how)
        if how then
            hold(function()
                if record.made.step-base~=kept or record.changed() or not guide.plan() or not guide.plan().ready then return false end
                if where=='commit' then return committing() end
                return where~='picked' or guide.plan().selected and guide.plan().selected>0
            end)
            lie(lay,kept)
            if how=='key' then input('key','F10') else toggle(G.hand.cards[7]) end
        else gate.cut=where; input('key','F9') end
        wait('stopped',function() return gate.stops==stops+1 end)
        job=gate.job; gate.at=nil
        frames(8); stale(job)
        if kept>0 then
            -- The new order is a new table, and is asked about as such.
            wait('asked again',function() return kit.count.ask>asks and newest().op=='ask' end)
            assert(newest().previous==commands[kept],'asked after '..tostring(newest().previous))
            for i,c in ipairs(G.hand.cards) do assert(record.page.rows.hand[i]==c) end
            assert(not guide.plan())
        else assert(guide.plan() and guide.plan().ready and kit.count.ask==asks) end
        frames(24)
        stale(job); lie(lay,kept); differs(was,{})
        assert(kit.spent()==spent and record.made.step==base+kept and not step.pending)
        since(n,unpack(commands,1,kept))
        note('kept',kept,'nothing played','fps',(gate.frames-f)/(now()-t))
    end
    for _,how in ipairs({'return','pending','step','hand'}) do
        local a=fresh(); pace()
        local plan=offer(a,playing(a))
        local was,lay,spent,asks,n=state(),rows(),kit.spent(),kit.count.ask,#done
        local t,f=now(),gate.frames
        note('case',how)
        if how=='hand' then kit.byHand()
        else
            if how=='return' then gate.cut='return' end
            local sent=record.sent
            input('key','F9'); input('key','F9')
            wait('given',function() return record.sent>sent end)
            job=gate.job
            if how=='pending' then input('key','F10') end
        end
        settled(asks)
        stale(job); input('key','F9'); frames(20)
        since(n,commands[1],commands[2],commands[3],'play 42')
        assert(kit.spent()==spent+1 and not gate.cut and not step.pending)
        for i,k in ipairs(orders.jokers[3]) do assert(G.jokers.cards[i]==lay.jokers[k]) end
        for _,k in ipairs({1,4,8}) do assert(lay.hand[k].area~=G.hand) end
        differs(was,{played=3,hands=-1})
        assert(how=='hand' or plan.moved)
        note('settled once',how,'fps',(gate.frames-f)/(now()-t))
    end
end

-- Other ends than a play, with cards moved in both rows first. Death copies what lies on the right once all is moved.
function cases.Ends()
    inHand(function(g) three(); g.dollars=60; for _,k in ipairs({'c_death','c_pluto'}) do add_joker(k,nil,true) end end)
    local function go(last,want,how)
        local a=fresh(); pace()
        offer(a,moves(a,last(a)))
        local lay,asks,n,spent=rows(),kit.count.ask,#done,kit.spent()
        if how=='hand' then kit.byHand() else kit.byKey() end
        settled(asks); frames(10)
        since(n,commands[1],commands[2],commands[3],want)
        assert(kit.spent()==spent+1)
        return lay
    end
    -- 1 lies right of 8 by then, so 8 becomes 1.
    local lay
    local function death(a) return {op='use',zone='consumables',ref=ref(a,'consumables',1),cards={ref(a,'hand',1),ref(a,'hand',8)}} end
    lay=go(death,'use 0 34','step')
    assert(lay.hand[8].base.id==lay.hand[1].base.id and lay.hand[8].base.suit==lay.hand[1].base.suit)
    go(function(a) return {op='discard',cards={ref(a,'hand',1),ref(a,'hand',2)}} end,'discard 33','step')
    lay=go(function(a) return {op='sell_joker',zone='jokers',ref=ref(a,'jokers',3)} end,'sell_joker 0','hand')
    assert(lay.jokers[3].area~=G.jokers); add_joker('j_zany',nil,true)
    go(function(a) return {op='sell_consumable',zone='consumables',ref=ref(a,'consumables',1)} end,'sell_consumable 0','step')
    go(function(a) return {op='discard',cards={ref(a,'hand',8)}} end,'discard 2','hand')
end

-- Cards that look the same, and cards that leave while the others are moved.
function cases.Twins()
    inHand(three)
    local function twins() local h=G.hand.cards; h[2]:set_base(h[1].config.card) end
    twins()
    local a=fresh(); pace()
    local plan=offer(a,playing(a))
    local lay=rows()
    -- By hand the advice follows the first card, not its place.
    kit.drag(G.hand.cards[1],2); frames(12)
    assert(guide.plan()==plan and G.hand.cards[2]==lay.hand[1])
    local n,asks=#done,kit.count.ask
    kit.byHand(); settled(asks)
    assert(lay.hand[1].area~=G.hand and lay.hand[2].area==G.hand,'the other twin was played')
    note('followed',table.concat(done,', ',n))
    -- With a grant any other order ends it, before another card is moved.
    for _,change in ipairs({'swapped','left','replaced','returned'}) do
        twins()
        a=fresh(); pace(); plan=offer(a,playing(a))
        lay=rows(); n=#done
        local base,spent,stops=record.made.step,kit.spent(),gate.stops
        hold(function() return record.made.step-base==1 and not record.changed() and guide.plan() and guide.plan().ready end)
        local job,h=gate.job,G.hand.cards
        if change=='swapped' then h[1],h[2]=h[2],h[1]; G.hand:set_ranks(); G.hand:align_cards()
        else
            local card=G.hand:remove_card(h[4])
            if change=='replaced' then
                local other=copy_card(card,nil,nil,G.playing_card); other:add_to_deck(); G.hand:emplace(other)
                for i,c in ipairs(G.playing_cards) do if c==card then G.playing_cards[i]=other end end
                card:remove()
            elseif change=='returned' then
                G.hand:emplace(card); table.insert(h,4,table.remove(h)); G.hand:set_ranks(); G.hand:align_cards()
            else G.deck:emplace(card) end
        end
        gate.at=nil; frames(1)
        assert(gate.stops==stops+1,'went on after a card was '..change)
        note('stopped',change,guide.status,guide.reason)
        if change~='swapped' then shot('gone-'..change) end
        frames(20); stale(job)
        assert(kit.spent()==spent and record.made.step==base+1 and #done==n+1,'acted after a card was '..change)
        wait('asked again',function() return newest().op=='ask' and newest().page==record.page.n end)
        if change=='left' then draw_card(G.deck,G.hand,100,'up',true); wait('drawn',speed.ready) end
    end
end

-- Cards that are dragged after they were moved. Nothing is given to the game in another order than the advised one.
function cases.Order()
    inHand(three)
    local function begin()
        local a=fresh(); pace()
        return offer(a,playing(a)),rows(),kit.spent(),#done,kit.count.ask
    end
    local function played(lay,spent,n,asks,...)
        settled(asks); frames(10); since(n,...)
        assert(kit.spent()==spent+1)
        for i,k in ipairs(orders.jokers[3]) do assert(G.jokers.cards[i]==lay.jokers[k],'played with the jokers in another order') end
        for _,k in ipairs({1,4,8}) do assert(lay.hand[k].area~=G.hand) end
    end
    local function calm(test) wait('settled look',function() return guide.plan() and guide.plan().ready and test(guide.plan()) end) end
    -- The first move is taken back. It is shown again, and a single step makes it again.
    local plan,lay,spent,n,asks=begin()
    kit.drag(lay.jokers[3],1); calm(function(p) return p.moves.index==2 end)
    kit.drag(lay.jokers[3],3); calm(function(p) return p==plan and p.moves.index==1 end)
    assert(plan.moves.card==lay.jokers[3] and plan.moves.to==1); shot('taken-back')
    input('key','F9')
    played(lay,spent,n,asks,commands[1],'move_joker 0 2',commands[1],commands[2],commands[3],'play 42')
    note('made again','step')
    -- All is moved by hand. Then a card is dragged away: first the last one, then one that leaves no way back.
    for _,how in ipairs({'hand','step'}) do
        plan,lay,spent,n,asks=begin()
        kit.drag(lay.jokers[3],1); calm(function(p) return p.moves.index==2 end)
        kit.drag(lay.hand[1],5); calm(function(p) return p.moves.index==3 end)
        kit.drag(lay.hand[8],2); calm(function(p) return p.moves.done end)
        kit.drag(lay.hand[8],6); calm(function(p) return p==plan and p.moves.index==3 and not p.moves.done end)
        assert(not guide.target() and plan.moves.to==2)
        if how=='hand' then kit.byHand() else input('key','F9') end
        played(lay,spent,n,asks,commands[1],commands[2],commands[3],'move_hand 1 5','move_hand 5 1','play 42')
        note('put right',how)
    end
    plan,lay,spent,n,asks=begin()
    kit.drag(lay.jokers[3],1); calm(function(p) return p.moves.index==2 end)
    kit.drag(lay.hand[1],5); calm(function(p) return p.moves.index==3 end)
    kit.drag(lay.hand[8],2); calm(function(p) return p.moves.done end)
    kit.drag(lay.hand[5],1)
    wait('asked again',function() return kit.count.ask>asks and newest().op=='ask' end)
    input('key','F9'); frames(20)
    assert(not guide.plan() and kit.spent()==spent and #done==n+4)
    note('asked again','nothing played')
    -- A single step has moved everything and picks the cards. The jokers, then the hand, change their order.
    for _,name in ipairs({'jokers','hand'}) do
        plan,lay,spent,n,asks=begin()
        local base,stops=record.made.step,gate.stops
        hold(function() local p=guide.plan(); return record.made.step-base==3 and not record.changed() and p and p.ready and p.selected and p.selected>0 end)
        local job,area=gate.job,G[name]
        area.cards[1],area.cards[2]=area.cards[2],area.cards[1]; area:set_ranks(); area:align_cards()
        gate.at=nil; frames(1)
        assert(gate.stops==stops+1,'went on after the '..name..' changed')
        frames(20); stale(job)
        assert(kit.spent()==spent and record.made.step==base+3)
        wait('asked again',function() return kit.count.ask>asks and newest().op=='ask' end)
        note('stopped',name,'nothing played')
    end
end

-- Jokers that lie face down: nothing of them is told, and everything can be done with them.
function cases.Hidden()
    inHand(function() for _,k in ipairs({'j_joker','j_jolly','j_zany','j_mad'}) do add_joker(k,nil,true) end; G.jokers.cards[4]:set_rental(true) end,'bl_final_acorn')
    local function down() for _,c in ipairs(G.jokers.cards) do assert(c.facing=='back') end end
    local function told(plan)
        down()
        assert(not plan.price and not plan.terms and not plan.warning and not plan.label:find('%$'),'tells '..plan.label)
    end
    local function views(label)
        shot(label); kit.detailed(label..'-details')
        input('key','F2'); shot(label..'-hidden'); input('key','F2')
        input('key','F3'); kit.detailed(label..'-unmarked'); input('key','F3')
    end
    local function go(steps,want,how)
        local a=fresh(); pace()
        local asks,n,spent=kit.count.ask,#done,kit.spent()
        local plan=offer(a,steps(a)); told(plan)
        if how=='hand' then kit.byHand() else input('key','F9') end
        if #want>1 or want[1]:find('^move')==nil then settled(asks) else wait('page',function() return #done>n end) end
        frames(10); since(n,unpack(want)); down()
        return plan
    end
    local function move(a) return {op='move',zone='jokers',ref=ref(a,'jokers',1),anchor=ref(a,'jokers',3),side='after'} end
    local a=fresh(); local plan=offer(a,first('jokers','sell_joker')(a)); told(plan)
    assert(plan.label=='售出背面小丑牌'); views('face-down-sale')
    toggle(G.jokers.cards[1]); wait('button',guide.target); views('face-down-confirm'); toggle(G.jokers.cards[1])
    for _,how in ipairs({'hand','step'}) do
        go(function(q) return {move(q)} end,{'move_joker 0 2'},how)
        go(function(q) return {move(q),{op='play',cards={ref(q,'hand',1)}}} end,{'move_joker 0 2','play 1'},how)
    end
    go(first('jokers','sell_joker'),{'sell_joker 0'},'hand')
    -- Moved first, then sold: the same card, at its new place.
    local sold=G.jokers.cards[1]
    go(function(q) return {move(q),{op='sell_joker',zone='jokers',ref=ref(q,'jokers',1)}} end,{'move_joker 0 2','sell_joker 2'},'step')
    assert(sold.area~=G.jokers)
    G.jokers.cards[1]:set_eternal(true)
    a=fresh(); kit.advice(a,first('jokers','sell_joker')(a)); wait('refused',function() return guide.status=='售出背面小丑牌 不能卖出' end)
    assert(not guide.plan()); frames(4); down()
end

-- Why an action can't be had. The text takes the place of the advice, and nothing can be granted.
function cases.Reasons()
    local function refused(steps,want,label)
        local a=fresh()
        kit.advice(a,steps(a))
        wait('refused',function() return guide.status==want end)
        local spent=kit.spent()
        input('key','F9'); frames(8); assert(not guide.plan() and not step.status and kit.spent()==spent)
        shot(label); input('key','F2'); shot(label..'-hidden'); input('key','F2')
    end
    local function boss() return {{op='reroll_boss'}} end
    director('v_directors_cut')
    kit.driven(function(g) kit.rich(g); g.dollars=9 end); question()
    local name=localize('b_reroll_boss')..' $10 '
    refused(boss,name..'余额不足','boss-poor')
    G.GAME.dollars=60
    local a=fresh(); local plan=offer(a,boss()); assert(plan.terms=='本底注仅可重掷 1 次')
    local asks=kit.count.ask; kit.byKey(); settled(asks)
    refused(boss,name..'本底注已重掷','boss-done')
    local box=G.blind_prompt_box:get_UIE_by_ID('prompt_dynatext2').parent.parent
    for i=#box.children,1,-1 do if box.children[i].children[1] and box.children[i].children[1].config.button==nil and i==3 then box.children[i]:remove(); box.children[i]=nil end end
    refused(boss,name..'没有重掷资格','boss-none')
    assert(speed.request(4)); a=fresh(); offer(a,{{op='select'}}); kit.toShop()
    clear(G.shop_jokers); put('c_hermit'); put('c_sun')
    local function at(i,kind,zone) return function(q) return {{op=kind,zone=zone,ref=ref(q,zone,i),cards=kind=='buy_use' and {} or nil}} end end
    local sun='购买并使用'..localize{type='name_text',set='Tarot',key='c_sun'}..' $'..G.shop_jokers.cards[2].cost
    refused(at(2,'buy_use','shop_jokers'),sun..' 不能使用','use-none')
    G.GAME.dollars=0
    local function called(card,verb) return verb..localize{type='name_text',set=card.ability.set,key=card.config.center.key}..' $'..card.cost..' 余额不足' end
    refused(at(1,'buy_use','shop_jokers'),called(G.shop_jokers.cards[1],'购买并使用'),'use-poor')
    refused(at(1,'redeem','shop_vouchers'),called(G.shop_vouchers.cards[1],'兑换'),'voucher-poor')
end

-- The game has taken the click, but what would show that it is settled is missing. Nothing is given twice.
function cases.Unclear()
    director('v_retcon')
    local function unsure(steps,hide,back,change)
        local a=fresh(); pace()
        local plan=offer(a,steps(a))
        local was,spent,sent,asks=state(),kit.spent(),record.sent,kit.count.ask
        input('key','F9'); wait('given',function() return record.sent>sent end)
        hide(1); wait('calm',speed.ready)
        for _=1,2 do input('key','F9'); frames(8); input('key','F10'); stale(gate.job); frames(8) end
        assert(step.pending and guide.status=='结果待确认' and kit.spent()==spent+1 and kit.count.ask==asks and not guide.target())
        shot('unsure-'..plan.kind)
        hide(-1); settled(asks); frames(12)
        assert(kit.spent()==spent+1); differs(was,change(was,plan))
        note('settled late',plan.kind)
    end
    local function money(n) G.GAME.dollars=G.GAME.dollars+n end
    kit.driven(function(g) kit.rich(g) end); question()
    unsure(function() return {{op='reroll_boss'}} end,money,nil,function() return {dollars=-10,boss=G.GAME.round_resets.blind_choices.Boss} end)
    assert(speed.request(4)); local a=fresh(); offer(a,{{op='select'}}); kit.toShop()
    unsure(first('shop_vouchers','redeem'),money,nil,function(_,plan) return {dollars=-plan.price,bought=1,vouchers=1,shelf=-1} end)
    G.GAME.dollars=17; clear(G.shop_jokers); put('c_hermit')
    local function bought(n) local s=G.GAME.round_scores.cards_purchased; s.amt=s.amt+n end
    -- The count goes up with the purchase itself, a moment after the click.
    unsure(first('shop_jokers','buy_use'),function(n)
        if n>0 then wait('bought',function() return G.CONTROLLER.locks.use end) end
        bought(n)
    end,nil,function(was,plan) return {dollars=was.dollars-2*plan.price,bought=1,used=1,stock=-1} end)
end

-- What the advice rests on changes between the grant and the click.
function cases.Guard()
    director('v_retcon')
    local function guarded(label,steps,change,back)
        local a=fresh(); pace()
        local plan=offer(a,steps(a))
        local spent,sent,stops=kit.spent(),record.sent,gate.stops
        hold(committing)
        change(plan); gate.at=nil; frames(1)
        assert(gate.stops==stops+1,'went on after '..label)
        note('stopped',label,guide.status)
        if back then back(plan) end
        stale(gate.job); frames(20); stale(gate.job)
        assert(kit.spent()==spent and record.sent==sent and not step.pending,'acted after '..label)
    end
    local function money(n) return function() G.GAME.dollars=G.GAME.dollars+n end end
    local function price(n) return function(plan) plan.card.cost=plan.card.cost+n end end
    local function boss() return {{op='reroll_boss'}} end
    kit.driven(function(g) kit.rich(g); add_joker('j_joker',nil,true); add_joker('j_jolly',nil,true) end); question()
    guarded('the balance',boss,money(-55),money(55))
    guarded('another reroll',boss,function() G.GAME.round_resets.boss_rerolled=true end,function() G.GAME.round_resets.boss_rerolled=false end)
    local kept
    guarded('the button went',boss,function(plan) kept=plan.node; kept.REMOVED=true end,function() kept.REMOVED=nil end)
    guarded('another Boss',boss,function() kept=G.GAME.round_resets.blind_choices.Boss; G.GAME.round_resets.blind_choices.Boss='bl_hook' end,
        function() G.GAME.round_resets.blind_choices.Boss=kept end)
    guarded('a price at the blind',first('jokers','sell_joker'),function(plan) plan.card.sell_cost=plan.card.sell_cost+1 end)
    guarded('a card for life',first('jokers','sell_joker'),function(plan) plan.card:set_eternal(true) end,function() G.jokers.cards[1]:set_eternal(false) end)
    guarded('the jokers trade places',first('jokers','sell_joker'),function()
        local j=G.jokers.cards; j[1],j[2]=j[2],j[1]; G.jokers:set_ranks(); G.jokers:align_cards() end)
    assert(speed.request(4)); local a=fresh(); offer(a,{{op='select'}}); kit.toShop()
    clear(G.shop_jokers); put('c_hermit')
    for name,steps in pairs({voucher=first('shop_vouchers','redeem'),use=first('shop_jokers','buy_use')}) do
        guarded(name..' balance',steps,money(-20),money(20))
        guarded(name..' price',steps,price(1),price(-1))
        guarded(name..' replaced',steps,function(plan)
            local area,key=plan.card.area,plan.card.config.center.key
            area:remove_card(plan.card):remove()
            if area==G.shop_vouchers then SMODS.add_voucher_to_shop(key) else put(key) end
        end)
        guarded(name..' left and came back',steps,function(plan) local area=plan.card.area; area:remove_card(plan.card); area:emplace(plan.card) end)
    end
end

-- Everything new that is shown, at every size of the panel.
function cases.Look()
    local function views(label,confirm)
        shot(label); kit.detailed(label..'-details')
        input('key','F2'); shot(label..'-hidden'); input('key','F2')
        input('key','F3'); kit.detailed(label..'-unmarked'); input('key','F3')
        resize(640,360); shot(label..'-small'); resize(1024,768); shot(label..'-narrow')
        input('key','F2'); shot(label..'-narrow-hidden'); input('key','F2'); resize(960,540); frames(8)
        if confirm then
            local plan=guide.plan()
            while guide.plan() and (plan.cancel or plan.pick) do toggle(plan.cancel or plan.pick); frames(4) end
            wait('button',guide.target)
            shot(label..'-confirm'); input('key','F2'); shot(label..'-confirm-hidden'); input('key','F2')
            input('key','F3'); kit.detailed(label..'-confirm-unmarked'); input('key','F3')
            resize(640,360); shot(label..'-confirm-small'); resize(1024,768); shot(label..'-confirm-narrow'); resize(960,540); frames(8)
        end
    end
    director('v_directors_cut')
    kit.driven(function(g) kit.rich(g); g.dollars=60; three(); add_joker('c_sun',nil,true) end); question()
    local function boss() return {{op='reroll_boss'}} end
    local a=fresh(); offer(a,boss()); views('boss')
    local asks=kit.count.ask
    kit.byHand(); settled(asks); assert(G.GAME.round_resets.boss_rerolled)
    a=fresh(); offer(a,{{op='select'}}); kit.byKey()
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    a=fresh(); offer(a,playing(a)); views('moves')
    kit.drag(guide.plan().moves.card,guide.plan().moves.to); wait('second move',function() return guide.plan() and guide.plan().ready and guide.plan().moves.index==2 end)
    shot('moves-second')
    a=fresh(); offer(a,first('jokers','sell_joker')(a)); views('sale',true)
    a=fresh(); offer(a,first('consumables','sell_consumable')(a)); views('sale-item',true)
    G.GAME.blind.chips=300
    assert(speed.request(4)); a=fresh(); offer(a,{{op='play',cards={ref(a,'hand',1)}}})
    for _,c in ipairs({unpack(G.hand.highlighted)}) do toggle(c) end
    asks=kit.count.ask; kit.byKey(); wait('cash',function() return G.STATE==G.STATES.ROUND_EVAL and speed.ready() end)
    a=question(); offer(a,{{op='cash_out'}}); kit.byKey()
    wait('shop',function() return G.STATE==G.STATES.SHOP and speed.ready() end)
    clear(G.shop_jokers); put('c_hermit'); put('c_wraith')
    a=fresh(); offer(a,first('shop_vouchers','redeem')(a)); views('voucher',true)
    a=fresh(); offer(a,first('shop_jokers','buy_use')(a)); views('use',true)
    a=fresh(); offer(a,{{op='buy_use',zone='shop_jokers',ref=ref(a,'shop_jokers',2),cards={}}}); views('use-cost',true)
    -- A sale that makes room for something: only the sale, then a new page.
    a=fresh(); offer(a,first('jokers','sell_joker')(a),true); shot('sale-first')
    local stock,n,spent=#G.shop_jokers.cards,#done,kit.spent()
    asks=kit.count.ask; kit.byKey(); settled(asks); frames(30)
    since(n,'sell_joker 0'); assert(kit.spent()==spent+1 and #G.shop_jokers.cards==stock and not guide.plan())
end

-- Jokers of other sizes, each to be picked and then picked.
function cases.Sizes()
    local keys={'j_half','j_photograph','j_square','j_wee'}
    inHand(function() for _,k in ipairs(keys) do add_joker(k,nil,true) end end)
    for i,k in ipairs(keys) do
        local a=fresh(); offer(a,{{op='sell_joker',zone='jokers',ref=ref(a,'jokers',i)}})
        frames(20); shot(k)
        toggle(G.jokers.cards[i]); wait('button',guide.target); frames(20); shot(k..'-picked'); toggle(G.jokers.cards[i])
    end
end

-- The mark of every button, and the three frames of a card. What was clicked last lies tilted below the pointer.
function cases.Marks()
    local function views(label)
        frames(20); shot(label)
        input('key','F2'); shot(label..'-hidden'); input('key','F2')
        resize(640,360); shot(label..'-small'); resize(1024,768); shot(label..'-narrow'); resize(960,540); frames(8)
    end
    local function chosen()
        wait('ready plan',function() return guide.plan() and guide.plan().ready end)
        while guide.plan() and not guide.target() do
            local plan=guide.plan(); local card=plan.cancel or plan.pick
            if card then toggle(card) end
            frames(6)
        end
    end
    local function go(label,steps)
        local a=fresh(); local plan=offer(a,steps(a))
        chosen(); views(label)
        return plan
    end
    local function alone(op) return function() return {{op=op}} end end
    local function hand(op,...)
        local slots={...}
        return function(a) local t={}; for i,k in ipairs(slots) do t[i]=ref(a,'hand',k) end; return {{op=op,cards=t}} end
    end
    local function clean() for _,c in ipairs({unpack(G.hand.highlighted)}) do toggle(c) end end
    director('v_directors_cut')
    kit.driven(function(g) kit.rich(g); three(); add_joker('c_sun',nil,true); add_joker('c_hermit',nil,true) end); question()
    go('skip',alone('skip')); go('reroll-boss',alone('reroll_boss')); go('select',alone('select'))
    kit.byKey(); wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    local a=fresh(); offer(a,hand('play',1,2,5,8)(a))
    toggle(G.hand.cards[7]); toggle(G.hand.cards[1]); toggle(G.hand.cards[5]); views('frames')
    toggle(G.hand.cards[7]); toggle(G.hand.cards[7]); frames(10); views('frames-hover')
    chosen(); views('play'); clean()
    go('discard',hand('discard',1,8)); clean()
    go('use-held',function(q) return {{op='use',zone='consumables',ref=ref(q,'consumables',2)}} end)
    go('sell-item',first('consumables','sell_consumable')); toggle(G.consumeables.cards[1])
    go('sell-last',function(q) return {{op='sell_consumable',zone='consumables',ref=ref(q,'consumables',2)}} end); toggle(G.consumeables.cards[2])
    go('sell-joker',first('jokers','sell_joker')); toggle(G.jokers.cards[1])
    assert(speed.request(4)); a=fresh(); offer(a,hand('play',1)(a)); kit.byKey()
    wait('cash',function() return G.STATE==G.STATES.ROUND_EVAL and speed.ready() end)
    G.GAME.current_round.used_packs={'p_arcana_normal_1','p_buffoon_normal_1'}
    go('cash',alone('cash_out')); kit.byKey()
    wait('shop',function() return G.STATE==G.STATES.SHOP and speed.ready() end); frames(20)
    clear(G.shop_jokers); put('c_hermit'); put('c_wraith')
    G.consumeables:change_size(1)
    go('reroll',alone('reroll')); go('leave',alone('end_shop'))
    go('redeem',first('shop_vouchers','redeem')); go('buy',first('shop_jokers','buy'))
    go('buy-use',first('shop_jokers','buy_use'))
    go('buy-use-last',function(q) return {{op='buy_use',zone='shop_jokers',ref=ref(q,'shop_jokers',2),cards={}}} end)
    a=fresh(); offer(a,first('shop_jokers','buy')(a)); views('wrong-card')
    for i,label in ipairs({'open','open-last'}) do
        go(label,function(q) return {{op='open',zone='shop_booster',ref=ref(q,'shop_booster',i)}} end)
    end
    go('open',first('shop_booster','open')); kit.byKey()
    wait('pack',function() return G.pack_cards and G.pack_cards.cards and G.pack_cards.cards[1] and speed.ready() end)
    go('pass',alone('skip_pack'))
    for i=1,#G.pack_cards.cards do
        local card,cards=G.pack_cards.cards[i],nil
        a=fresh()
        local n=card.ability.consumeable.mod_num or card.ability.consumeable.max_highlighted
        if n then cards={}; for k=1,n do cards[k]=ref(a,'hand',k) end end
        kit.advice(a,{{op='pick',zone='pack_cards',ref=ref(a,'pack_cards',i),cards=cards}})
        if kit.advised() then chosen(); views('pick-'..i); clean() end
    end
    go('use-pack',function(q) return {{op='use',zone='consumables',ref=ref(q,'consumables',1),cards={ref(q,'hand',1)}}} end); clean()
    go('pass',alone('skip_pack')); kit.byKey()
    wait('shop again',function() return G.STATE==G.STATES.SHOP and speed.ready() end); frames(20)
    go('open-jokers',first('shop_booster','open')); kit.byKey()
    wait('pack',function() return G.pack_cards and G.pack_cards.cards and G.pack_cards.cards[1] and speed.ready() end)
    go('pick-joker',first('pack_cards','pick'))
end

-- The mode may end in the speed to play at.
for _,name in ipairs({'Redeem','Use','Boss','Sell','Item','Moves'}) do
    local case=cases[name]
    for _,x in ipairs({1,4}) do
        cases[name..x]=function()
            rate=x
            -- The smaller picture leaves the frame rate to the cap.
            resize(640,360); case()
        end
    end
end
rate=4
gate.frames=0
local update=love.update
function love.update(dt) gate.frames=gate.frames+1; return update(dt) end
