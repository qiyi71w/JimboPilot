-- Route F: full auto. Loaded by advice.lua, which lends its window and its wire. Some cases use the real package, the
-- others the scripted one, which then says what `policy` gives for each question.
local cases,kit=...
local note,wait,frames,shot,input,toggle=kit.note,kit.wait,kit.frames,kit.shot,kit.input,kit.toggle
local ref,newest,resize,count=kit.ref,kit.newest,kit.resize,kit.count
local guide,step,speed,service,page,record,auto=JimboPilot.guidance,JimboPilot.step,JimboPilot.speed,JimboPilot.service,
    JimboPilot.page,JimboPilot.record,JimboPilot.auto
local now=love.timer.getTime
local windows=jit.os=='Windows'

-- What the scripted package says. `mute` keeps it from answering pages, and without a policy a question stays open.
local scripted,mute,policy,question=false,false,nil,nil
local send=service.send
function service.send(line)
    local ok,m=send(line),JSON.decode(line)
    if scripted and m.op=='page' and not mute then kit.say('page',{game=m.game,n=m.n,counts={kept=true}})
    elseif scripted and m.op=='ask' then
        question=m
        local steps=policy and policy(m)
        if steps then m.answered=true; kit.advice(m,steps) end
    end
    return ok
end
-- Whether the newest question is still open.
local function current() return question and not question.answered and newest().op=='ask' and newest().id==question.id end
local function answer(steps) assert(question,'nothing was asked'); question.answered=true; kit.advice(question,steps(question)) end

