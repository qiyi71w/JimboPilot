-- Route R: one evening, broken off in every way there is. Each step leaves one line in steps.jsonl, to be compared
-- with an evening that nobody broke off by tests/saved.py. Loaded by advice.lua after record.lua, which lends its hands.
local cases,kit,hands=...
local note,wait,frames,input,shot=kit.note,kit.wait,kit.frames,kit.input,kit.shot
local guide,step,service,page,record=JimboPilot.guidance,JimboPilot.step,JimboPilot.service,JimboPilot.page,JimboPilot.record
local null=page.null
local out=assert(io.open(os.getenv('HOME')..'/evidence/steps.jsonl','w'))
local file='jimbopilot-evening'
-- To go on with a saved run unlocks this joker the first time, and the page tells what is still locked.
G.P_CENTERS.j_throwback.unlocked=true
-- The game itself forgets one flag of the last blind when it goes on with a saved run, with or without the assistant.
local function plain(text) return (text:gsub('"prepped":%a+','"prepped":0')) end

-- What the package gets, as it is sent. A page that is only told once more, for its counts, is `base`.
local sent={}
local send=service.send
function service.send(line)
    local m=JSON.decode(line)
    if m.op=='page' then
        sent[#sent+1]={n=m.n,game=m.game,command=m.command,counts=service.member(line,'counts'),visible=service.member(line,'visible'),
            turned=service.member(line,'turned'),base=m.n~=record.page.n}
    end
    return send(line)
end

local function inHand() return G.STATE==G.STATES.SELECTING_HAND end
local function path() return G.SETTINGS.profile..'/save.jkr' end
-- A new page that the package has answered.
local function told(p)
    wait('page told',function() return record.page and record.page.view and record.page~=p and record.page.counts and not record.commands[1] end,95)
    return record.page
end
local function goOn(text)
    local p=record.page
    G.FUNCS.start_run(nil,{savetext=STR_UNPACK(text)})
    wait('running',function() return G.STAGE==G.STAGES.RUN and G.GAME and not G.screenwipe end,60)
    assert(not guide.enabled or JimboPilot.speed.request(4))
    return p
end
local function toMenu() G.FUNCS.go_to_menu(); kit.menu() end

