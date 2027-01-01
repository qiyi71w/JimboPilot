-- Route H: the script plays by itself and looks at what the record and the package make of it. Loaded by advice.lua,
-- which lends its window and its wire. What is true behind the cards goes into the judge's file only, to be compared
-- after the run by tests/counts.py. It is never sent.
local cases,kit=...
local note,wait,frames,shot,input,press,toggle=kit.note,kit.wait,kit.frames,kit.shot,kit.input,kit.press,kit.toggle
local button,anywhere,drag,advised,onward,run=kit.button,kit.anywhere,kit.drag,kit.advised,kit.onward,kit.run
local asked,advice,ref,count=kit.asked,kit.advice,kit.ref,kit.count
local guide,step,speed,service,page,record=JimboPilot.guidance,JimboPilot.step,JimboPilot.speed,JimboPilot.service,
    JimboPilot.page,JimboPilot.record
local now,null,dir=love.timer.getTime,page.null,os.getenv('HOME')..'/evidence/'
local function file(name)
    local f=assert(io.open(dir..name,'w'))
    return function(text) f:write(text,'\n'); f:flush() end
end

-- The commands since the last page, as the next page finds them, and why counts start anew. What is true is taken
-- down in the same moment, before anything can change again.
local entries=file('record.jsonl')
local read=record.read
local truth
function record.read(...)
    local commands=record.commands
    local view,reason=read(...)
    local p=record.page
    if p then truth(p.n) end
    for _,e in ipairs(commands) do
        entries(page.encode{n=p and p.n or null,command=e.command or null,by=e.by or 'saved',at=e.at,turned=e.turned,settled=e.settled~=nil})
    end
    return view,reason
end