-- What was done, as the record has it, and when the game was given something to do.
local done,given={},{}
local read=record.read
function record.read(...)
    for _,entry in ipairs(record.commands) do done[#done+1]=entry.command; note('command',entry.command,entry.by,entry.settled) end
    return read(...)
end
-- The last command of a run gets no page any more.
local function rest() for _,entry in ipairs(record.commands) do done[#done+1]=entry.command; note('command',entry.command,entry.by,entry.settled) end end
local function made() return record.made.auto end
local total=0
local function watch()
    local n=record.made.auto+record.made.step+record.made.player
    if n~=total then
        if n>total then given[#given+1]={at=now(),frame=G.FRAMES.MOVE,auto=record.made.auto} end
        total=n
    end
end

-- Where a grant can be held or stopped, as in actions.lua.
local gate={frames=0}
-- What the pictures showed. Full auto never begins with what was in none of them, in any of these cases. `gate.prove`
-- keeps the picture in which each kind of action was first seen. `finalIn` is the first one after the package was done with
-- it, which the advice before that may look just like.
local seenIn,finalIn,proven=setmetatable({},{__mode='k'}),setmetatable({},{__mode='k'}),{}
local draw=love.draw
function love.draw(...)
    draw(...)
    local p=guide.plan()
    if p and p.ready and speed.visible() and not guide.more() and not finalIn[p] then finalIn[p]=gate.frames end
    if p and p.ready and speed.visible() and not seenIn[p] then
        seenIn[p]=gate.frames
        if gate.prove and not proven[p.kind] then
            proven[p.kind]=true
            love.graphics.captureScreenshot('shown-'..p.kind..'.png')
        end
    end
end
local begin=step.start
function step.start(by)
    local p=by=='auto' and guide.plan()
    local ok=begin(by)
    if ok and p then
        note('granted',p.kind,'seen in',seenIn[p],'final in',finalIn[p],'done in',gate.frames)
        assert(seenIn[p] and seenIn[p]<gate.frames or not love.graphics.isActive(),'done before it was shown')
        assert(finalIn[p] and finalIn[p]<gate.frames or not love.graphics.isActive(),'done before it was shown as final')
    end
    return ok
end
local keyed
local keypressed=love.keypressed
function love.keypressed(k,...)
    keypressed(k,...)
    keyed={key=k,frame=G.FRAMES.MOVE,on=auto.on(),running=auto.running(),at=now()}
end
local wake,recheck,moved=step.wake,step.recheck,record.moved
function step.wake(job)
    gate.job=job
    if gate.at and gate.at() then gate.blocked=true; return end
    gate.inside,gate.checks=true,0
    wake(job)
    gate.inside=false
end
function step.recheck()
    local ok=recheck()
    if gate.inside then
        gate.checks=gate.checks+1
        if ok and gate.checks==2 and gate.last and guide.target() then local f=gate.last; gate.last=nil; f() end
    end
    return ok
end
function record.moved(...)
    local confirm=moved(...)
    if gate.moved then gate.moved=nil; note('stopped in the move'); step.stop() end
    return confirm
end
for _,name in ipairs({'play_cards_from_highlighted'}) do
    local native=G.FUNCS[name]
    G.FUNCS[name]=function(...)
        local result=native(...)
        if gate.back then gate.back=nil; note('stopped as the game returns'); step.stop() end
        return result
    end
end
local function stale(job)
    local spent,n=kit.spent(),made()
    job.due=0; wake(job)
    assert(kit.spent()==spent and made()==n,'a dead grant acted')
end
local function committing() return guide.target()~=nil end
local function hold(at)
    gate.at,gate.blocked=at,nil
    wait('held',function() return gate.blocked end,60)
    return gate.job
end
local function free() gate.at,gate.blocked=nil,nil end

-- Nothing at all may be given to the game for this long.
local function quiet(seconds,label)
    local spent,n,t=kit.spent(),#given,now()
    while now()-t<seconds do
        coroutine.yield()
        assert(kit.spent()==spent and #given==n,'acted '..label)
    end
    note('quiet',seconds,label)
end
local function on(key) input('key',key or 'F6'); wait('auto',auto.running) end
local function calm() wait('calm',function() return speed.ready() and not step.busy() end,60) end
local function told(why,what,label)
    local a,b=auto.lines()
    assert(a==why and (what==nil or b==what),(label or '')..' says '..tostring(a)..' / '..tostring(b))
    note('told',a,b)
end
-- The settings that the mod itself works with.
local modes
for i=1,60 do
    local name,value=debug.getupvalue(auto.prefer,i)
    if name=='modes' then modes=value end
end
local function setting(gap,rate)
    modes.set('auto','gap',gap)
    if rate then auto.prefer(rate,'auto') end
end
local function screens(label)
    shot(label)
    input('key','F2'); shot(label..'-hidden'); input('key','F2')
    input('key','F1'); kit.tab(60); frames(2); shot(label..'-page'); input('key','F1')
end

local function one(a) return {{op='play',cards={ref(a,'hand',1)}}} end

-- The table of most cases: a blind that cannot be beaten, hands enough, three jokers.
local function inHand(change)
    scripted=true
    kit.driven(function(g,r)
        r.hands,g.current_round.hands_left=90,90
        for _,k in ipairs({'j_joker','j_jolly','j_zany'}) do add_joker(k,nil,true) end
        if change then change(g,r) end
    end)
    wait('asked',function() return question end)
    answer(function() return {{op='select'}} end); kit.advised(); kit.byKey()
    wait('hand',function() return G.STATE==G.STATES.SELECTING_HAND and speed.ready() end)
    G.GAME.blind.chips=1e9
    wait('a question',function() return current() end)
end
local function first(a) return {{op='move',zone='jokers',ref=ref(a,'jokers',1),anchor=ref(a,'jokers',2),side='after'}} end
-- From here on every question is answered this way, and the one that is open too.
local function follow(f) policy=f; if current() then answer(f) end end
-- Two moves and a play of three.
local function compound(a)
    return {{op='move',zone='jokers',ref=ref(a,'jokers',3),anchor=ref(a,'jokers',1),side='before'},
        {op='move',zone='hand',ref=ref(a,'hand',1),anchor=ref(a,'hand',5),side='after'},
        {op='play',cards={ref(a,'hand',1),ref(a,'hand',4),ref(a,'hand',8)}}}
end
local commands={'move_joker 2 0','move_hand 0 4','play 148'}

-- Taken over and stopped at every moment of a decision, then begun again for the same aim.
local function cuts(rate)
    resize(640,360)
    inHand(); setting(0,rate)
    for _,cut in ipairs({{'gap','key'},{'gap','table'},{'between','key'},{'between','table'},{'moved'},{'commit','key'},{'commit','table'},
        {'last'},{'return'},{'pending','key'},{'pending','table'}}) do
        local where,how=unpack(cut)
        note('case',where,how)
        calm()
        policy=compound
        if where=='gap' then
            -- One action first: there is nothing to keep apart before that.
            local from=made()
            policy=function(a) return made()==from and first(a) or compound(a) end
            setting(3)
        else setting(0) end
        input('key','F4'); kit.advised()
        local base,n,spent,sent,hands=made(),#done,kit.spent(),record.sent,G.GAME.current_round.hands_left
        local f,t=gate.frames,now()
        local kept=where=='gap' and 1 or (where=='between' or where=='moved') and 1 or 2
        local job,aim
        local function aimed()
            local p=guide.plan()
            return {node=guide.target() or G.buttons:get_UIE_by_ID('play_button'),cards={unpack(p.targets)}}
        end
        if where=='between' or where=='commit' then
            gate.at=function()
                local p=guide.plan()
                if made()-base~=kept or record.changed() or not p or not p.ready then return false end
                return where=='between' or committing()
            end
            gate.blocked=nil
        elseif where=='moved' then gate.moved=true
        elseif where=='last' then gate.last=function() aim=aimed(); note('stopped after the last check'); step.stop() end
        elseif where=='return' then gate.back=true end
        input('key','F6')
        if where~='moved' and where~='last' and where~='return' then wait('auto',auto.running) end
        if where=='gap' then
            wait('in the gap',function() return made()-base==1 and not step.busy() and guide.plan() and guide.plan().ready and guide.plan().moves and guide.plan().final end)
            frames(3); job=gate.job
        elseif where=='between' or where=='commit' then wait('held',function() return gate.blocked end,60); aim=aimed()
        elseif where=='pending' then wait('given',function() return record.sent>sent end,60) end
        local stopped=now()
        if how=='key' then input('key','F10')
        elseif how=='table' then
            -- The hand is on its way down while it is played. The jokers stay where they are.
            if where=='pending' then input('click',G.jokers.cards[1]) else toggle(G.hand.cards[7]) end
        end
        wait('ended',function() return not auto.on() end,60)
        job=gate.job or job; free()
        local after=where=='return' or where=='pending'
        if how=='table' then told('你已接管，自动停止','按 F6 重新开启') elseif not after then told('自动已停止','按 F6 重新开启') end
        if after then calm() end
        policy=nil
        stale(job)
        quiet(where=='gap' and 3.5 or .8,'after '..where)
        stale(job)
        assert(kit.spent()==spent+(after and 1 or 0) and record.sent==sent+(after and 1 or 0),'not exactly '..(after and 'once' or 'none'))
        assert(made()==base+kept+(after and 1 or 0) and G.GAME.current_round.hands_left==hands-(after and 1 or 0))
        for i=1,#done-n do
            local want=where=='gap' and 'move_joker 0 1' or commands[i]
            assert(done[n+i]==want,'did '..done[n+i]..', not '..want)
        end
        wait('own speed',function() return not speed.pending and not speed.override end)
        note('stopped',where,how,'kept',kept,after and 'played once' or 'nothing played','fps',(gate.frames-f)/(now()-t),now()-stopped)
        if not aim then for _,c in ipairs({unpack(G.hand.highlighted)}) do toggle(c) end
        else
            -- The same cards and the same button with a new grant. The old one is still dead, and the new one acts once.
            local asks=count.ask
            policy=function(a)
                local cards={}
                for i,c in ipairs(G.hand.cards) do
                    for _,want in ipairs(aim.cards) do if c==want then cards[#cards+1]=ref(a,'hand',i) end end
                end
                assert(#cards==3)
                return {{op='play',cards=cards}}
            end
            input('key','F4')
            wait('asked again',function() return count.ask>asks and question.page==record.page.n and guide.plan() and guide.plan().ready end)
            gate.at=committing; gate.blocked=nil
            on(); wait('held',function() return gate.blocked end,60)
            local fresh,again=gate.job,aimed()
            assert(fresh~=job and again.node==aim.node and guide.target()==aim.node,'another button')
            for _,c in ipairs(again.cards) do
                local same=false
                for _,want in ipairs(aim.cards) do same=same or c==want end
                assert(same and c.highlighted,'another card')
            end
            stale(job)
            policy=nil; free()
            wait('given',function() return record.sent>sent end,60)
            input('key','F10'); calm(); stale(job); stale(fresh)
            assert(record.sent==sent+1 and kit.spent()==spent+1)
            note('granted again',where,how,'once')
        end
    end
end
for _,rate in ipairs({1,4}) do cases['Cuts'..rate]=function() cuts(rate) end end

-- Everything else that ends or halts it, each with a grant that is out and about to play.
function cases.Keys()
    inHand(); setting(0,4); follow(one)
    local function granted()
        gate.at,gate.blocked=committing,nil
        if not auto.running() then on() end
        return hold(committing)
    end
    local function dead(job,spent,label)
        free(); stale(job); quiet(1.5,label); stale(job)
        assert(kit.spent()==spent and not auto.running())
    end
    local function play() local n=made(); wait('plays',function() return made()>n end,60) end
    local job,spent=granted(),kit.spent()
    input('key','F7'); assert(auto.on()); dead(job,spent,'paused with a grant')
    input('key','F7'); play(); stale(job)
    job,spent=granted(),kit.spent()
    input('key','F6'); assert(not auto.on()); dead(job,spent,'F6 with a grant')
    job,spent=granted(),kit.spent()
    input('key','F8'); assert(not auto.on() and not guide.enabled); dead(job,spent,'closed with a grant')
    guide.toggle(); wait('advice',kit.answered); on(); play(); stale(job)
    -- The package refuses the page that follows the first move of an action. The rest of the action is off. It is asked
    -- once more about the table as it is, refuses that too, and then it is for the player to go on.
    wait('between',function() return not step.busy() end,60)
    policy=function(a) mute=true; return compound(a) end
    job=hold(function() local m=guide.plan() and guide.plan().moves; return m and m.index==2 and not record.changed() end)
    wait('page of the move',function() return newest().op=='page' and newest().n==record.page.n end)
    spent=kit.spent()
    local pages,n=count.page,made()
    kit.say('page-error',{game=newest().game,n=newest().n,code='invalid'})
    wait('sent anew',function() return count.page>pages end); free(); stale(job); assert(made()==n)
    kit.say('page-error',{game=newest().game,n=newest().n,code='invalid'})
    wait('held',function() return auto.on() and not auto.running() end); dead(job,spent,'page refused'); assert(made()==n)
    told('推理包未能分析（invalid）'); shot('page-refused')
    mute,policy=false,one; input('key','F7'); play(); stale(job)
    job,spent=granted(),kit.spent()
    free()
    -- The title of the panel is in the player's hand, until all of the gesture is over. That is no takeover, but both
    -- keys work.
    local function title(key)
        local w,h=love.graphics.getDimensions()
        local u=math.min(w/1280,h/720)
        keyed,gate.up=nil,nil
        kit.send{choice='held',action='held',step=true,key=key,hold=.06,rest=4,x=w-222*u+60*u,y=math.min(h-214*u,h/2-148*u)+22*u}
    end
    local function between() wait('between',function() return not step.busy() and guide.plan() and guide.plan().ready and auto.running() end,60) end
    setting(2); play(); between()
    local n=#given; title()
    assert(auto.running() and #given==n+1 and given[#given].at<gate.up-1); note('played with the title held')
    for _,key in ipairs({'F7','F6'}) do
        between(); play(); between(); job,n=gate.job,#given; title(key)
        assert(not keyed.running and keyed.on==(key=='F7') and gate.up-keyed.at>3,key..' did nothing while the title was held')
        assert(#given==n,'acted after '..key); note('off with the title held',key,gate.up-keyed.at)
        quiet(1,'after that'); stale(job)
        input('key',key); wait('auto',auto.running)
    end
    setting(0); job,spent=granted(),kit.spent()
    G.FUNCS.go_to_menu(); wait('main menu',function() return G.STAGE==G.STAGES.MAIN_MENU end,60)
    assert(not auto.on()); free(); stale(job); kit.menu()
    policy=function() return {{op='select'}} end
    kit.run(8); wait('advice',kit.answered); stale(job); quiet(2,'another run'); assert(not auto.on())
    job=granted()
    local game=G.GAME
    G.FUNCS.start_run(nil,{stake=8,seed=os.getenv('PROBE_SEED')}); wait('anew',function() return G.GAME~=game and G.STATE==G.STATES.BLIND_SELECT and speed.ready() end,60)
    free(); stale(job); wait('advice',kit.answered); stale(job); quiet(2,'begun anew')
    assert(not auto.on() and G.STATE==G.STATES.BLIND_SELECT)
end

local released=love.mousereleased
function love.mousereleased(...) gate.up=now(); return released(...) end

-- The ways to leave the table and to come back.
local function menu(open)
    input('key','Escape')
    wait(open and 'menu' or 'closed',function() return (G.OVERLAY_MENU~=nil)==open and G.SETTINGS.paused==open and not G.CONTROLLER.locks.frame end)
end
local ways={menu={function() menu(true) end,function() menu(false) end}}
if windows then
    ways.minimized={function() kit.send{choice='minimized',action='minimized',step=true}; wait('minimized',love.window.isMinimized) end,
        function() kit.send{choice='restored',action='restored',step=true}; wait('restored',function() return not love.window.isMinimized() end) end}
else
    ways.blur={function() kit.send{choice='leave',action='leave',step=true}; wait('blurred',function() return not love.window.hasFocus() end) end,
        function() kit.send{choice='return',action='return',step=true}; wait('focused',love.window.hasFocus) end}
end

-- The table is out of reach for a while. Back at it, the table is read again and it goes on by itself, unless the
-- player has paused.
function cases.Away()
    inHand(); setting(1,4); follow(one)
    local function going(label)
        local n=made(); wait('goes on '..label,function() return made()>n end,60)
    end
    local function between() wait('between',function() return not step.busy() and guide.plan() and guide.plan().ready and auto.running() end,60) end
    on(); going('first')
    for label,way in pairs(ways) do
        -- Between two actions.
        between(); way[1]()
        local pages,n=count.page,made()
        quiet(3,label..' between')
        if label=='blur' then told('窗口失焦，自动已暂停','切回窗口后继续'); shot('blurred') end
        assert(auto.running() and count.page==pages)
        way[2](); wait('read again',function() return count.page>pages end)
        going(label)
        note('went on',label,'between',made()-n)
        -- Between the moves of one action.
        policy=compound; between()
        local base=made()
        hold(function() local p=guide.plan(); return p and p.final and p.ready and p.moves.index==2 and not record.changed() end)
        local job=gate.job
        way[1](); free()
        quiet(3,label..' in the middle')
        stale(job); assert(auto.running())
        local asks=count.ask
        policy=one; way[2](); wait('asked again',function() return count.ask>asks end); stale(job); going(label)
        note('went on',label,'middle')
        -- The package says meanwhile that it has nothing. Coming back does not ask again.
        policy=nil; wait('asked',function() return not step.busy() and current() end,60)
        local asks,registered,n=count.ask,count.page,made()
        way[1](); assert(auto.running())
        kit.say('error',{game=question.game,point=question.point,id=question.id,code='terminal'})
        wait('held',function() return auto.on() and not auto.running() end,10)
        policy=one; quiet(1,label..' with an error'); way[2](); quiet(3,'back from '..label..' with an error')
        assert(count.ask==asks and count.page==registered and made()==n and auto.on() and not auto.running(),'asked again')
        told('推理包没有找到可选动作','手动走这一步，再按 F7')
        input('key','F7'); going('after the error'); note('held',label,'error')
    end
    -- Paused by the player it stays so, whatever is opened and closed.
    between(); input('key','F7'); assert(auto.on() and not auto.running()); told('已暂停','按 F7 继续'); quiet(2,'paused')
    for label,way in pairs(ways) do way[1](); frames(10); way[2](); quiet(2.5,'paused after '..label) end
    assert(not auto.running()); input('key','F7'); assert(auto.running()); going('after the pause')
    -- Paused under a menu.
    between(); menu(true); input('key','F7'); assert(auto.on() and not auto.running()); menu(false); quiet(2.5,'paused under a menu')
    input('key','F7'); going('after that')
    -- The option to go on without the focus, on both platforms.
    input('key','F1'); kit.tab(60); frames(2)
    assert(not modes.auto.unfocused); kit.inPanel(156,265); assert(modes.auto.unfocused); shot('goes on without the focus'); input('key','F1')
    local way=ways.blur or ways.minimized
    between(); way[1](); going('without the focus'); going('without the focus'); way[2]()
    going('with the focus')
    -- Everything else that ends it under a menu.
    between(); menu(true); input('key','F10'); assert(not auto.on()); menu(false); quiet(2,'stopped under a menu')
    on(); going('once more'); between(); input('key','F8'); assert(not guide.enabled and not auto.on()); quiet(2,'closed')
    guide.toggle()
    quiet(2,'opened again'); assert(not auto.on())
    wait('advice',kit.answered); on(); going('opened')
    between(); G.FUNCS.go_to_menu(); wait('main menu',function() return G.STAGE==G.STAGES.MAIN_MENU end,60); assert(not auto.on())
    kit.menu(); policy=nil
    kit.run(8); wait('asked',function() return current() end)
    answer(function() return {{op='select'}} end); kit.advised(); quiet(3,'another run'); assert(not auto.on())
    -- A run begun anew while it plays.
    on(); wait('round',function() return G.STATE==G.STATES.SELECTING_HAND end)
    policy=nil; local game=G.GAME
    G.FUNCS.start_run(nil,{stake=8,seed=os.getenv('PROBE_SEED')}); wait('anew',function() return G.GAME~=game and G.STATE==G.STATES.BLIND_SELECT and speed.ready() end,60)
    assert(not auto.on()); quiet(2,'begun anew')
end

-- The package takes its time. The picture goes on, and F10 ends it in the frame of the key.
function cases.Wait()
    inHand(); setting(0,4)
    local stopped
    local stop=step.stop
    function step.stop(...) stop(...); stopped={frame=G.FRAMES.MOVE,on=auto.on()} end
    local function hanging(label)
        policy,mute=nil,label=='page'
        local pages=count.page
        input('key','F4'); wait('sent',function() return count.page>pages and (mute or question.page==record.page.n) end)
        on(); kit.pace()
        quiet(3,'waiting for '..label)
        local longest,drawn=kit.pace()
        assert(auto.running() and drawn>30 and longest<.5)
        shot('waiting-'..label)
        input('key','F10'); assert(stopped and not stopped.on and not auto.on())
        assert(keyed.key=='f10' and not keyed.on and keyed.frame==stopped.frame,'F10 was late')
        note('F10 in frame',keyed.frame,'off in frame',stopped.frame); stopped=nil
        note('waited',label,'longest',longest,'frames',drawn)
        local p=record.page
        if mute then mute=false; kit.say('page',{game=newest().game,n=p.n,counts={kept=true}}); wait('asked',function() return question.page==p.n end) end
        answer(one); wait('advice',kit.answered)
        quiet(2,'late answer of '..label)
        assert(guide.plan() and not auto.on())
    end
    hanging('page'); hanging('ask')
    policy=one; on(); local n=made(); wait('goes on',function() return made()>n+1 end,60)
end

-- The package fails or has nothing to say. It waits for the player with the plan kept.
function cases.Fault()
    inHand(); setting(0.5,4); follow(one); on()
    local function play(label) local n=made(); wait('plays '..label,function() return made()>n end,60) end
    play('first')
    local game=G.GAME.jimbopilot
    policy=nil; wait('asked',function() return not step.busy() and current() end)
    local pages,n=count.page,made()
    policy=one; kit.line('exit'); wait('held',function() return auto.on() and not auto.running() end)
    assert(speed.pending=='native' or not speed.override)
    told('推理包意外退出','正在重新启动'); shot('fault')
    wait('advice again',kit.answered,60)
    assert(newest().game==game and record.page.counts)
    told('推理包意外退出','按 F7 继续'); screens('fault-over')
    quiet(3,'after the restart'); assert(made()==n)
    -- By hand the player can go on meanwhile.
    kit.byKey(); assert(record.made.step>0 and auto.on() and not auto.running())
    calm(); wait('advice',kit.answered); quiet(1,'after a single step')
    input('key','F7'); play('after the fault')
    -- No advice for this table.
    policy=nil; wait('asked',function() return not step.busy() and current() end)
    kit.say('error',{game=question.game,point=question.point,id=question.id,code='terminal'})
    wait('held',function() return auto.on() and not auto.running() end)
    told('推理包没有找到可选动作','手动走这一步，再按 F7'); screens('no-advice')
    n=made(); quiet(2,'without advice')
    policy=one
    toggle(G.hand.cards[2]); kit.press(G.buttons:get_UIE_by_ID('play_button'),function() return G.STATE~=G.STATES.SELECTING_HAND end)
    wait('advice',kit.answered,60); quiet(2,'after the player went on'); assert(made()==n); told('推理包没有找到可选动作','按 F7 继续')
    input('key','F7'); play('after no advice')
    -- Three ends in ten minutes: no more restarts until the player asks for one.
    for i=2,3 do
        wait('ready',function() return service.state=='ready' and not step.busy() end,60); kit.line('exit')
        wait('held',function() return not auto.running() end)
        if i<3 then wait('advice',kit.answered,60); input('key','F7'); play('again') end
    end
    told('推理包意外退出','按 F4 重试'); shot('fault-stopped')
    input('key','F7'); assert(not auto.running()); quiet(2,'no package')
    input('key','F4'); wait('advice',kit.answered,60); quiet(2,'connected again'); input('key','F7'); play('last')
end

-- The game takes the click without a word, or never shows that it is done. Nothing is given to it again.
function cases.Unclear()
    inHand(); setting(0.5,4)
    policy=function(a) return {{op='sell_joker',zone='jokers',ref=ref(a,'jokers',1)}} end
    input('key','F4'); kit.advised()
    -- Taken, but the balance does not show it.
    local sent,base=record.sent,made()
    on(); wait('given',function() return record.sent>sent end,60)
    policy=one
    G.GAME.dollars=G.GAME.dollars+1
    -- The time away does not count, and what was waited before is not lost.
    local t,gone=now(),0
    quiet(30,'waiting')
    for label,way in pairs(ways) do
        local left=now(); way[1](); quiet(8,label..' while it waits'); way[2](); gone=gone+now()-left
        assert(auto.running()); quiet(5,'back from '..label)
    end
    wait('held',function() return auto.on() and not auto.running() end,120)
    local there=now()-t-gone
    note('gave up after',there,'away for',gone); assert(there>88 and there<92)
    told('结果待确认','核对牌桌，请勿重复提交'); screens('unclear'); resize(640,360); shot('unclear-small'); resize(960,540)
    assert(record.sent==sent+1 and made()==base+1 and step.pending and not auto.resumable())
    input('key','F7'); quiet(3,'unclear'); assert(not auto.running())
    G.GAME.dollars=G.GAME.dollars-1
    wait('settled late',function() return not step.pending end); wait('advice',kit.answered)
    told('结果已确认','按 F7 继续'); quiet(2,'settled late')
    assert(made()==base+1 and #G.jokers.cards==2)
    input('key','F7'); wait('goes on',function() return made()>base+1 end,60)
    input('key','F10'); calm()
    -- Not taken at all: the button was pressed a moment ago.
    policy=function(a) return {{op='sell_joker',zone='jokers',ref=ref(a,'jokers',1)}} end
    input('key','F4'); kit.advised(); sent,base=record.sent,made()
    local spent=kit.spent()
    gate.last=function() guide.plan().node.last_clicked=G.TIMERS.REAL; note('button just pressed') end
    input('key','F6'); wait('held',function() return auto.on() and not auto.running() end,20)
    told('结果待确认','核对牌桌，请勿重复提交')
    assert(kit.spent()==spent and record.sent==sent); quiet(5,'not taken'); input('key','F7'); quiet(2,'not taken, F7')
    assert(record.sent==sent and made()==base and not auto.running())
    input('key','F10'); assert(not auto.on()); quiet(1,'stopped')
end

-- The game shows what was unlocked. That is no decision.
function cases.Unlock()
    inHand(); setting(0.5,4); follow(one); on()
    local function play() local n=made(); wait('plays',function() return made()>n end,60) end
    play()
    for _,key in ipairs({'j_throwback','b_blue'}) do
        wait('between',function() return not step.busy() and guide.plan() and guide.plan().ready end,60)
        local n,sent=made(),record.sent
        create_unlock_overlay(key); wait('shown',function() return G.OVERLAY_MENU end)
        local t=now(); frames(8); shot('unlock-'..key)
        wait('closed',function() return not G.OVERLAY_MENU end,10)
        note('closed after',now()-t); assert(made()==n and record.sent==sent and auto.running())
        play()
    end
    -- Two at once, and then one that is the player's.
    wait('between',function() return not step.busy() and guide.plan() and guide.plan().ready end,60)
    create_unlock_overlay('j_throwback'); create_unlock_overlay('b_blue'); play(); assert(not G.OVERLAY_MENU)
    wait('between',function() return not step.busy() and guide.plan() and guide.plan().ready end,60)
    input('key','F7'); create_unlock_overlay('j_throwback'); wait('shown',function() return G.OVERLAY_MENU end)
    quiet(3,'paused'); assert(G.OVERLAY_MENU,'the player was to close it')
end

-- Seconds between two actions, by the clock of the wall, and the speed of each side.
function cases.Gaps()
    inHand()
    local ready
    local start=step.start
    local starts={}
    function step.start(by)
        gate.look()
        local ok=start(by)
        if ok and by=='auto' then starts[#starts+1]={at=now(),ready=ready,frame=gate.frames} end
        return ok
    end
    local seen
    gate.look=function()
        local p=auto.running() and not step.busy() and guide.plan()
        if p and p.ready then if p~=seen then seen,ready=p,now() end else seen=p or seen end
    end
    for _,rate in ipairs({1,4}) do
        for _,gap in ipairs({0,0.5,5}) do
            setting(gap,rate); policy=one; calm(); input('key','F4'); kit.advised()
            starts={}; seen=nil
            on(); wait('three',function() return #starts>=3 end,90)
            assert(speed.current()==rate)
            input('key','F10'); calm()
            for i=2,3 do
                local d=starts[i].at-starts[i].ready
                note('gap',rate,gap,d); assert(d>=gap-.05 and d<gap+.25,'waited '..d..' for '..gap)
            end
            assert(not speed.override)
        end
    end
    -- A pause does not take the gap away.
    setting(2,4); policy=one; input('key','F4'); kit.advised()
    on(); local n=made(); wait('one',function() return made()>n end,60)
    wait('next',function() return not step.busy() and guide.plan() and guide.plan().ready end,60)
    input('key','F7'); wait('paused',function() return not auto.running() end); quiet(.3,'paused in the gap')
    starts={}; input('key','F7'); wait('goes on',auto.running); local resumed=now()
    wait('two',function() return #starts>0 end,20)
    note('gap after a pause',starts[1].at-resumed); assert(starts[1].at-resumed>1.8 and starts[1].at-resumed<2.4)
    input('key','F10'); calm()
    -- None inside of an action: picking and moving follow the game alone.
    setting(5,4); policy=compound; input('key','F4'); kit.advised()
    local base,sent=made(),record.sent
    on(); local t=now(); wait('played',function() return record.sent>sent end,60)
    note('one action of several steps',now()-t,made()-base); assert(now()-t<5)
    input('key','F10'); calm()
    -- The player's own speed comes back once it is safe, and each side keeps its own.
    policy=one; assert(speed.request(1) and speed.override==1)
    setting(0.2,4); input('key','F4'); kit.advised(); sent=record.sent
    on(); wait('played',function() return record.sent>sent end,60); assert(speed.current()==4)
    input('key','F10'); assert(speed.current()==4 and speed.pending==1); calm(); assert(speed.override==1 and not speed.pending)
    input('key','F4'); kit.advised(); on(); assert(speed.override==4)
    input('key','F1'); kit.inPanel(36,233); assert(modes.auto.speed==1); input('key','F1')
    input('key','F7'); wait('own',function() return not speed.pending and speed.override==1 end)
    assert(speed.request('native')); wait('native',function() return not speed.override end)
    input('key','F7'); wait('auto speed',function() return speed.override==1 end); input('key','F10')
    wait('native again',function() return not speed.override and not speed.pending end)
    modes.set('auto','speed',4)
end

-- When it cannot begin, and why.
function cases.Begin()
    kit.run(8)
    wait('starting',function() return service.state=='starting' end)
    input('key','F6'); assert(not auto.on()); told('现在不能开启自动','正在启动推理包'); screens('begin-starting')
    quiet(1,'no package yet')
    local stakes
    for i=1,60 do local name,value=debug.getupvalue(service.update,i); if name=='record' then stakes=value.stakes end end
    local function again(...) G.FUNCS.go_to_menu(); kit.menu(); kit.run(...); frames(10) end
    stakes[1]=nil; again(1)
    input('key','F6'); assert(not auto.on()); told('现在不能开启自动','当前推理包不支持此难度'); screens('begin-stake')
    again(1,nil,G.CHALLENGES[1])
    input('key','F6'); assert(not auto.on()); told('现在不能开启自动','挑战模式不支持自动'); shot('begin-challenge'); quiet(1,'challenge')
    wait('silent again',function() return not auto.lines() end)
end

local function finished(result,limit)
    wait('the page that ends the run',function() return speed.result()==result end,limit)
    assert(not auto.on())
    local asks,n,spent=count.ask+count.page,made(),kit.spent()
    told('本局已打完，自动停止','下一步由你选择'); shot(result)
    quiet(6,'on the last page')
    assert(count.ask+count.page==asks and made()==n and kit.spent()==spent and G.OVERLAY_MENU and speed.result()==result)
    resize(1024,768); frames(8); shot(result..'-narrow'); resize(960,540)
    wait('the game\'s own speed',function() return not speed.override end)
end
local ended=0
local function counting()
    local stand=false
    gate.look=function()
        local on=auto.on()
        if stand and not on then ended=ended+1 end
        stand=on
    end
end

-- From a blind through the hand, the payout and the shop.
local function through(a)
    local state=record.page.view.state
    if state=='SELECTING_HAND' then return one(a) end
    return {{op=state=='BLIND_SELECT' and 'select' or state=='ROUND_EVAL' and 'cash_out' or 'end_shop'}}
end
-- Two blinds before the end, with a hand that beats them.
local function nearly(g,r)
    r.ante,r.blind_ante,g.dollars=8,8,40
    r.blind_states={Small='Skipped',Big='Select',Boss='Upcoming'}
    r.blind_choices.Boss='bl_final_vessel'
    level_up_hand(nil,'High Card',true,999)
end

function cases.Win()
    scripted,policy=true,through
    kit.driven(nearly)
    counting(); setting(0,4); gate.prove=true
    wait('advice',kit.answered); on()
    finished('won',400); rest()
    assert(ended==1 and #done==made()); note('commands',#done,table.concat(done,', '))
    local seen={}
    for _,c in ipairs(done) do seen[c:match('^%S+')]=true end
    for _,c in ipairs({'select','play','cash_out','end_shop'}) do assert(seen[c],'never '..c) end
    assert(record.made.player==0 and record.made.step==0)
    -- Endless is the player's own.
    kit.press(kit.button(G.OVERLAY_MENU,'exit_overlay_menu'),function() return not G.OVERLAY_MENU end)
    wait('payout',function() return kit.anywhere('cash_out') and not G.CONTROLLER.locked end)
    frames(10); assert(not auto.lines())
    input('key','F6'); assert(not auto.on()); told('现在不能开启自动','通关后不支持自动'); shot('endless'); quiet(2,'endless')
end

function cases.Loss()
    kit.run(8); wait('connected',kit.connected,95); counting(); setting(0.2,4)
    wait('advice',kit.answered); on()
    wait('round',function() return G.STATE==G.STATES.SELECTING_HAND end,60); G.GAME.blind.chips=5e6
    if windows then
        -- The moments that matter, in the window of this platform: a key, a card, a menu and the window put away.
        local function play() local n=made(); wait('plays',function() return made()>n end,60) end
        local function between() wait('between',function() return not step.busy() and guide.plan() and guide.plan().ready end,60) end
        setting(2); play(); between(); input('key','F10'); assert(not auto.on()); quiet(3,'stopped'); stale(gate.job)
        on(); play(); between(); toggle(G.hand.cards[2]); assert(not auto.on()); told('你已接管，自动停止'); quiet(3,'taken over'); stale(gate.job)
        on()
    end
    finished('lost',300); rest()
    assert(ended==(windows and 3 or 1)); note('commands',#done,table.concat(done,', '))
    kit.press(kit.anywhere('go_to_menu'),function() return G.STAGE==G.STAGES.MAIN_MENU or G.screenwipe end)
    kit.menu(); kit.run(8); wait('advice',kit.answered,60); quiet(3,'the next run'); assert(not auto.on() and not auto.lines())
end

-- What the results make of it: all by itself, and with a hand of the player in between. They cannot be written for a
-- while, which is told beside whatever full auto has to say.
function cases.Results()
    local results,tally=JimboPilot.results,assert(SMODS.load_file('tally.lua','JimboPilot'))()
    local append=love.filesystem.append
    local function writable(on)
        love.filesystem.append=on and append or function(path,...) return not path:find('^JimboPilot/records/') and append(path,...) end
    end
    local function sizes(label)
        assert(results.failed); shot(label)
        resize(1024,768); frames(8); shot(label..'-narrow'); resize(640,360); frames(8); shot(label..'-small'); resize(960,540)
    end
    local function play() local n=made(); wait('plays',function() return made()>n end,60) end
    local function between() wait('between',function() return not step.busy() and guide.plan() and guide.plan().ready end,60) end
    -- The run that has just ended is in the list once, as it was played. `from` is where its commands begin.
    local function entry(n,from,result,kind)
        writable(true); wait('written',function() return not results.failed end,20); rest(); frames(3)
        local rows=results.entries(); local last=rows[n]
        local decisions=0
        for i=from+1,#done do if not done[i]:find('^move_') then decisions=decisions+1 end end
        note('entry',#rows,last.result,tally.kind(last),JSON.encode(last.made),last.decisions,decisions,last.timed)
        assert(#rows==n and last.result==result and tally.kind(last)==kind and last.decisions==decisions)
        for by,count in pairs(record.made) do assert((last.made[by] or 0)==count,by) end
        local lines=0
        for _ in love.filesystem.read('JimboPilot/records/1.jsonl'):gmatch('[^\n]+') do lines=lines+1 end
        assert(lines==n,'the list has '..lines)
        return last
    end
    scripted,policy=true,through
    kit.driven(nearly); setting(0,4); wait('advice',kit.answered); on(); play(); writable(false)
    wait('won',function() return speed.result()=='won' end,400); told('本局已打完，自动停止','下一步由你选择'); frames(60); sizes('won-unsaved')
    local last=entry(1,0,'win','auto'); assert(last.made.auto==#done and not last.made.player and not last.made.step)
    shot('won-saved')
    G.FUNCS.go_to_menu(); kit.menu()
    local from=#done
    policy=function(a) return record.page.view.state=='SELECTING_HAND' and first(a) or through(a) end
    kit.run(7,function(g,r)
        r.hands,g.current_round.hands_left=5,5
        for _,k in ipairs({'j_joker','j_jolly'}) do add_joker(k,nil,true) end
    end)
    setting(1); wait('advice',kit.answered); on(); wait('round',function() return G.STATE==G.STATES.SELECTING_HAND end,60); G.GAME.blind.chips=1e9
    writable(false); play(); policy=through; play(); between(); input('key','F7'); told('已暂停','按 F7 继续')
    sizes('paused-unsaved'); input('key','F2'); sizes('paused-unsaved-hidden'); input('key','F2')
    input('key','F7'); play(); between(); toggle(G.hand.cards[2]); told('你已接管，自动停止'); policy=nil
    kit.press(G.buttons:get_UIE_by_ID('play_button'),function() return G.STATE~=G.STATES.SELECTING_HAND end)
    wait('asked',function() return not step.busy() and current() end,60); on()
    kit.say('error',{game=question.game,point=question.point,id=question.id,code='terminal'})
    wait('held',function() return auto.on() and not auto.running() end); told('推理包没有找到可选动作','手动走这一步，再按 F7')
    sizes('none-unsaved'); input('key','F2'); sizes('none-unsaved-hidden'); input('key','F2')
    policy=through; input('key','F7')
    wait('lost',function() return speed.result()=='lost' end,300); told('本局已打完，自动停止','下一步由你选择'); frames(60); sizes('lost-unsaved')
    last=entry(2,from,'loss','mixed'); assert(last.made.player==1 and last.made.auto==#done-from-1)
end

-- The real package leaves while it plays: after a grant, and after the game took the action.
function cases.Drop()
    kit.run(8); wait('connected',kit.connected,95); setting(0.5,4)
    wait('advice',kit.answered); on()
    local n=made(); wait('plays',function() return made()>n+1 end,60)
    local job=hold(committing)
    local spent,base=kit.spent(),made()
    service.send('{"v":1,"op":"quit"}'); wait('held',function() return not auto.running() end); free()
    stale(job); told('推理包意外退出'); quiet(2,'with a grant')
    wait('advice',kit.answered,60); quiet(3,'connected again'); assert(made()==base and kit.spent()==spent); stale(job)
    local p=record.page
    assert(p.counts and not p.reason,'counts were lost: '..tostring(p.reason))
    input('key','F7'); local sent=record.sent
    wait('given',function() return record.sent>sent end,60); spent=kit.spent()
    service.send('{"v":1,"op":"quit"}'); wait('held',function() return not auto.running() end)
    wait('advice',kit.answered,90); quiet(3,'after the game took it')
    assert(kit.spent()==spent and record.sent==sent+1 and not step.pending)
    input('key','F7'); n=made(); wait('goes on',function() return made()>n+2 end,90)
end

-- Every state of the panel, and the page with its settings.
function cases.Look()
    inHand(); setting(0.5,4); policy=one; input('key','F4'); kit.advised()
    local function between() wait('between',function() return not step.busy() and guide.plan() and guide.plan().ready end,60) end
    local function all(label,after)
        screens(label)
        resize(1024,768); shot(label..'-narrow'); input('key','F2'); shot(label..'-narrow-hidden'); input('key','F2')
        input('key','F1'); kit.tab(60); frames(2); shot(label..'-narrow-page'); input('key','F1')
        resize(640,360); shot(label..'-small'); input('key','F1'); kit.tab(60); frames(2); shot(label..'-small-page'); input('key','F1')
        resize(960,540)
    end
    all('manual')
    setting(5); on(); shot('running-first'); local n=made(); wait('plays',function() return made()>n end,60); between()
    wait('told',function() return not auto.lines() end); setting(5); shot('running')
    input('key','F2'); frames(2); shot('running-hidden'); input('key','F2')
    input('key','F1'); kit.tab(60); frames(2); shot('running-page'); input('key','F1')
    n=record.sent; wait('given',function() return record.sent>n end,60); frames(3); shot('running-settling'); between()
    input('key','F7'); all('paused')
    input('key','F7'); between(); input('key','F10'); screens('stopped')
    resize(1024,768); shot('stopped-narrow'); resize(960,540)
    on(); between(); toggle(G.hand.cards[2]); shot('taken-over'); toggle(G.hand.cards[2])
    -- The settings by the window, and what is left of them after a restart of the mod.
    input('key','F1'); kit.tab(60); frames(2)
    local function gap(x,y,want) kit.inPanel(x,y); assert(math.abs(modes.auto.gap-want)<.001,'gap '..modes.auto.gap) end
    gap(62,233,0); gap(94,265,.1); gap(94,265,.2); gap(187,233,2); gap(94,265,2.5); gap(22,265,2); gap(155,233,1); gap(22,265,.9)
    for _=1,12 do kit.inPanel(94,265) end; assert(modes.auto.gap==5); shot('gap-longest'); gap(125,233,.5)
    kit.inPanel(72,201); assert(modes.auto.speed=='native'); kit.inPanel(175,201); assert(modes.auto.speed==4)
    kit.inPanel(156,265); shot('page-set')
    kit.tab(157); frames(2); shot('fields-manual'); kit.inPanel(57,169); shot('fields-full'); kit.inPanel(57,169); shot('fields-auto')
    kit.inPanel(155,169); assert(modes.auto.fields=='01111'); shot('fields-auto-off'); input('key','F1')
    local text=love.filesystem.read('jimbopilot-modes'); note('saved',text)
    assert(text:find('auto 4 0.5 01111 1\n',1,true))
    local other=assert(SMODS.load_file('modes.lua','JimboPilot'))()
    assert(other.auto.speed==4 and other.auto.gap==.5 and other.auto.fields=='01111' and other.auto.unfocused)
    on(); frames(3); shot('running-fewer-fields')
end

-- The real package plays the run at hand until that or the time ends. Nothing is touched, and every wait for the player
-- is told.
local function whole()
    wait('connected',kit.connected,95); counting()
    wait('advice',kit.answered); on()
    local stops={}
    local function over() return G.GAME.win_notified or G.STATE==G.STATES.GAME_OVER end
    while not over() and now()-kit.began<kit.limit-60 do
        if not auto.running() then
            stops[#stops+1]=tostring(auto.lines())..' '..tostring(guide.status)..' '..tostring(guide.reason)
            note('stopped',stops[#stops]); shot('stop'..#stops); break
        end
        coroutine.yield()
    end
    if over() then wait('last page',speed.result,60); rest(); assert(#done==made()) end
    local tally={}
    for _,c in ipairs(done) do c=c:match('^%S+'); tally[c]=(tally[c] or 0)+1 end
    local lines={'commands '..#done..', auto '..record.made.auto..', player '..record.made.player..', step '..record.made.step,
        'ante '..G.GAME.round_resets.ante..' round '..G.GAME.round,over() and 'over' or 'stopped by '..(stops[1] or 'the clock')}
    for c,k in pairs(tally) do lines[#lines+1]=c..' '..k end
    local rows=JimboPilot.results.entries(); local entry=rows[#rows]
    lines[#lines+1]='decisions '..entry.decisions..', rollouts '..entry.rollouts..', strategies '..JSON.encode(entry.strategies)..', seconds each '..entry.waited/entry.timed
    kit.save('coverage',table.concat(lines,'\n')..'\n')
    assert(#stops==0,'it stopped: '..tostring(stops[1]))
    if over() then frames(5); shot('ended'); assert(not auto.on() and ended==1); quiet(5,'over') end
end
function cases.Play() kit.run(8); whole() end

local update=love.update
function love.update(dt)
    gate.frames=gate.frames+1
    update(dt)
    watch()
    if gate.look then gate.look() end
end

-- For rollout.lua.
return {gate=gate,modes=modes,ways=ways,menu=menu,inHand=inHand,on=on,calm=calm,told=told,quiet=quiet,made=made,setting=setting,
    whole=whole,current=current,done=function() return done[#done] end,count=function() return #done end,question=function() return question end,
    silent=function(on) mute=on end,
    -- The scripted package answers every question this way from now on. Nil leaves them open.
    answers=function(f) scripted=true; policy=f; if f and current() then answer(f) end end,
    through=through,one=one,stale=stale,hold=hold,free=free,committing=committing}