-- The evening. A card that lies face down is turned over by the hand before the game saves. `at` names the places
-- where it is broken off. A blind is won when the script wants it: once the hand is on its way, nobody reads the
-- table until it is over.
local function weak() G.GAME.blind.chips=1 end
local evening={
    {at='first blind'},
    {'select',hands.selectBlind},
    {function() local _,bits=hands.down(2); return 'play '..bits end,function() hands.play(unpack((hands.down(2)))) end,at='face down'},
    {'use 1 0',function() hands.use(hands.find(G.consumeables,'c_hermit')) end},
    {'discard 3',function() hands.discard(1,2) end,at='discard'},
    {'play 5',function() hands.play(1,3) end,at='hand'},
    {'play 1',function() hands.play(1); weak() end,at='cash'},
    {'cash_out',function()
        kit.shelf('j_jolly','j_zany'); G.GAME.current_round.used_packs={'p_arcana_mega_1','p_buffoon_normal_1'}
        hands.cash()
    end,at='shop'},
    {'buy 0',function() hands.buy(G.shop_jokers.cards[1]) end},
    {'reroll',hands.reroll,at='reroll'},
    {'open 0',function() hands.spend(G.shop_booster.cards[1]) end,at='pack'},
    {'pick 0 6',function() hands.pick(hands.hand(2,3)); hands.take(G.pack_cards.cards[1]) end,at='second pick'},
    {'skip_pack',hands.pass,at='left pack'},
    {'open 0',function() hands.spend(G.shop_booster.cards[1]) end},
    {'pick 0 0',function() hands.take(G.pack_cards.cards[1]) end,at='joker picked'},
    {'end_shop',hands.leave,at='next blind'},
    {'select',hands.selectBlind,at='selected'},
    {'play 2',function() hands.play(2) end},
    {'play 3',function() hands.play(1,2); weak() end,at='last'},
}
local trail={}
local function keep(k,p,how)
    local entry={step=k,at=evening[k].at or '',how=how,game=G.GAME.jimbopilot,command=p.command or null,turned=p.turned,
        counts=p.counts,text=p.text,reason=p.reason or null}
    if type(p.turned)=='string' then entry.turned=p.turned else entry.turned=page.encode(p.turned) end
    -- What the package was really told.
    local m=sent[#sent]
    assert(m.n==p.n and m.visible==p.text and not m.base)
    entry.sent=m.counts
    out:write(page.encode(entry),'\n'); out:flush()
    local was=trail[k]
    assert(not was or was.counts==p.counts and plain(was.text)==plain(p.text),'another page or other counts than before at step '..k)
    if how=='played' then trail[k]={text=p.text,counts=p.counts} end
    note('step',k,how,p.n,p.command,p.reason)
end
-- Where a run that was broken off after step k goes on. The game can have saved it some steps earlier. If only the
-- package was replaced, the table is the very same.
local function found(k,p,how)
    for j=k,how=='kill' and k or 1,-1 do
        if trail[j].text==p.text or how~='kill' and plain(trail[j].text)==plain(p.text) then
            assert(trail[j].counts==p.counts,'other counts at step '..j)
            assert(j==1 or not p.reason,'started empty at step '..j..': '..tostring(p.reason))
            assert(j==k or not evening[k].saved,'the game saved earlier than step '..k)
            keep(j,p,how); note('goes on',k,j); kit.advised()
            return j
        end
    end
    kit.save('unknown.json',p.text); kit.save('expected.json',trail[k].text)
    error('no such page after step '..k)
end
local function begin()
    for i=1,2 do hands.stock(G.P_CENTERS['p_arcana_mega_'..i],'c_magician','c_hermit') end
    hands.begin(function(g,r)
        hands.boss('bl_house',r)
        g.dollars=60; hands.add('j_joker','c_sun','c_hermit')
    end)
    keep(1,record.page,'played')
end
local function play(k)
    local s=evening[k]
    local command=type(s[1])=='function' and s[1]() or s[1]
    keep(k,hands.did(command,s[2]),'played')
end
-- `broken(k)` after each place once, and the step to go on after.
local function walk(k,broken,done)
    done=done or {}
    while true do
        local at=evening[k].at
        if broken and at and not done[at] then done[at]=true; k=broken(k,done) or k end
        if k==#evening then break end
        k=k+1; play(k)
    end
    assert(record.made.step==0)
end

function cases.Whole() begin(); walk(1) end

-- Back to the menu and on with the saved run, in the same client.
local function menu()
    local game=G.GAME.jimbopilot
    walk(1,function(k)
        toMenu()
        local p=told(goOn(get_compressed(path())))
        assert(G.GAME.jimbopilot==game,'another name for the same run')
        return found(k,p,'menu')
    end)
    return game
end
function cases.Menu()
    begin()
    local game=menu()
    toMenu(); kit.run(8); told(); assert(G.GAME.jimbopilot~=game and record.page.reason=='start' and sent[#sent].game==G.GAME.jimbopilot)
end

-- The client ends at each place. The next one starts with its data and goes on.
function cases.Quit()
    local done,k={},nil
    local function quit(j,places)
        -- As a player does it, through the menu of the game. That also has it write what it has saved.
        input('key','Escape'); wait('paused',function() return G.SETTINGS.paused and not G.FILE_HANDLER.run end); frames(20)
        local rows={}
        for i,t in pairs(trail) do rows[tostring(i)]=t end
        love.filesystem.write(file,page.encode{step=j,done=places,trail=rows,game=G.GAME.jimbopilot})
        note('quits',j,evening[j].at); kit.save('again',evening[j].at)
        return #evening
    end
    local before=love.filesystem.read(file)
    if before then
        before=JSON.decode(before)
        for i,t in pairs(before.trail) do trail[tonumber(i)]=t end
        for i=1,2 do hands.stock(G.P_CENTERS['p_arcana_mega_'..i],'c_magician','c_hermit') end
        goOn(get_compressed(path()))
        assert(G.GAME.jimbopilot==before.game,'another name for the same run')
        k,done=found(before.step,told(),'quit'),before.done
    else begin(); k=1 end
    walk(k,quit,done)
end

-- The package's process is ended: at rest, or while the game still carries out the command.
local function killed(k,p,how)
    wait('ended',function() return service.state~='ready' end,20)
    if service.stopped then note('stopped',service.reason); input('key','F4') end
    return found(k,told(p),how)
end
function cases.Kill()
    begin()
    walk(1,function(k) local p=record.page; kit.kill(); return killed(k,p,'kill') end)
end
local function cut()
    for k=2,#evening do
        local s,p=evening[k],record.page
        local command=type(s[1])=='function' and s[1]() or s[1]
        if s.at then
            -- Below 4x the animation outlasts the way to the process and back.
            assert(JimboPilot.speed.request(1))
            s[2]()
            wait('accepted',function() return record.commands[1] or record.page~=p end)
            kit.kill()
            wait('ended',function() return service.state~='ready' end,20)
            -- What the record goes back to. The same page as before, unless the next one was quicker than all this.
            local early=record.page==p
            note('cut',s.at,early)
            if service.stopped then input('key','F4') end
            p=told(record.page)
            assert(not p.reason and p.command==(early and command or nil),'not counted: '..tostring(p.command)..' '..tostring(p.reason))
            assert(JimboPilot.speed.request(4))
            keep(k,p,'cut'); kit.advised()
        else play(k) end
    end
end
function cases.Cut() begin(); cut() end

-- Another evening: another Boss, sales in the middle of a round, a card used as it is bought, and a voucher. It is broken
-- off by way of the menu first. Then the same evening comes once more, and the package is ended after each of them.
-- The game saves with another Boss, but not with the rest: `saved` are the first times it does so after them.
function cases.Trade()
    evening={
        {},
        {'reroll_boss',hands.rerollBoss,at='boss',saved=true},
        {'select',hands.selectBlind},
        {'sell_joker 0',function() hands.sell(G.jokers.cards[1]) end,at='joker sold'},
        {'sell_consumable 0',function() hands.sell(G.consumeables.cards[1]) end,at='item sold'},
        {'play 1',function() hands.play(1); weak() end,at='cash',saved=true},
        {'cash_out',function() kit.shelf('c_hermit','j_zany'); hands.cash() end},
        {function() return ('buy_use %d 0'):format((select(2,hands.find(G.shop_jokers,'c_hermit')))) end,
            function() hands.buyUse((hands.find(G.shop_jokers,'c_hermit'))) end,at='used'},
        {'redeem 0',function() hands.spend(G.shop_vouchers.cards[1]) end,at='redeemed'},
        {'reroll',hands.reroll,at='reroll',saved=true},
        {'end_shop',hands.leave},
    }
    local function open()
        -- The button for another Boss is made together with the blinds.
        local make=create_UIBox_blind_select
        function create_UIBox_blind_select(...)
            create_UIBox_blind_select=make
            G.GAME.used_vouchers.v_directors_cut=true
            return make(...)
        end
        hands.begin(function(g) g.dollars=90; hands.add('j_joker','j_jolly','c_sun','c_pluto') end)
        keep(1,record.page,'played')
    end
    open(); menu()
    toMenu(); open(); cut()
end

-- One grant moves cards and then plays. The package ends after the first move: nothing more is done, and the counts go
-- on from the table as it lies. The package counts for real, only its advice is replaced.
function cases.Between()
    hands.begin(function() hands.add('j_joker','j_jolly') end)
    hands.did('select',hands.selectBlind); hands.did('play 1',hands.play,1)
    local steps
    local decode=JSON.decode
    function JSON.decode(text)
        local m=decode(text)
        if steps and type(m)=='table' and m.event=='immediate' then m.action={steps=steps(kit.newest()),reread=true,sale_prefix=false} end
        return m
    end
    local function offer()
        steps=function(a) return {{op='move',zone='jokers',ref=kit.ref(a,'jokers',2),anchor=kit.ref(a,'jokers',1),side='before'},
            {op='move',zone='hand',ref=kit.ref(a,'hand',1),anchor=kit.ref(a,'hand',4),side='after'},
            {op='play',cards={kit.ref(a,'hand',1),kit.ref(a,'hand',2)}}} end
        local n=kit.count.page
        input('key','F4'); kit.onward(n)
        wait('moves',function() local plan=guide.plan(); return plan and plan.final and plan.ready end)
        steps=nil
        return record.page
    end
    local p=offer()
    local spent,made=kit.facts(),record.made.step
    input('key','F9'); wait('moved',function() return record.made.step==made+1 end); kit.hold(true)
    p=told(p); assert(p.command=='move_joker 1 0' and not p.reason)
    wait('second move held',kit.held)
    assert(step.status=='单步执行')
    local counts,held=p.counts,kit.held()
    kit.kill(); wait('ended',function() return service.state~='ready' end,20)
    assert(step.status~='单步执行' and not guide.plan(),'the grant is still there')
    kit.hold(false); held.due=0; step.wake(held)
    p=told(p)
    note('went on',p.reason,p.command,sent[#sent].counts==counts,p.counts==counts)
    assert(not p.reason and not p.command and sent[#sent].counts==counts and p.counts==counts)
    kit.advised(); frames(20)
    assert(kit.facts()==spent and record.made.step==made+1,'the old grant acted')
    -- The whole of it, counted from there on.
    p=offer(); input('key','F9')
    wait('played',function() return record.page and record.page.command=='play 9' and record.page.counts end,60)
    assert(not record.page.reason and record.made.step==made+4 and #decode(record.page.counts).played==3)
    kit.advised(); hands.did('discard 3',hands.discard,1,2)
end

-- Saved runs that lack something or hold nonsense. They go on all the same, from empty counts.
function cases.Broken()
    hands.begin()
    hands.did('select',hands.selectBlind)
    local earlier=record.page.text
    hands.did('play 1',hands.play,1)
    local now=record.page
    toMenu()
    local good=get_compressed(path())
    local original=STR_UNPACK(good)
    local name=original.GAME.jimbopilot
    local kept=original.JimboPilot
    assert(kept.command=='play 1' and kept.turned=='[]' and name:match('^%x+$') and #name==16)
    for key,value in pairs(kept) do assert(type(value)=='string',key) end
    local function check(label,change,expect)
        local saved=STR_UNPACK(good)
        change(saved,saved.JimboPilot)
        -- Through the game's own file, as it would come back.
        compress_and_save(path(),saved)
        local first,made=#sent,service.stopped
        local p=goOn(get_compressed(path()))
        p=told(p)
        local same=G.GAME.jimbopilot==name
        note('broken',label,p.reason,p.command,same,#sent-first,p.previous)
        assert(same==not expect.renamed and G.GAME.jimbopilot:match('^%x+$') and #G.GAME.jimbopilot==16)
        assert(p.reason==expect.reason and p.command==expect.command,label..': '..tostring(p.reason)..' '..tostring(p.command))
        local m=sent[#sent]
        assert(m.game==G.GAME.jimbopilot and m.visible==now.text,'another table')
        if expect.reason then assert(m.counts=='null' and not m.command)
        else assert(p.counts==now.counts) end
        kit.advised(); assert(guide.plan(),'no advice after '..label)
        if expect.after then expect.after()
        else hands.did('play 2',hands.play,2) end
        toMenu()
    end
    check('whole',function() end,{command='play 1'})
    check('phase one',function(s) s.JimboPilot,s.GAME.jimbopilot=nil,nil end,{reason='start',renamed=true})
    check('no record',function(s) s.JimboPilot=nil end,{reason='start'})
    check('not a table',function(s) s.JimboPilot='gone' end,{reason='start'})
    check('no page',function(_,k) k.page=nil end,{reason='start'})
    check('half a page',function(_,k) k.page=k.page:sub(1,#k.page/2) end,{reason='start'})
    check('not a page',function(_,k) k.page='{"state":"SHOP"}' end,{reason='refused'})
    check('two lines',function(_,k) k.counts=k.counts:gsub(',',',\n',1) end,{reason='start'})
    check('half the counts',function(_,k) k.counts=k.counts:sub(1,-9) end,{reason='start'})
    check('no counts',function(_,k) k.counts=7 end,{reason='start'})
    check('other version',function(_,k) local n; k.counts,n=k.counts:gsub('"v":1','"v":2'); assert(n==1) end,{reason='refused'})
    check('other fields',function(_,k) local n; k.counts,n=k.counts:gsub('"missed":0','"missed":0,"late":0'); assert(n==1) end,{reason='refused'})
    check('less than none',function(_,k) local n; k.counts,n=k.counts:gsub('"missed":0','"missed":-1'); assert(n==1) end,{reason='refused'})
    check('no such command',function(_,k) k.command='dance 3' end,{reason='refused',after=function()
        assert(record.page.previous==nil); hands.did('play 2',hands.play,2)
    end})
    check('odd command',function(_,k) k.command={} end,{reason='start'})
    check('no such card',function(_,k) k.turned='[{"slot":0,"card":{}}]' end,{reason='refused'})
    check('no cards',function(_,k) k.turned=nil end,{reason='start'})
    check('another page',function(_,k) k.page,k.command,k.turned=earlier,nil,nil end,{reason='unknown'})
    check('this page',function(_,k) k.page,k.counts,k.command,k.turned=now.text,now.counts,nil,nil end,{})
    check('odd name',function(s) s.GAME.jimbopilot='JimboPilot' end,{command='play 1',renamed=true})
    shot('broken')
end

-- Consumables change places, which is no command: the counts go on as they are. So they do after a saved run has gone
-- on with a command or without one, and after the package was replaced.
function cases.Loaded()
    begin(); play(2); play(3)
    local function swap(label)
        local counts=record.page.counts
        assert(#JSON.decode(counts).played>0)
        for turn=1,2 do
            local p=record.page
            kit.drag(G.consumeables.cards[1],2); p=told(p)
            local m=sent[#sent]
            note('swapped',label,turn,p.reason,p.command,p.counts==counts,m.counts==counts)
            assert(not p.reason and not p.command and not m.command and m.counts==counts and p.counts==counts,'counted anew '..label)
            kit.advised()
        end
    end
    swap('before')
    toMenu(); found(3,told(goOn(get_compressed(path()))),'menu')
    assert(record.page.command and record.page.previous==record.page.command)
    swap('after a command')
    local p=record.page
    kit.kill(); wait('ended',function() return service.state~='ready' end,20); told(p); kit.advised()
    swap('after a restart')
    p=record.page
    toMenu()
    local saved=STR_UNPACK(get_compressed(path()))
    saved.JimboPilot={page=p.text,counts=p.counts}
    compress_and_save(path(),saved)
    p=told(goOn(get_compressed(path()))); kit.advised()
    assert(not p.reason and not p.command)
    swap('after the same page')
end

-- The game saves in the middle of the click that opens a pack. While the assistant is off that is no page to go on from.
function cases.OffPack()
    begin()
    for k=2,10 do play(k) end
    local name=G.GAME.jimbopilot
    guide.toggle(); assert(not guide.enabled)
    hands.spend(G.shop_booster.cards[1])
    wait('pack',function() return G.pack_cards and G.pack_cards.cards and #G.pack_cards.cards>0 end,60); frames(30)
    local t=G.culled_table
    note('saved while off',t.ACTION~=nil,t.JimboPilot~=nil,t.GAME.jimbopilot)
    assert(t.ACTION and not t.JimboPilot and t.GAME.jimbopilot==name,'counts were saved with what was done while off')
    toMenu(); goOn(get_compressed(path()))
    guide.toggle(); assert(guide.enabled)
    local p=told()
    note('goes on',p.reason,p.command,sent[#sent].counts)
    assert(p.reason=='start' and not p.command and sent[#sent].counts=='null' and G.GAME.jimbopilot==name)
    kit.advised()
end

-- Counts that are well formed but cannot be: a card still in the hand was played this round. The package refuses them
-- at once. They are handed over one time, out of a saved run or to a new process, and nothing ends over them.
function cases.Poison()
    hands.begin()
    hands.did('select',hands.selectBlind)
    local function played()
        local card=G.hand.cards[1]
        return ('"played":[["%s",%d,"%s","","",0,1,1,1,1]]'):format(card.config.center.key,card.base.id,card.base.suit)
    end
    local wrong=played()
    hands.did('play 1',hands.play,1)
    toMenu()
    local saved=STR_UNPACK(get_compressed(path()))
    local name,k=saved.GAME.jimbopilot,saved.JimboPilot
    assert(k.command=='play 1' and not k.counts:find('"played"',1,true))
    k.counts=k.counts:sub(1,-2)..','..wrong..'}'
    compress_and_save(path(),saved)
    local faults,refusals=0,0
    service.onFault(function(reason) faults=faults+1; note('fault',reason,step.status) end)
    local decode=JSON.decode
    function JSON.decode(text)
        local m=decode(text)
        if type(m)=='table' and m.event=='page-error' and m.code=='counts' then refusals=refusals+1 end
        return m
    end
    -- Goes on from the page before with those counts once, then without any.
    local function once(label,first,counts,p)
        local times=0
        assert(counts)
        for i=first+1,#sent do
            note('told',label,sent[i].n,sent[i].base,sent[i].command,sent[i].counts)
            if sent[i].counts==counts then times=times+1 end
        end
        note('poison',label,p.reason,faults,refusals,times)
        assert(times==1 and p.reason=='refused' and not p.command and sent[#sent].counts=='null' and G.GAME.jimbopilot==name)
        assert(service.state=='ready' and not service.stopped)
        kit.advised()
    end
    local first=#sent
    local p=told(goOn(get_compressed(path())))
    once('saved',first,k.counts,p); assert(faults==0 and refusals==1)
    hands.did('play 2',hands.play,2)
    -- The same from memory. The only process that ends is the one ended here.
    local good=record.page
    local counts,n=good.counts:gsub('"played":%[%[.-%]%]',played()); assert(n==1,good.counts)
    good.counts,first=counts,#sent
    kit.kill(); wait('ended',function() return service.state~='ready' end,20)
    p=told(good)
    once('memory',first,counts,p); assert(faults==1 and refusals==2)
    hands.did('discard 2',hands.discard,2); frames(60); assert(faults==1 and refusals==2)
end

-- Counts over which a process ends. They are handed over one time and no more; then it goes on without them. The
-- package says only what stands here.
function cases.Fatal()
    local faults=0
    service.onFault(function(reason) faults=faults+1; note('fault',reason,step.status) end)
    kit.driven()
    -- Takes the page and gives advice on it, so that choosing cards asks for nothing more.
    local function served(n)
        local p=kit.pageSent(n); kit.accept(p)
        local a=kit.askSent(p)
        kit.advice(a,{inHand() and {op='play',cards={kit.ref(a,'hand',1)}} or {op='select'}}); kit.advised()
        return kit.count.page
    end
    -- The process ends. Returns all that the next one is told of the table as it stands.
    local function ends(label)
        local before,first,n=faults,#sent,kit.count.page
        kit.line('exit'); wait('ended '..label,function() return faults>before end)
        -- The third end within ten minutes: the player has to ask for another.
        if service.stopped then frames(5); input('key','F4') end
        wait('connected again',kit.connected,60); kit.pageSent(n); frames(20)
        for i=first+1,#sent do note('told',label,sent[i].n,sent[i].base,sent[i].command,sent[i].counts,record.page.reason) end
        assert(faults==before+1 and #sent==first+1,'told more than once')
        return sent[#sent]
    end
    local function without(m) assert(m.counts=='null' and not m.command and record.page.reason=='restart','those counts came back') end
    local n=served(0); hands.selectBlind()
    n=served(n); hands.play(1)
    served(n)
    local name=G.GAME.jimbopilot
    toMenu(); n=kit.count.page; goOn(get_compressed(path())); kit.pageSent(n)
    local base,now=sent[#sent-1],sent[#sent]
    assert(base.base and base.counts~='null' and now.command=='play 1' and now.game==name)
    -- It ends over the command that follows the saved counts.
    without(ends('after a saved run')); assert(faults==1 and G.GAME.jimbopilot==name)
    n=served(n)
    -- At rest the next process gets the counts of this table. It ends over the next command, and they are gone.
    local counts=assert(record.page.counts)
    local m=ends('at rest'); assert(m.counts==counts and not m.command and not record.page.reason)
    n=served(n); hands.play(1); m=kit.pageSent(n); assert(m.command=='play 1')
    without(ends('after a restart')); assert(faults==3)
    n=served(n); hands.discard(1); m=kit.pageSent(n); assert(m.command=='discard 1' and not record.page.reason)
    served(n); assert(faults==3)
end

-- A page that is refused while its advice still stands. The package says only what stands here.
function cases.Follow()
    local a
    local function cards(...) local t={}; for i,slot in ipairs({...}) do t[i]=kit.ref(a,'hand',slot) end; return t end
    local function status() return guide.status..' '..tostring(step.status) end
    kit.driven(function(g,r) r.discards,g.current_round.discards_left=20,20; hands.add('j_joker','j_jolly','j_zany') end)
    a=kit.asked(); kit.advice(a,{{op='select'}}); kit.advised()
    local n=kit.count.page; kit.byHand(); kit.onward(n)
    local heard
    local decode=JSON.decode
    function JSON.decode(text)
        local m=decode(text)
        if type(m)=='table' and (m.event=='page-error' or m.event=='reject') then heard=m end
        return m
    end
    -- Answers the page that only followed. At the end of the very frame that brings it nothing may be left.
    local function refuse(label,p,event,grant)
        local before=guide.plan(); assert(before)
        -- Not about this page: dropped.
        for _,other in ipairs({{game=p.game,n=p.n-1},{game=p.game,n=p.n+1},{game='other',n=p.n},{n=p.n}}) do
            other.code='order'; heard=nil; kit.say('page-error',other); wait('heard',function() return heard end); frames(3)
            assert(guide.plan()==before and kit.count.page==p.n,'an error about something else counted')
        end
        local held=grant and kit.held()
        heard=nil; kit.say(event,event=='reject' and {code='invalid'} or {game=p.game,n=p.n,code='order'})
        while not heard do coroutine.yield() end
        note('refused',label,status(),guide.plan())
        assert(not guide.plan() and not guide.target() and not guide.reason,'the old advice is still there')
        if held then assert(step.status=='已停止','the grant is still there') end
        local asks,spent=kit.count.ask,kit.facts()
        kit.hold(false)
        if held then held.due=0; step.wake(held) end
        wait('registered anew',function() return kit.count.page==p.n+1 end)
        local q=kit.newest(); local s=sent[#sent]
        assert(not q.command and s.counts=='null' and record.page.reason=='refused' and kit.count.ask==asks)
        frames(20); assert(kit.facts()==spent,'the old grant acted')
        kit.accept(q); a=kit.askSent(q); note('asked anew',label,a.previous)
        return q
    end
    for _,event in ipairs({'page-error','reject'}) do
        -- The player moves one card while the advice stands.
        a=kit.asked(n); kit.advice(a,{{op='play',cards=cards(1)}}); assert(kit.advised().kind=='play')
        n=kit.count.page; kit.drag(G.hand.cards[2],5); kit.onward(n)
        local p=kit.newest(); assert(p.command and p.command:match('^move_hand') and guide.plan())
        refuse('moved by hand',p,event)
        kit.advice(a,{{op='discard',cards=cards(1)}}); assert(kit.advised().kind=='discard')
        -- One grant for two moves, alone or before something else. The page of the first is refused before the second is made.
        for _,last in ipairs({false,true}) do
            n=kit.count.page; input('key','F4'); kit.onward(n); a=kit.asked(n)
            kit.advice(a,{{op='move',zone='jokers',ref=kit.ref(a,'jokers',3),anchor=kit.ref(a,'jokers',1),side='before'},
                {op='move',zone='jokers',ref=kit.ref(a,'jokers',2),anchor=kit.ref(a,'jokers',1),side='before'},
                last and {op='discard',cards=cards(1,2)} or nil})
            assert(kit.advised().kind==(last and 'discard' or 'reorder') and guide.plan().moves); n=kit.count.page
            local made=record.made.step
            input('key','F9'); wait('moved',function() return record.made.step==made+1 end); kit.hold(true); kit.onward(n)
            wait('second move held',kit.held)
            refuse('moved by a step'..(last and ' before a discard' or ''),kit.newest(),event,true)
            assert(record.made.step==made+1)
            -- Advice comes back and can be carried out.
            kit.advice(a,{{op='discard',cards=cards(1)}}); assert(kit.advised().kind=='discard')
            n=kit.count.page; kit.byKey(); kit.onward(n); assert(kit.newest().command=='discard 1')
            if not last then a=kit.asked(n); kit.advice(a,{{op='play',cards=cards(1)}}); kit.advised() end
        end
    end
    -- A page without earlier counts that is refused has no advice, and is not told again.
    a=kit.asked(n); n=kit.count.page; input('key','F4'); kit.onward(n)
    local p=kit.newest(); kit.say('page-error',{game=p.game,n=p.n,code='counts'}); kit.onward(p.n)
    p=kit.newest(); assert(sent[#sent].counts=='null'); kit.say('page-error',{game=p.game,n=p.n,code='page'})
    wait('no advice',function() return guide.reason end); frames(30)
    assert(guide.status=='当前局面没有建议' and kit.count.page==p.n)
end