-- Same looks, different marks: only the judge tells them apart.
local judge=file('judge.jsonl')
function truth(n)
    local looks,rows={},{}
    for _,zone in ipairs({'deck','hand','discard'}) do
        for _,card in ipairs(G[zone].cards) do
            local f=page.describe(card,true)
            local function plain(v) return v~=null and v or '' end
            local look={f.key,f.rank or 0,f.suit or '',plain(f.seal),plain(f.edition),f.perma_bonus}
            local key=page.encode(look)
            local row=looks[key]
            if not row then row={look=look,marked=0,total=0}; looks[key]=row; rows[#rows+1]=row end
            row.total=row.total+1
            if card.ability.played_this_ante then row.marked=row.marked+1 end
        end
    end
    local loyalty=null
    for _,down in ipairs({false,true}) do
        for _,card in ipairs(G.jokers.cards) do
            if loyalty==null and card.config.center.key=='j_loyalty_card' and (card.facing=='back')==down then
                local a=card.ability
                loyalty={every=a.extra.every,shown=a.loyalty_remaining,created=a.hands_played_at_create,hands=G.GAME.hands_played,debuff=not not card.debuff}
            end
        end
    end
    judge(page.encode{n=n,rows=rows,pack_choices=G.GAME.pack_choices or null,loyalty=loyalty,state=record.page.view.state,
        ante=G.GAME.round_resets.ante,round=G.GAME.round})
end

-- What the package was told and what it said. Of a page only the parts beside the table.
local wire=file('wire.jsonl')
local send=service.send
function service.send(line)
    local m=JSON.decode(line)
    if m.op=='page' then
        -- A new package is told once more of the page before this one. That is not a page of its own.
        local p=record.page
        wire(('{"op":"page","n":%d,"game":"%s","command":%s,"counts":%s,"turned":%s,"reason":%s,"state":"%s","again":%s}'):format(m.n,m.game,
            service.member(line,'command'),service.member(line,'counts'),service.member(line,'turned'),
            JSON.encode(p.reason or ''),m.visible.state,tostring(m.n~=p.n)))
    elseif m.op=='ask' then wire(('{"op":"ask","page":%d,"previous":%s}'):format(m.page,service.member(line,'previous'))) end
    return send(line)
end
local decode=JSON.decode
function JSON.decode(text)
    local m=decode(text)
    if type(m)=='table' and (m.event=='page' or m.event=='page-error' or m.event=='error' or m.event=='reject') then wire(text) end
    return m
end

local function selectBlind()
    local round=G.GAME.round
    press(G.blind_select_opts[G.GAME.blind_on_deck:lower()]:get_UIE_by_ID('select_blind_button'),
        function() return G.GAME.facing_blind or G.GAME.round>round end)
end
local function skipBlind()
    local skips,name=G.GAME.skips or 0,G.GAME.blind_on_deck
    press(G.blind_select_opts[name:lower()]:get_UIE_by_ID('tag_'..name).children[2],function() return (G.GAME.skips or 0)>skips end)
end
local function pick(cards)
    for i=#G.hand.highlighted,1,-1 do
        local card,wanted=G.hand.highlighted[i],false
        for _,c in ipairs(cards) do wanted=wanted or c==card end
        if not wanted then toggle(card) end
    end
    for _,c in ipairs(cards) do if not c.highlighted then toggle(c) end end
end
local function hand(...)
    local cards={}
    for i,slot in ipairs({...}) do cards[i]=G.hand.cards[slot] end
    return cards
end
local function commit(id,...)
    pick(hand(...))
    press(G.buttons:get_UIE_by_ID(id),function() return G.STATE~=G.STATES.SELECTING_HAND end)
end
local function play(...) commit('play_button',...) end
local function discard(...) commit('discard_button',...) end
-- A card's own button appears once it is raised.
local function click(card,child,name,low)
    if not card.highlighted then toggle(card) end
    wait('its button',function() return card.children[child] and button(card.children[child],name) end)
    local area=card.area
    press(button(card.children[child],name),function()
        return card.area~=area or G.CONTROLLER.locks.selling_card or not card.children[child]
    end,low)
end
local function take(card) click(card,'use_button','use_card',true) end
local function use(card,...) pick(hand(...)); click(card,'use_button','use_card') end
local function sell(card) click(card,'use_button','sell_card') end
local function buy(card) click(card,'buy_button','buy_from_shop') end
local function buyUse(card) click(card,'buy_and_use_button','buy_from_shop') end
local function spend(card) click(card,'buy_button','use_card') end
local function pass() press(assert(button(G.booster_pack,'skip_booster')),function() return (G.GAME.STOP_USE or 0)>0 or not G.booster_pack end) end
local function leave() press(anywhere('toggle_shop'),function() return G.CONTROLLER.locks.toggle_shop end) end
local function reroll() press(anywhere('reroll_shop'),function() return G.CONTROLLER.locks.shop_reroll end) end
local function cash() press(anywhere('cash_out'),function() return not anywhere('cash_out') end) end
local function rerollBoss() press(anywhere('reroll_boss'),function() return G.CONTROLLER.locks.boss_reroll end) end

-- Does something and waits for its page. The command is written out here, not taken from the record.
local seen={}
local function did(command,f,...)
    local p=record.page
    f(...)
    wait('page of '..tostring(command or 'no command'),function() return record.page and record.page~=p and record.page.counts end,60)
    p=record.page
    if type(command)=='function' then command=command() end
    note('did',p.n,p.command,p.reason,#p.turned,p.view.state)
    assert(p.command==command and not p.reason and p.after==p.n-1,'taken down as '..tostring(p.command)..' '..tostring(p.reason)..', not '..tostring(command))
    if command then seen[command:match('^%S+')]=true; assert(p.previous==command) end
    advised()
    return p
end
-- Drags a card once. Where it was let go decides the place, so the command follows from what the row shows.
local function carry(card,to)
    local area,from=card.area,card.rank
    did(function() return ('%s %d %d'):format(area==G.hand and 'move_hand' or 'move_joker',from-1,card.rank-1) end,function()
        kit.still(card); input('drag',card,area.cards[to]); wait('dropped',function() return not G.CONTROLLER.dragging.target end)
        wait('moved',function() return card.rank~=from end)
    end)
end
local function find(area,key)
    for i,card in ipairs(area.cards) do if card.config.center.key==key then return card,i-1 end end
    error('no '..key)
end
local function add(...) for _,key in ipairs({...}) do add_joker(key,nil,true) end end
local function strong() level_up_hand(nil,'High Card',true,199) end
local function boss(key,r)
    r.ante,r.blind_ante=2,2
    r.blind_states={Small='Skipped',Big='Skipped',Boss='Select'}
    r.blind_choices.Boss=key
end
local function begin(change)
    run(8,change)
    wait('connected',kit.connected,95)
    assert(speed.request(4))
    wait('first page',function() return record.page and record.page.counts end)
    assert(record.page.reason=='start' and not record.page.command)
    advised()
end
local function inHand() return G.STATE==G.STATES.SELECTING_HAND end
-- Where the first cards lie that are face down, and what the command calls them.
local function down(n)
    local slots,bits={},0
    for i,c in ipairs(G.hand.cards) do
        if c.facing=='back' and #slots<n then slots[#slots+1]=i; bits=bits+2^(i-1) end
    end
    assert(#slots==n)
    return slots,bits
end
-- Contents for the next packs, from the left.
local function stock(kind,...)
    local keys,spawn={...},kind.create_card
    function kind:create_card(card,i)
        if keys[i] then return {set=G.P_CENTERS[keys[i]].set,area=G.pack_cards,key=keys[i],skip_materialize=true} end
        return spawn(self,card,i)
    end
end

-- Every command there is, by the player's own hands, with the adapter counting.
function cases.Each()
    local make=create_UIBox_blind_select
    function create_UIBox_blind_select(...)
        create_UIBox_blind_select=make
        G.GAME.used_vouchers.v_directors_cut=true
        return make(...)
    end
    for i=1,2 do stock(G.P_CENTERS['p_arcana_mega_'..i],'c_magician','c_hermit') end
    begin(function(g,r)
        g.dollars=90; strong(); add('j_joker','j_jolly','c_sun','c_pluto')
        r.blind_tags.Small='tag_charm'
    end)
    did('reroll_boss',rerollBoss)
    -- The tag opens its pack by itself. That is part of the skip, and no command.
    local p=did('skip',skipBlind); assert(p.view.state=='TAROT_PACK' and record.made.player==2)
    carry(G.hand.cards[1],4)
    did('pick 0 6',function() pick(hand(2,3)); take(G.pack_cards.cards[1]) end)
    shot('pack')
    did('skip_pack',pass)
    did('select',selectBlind)
    local suit=G.hand.config.sort~='suit desc'
    did(suit and 'sort 1' or 'sort 0',function()
        local first={unpack(G.hand.cards)}
        press(anywhere(suit and 'sort_hand_suit' or 'sort_hand_value'),function()
            for i,c in ipairs(first) do if G.hand.cards[i]~=c then return true end end
        end)
    end)
    carry(G.hand.cards[6],2)
    carry(G.jokers.cards[1],2)
    -- Raising cards and putting them back is no command and no new page.
    local n,made=count.page,record.made.player
    toggle(G.hand.cards[1]); toggle(G.hand.cards[4]); toggle(G.hand.cards[1]); toggle(G.hand.cards[4]); frames(8)
    assert(count.page==n and record.made.player==made)
    -- Consumables in another order: a page without a command that keeps its counts.
    local counts=record.page.counts
    p=did(nil,drag,G.consumeables.cards[1],2); assert(p.counts==counts and record.made.player==made)
    did('use 1 5',use,find(G.consumeables,'c_sun'),1,3)
    did('sell_consumable 0',sell,find(G.consumeables,'c_pluto'))
    did('discard 130',discard,2,8)
    did('play 8',play,4); assert(G.STATE==G.STATES.ROUND_EVAL)
    kit.shelf('j_blueprint','c_hermit')
    G.GAME.current_round.used_packs={'p_buffoon_normal_1','p_celestial_normal_1'}
    did('cash_out',cash)
    did('buy_use 0 0',buyUse,find(G.shop_jokers,'c_hermit'))
    did('buy 0',buy,find(G.shop_jokers,'j_blueprint'))
    did('redeem 0',spend,G.shop_vouchers.cards[1])
    did('reroll',reroll)
    did('sell_joker 1',sell,G.jokers.cards[2])
    did('open 0',spend,G.shop_booster.cards[1])
    did('pick 1 0',take,G.pack_cards.cards[2])
    did('open 0',spend,G.shop_booster.cards[1])
    did('skip_pack',pass)
    did('end_shop',leave)
    local all={}
    for op in pairs(seen) do all[#all+1]=op end
    table.sort(all); note('commands',#all,table.concat(all,' ')); assert(#all==20)
    assert(record.made.step==0)
end

-- What changes a card after it was marked. The fixture is only the opening; the package counts from there.
local function marks(joker,change)
    begin(function(g)
        add(joker)
        if change then change(g) end
    end)
    did('select',selectBlind)
    for _=1,2 do
        local at
        local function face()
            for i,c in ipairs(G.hand.cards) do if c.base.id>10 and c.base.id<14 and (joker~='j_midas_mask' or c.config.center.key=='c_base') then return i end end
        end
        at=joker=='j_midas_mask' and face() or joker~='j_midas_mask' and 1
        while not at do did('discard 31',discard,1,2,3,4,5); at=face() end
        did(('play %d'):format(2^(at-1)),play,at)
    end
end
function cases.Midas() marks('j_midas_mask') end
function cases.Vampire() marks('j_vampire',function() for _,c in ipairs(G.playing_cards) do c:set_ability(G.P_CENTERS.m_bonus) end end) end
function cases.Dna() marks('j_dna') end

-- A hand that lies face down: changed, thrown away unseen and played.
function cases.House()
    begin(function(g,r)
        boss('bl_house',r)
        add('c_strength','c_star')
    end)
    did('select',selectBlind)
    down(8); shot('house')
    local p=did('discard 17',discard,1,5); assert(#p.turned==0 and p.view.unseen.discarded==2)
    local function on(key,n)
        local slots,bits=down(n)
        local before=p.view.unseen.discarded
        p=did(('use 0 %d'):format(bits),use,find(G.consumeables,key),unpack(slots))
        assert(#p.turned==n and p.view.unseen.discarded==before); down(6)
    end
    on('c_strength',2); on('c_star',3)
    -- Two more from nowhere: a table that changed without a command.
    did(nil,add,'c_sigil','c_ouija')
    for _,key in ipairs({'c_sigil','c_ouija'}) do
        p=did('use 0 0',use,find(G.consumeables,key)); assert(#p.turned==6); down(6)
    end
    local slots,bits=down(3)
    p=did(('play %d'):format(bits),play,unpack(slots)); assert(#p.turned==3); shot('turned')
    slots,bits=down(1)
    did(('play %d'):format(bits),play,unpack(slots))
end

-- Hands that Loyalty Card does not count: not allowed by the blind, or while it is debuffed.
function cases.Psychic()
    begin(function(_,r) boss('bl_psychic',r); add('j_loyalty_card') end)
    did('select',selectBlind)
    did('play 1',play,1); did('play 31',play,1,2,3,4,5); did('play 1',play,1)
end
function cases.Heart()
    begin(function(_,r) boss('bl_final_heart',r); add('j_loyalty_card','j_joker') end)
    did('select',selectBlind)
    for _=1,3 do note('loyalty debuffed',find(G.jokers,'j_loyalty_card').debuff); did('play 1',play,1) end
end

-- The assistant joins late and is turned off for a while. Then a saved run goes on with its counts.
function cases.Off()
    guide.toggle(); assert(not guide.enabled)
    run(8)
    selectBlind(); wait('hand',function() return inHand() and speed.ready() end); play(1)
    wait('played',function() return inHand() and speed.ready() end); frames(10)
    assert(count.page==0 and not service.state and record.made.player==2)
    local function anew(reason)
        wait('page',function() return record.page and record.page.counts and record.page.reason==reason end,95); advised()
        assert(not record.page.command and not record.page.after); note('from empty',record.page.n,reason,record.made.player,record.page.previous)
    end
    guide.toggle(); anew('start'); assert(record.page.previous=='play 1' and record.made.player==2)
    did('discard 3',discard,1,2)
    -- Off and on again with nothing done in between: the counts are still those of this table.
    local p=record.page
    input('key','F8'); assert(not guide.enabled); frames(10)
    did(nil,guide.toggle); assert(record.page.counts==p.counts)
    input('key','F8'); assert(not guide.enabled)
    discard(1); wait('discarded',function() return inHand() and speed.ready() end); frames(10)
    assert(record.page.command==nil and #record.commands==1)
    guide.toggle(); anew('closed'); assert(record.made.player==4)
    p=did('play 2',play,2); shot('again')
    G.FUNCS.go_to_menu(); kit.menu()
    G.FUNCS.start_run(nil,{savetext=STR_UNPACK(get_compressed(G.SETTINGS.profile..'/save.jkr'))})
    -- To go on with a saved run unlocks a joker the first time.
    wait('unlocked',function() return G.OVERLAY_MENU and button(G.OVERLAY_MENU,'continue_unlock') end,60); frames(20)
    press(button(G.OVERLAY_MENU,'continue_unlock'),function() return not G.OVERLAY_MENU end)
    wait('continued',function() return record.page and record.page.view and record.page.counts end,60); advised()
    local q=record.page; assert(q.command=='play 2' and not q.reason and q.text==p.text and q.counts==p.counts)
    did('play 1',play,1)
end

-- Two clicks that leave no time for a page, and pages that no command led to. The package says only what stands here.
function cases.Hurry()
    local odd='{"z":[1,{},[],null],"a":"}\\",{\\"counts\\":0","v":1.50}'
    local function accept(p) kit.line(('{"v":1,"event":"page","game":"%s","n":%d,"counts":%s}'):format(p.game,p.n,odd)) end
    local function turn(steps)
        local p=kit.newest()
        if p.op~='page' then p=kit.pageSent(count.page) end
        accept(p)
        local a=kit.askSent(p)
        advice(a,steps(a)); advised()
        return p
    end
    local function none() return {{op='play',cards={'hand:1'}}} end
    local raw
    local tell=service.send
    function service.send(line) if line:find('"op":"page"',1,true) then raw=service.member(line,'counts') end; return tell(line) end
    kit.driven(function(g) g.dollars=60; strong(); add('j_joker','j_jolly','c_sun','c_pluto') end)
    turn(function() return {{op='select'}} end); assert(record.page.reason=='start' and raw=='null')
    local n=count.page
    selectBlind(); onward(n)
    local p=turn(function(a) return {{op='use',zone='consumables',ref=ref(a,'consumables',1),cards={'hand:1'}}} end)
    assert(p.command=='select' and raw=='null')
    -- Not asked again while its advice stands, but told. What it said comes back letter by letter.
    local asks=count.ask
    drag(G.consumeables.cards[1],2)
    wait('told',function() return count.page==p.n+1 end); p=kit.newest()
    assert(not p.command and raw==odd and guide.plan()); note('handed back',raw)
    -- The next such page has to wait for the counts of this one.
    drag(G.consumeables.cards[1],2); frames(12); assert(count.page==p.n and count.ask==asks)
    accept(p); wait('told later',function() return count.page==p.n+1 end); p=kit.newest(); assert(raw==odd and not p.command); accept(p)
    frames(5); assert(count.ask==asks and guide.plan())
    drag(G.hand.cards[1],3); wait('moved',function() return count.page==p.n+1 end); p=kit.newest()
    assert(p.command=='move_hand 0 2' and raw=='null' and guide.plan()); accept(p); frames(5); assert(count.ask==asks)
    -- F4 asks about the same table.
    input('key','F4'); wait('asked anew',function() return count.page==p.n+1 end); assert(raw==odd); p=turn(none)
    -- A joker moved while the hand is scored changes what the hand did.
    kit.quick(true); pick(hand(1))
    assert(speed.request(1))
    press(G.buttons:get_UIE_by_ID('play_button'),function() return not inHand() end)
    drag(G.jokers.cards[1],2); note('dragged',G.STATE,#record.commands)
    assert(#record.commands==2 and record.commands[1].command:match('^play') and record.commands[2].command=='move_joker 0 1')
    wait('round over',function() return count.page==p.n+1 end,60); p=kit.newest()
    assert(not p.command and raw=='null' and record.page.reason=='hurried' and record.page.previous=='move_joker 0 1')
    assert(speed.request(4)); turn(function() return {{op='cash_out'}} end)
    kit.shelf('j_zany','j_droll'); n=count.page; cash(); onward(n); p=turn(function() return {{op='reroll'}} end); assert(p.command=='cash_out')
    -- Two purchases in a row.
    local card,pack=G.shop_jokers.cards[1],G.shop_booster.cards[1]
    toggle(card); toggle(pack); wait('raised',function() return button(card.children.buy_button,'buy_from_shop') and button(pack.children.buy_button,'use_card') end)
    frames(20); assert(speed.request(1)); n=count.page
    local x,y=kit.center(button(card.children.buy_button,'buy_from_shop')); local a,b=kit.center(button(pack.children.buy_button,'use_card'))
    kit.send({choice='taps',action='taps',x=x,y=y,points={{x,y},{a,b}},step=true})
    onward(n); assert(speed.request(4)); p=kit.newest(); note('rush',record.page.reason,record.page.previous,raw)
    assert(not p.command and raw=='null' and record.page.reason=='hurried' and record.page.previous=='open 0' and card.area==G.jokers)
    turn(function() return {{op='skip_pack'}} end); shot('rush')
    -- After a refusal the package holds no page: the same table is told anew, from empty counts. Refused again, it has
    -- no advice, and the next one starts empty as well.
    n=count.page; pass(); onward(n); p=kit.newest(); assert(p.command=='skip_pack')
    kit.say('page-error',{game=p.game,n=p.n,code='counts'}); onward(p.n); p=kit.newest()
    assert(not p.command and raw=='null' and record.page.reason=='refused' and record.page.previous=='skip_pack' and not guide.reason)
    kit.say('page-error',{game=p.game,n=p.n,code='page'}); wait('refused',function() return guide.reason end)
    leave(); onward(p.n); p=kit.newest(); assert(not p.command and raw=='null' and record.page.reason=='refused')
    turn(function() return {{op='select'}} end)
    assert(record.made.step==0)
end

-- One suit in the whole deck, so that both ways to sort a hand give the same order.
local function flush()
    for _,c in ipairs(G.playing_cards) do c:set_base(G.P_CARDS['S_'..c.config.card_key:sub(3)]) end
end
local function sortBy(name)
    input('click',anywhere(name))
    wait('sorted by '..name,function() return G.hand.config.sort==(name=='sort_hand_suit' and 'suit desc' or 'desc') end)
end
-- Another way to sort is a command even if no card changes its place. The same way once more is none.
function cases.Sort()
    begin(flush)
    did('select',selectBlind); did('play 1',play,1)
    local function played() return JSON.encode(JSON.decode(record.page.counts).played) end
    local order,was,made,n={unpack(G.hand.cards)},played(),record.made.player,count.page
    assert(G.hand.config.sort=='desc' and #was>2)
    for i,x in ipairs({{'sort_hand_suit','sort 1','suit desc'},{'sort_hand_value','sort 0','desc'}}) do
        local p=did(x[2],sortBy,x[1])
        assert(p.view.sort_mode==x[3] and record.made.player==made+i and count.page==n+i and played()==was)
        for k,c in ipairs(order) do assert(G.hand.cards[k]==c) end
        sortBy(x[1]); frames(40)
        assert(record.made.player==made+i and count.page==n+i and not record.changed())
    end
    drag(G.hand.cards[2],5); wait('moved',function() return count.page==n+3 end)
    did('sort 0',sortBy,'sort_hand_value')
end

-- Every way a card can go, by hand and by a single step. The places are those of the card that went.
function cases.Turns()
    kit.driven(function() flush(); add('j_joker','j_jolly','j_zany','j_mad') end)
    local a=asked(); advice(a,{{op='select'}}); advised(); local n=count.page; kit.byHand(); onward(n)
    local previous='select'
    local function next() a=asked(n); note('previous',a.previous); assert(a.previous==previous,'asked after '..tostring(a.previous)..', not '..previous) end
    for _,zone in ipairs({'hand','jokers'}) do
        for _,by in ipairs({'player','step'}) do
            for _,way in ipairs({{2,3},{3,2},{1,4},{4,2}}) do
                next()
                local from,to=way[1],way[2]
                local card,made=G[zone].cards[from],record.made[by]
                advice(a,{{op='move',zone=zone,ref=ref(a,zone,from),anchor=ref(a,zone,to),side=to<from and 'before' or 'after'}}); advised()
                n=count.page
                if by=='player' then kit.byHand() else input('key','F9') end
                onward(n)
                local p=kit.newest()
                previous=('move_%s %d %d'):format(zone=='hand' and 'hand' or 'joker',from-1,to-1)
                note('went',by,previous,p.command)
                assert(G[zone].cards[to]==card and count.page==n+1 and record.made[by]==made+1)
                assert(p.command==previous and record.page.command==previous,'taken down as '..tostring(p.command)..', not '..previous)
            end
        end
    end
    -- The other way to sort, with no card changing its place: words are asked about again, a plan stays and is not.
    -- The moves have undone each other, so the hand lies sorted by rank again.
    next(); advice(a,{{op='move',zone='hand',ref=ref(a,'hand',1),anchor=ref(a,'hand',2),side='after'},
        {op='discard',cards={ref(a,'hand',1)}}}); advised(); assert(guide.manual); n=count.page
    sortBy('sort_hand_suit'); onward(n); local p=kit.newest(); previous='sort 1'
    assert(p.command==previous and p.visible.sort_mode=='suit desc' and count.page==n+1)
    next(); advice(a,{{op='play',cards={ref(a,'hand',1)}}}); advised(); n=count.page
    local asks=count.ask
    sortBy('sort_hand_value'); onward(n); p=kit.newest()
    assert(p.command=='sort 0' and p.visible.sort_mode=='desc'); frames(30)
    assert(count.page==n+1 and count.ask==asks and guide.plan() and guide.plan().kind=='play')
    kit.say('page',{game=p.game,n=p.n,counts={kept=true}}); frames(5)
    -- Two others change places while a card is held: that is no move of one card, and nobody guesses which it was.
    local native=Card.stop_drag
    function Card:stop_drag(...)
        Card.stop_drag=native
        local row=G.jokers.cards
        row[3].T.x,row[4].T.x=row[4].T.x,row[3].T.x; row[3],row[4]=row[4],row[3]
        return native(self,...)
    end
    n=count.page; drag(G.jokers.cards[1],2); onward(n); p=kit.newest()
    note('not guessed',p.command,p.counts,record.page.reason)
    assert(not p.command and not p.counts and record.page.reason=='unknown')
end

-- One way to play the same evening twice: every step by hand, or every step by F9. The two records must agree.
local function evening(how)
    local function go(steps,test)
        local a=asked(count.page-1)
        advice(a,steps(a)); advised()
        local n,plan=count.page,guide.plan()
        if how=='Player' then kit.byHand()
        elseif plan.kind=='reorder' then input('key','F9')
        else kit.byKey() end
        if test then test() end
        onward(n)
        if how=='Step' then wait('confirmed',function() return not step.pending end) end
        assert(record.page.command and not record.page.reason)
        note('went',record.page.command)
    end
    local function cards(a,...) local t={}; for i,slot in ipairs({...}) do t[i]=ref(a,'hand',slot) end; return t end
    local function at(zone,i,op,...)
        local slots={...}
        return function(a) return {{op=op,zone=zone,ref=ref(a,zone,i),cards=op~='buy' and not op:find('sell') and op~='open' and cards(a,unpack(slots)) or nil}} end
    end
    local function plain(op) return function() return {{op=op}} end end
    for i=1,2 do stock(G.P_CENTERS['p_arcana_mega_'..i],'c_magician','c_hermit') end
    kit.driven(function(g,r)
        boss('bl_house',r); g.dollars=60; strong(); add('j_joker','j_jolly','c_sun')
    end)
    assert(speed.request(4))
    go(plain('select'))
    go(at('consumables',1,'use',1,2))
    go(function(a) return {{op='move',zone='hand',ref=ref(a,'hand',1),anchor=ref(a,'hand',5),side='after'}} end)
    go(function(a) return {{op='discard',cards=cards(a,2,3)}} end,function() assert(#record.commands[1].turned==0) end)
    -- The face is taken down as the card turns over: not when the hand is accepted, and not when it is done.
    local played,faces,accepted={},0,false
    local slots,bits=down(2)
    for _,c in ipairs(hand(unpack(slots))) do played[c]=true end
    local submit,flip=G.FUNCS.play_cards_from_highlighted,Card.flip
    G.FUNCS.play_cards_from_highlighted=function(...)
        submit(...)
        local entry=record.commands[1]
        assert(entry.command=='play '..bits and entry.at and #entry.turned==0,'read before it was turned over')
        for c in pairs(played) do assert(c.facing=='back') end
        accepted=true; note('accepted face down',entry.at)
    end
    function Card:flip(...)
        local turning=played[self] and self.facing=='back' and faces<2
        flip(self,...)
        if turning then
            local entry=record.commands[1]
            faces=faces+1
            assert(accepted and #entry.turned==faces and not entry.settled and self.sprite_facing=='back','not read as it was turned over')
            note('turned',faces,entry.turned[faces].slot)
        end
    end
    go(function(a) return {{op='play',cards=cards(a,unpack(slots))}} end)
    G.FUNCS.play_cards_from_highlighted,Card.flip=submit,flip
    assert(faces==2)
    kit.shelf('j_zany','c_hermit'); G.GAME.current_round.used_packs={'p_arcana_mega_1','p_buffoon_normal_1'}
    go(plain('cash_out'))
    go(at('shop_jokers',2,'buy'))
    go(at('shop_jokers',1,'buy'))
    go(at('jokers',1,'sell_joker'))
    go(at('consumables',1,'use'))
    go(plain('reroll'))
    go(function(a) return {{op='move',zone='jokers',ref=ref(a,'jokers',1),anchor=ref(a,'jokers',2),side='after'}} end)
    go(at('shop_booster',1,'open'))
    go(at('pack_cards',1,'pick',2,3))
    go(plain('skip_pack'))
    go(plain('end_shop'))
    go(plain('skip'))
    local made=record.made
    note('made',made.player,made.step)
    assert(how=='Player' and made.step==0 or how=='Step' and made.player==0)
end
function cases.Player() evening('Player') end
function cases.Step() evening('Step') end

-- A whole game against the real build: mostly by the advice, with the player's own ideas in between.
function cases.Game()
    kit.quick(true)
    begin()
    local g=G.GAME
    local function room(card) return card.ability.set=='Joker' and #G.jokers.cards<G.jokers.config.card_limit
        or card.ability.consumeable and #G.consumeables.cards<G.consumeables.config.card_limit end
    local function at(state) return function() return G.STATE==G.STATES[state] end end
    local function spare() return inHand() and g.current_round.hands_left>2 end
    local function low(n)
        local list={unpack(G.hand.cards)}
        table.sort(list,function(a,b) return a.base.id<b.base.id end)
        local slots={}
        for i=1,n do for k,c in ipairs(G.hand.cards) do if c==list[i] then slots[i]=k end end end
        return unpack(slots)
    end
    local function rushed()
        for _,card in ipairs(G.shop_jokers.cards) do
            for _,pack in ipairs(G.shop_booster.cards) do
                if room(card) and card.cost+pack.cost<=g.dollars then return card,pack end
            end
        end
    end
    -- `n` is how often it may happen. Nothing here waits for the page of what it does.
    local ideas={
        {'cancel',n=6,when=inHand,act=function() toggle(G.hand.cards[1]); toggle(G.hand.cards[3]); toggle(G.hand.cards[1]); toggle(G.hand.cards[3]) end,still=true},
        {'move hand',n=12,when=function() return inHand() and #G.hand.cards>5 end,act=function() drag(G.hand.cards[2],5) end},
        {'rush',n=4,when=function() return G.STATE==G.STATES.SHOP and rushed() end,act=function()
            local card,pack=rushed()
            toggle(card); toggle(pack)
            wait('raised',function() return button(card.children.buy_button,'buy_from_shop') and button(pack.children.buy_button,'use_card') end)
            frames(15); assert(speed.request(1))
            local x,y=kit.center(button(card.children.buy_button,'buy_from_shop')); local a,b=kit.center(button(pack.children.buy_button,'use_card'))
            kit.send({choice='taps',action='taps',x=x,y=y,points={{x,y},{a,b}},step=true})
            speed.request(4)
        end},
        {'sort',n=8,when=inHand,act=function()
            local mode=G.hand.config.sort
            press(anywhere(mode=='desc' and 'sort_hand_suit' or 'sort_hand_value'),function() return G.hand.config.sort~=mode end)
        end},
        {'move joker',n=10,when=function() return #G.jokers.cards>1 end,act=function() drag(G.jokers.cards[1],2) end},
        {'discard',n=10,when=function() return inHand() and g.current_round.discards_left>1 end,act=function() discard(low(3)) end},
        {'items',n=8,when=function() return #G.consumeables.cards>1 end,act=function() drag(G.consumeables.cards[1],2) end},
        {'play',n=5,when=function() return spare() and g.round_resets.ante<4 end,act=function() play(low(2)) end},
        {'reroll',n=5,when=function() return G.STATE==G.STATES.SHOP and g.dollars>g.current_round.reroll_cost+15 end,act=reroll},
        {'sell item',n=2,when=function() return #G.consumeables.cards>0 and g.round>3 end,act=function() sell(G.consumeables.cards[1]) end},
        {'pass',n=2,when=function() return G.booster_pack and g.round>2 and button(G.booster_pack,'skip_booster') end,act=pass},
        {'skip',n=1,when=function() return at('BLIND_SELECT')() and g.blind_on_deck=='Small' and g.round>5 end,act=skipBlind},
        {'pack and item',n=3,when=function()
            return G.booster_pack and #G.consumeables.cards>0 and G.consumeables.cards[1].ability.set=='Planet' end,
            act=function() use(G.consumeables.cards[1]) end},
    }
    local turns,done=0,{}
    while not kit.over() and now()-kit.began<kit.limit-60 do
        wait('advice',function() return kit.over() or kit.answered() end,90)
        if kit.over() then break end
        turns=turns+1
        local n,idea=count.page
        if turns%3==0 then
            for i,x in ipairs(ideas) do
                if (done[x[1]] or 0)<x.n and x.when() then idea=table.remove(ideas,i); ideas[#ideas+1]=idea; break end
            end
        end
        if idea then
            done[idea[1]]=(done[idea[1]] or 0)+1
            note('idea',idea[1],G.GAME.round,n)
            idea.act()
            if idea.still then n=-1 end
        else
            local plan=guide.plan()
            note('decision',plan and plan.kind or guide.manual and kit.last().action.steps[1].op or 'none',plan and plan.label or guide.status,g.round,n)
            if plan then kit.byHand()
            elseif guide.manual then kit.byWords()
            else note('no advice',guide.reason,guide.hint); pass() end
        end
        onward(n)
    end
    local list={}
    for name,times in pairs(done) do list[#list+1]=name..' '..times end
    table.sort(list)
    frames(10); shot('end')
    kit.save('coverage',table.concat(list,'\n')..'\n'..(kit.over() and (g.win_notified and 'won' or 'lost') or 'stopped')..' ante '..g.round_resets.ante
        ..' round '..g.round..'\nplayer '..record.made.player..' step '..record.made.step..'\n')
    assert(kit.over(),'the game did not end in time')
end

return {begin=begin,did=did,down=down,hand=hand,pick=pick,play=play,discard=discard,use=use,find=find,add=add,boss=boss,stock=stock,
    selectBlind=selectBlind,cash=cash,buy=buy,spend=spend,take=take,pass=pass,leave=leave,reroll=reroll}
