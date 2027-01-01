-- Route G: every way for a run to end, and what the results make of it. Loaded by advice.lua after record.lua, which
-- lends its hands. Some cases go on in the next client, with the data of this one; `again` tells the next part.
local cases,kit,hands=...
local note,wait,frames,input,shot,press,anywhere=kit.note,kit.wait,kit.frames,kit.input,kit.shot,kit.press,kit.anywhere
local guide,speed,record,results=JimboPilot.guidance,JimboPilot.speed,JimboPilot.record,JimboPilot.results
local tally=assert(SMODS.load_file('tally.lua','JimboPilot'))()
local folder,file='JimboPilot/records/','jimbopilot-part'
-- To go on with a saved run unlocks this joker the first time.
G.P_CENTERS.j_throwback.unlocked=true
local before=love.filesystem.read(file)
before=before and JSON.decode(before) or {part=1}

local function inHand() return G.STATE==G.STATES.SELECTING_HAND end
local function savePath() return G.SETTINGS.profile..'/save.jkr' end
local function listed() return love.filesystem.read(folder..G.SETTINGS.profile..'.jsonl') or '' end
-- The sums of the profile as `won lost broken open`, in memory and in its file alike. No run is there twice.
local function expect(label,wanted)
    frames(3)
    local rows=results.entries()
    local s,seen,filed=tally.sum(rows),{},0
    for _,one in ipairs(rows) do assert(not seen[one.id],'twice'); seen[one.id]=true end
    local got=('%d %d %d %d'):format(s.won,s.lost,s.broken,s.started-s.won-s.lost-s.broken)
    note('results',label,got)
    assert(got==wanted,label..': '..got..', not '..wanted)
    local written={}
    -- What stands before the last of these lines belongs to a profile that was deleted.
    for text in (listed():match('.*\n%["deleted"[^\n]*(.*)') or listed()):gmatch('[^\n]+') do
        local ok,one=pcall(JSON.decode,text)
        if ok then assert(seen[one.id] and not written[one.id],'the list has a run twice'); written[one.id]=true; filed=filed+1 end
    end
    assert(results.failed or filed==s.won+s.lost+s.broken,'the list has '..filed)
    return rows[#rows]
end
local function told(one)
    note('entry',one.id,one.result,one.left,one.blind,one.ante,one.round,one.best,tally.kind(one),JSON.encode(one.made),one.decisions,one.timed,
        one.waited,one.rollouts,tally.strategy(one),#one.packages,one.seconds,one.deck,one.stake,one.joined)
    return one
end

-- What is written on the screen within one frame.
local function words()
    local native,lines=love.graphics.print,{}
    function love.graphics.print(text,...) lines[#lines+1]=tostring(text); return native(text,...) end
    frames(1); love.graphics.print=native
    return table.concat(lines,'|')
end
local function counted(text) local _,n=words():gsub(text,''); return n end

local function start(change)
    kit.run(8,change)
    wait('connected',kit.connected,95)
    assert(not guide.enabled or speed.request(4))
end
local function ready() wait('ready',function() return kit.over() or inHand() and speed.ready() end,60) end
-- The first card of the hand, played by a single step. What to play does not come from the package here.
local function byStep(action)
    action=action or {kind='play',cards={1}}
    local advice=JimboPilot.advice
    guide.setSource(function(_,reply) reply{protocol=1,revision=1,action=action} end)
    wait('advice to play',function() local plan=guide.plan() return plan and plan.ready and plan.kind==action.kind end)
    kit.byKey(); guide.setSource(advice.request,JimboPilot.service.text,advice.follow); ready()
end
local function turn() hands.play(1); ready() end
local function enter() hands.selectBlind(); ready() end
local function lose() while not kit.over() do turn() end; frames(5) end
local function toMenu() G.FUNCS.go_to_menu(); kit.menu() end
-- As the player opens a run from the menu of the game or from the one in a run.
local function setup(tab)
    if not anywhere('setup_run') then input('key','Escape'); wait('menu of the run',function() return anywhere('setup_run') end); frames(15) end
    press(anywhere('setup_run'),function() return anywhere('start_setup_run') end); frames(20)
    local node=G.OVERLAY_MENU:get_UIE_by_ID('tab_but_'..localize(tab))
    if node and not node.config.chosen then press(node,function() return node.config.chosen end); frames(20) end
    local was=G.GAME
    press(anywhere('start_setup_run'),function() return G.screenwipe or G.GAME~=was end)
    wait('run',function() return G.GAME~=was and G.STAGE==G.STAGES.RUN and not G.screenwipe and (speed.ready() or kit.over()) end,60); frames(5)
    if guide.enabled then speed.request(4) end
end
-- The game writes what it has saved once it is paused.
local function written()
    input('key','Escape')
    wait('written',function()
        local text=not G.FILE_HANDLER.run and love.filesystem.getInfo(savePath()) and get_compressed(savePath())
        return text and text:find(G.GAME.jimbopilot,1,true)
    end,40)
    frames(20); input('key','Escape'); wait('back',function() return not G.OVERLAY_MENU and not G.SETTINGS.paused end); frames(5)
end
local function restart()
    local was=G.GAME
    kit.send{choice='r',action='key',hold=1.6,step=true}
    wait('restarted',function() return G.GAME~=was and G.STATE==G.STATES.BLIND_SELECT and not G.screenwipe and speed.ready() end,60); frames(5)
end

local function again(part,more)
    more=more or {}
    more.part=part
    love.filesystem.write(file,JSON.encode(more)); kit.save('again',tostring(part))
end
local function kill() kit.save('result','ok'); kit.send{watch='kill'}; while true do coroutine.yield() end end

-- In one sitting: restarted, given up for a new run, written over from the menu, lost and won.
function cases.Ends()
    start(); enter(); turn()
    frames(60); assert(results.entries()[1].best==G.GAME.round_scores.hand.amt and G.GAME.round_scores.hand.amt>0)
    local a=G.GAME.jimbopilot
    expect('playing','0 0 0 1')
    restart(); expect('restarted','0 1 0 1')
    local one=told(results.entries()[1])
    assert(one.id==a and one.left and not one.blind and one.round==1 and one.ante==1 and one.decisions==2 and tally.kind(one)=='manual')
    enter(); setup('b_new_run'); expect('given up','0 2 0 1'); assert(told(results.entries()[2]).left)
    enter(); written(); toMenu(); expect('in the menu','0 2 0 1')
    setup('b_new_run'); expect('written over','0 3 0 1'); assert(told(results.entries()[3]).left)
    toMenu(); setup('b_continue'); expect('goes on','0 3 0 1'); enter()
    lose(); one=told(expect('lost','0 4 0 0')); assert(one.blind=='bl_small' and not one.left and one.best>0 and one.decisions==5)
    assert(not love.filesystem.getInfo(savePath())); shot('lost')
    start(function(_,r)
        hands.boss('bl_goad',r); r.ante,r.blind_ante=8,8
        level_up_hand(nil,'High Card',true,199)
    end)
    hands.selectBlind(); ready(); G.GAME.blind.chips=1; hands.play(1)
    wait('win told',function() return G.GAME.win_notified end,60)
    one=told(expect('won','1 4 0 0')); assert(one.result=='win' and one.ante==8 and not one.blind)
    wait('won',function() return G.OVERLAY_MENU and G.OVERLAY_MENU:get_UIE_by_ID('you_win_UI') end,60); frames(60); shot('won')
    press(kit.button(G.OVERLAY_MENU,'exit_overlay_menu'),function() return not G.OVERLAY_MENU end)
    wait('settled',function() return anywhere('cash_out') and not G.CONTROLLER.locked end); frames(10)
    press(anywhere('cash_out'),function() return G.STATE==G.STATES.SHOP end)
    wait('shop',function() return anywhere('toggle_shop') and G.STATE_COMPLETE and not G.CONTROLLER.locked end); frames(60)
    assert(G.GAME.round_resets.ante==9); expect('endless','1 4 0 0')
    toMenu(); start(); expect('next','1 4 0 1')
end

-- Who played decides the kind. What was done while the assistant was off is the player's.
function cases.Types()
    guide.toggle(); assert(not guide.enabled)
    kit.run(8); hands.selectBlind(); wait('hand',function() return inHand() and speed.ready() end); lose()
    expect('never on','0 0 0 0')
    kit.run(8); hands.selectBlind(); wait('hand',function() return inHand() and speed.ready() end); turn(); expect('still off','0 0 0 0')
    guide.toggle(); wait('connected',kit.connected,95); assert(speed.request(4)); kit.advised()
    local one=told(expect('turned on','0 0 0 1')); assert(tally.kind(one)=='manual' and one.made.player==2 and not one.joined)
    byStep(); one=told(expect('then a step','0 0 0 1')); assert(tally.kind(one)=='mixed' and one.made.step==1)
    start(); expect('left','0 1 0 1')
    enter(); lose(); one=told(expect('all by hand','0 2 0 0')); assert(tally.kind(one)=='manual' and not one.made.step)
    start(); enter(); byStep(); lose(); one=told(expect('both','0 3 0 0')); assert(tally.kind(one)=='mixed')
    start(); frames(10); shot('compact')
end
-- From the first decision to the last by single steps, with a package that says what stands here.
function cases.Steps()
    kit.driven()
    local function step(f)
        local a=kit.asked(); kit.advice(a,f(a)); assert(kit.advised())
        local n=kit.count.page; kit.byKey(); kit.onward(n)
    end
    step(function() return {{op='select'}} end)
    while not kit.over() do step(function(a) return {{op='play',cards={kit.ref(a,'hand',1)}}} end) end
    local one=told(expect('all by steps','0 1 0 0'))
    assert(tally.kind(one)=='auto' and not one.made.player and one.made.step==5 and one.decisions==5 and one.timed==5 and one.waited>0)
    assert(one.rollouts==0 and one.strategies.fast==5 and tally.strategy(one)=='fast' and #one.packages==1)
    for name,value in pairs(JimboPilot.service.identity) do assert(one.packages[1][name]==value) end
    kit.run(8); frames(20); shot('compact')
end
-- Every other action by single steps: each is one decision, whatever it takes to carry it out. Cards that change places
-- are none, alone or before something else, but they tell who played.
function cases.Actions()
    local send,step=JimboPilot.service.send,JimboPilot.step
    function JimboPilot.service.send(line)
        local ok,m=send(line),JSON.decode(line)
        if m.op=='page' then kit.say('page',{game=m.game,n=m.n,counts={kept=true}}) end
        return ok
    end
    -- The button for another Boss is made together with the blinds.
    local make=create_UIBox_blind_select
    function create_UIBox_blind_select(...)
        create_UIBox_blind_select=make
        G.GAME.used_vouchers.v_directors_cut=true
        return make(...)
    end
    kit.driven(function(g)
        g.dollars=90; hands.add('j_joker','j_jolly','j_zany','c_sun')
        for _,name in ipairs({'High Card','Pair'}) do level_up_hand(nil,name,true,199) end
    end)
    assert(speed.request(4))
    local asked,made,decisions=0,0,0
    local function act(steps,...)
        wait('question',function() local m=kit.newest() return m and m.op=='ask' and m.id>asked and speed.ready() end,60)
        local a=kit.newest(); asked=a.id
        kit.advice(a,steps(a)); assert(kit.advised(),guide.reason)
        local commands={...}
        input('key','F9')
        wait('done',function() return record.page and record.page.command==commands[#commands] and record.page.n>a.page and not step.pending end,60)
        for _,command in ipairs(commands) do
            made=made+1
            if not command:find('^move') then decisions=decisions+1 end
        end
        local one=told(expect(commands[#commands],'0 0 0 1'))
        assert(one.made.step==made and not one.made.player and one.decisions==decisions and one.timed==decisions,'counted otherwise')
        assert(one.strategies.fast==(decisions>0 and decisions or nil) and one.rollouts==0 and tally.kind(one)=='auto' and #one.packages==1)
    end
    local function alone(op) return function() return {{op=op}} end end
    local function first(op,zone,i) return function(a) return {{op=op,zone=zone,ref=kit.ref(a,zone,i or 1),cards=op=='buy_use' and {} or nil}} end end
    local function move(a,zone,from,to) return {op='move',zone=zone,ref=kit.ref(a,zone,from),anchor=kit.ref(a,zone,to),side=to<from and 'before' or 'after'} end
    act(alone('reroll_boss'),'reroll_boss')
    act(alone('select'),'select')
    act(first('sell_joker','jokers'),'sell_joker 0')
    act(first('sell_consumable','consumables'),'sell_consumable 0')
    act(function(a) return {move(a,'hand',1,3)} end,'move_hand 0 2')
    act(function(a) return {move(a,'jokers',2,1),move(a,'hand',1,4),{op='play',cards={kit.ref(a,'hand',1),kit.ref(a,'hand',2)}}} end,
        'move_joker 1 0','move_hand 0 3','play 9')
    kit.shelf('c_hermit','j_zany')
    act(alone('cash_out'),'cash_out')
    local _,slot=hands.find(G.shop_jokers,'c_hermit')
    act(first('buy_use','shop_jokers',slot+1),'buy_use '..slot..' 0')
    act(first('redeem','shop_vouchers'),'redeem 0')
    act(alone('end_shop'),'end_shop')
    assert(made==12 and decisions==9)
    -- One card moved by hand makes it a run of both.
    kit.drag(G.jokers.cards[1],2); wait('moved',function() return record.page and record.page.command=='move_joker 0 1' end)
    local one=told(expect('a move by hand','0 0 0 1'))
    assert(one.made.player==1 and one.made.step==made and one.decisions==decisions and tally.kind(one)=='mixed')
    local last; for text in love.filesystem.read(folder..'1-'..one.id..'.jsonl'):gmatch('[^\n]+') do last=JSON.decode(text) end
    assert(last.decisions==decisions and last.made.step==made and last.made.player==1 and last.packages[1].package==JimboPilot.service.identity.package)
end

-- The client is ended by force again and again. Nothing is lost, and every run is settled once.
local parts={}
function parts.Kill1()
    start(); enter(); byStep(); turn(); written(); turn()
    local one=told(expect('before the end','0 0 0 1'))
    again(2,{id=one.id,made=one.made,seconds=one.seconds}); kill()
end
function parts.Kill2()
    local one=told(expect('after the end','0 0 0 1'))
    assert(one.id==before.id and one.made.step==1 and one.made.player==before.made.player and one.seconds>=before.seconds-5)
    setup('b_continue'); ready(); assert(G.GAME.jimbopilot==one.id and results.entries()[1]==one)
    hands.play(1)
    assert(one.made.player==before.made.player+1); frames(2)
    again(3,{id=one.id,made=one.made}); kill()
end
function parts.Kill3()
    local one=told(expect('after an end in the middle','0 0 0 1')); assert(one.made.player==before.made.player)
    setup('b_continue'); ready(); lose(); told(expect('lost','0 1 0 0')); assert(tally.kind(one)=='mixed' and one.made.step==1)
    start(); enter(); written(); expect('another','0 1 0 1')
    again(4); kill()
end
-- Its saved game went missing in the meantime. This file runs before the game looks for it.
if before.part==4 then love.filesystem.remove((G.SETTINGS.profile or 1)..'/save.jkr') end
function parts.Kill4()
    told(expect('saved game gone','0 1 1 0'))
    start(); enter()
    -- The client ends in the middle of the line for the list.
    local append=love.filesystem.append
    function love.filesystem.append(path,text)
        if path~=folder..'1.jsonl' then return append(path,text) end
        again(5,{id=G.GAME.jimbopilot,list=listed(),half=text:sub(1,math.floor(#text/2))})
        append(path,text:sub(1,math.floor(#text/2))); kit.save('result','ok')
        note('half a line',#text)
        kit.ending()
        while true do love.timer.sleep(.05) end
    end
    lose(); error('the line was never written')
end
function parts.Kill5()
    local text=listed(); assert(text:sub(1,#before.list+#before.half)==before.list..before.half)
    local one=told(expect('half a line','0 2 1 0')); assert(one.id==before.id and one.blind=='bl_small')
    assert(select(2,results.entries())==0)
    -- Lost, and played once more from a copy of the saved game.
    start(); hands.selectBlind(); ready(); turn(); written()
    local kept=love.filesystem.read(savePath())
    lose(); one=told(expect('lost','0 3 1 0'))
    local copy=JSON.encode(one)
    love.filesystem.write(savePath(),kept); toMenu(); setup('b_continue'); ready(); assert(G.GAME.jimbopilot==one.id)
    lose(); expect('lost once more','0 3 1 0'); assert(JSON.encode(one)==copy)
    love.filesystem.write(savePath(),kept); toMenu(); setup('b_continue'); ready(); expect('open again','0 3 1 0')
end
function cases.Kill() parts['Kill'..before.part]() end

-- Each profile has its own results. They are there after a restart, also with a later version of the mod.
local function profile(n) toMenu(); G.focused_profile=n; G.FUNCS.load_profile(); frames(5); kit.menu(); assert(G.SETTINGS.profile==n) end
function parts.Profile1()
    start(); enter(); lose(); expect('first profile','0 1 0 0')
    profile(2); expect('second profile','0 0 0 0')
    start(); enter(); written(); restart(); enter(); written(); expect('its own runs','0 1 0 1')
    profile(1); expect('back','0 1 0 0'); profile(2); expect('and again','0 1 0 1')
    again(2,{list=listed()})
    frames(30)
end
function parts.Profile2()
    note('version',SMODS.Mods.JimboPilot.version)
    assert(G.SETTINGS.profile==2); expect('after a restart','0 1 0 1'); assert(listed()==before.list)
    setup('b_continue'); ready(); lose(); expect('goes on','0 2 0 0')
    profile(1); expect('first profile','0 1 0 0')
end
function cases.Profile() parts['Profile'..before.part]() end

-- A deleted profile takes its results along, and the page shows nothing of another profile. Everything is clicked.
local function remove(n)
    press(anywhere('profile_select'),function() return anywhere('delete_profile') end); frames(20)
    if G.focused_profile~=n then press(G.OVERLAY_MENU:get_UIE_by_ID('tab_but_'..n),function() return G.focused_profile==n end); frames(20) end
    wait('button',function() return anywhere('delete_profile') end)
    local was=G.PROFILES[n]
    local function warned() local node=G.OVERLAY_MENU:get_UIE_by_ID('warning_text') return node and node.config.colour==G.C.WHITE end
    press(anywhere('delete_profile'),warned); frames(40); assert(G.PROFILES[n]==was)
    press(anywhere('delete_profile'),function() return G.PROFILES[n]~=was end); frames(10)
    if n~=G.SETTINGS.profile then input('key','Escape'); wait('closed',function() return not G.OVERLAY_MENU end) end
    kit.menu(); frames(20)
end
function parts.Delete1()
    local click=kit.local_
    start(); enter(); lose(); expect('lost','0 1 0 0')
    local seed=results.entries()[1].seed
    start(); enter(); written(); expect('and one being played','0 1 0 1')
    -- The single run, with its seed.
    input('key','F1'); click(101,302); click(71,168); click(155,170); click(57,170); click(32,265); click(169,168); click(106,202)
    frames(3); assert(counted('失败：')==1); click(178,265); click(178,265); frames(3); assert(counted(seed)==1); shot('detail')
    local list=listed()
    profile(2); start(); frames(3); local s=words(); assert(not s:find(seed,1,true) and not s:find('失败',1,true) and s:find('没有符合筛选',1,true),s); shot('detail-other')
    input('key','F1'); enter(); lose(); expect('second profile','0 1 0 0')
    profile(1); expect('back','0 1 0 1')
    local own=folder..'1-'..results.entries()[2].id..'.jsonl'
    remove(1); assert(G.SETTINGS.profile==1); expect('deleted','0 0 0 0')
    assert(listed():sub(1,#list)==list and love.filesystem.getInfo(own) and not love.filesystem.getInfo(savePath()),'not kept')
    start(); input('key','F1'); click(101,302); frames(3); s=words()
    assert(not s:find(seed,1,true) and not s:find('失败',1,true) and s:find('其他对局共 1 局',1,true),s); shot('detail-deleted'); input('key','F1')
    enter(); lose(); expect('the next profile','0 1 0 0')
    toMenu(); remove(2); expect('another one deleted','0 1 0 0')
    again(2,{list=listed()}); frames(30)
end
function parts.Delete2()
    expect('after a restart','0 1 0 0'); assert(listed()==before.list)
    profile(2); expect('the other one','0 0 0 0')
end
function cases.Delete() parts['Delete'..before.part]() end

-- Saved before anything was done, and saved before the mod was there.
function parts.Old1()
    guide.toggle(); kit.run(8); written(); toMenu(); guide.toggle()
    setup('b_continue'); wait('connected',kit.connected,95)
    byStep{kind='select',blind='Small'}; while not kit.over() do byStep() end; frames(5)
    local one=told(expect('untouched','0 1 0 0')); assert(tally.kind(one)=='auto' and not one.joined and one.made.step==5)
    guide.toggle(); kit.run(8,function() level_up_hand(nil,'High Card',true,199) end)
    hands.selectBlind(); wait('hand',function() return inHand() and speed.ready() end); hands.play(1)
    wait('settled',function() return anywhere('cash_out') and not G.CONTROLLER.locked end,60); frames(10)
    press(anywhere('cash_out'),function() return G.STATE==G.STATES.SHOP end)
    wait('shop',function() return anywhere('toggle_shop') and G.STATE_COMPLETE and not G.CONTROLLER.locked end); frames(60); written()
    toMenu(); frames(60)
    local saved=STR_UNPACK(get_compressed(savePath())); assert(saved.STATE==G.STATES.SHOP)
    saved.GAME.jimbopilot,saved.JimboPilot=nil,nil; compress_and_save(savePath(),saved); G.SAVED_GAME=nil
    guide.toggle(); setup('b_continue'); assert(G.STATE==G.STATES.SHOP)
    one=told(expect('from before the mod','0 1 0 1')); assert(one.joined and one.id==G.GAME.jimbopilot)
    frames(60); assert(not get_compressed(savePath()):find('jimbopilot',1,true),'the game saved by itself')
    again(2,{id=one.id}); frames(30)
end
function parts.Old2()
    assert(not get_compressed(savePath()):find('jimbopilot',1,true))
    expect('nothing done','0 1 0 1'); setup('b_continue')
    local one=told(expect('goes on','0 1 0 1')); assert(one.id==before.id and G.GAME.jimbopilot==one.id)
    press(anywhere('toggle_shop'),function() return G.STATE==G.STATES.BLIND_SELECT end)
    wait('blind',function() return G.blind_select and speed.ready() end,30); enter(); written(); toMenu(); setup('b_continue'); ready()
    expect('with its name','0 1 0 1'); assert(G.GAME.jimbopilot==one.id)
    restart(); expect('given up','0 2 0 1')
end
function cases.Old() parts['Old'..before.part]() end

-- A file that cannot be written, and one that went bad. The run goes on, and the file keeps what it has.
local root=love.filesystem.getSaveDirectory()..'/'..folder
local function allow(on) assert(os.execute(("chmod -R %s '%s'"):format(on and 'u+w' or 'a-w',root))==0) end
function parts.Fault1()
    start(); enter(); lose(); expect('lost','0 1 0 0')
    start(); enter(); local good=listed()
    allow(false); turn(); kit.advised(); assert(results.failed and guide.plan()); shot('failed')
    input('key','F1'); kit.local_(101,302); frames(3); shot('failed-page'); input('key','F1')
    byStep(); lose(); expect('not written','0 2 0 0'); assert(results.failed and listed()==good)
    allow(true); wait('written',function() return not results.failed end,20); expect('written later','0 2 0 0')
    assert(listed():sub(1,#good)==good)
    -- One byte in the first line, and the beginning of another line at the end.
    local text=listed(); text=text:gsub('{','#',1)..'\n{"ante":1,"be'
    love.filesystem.write(folder..'1.jsonl',text); again(2,{list=text})
end
function parts.Fault2()
    expect('read what is left','0 1 0 0'); assert(select(2,results.entries())==2)
    start(); kit.advised(); shot('damaged'); input('key','F1'); kit.local_(101,302); frames(3); shot('damaged-page')
    kit.local_(27,302); frames(3); shot('damaged-seen'); input('key','F1')
    enter(); lose(); expect('goes on','0 2 0 0'); assert(listed():sub(1,#before.list)==before.list)
    -- A result that cannot be written, on the page that tells of the loss. Then with the panel hidden, and with no help.
    local warning='战绩未保存'
    start(); enter(); allow(false); lose(); frames(150); expect('not written','0 3 0 0')
    assert(results.failed and not speed.visible() and counted(warning)==1); shot('failed-result')
    kit.resize(1024,768); shot('failed-result-narrow'); kit.resize(960,540)
    allow(true); wait('written',function() return not results.failed end,20); frames(3); assert(counted(warning)==0); expect('written','0 3 0 0'); shot('written-result')
    start(); enter(); input('key','F2'); allow(false); turn(); kit.advised(); assert(results.failed and counted(warning)==1); shot('failed-hidden')
    guide.toggle(); frames(5); assert(counted(warning)==1); shot('failed-off')
    allow(true); wait('written',function() return not results.failed end,20); frames(3); assert(counted(warning)==0); shot('written-off')
    guide.toggle(); input('key','F2')
end
function cases.Fault() parts['Fault'..before.part]() end

-- A list made up for the look of the page: every deck and stake, two packages and a long list.
local function fill()
    local decks={}
    for _,back in ipairs(G.P_CENTER_POOLS.Back) do if back.key~='b_challenge' then decks[#decks+1]=back.key end end
    local lines={}
    for i=1,137 do
        local at=1798000000+i*5400
        local result=i%19==0 and 'broken' or (i*7)%10<8 and 'win' or 'loss'
        local helper=i%5>0
        lines[i]=JSON.encode{v=1,id=('%016x'):format(i),result=result,deck=decks[i%#decks+1],stake=i%4==0 and i%8+1 or 8,seed='LOOK'..i,started=at,at=at+2900,ended=at+2900,
            seconds=2650+i*9,ante=result=='win' and 8 or i%8+1,round=result=='win' and 24 or i%24+1,best=i*i*i*977,blind=result=='loss' and 'bl_final_heart' or nil,
            decisions=180+i,timed=180+i,waited=(180+i)*.43,rollouts=i%3*20,made=helper and {step=200+i,player=i%7==0 and 3 or nil} or {player=200},
            strategies=i%6==0 and {fast=20,balanced=160} or {fast=180},packages={{package=i>90 and 'jimbomind-v2-pilot1' or 'jimbomind-v1',engine='e',sha256=('8b8206f8'):rep(8)}}}
    end
    love.filesystem.createDirectory(folder); love.filesystem.write(folder..'1.jsonl','\n'..table.concat(lines,'\n'))
end
if os.getenv('PROBE_MODE')=='Look' then fill() end
function cases.Look()
    local click=kit.local_
    local function all(label)
        shot(label)
        kit.resize(640,360); shot(label..'-small'); kit.resize(1024,768); shot(label..'-narrow'); kit.resize(960,540)
    end
    kit.menu(); G.focused_profile=2; G.FUNCS.load_profile(); frames(5); kit.menu()
    start(); kit.advised(); all('new-compact')
    input('key','F1'); click(101,302); frames(3); all('new')
    click(71,168); frames(3); shot('new-filters'); click(155,170); frames(3); shot('new-kinds'); input('key','F1')
    profile(1); start(); kit.advised(); all('compact')
    input('key','F1'); click(101,302); frames(3); all('sums')
    click(71,168); frames(3); all('filters')
    -- Every deck that occurs, over several pages.
    click(57,202); frames(3); shot('decks'); click(178,265); frames(3); shot('decks-2'); click(57,170); frames(3); shot('one-deck')
    click(32,265); frames(3); shot('sums-filtered'); click(71,168); frames(3)
    click(160,265); frames(3); click(155,170); frames(3); shot('kinds'); click(57,170); frames(3)
    click(57,170); frames(3); shot('ranges'); click(155,202); frames(3)
    click(57,234); frames(3); shot('packages'); click(155,170); frames(3); all('filters-set')
    click(32,265); frames(3); shot('sums-set'); click(169,168); frames(3); all('runs')
    click(178,265); frames(3); shot('runs-2'); click(106,202); frames(3); all('run')
    for i=2,4 do click(178,265); frames(3); shot('run-'..i) end
    click(32,265); frames(3); shot('runs-back')
    -- Every run, with the one being played on top.
    click(32,265); click(71,168); click(160,265); click(155,170); click(57,170); click(32,265); click(169,168); frames(3); shot('runs-all')
    click(138,302); frames(3); shot('fields'); click(57,234); frames(3); shot('fields-off')
    click(27,302); frames(3); shot('controls'); input('key','F1'); frames(3); shot('compact-after')
end
