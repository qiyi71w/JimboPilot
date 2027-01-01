-- Route F, as far as the package thinks for longer than the immediate advice takes. Loaded by advice.lua after auto.lua,
-- which lends its table and its gates. `Deep`, `White`, `Locked` and `Amid` use the real package, the others the scripted one.
local cases,kit,full=...
local note,wait,frames,shot,input,toggle,ref=kit.note,kit.wait,kit.frames,kit.shot,kit.input,kit.toggle,kit.ref
local guide,step,service,record,auto,advice=JimboPilot.guidance,JimboPilot.step,JimboPilot.service,JimboPilot.record,
    JimboPilot.auto,JimboPilot.advice
local now=love.timer.getTime
local modes,quiet,told,made=full.modes,full.quiet,full.told,full.made

-- The line of the newest question, when each kind of message was heard last, and when full auto was given its grants.
-- `paged` is done once, as soon as the next page is sent. `sentAt` is when the newest one was.
local asking,paged,sentAt
local send=service.send
function service.send(text)
    if text:find('"op":"ask"',1,true) then asking=text end
    local sent=send(text)
    if text:find('"op":"page"',1,true) then sentAt=now() end
    if paged and text:find('"op":"page"',1,true) then paged(); paged=nil end
    return sent
end
local heard={}
local decode=JSON.decode
function JSON.decode(text)
    local m=decode(text)
    if type(m)=='table' and m.event then heard[m.event],heard.last=now(),m end
    -- A package that leaves ends its question too, without an action.
    if type(m)=='table' and m.event=='end' and m.reason~='shutdown' then heard.over=m.id end
    return m
end
-- `waits` is what the panel and the results say of the wait for the advice behind each grant.
local grants,waits={},{}
local start=step.start
function step.start(by)
    local ok=start(by)
    if ok and by=='auto' then grants[#grants+1]=now(); waits[#grants]={shown=guide.elapsed,kept=advice.point.seconds} end
    return ok
end
-- How long all advice of this run took, as the last line of its file has it.
local function waited()
    local last
    for text in love.filesystem.lines('JimboPilot/records/'..G.SETTINGS.profile..'-'..G.GAME.jimbopilot..'.jsonl') do last=text end
    return decode(last).waited
end
-- The panel, the results and the file agree on the wait, and it goes from the page up to the grant, less the picture before.
local function counted(g,before,from)
    local w,all=waits[g],grants[g]-from; frames(3); local more=waited()-before
    note('waited','shown',w.shown,'kept',w.kept,'written',more,'from page to grant',all)
    assert(w.shown and w.kept and math.abs(w.shown-w.kept)<.001 and math.abs(more-w.kept)<.01,'the waits differ')
    assert(w.kept>all-.3 and w.kept<all+.05,'waited '..w.kept..' of '..all)
end

-- What the package says about a question, in its own order. `used` is the last one that anything was said about.
local used=0
local function say(event,a,m)
    m.game,m.point,m.id=a.game,a.point,a.id
    used=math.max(used,a.id)
    kit.say(event,m)
end
local function action(steps) return {steps=steps,reread=true,sale_prefix=false} end
local function immediate(a,steps)
    say('immediate',a,{action=action(steps),ms=10})
    wait('immediate',function() return heard.last.event=='immediate' and heard.last.id==a.id and guide.plan() and guide.plan().ready end)
end
local function thinking(a) say('thinking',a,{ms=11}); wait('thinking',function() return heard.last.event=='thinking' and heard.last.id==a.id end) end
local function update(a,stage,steps,ms) say('update',a,{stage=stage,action=action(steps),ms=ms or 400}) end
local function finish(a,reason,steps,stage,ms)
    say('end',a,{reason=reason,stage=stage or 1,triggered=reason=='complete' or reason=='deadline',action=action(steps),ms=ms or 1234})
end
local function settled(event,a) wait(event..' heard',function() return heard.last.event==event and heard.last.id==a.id end); frames(3) end
local function play(a,...)
    local cards={}
    for i,slot in ipairs({...}) do cards[i]=ref(a,'hand',slot) end
    return {{op='play',cards=cards}}
end
local function discard(a,...) local steps=play(a,...); steps[1].op='discard'; return steps end
-- The newest question, if nothing was said about it yet.
local function question(n)
    wait('question',function() return full.current() and full.question().id>math.max(n or 0,used) and not step.busy() end,60)
    return full.question()
end
-- Asked again by the player's own key.
local function fresh()
    local n=full.question().id
    input('key','F4')
    return question(n)
end

-- So many commands were done, and the last one was this.
local function did(n,want)
    wait('command '..n,function() return full.count()>=n end,20); assert(full.count()==n and full.done()==want,'did '..full.done())
end

-- What one frame writes on the screen.
local function words()
    local native,lines=love.graphics.print,{}
    function love.graphics.print(text,...) lines[#lines+1]=tostring(text); return native(text,...) end
    frames(1); love.graphics.print=native
    return table.concat(lines,'|')
end
local function says(text) return words():find(text,1,true)~=nil end
-- The advice is the very same, and there to be followed, in every frame.
local function steady(plan,n)
    for _=1,n or 12 do coroutine.yield(); assert(guide.plan()==plan and plan.ready,'the advice was taken away') end
end
-- The strategy of whoever plays, from the page with the controls.
local function turn() input('key','F1'); kit.inPanel(171,233); frames(2); input('key','F1') end

-- By hand: the immediate advice at once, and better advice in its place until the player begins.
function cases.Revise()
    full.inHand()
    local a=full.question()
    assert(a.think==true and a.budget_ms==1500,'no rollout was asked for')
    local spent,sent=kit.spent(),record.sent
    immediate(a,play(a,1))
    assert(guide.plan().kind=='play' and guide.more()=='open' and not advice.point.rollout and not says('推演中'))
    thinking(a); assert(guide.plan().kind=='play' and says('推演中') and advice.point.rollout and advice.point.strategy=='balanced'); shot('thinking')
    update(a,1,discard(a,1,2)); wait('revised',function() return guide.plan() and guide.plan().kind=='discard' and guide.plan().ready end)
    assert(says('推演中') and #guide.plan().targets==2); shot('revised')
    finish(a,'complete',discard(a,1,2)); settled('end',a)
    assert(guide.plan().kind=='discard' and not guide.more() and not says('推演中') and says('耗时'))
    assert(kit.spent()==spent and record.sent==sent,'acted by itself')
    note('revised','elapsed',guide.elapsed,'seconds',advice.point.seconds)
    -- Nothing moves when it comes to the same.
    a=fresh(); immediate(a,play(a,1,2)); local plan=guide.plan()
    thinking(a); steady(plan); update(a,1,play(a,1,2)); steady(plan); finish(a,'complete',play(a,1,2)); steady(plan); settled('end',a)
    assert(guide.plan()==plan and plan.details.change=='无' and plan.details.seconds==1.22); note('confirmed')
    input('key','F1'); kit.tab(91); frames(2); assert(says('推演耗时 1.22 秒') and says('建议变化：无') and not says('选择第 1 ')); shot('details')
    -- Without the markers the page also tells where to click.
    local function both(label)
        assert(says('选择第 1 张手牌') and says('推演耗时 1.22 秒') and says('建议变化：无'),'the details do not tell both'); shot(label)
    end
    input('key','F3'); frames(2); both('details-hidden')
    kit.resize(1024,768); both('details-hidden-narrow'); kit.resize(640,360); both('details-hidden-small'); kit.resize(960,540)
    -- As many rows as the page has, which is one too many beside that.
    plan.details={score=1.5,simulations=12,seconds=3.25,change='无',{name='高牌'}}; frames(2)
    assert(says('选择第 1 张手牌') and says('评分 1.5') and says('1/2') and not says('高牌')); shot('details-five')
    kit.inPanel(170,266); frames(2); assert(says('选择第 1 张手牌') and says('高牌') and says('2/2') and not says('评分 1.5')); shot('details-five-next')
    input('key','F3'); frames(2); assert(says('评分 1.5') and says('高牌') and not says('/2') and not says('选择第 1 ')); shot('details-five-shown')
    input('key','F1')
    -- A result that changes it, as the page of details tells it.
    a=fresh(); immediate(a,discard(a,1)); thinking(a); update(a,1,play(a,2,3)); finish(a,'complete',play(a,2,3)); settled('end',a)
    assert(guide.plan().kind=='play' and guide.plan().details.change=='推演后改选')
    -- Once the player has chosen a card, the advice stays whatever comes.
    a=fresh(); immediate(a,play(a,1,2)); thinking(a); plan=guide.plan()
    toggle(G.hand.cards[1]); assert(not guide.more() and not says('推演中')); update(a,1,discard(a,4)); settled('update',a)
    assert(guide.plan()==plan); finish(a,'complete',discard(a,4)); settled('end',a); steady(plan); toggle(G.hand.cards[1]); frames(8); steady(plan); note('kept','chosen')
    -- The same after a card was moved.
    a=fresh(); immediate(a,play(a,1,2)); thinking(a); plan=guide.plan()
    local pages=kit.count.page
    kit.drag(G.hand.cards[5],7); update(a,1,discard(a,4)); wait('page of the move',function() return kit.count.page>pages end)
    finish(a,'superseded',discard(a,4)); frames(10)
    assert(guide.plan()==plan and not guide.more() and kit.count.page==pages+1); note('kept','moved')
    -- And under a single step.
    a=fresh(); immediate(a,play(a,1)); thinking(a); plan=guide.plan()
    kit.hold(true); input('key','F9'); wait('granted',kit.held); assert(step.status=='单步执行')
    update(a,1,discard(a,4)); settled('update',a); assert(guide.plan()==plan and step.status=='单步执行')
    local n=record.sent
    kit.hold(false); wait('played',function() return record.sent>n end); finish(a,'complete',discard(a,4))
    a=question(a.id); assert(full.done()=='play 1'); note('kept','granted')
    -- The player plays something else, and what was thought of the last table comes late.
    immediate(a,discard(a,1,2)); thinking(a); toggle(G.hand.cards[3])
    kit.press(G.buttons:get_UIE_by_ID('play_button'),function() return G.STATE~=G.STATES.SELECTING_HAND end)
    update(a,1,play(a,4)); local b=question(a.id); finish(a,'complete',play(a,4)); settled('end',a)
    assert(not guide.plan() and guide.status=='等待建议'); note('void','another table')
    -- It gets a second and a half by the clock. What comes after that is void.
    immediate(b,play(b,1)); local from=heard.immediate; thinking(b); plan=guide.plan()
    wait('limit',function() return not guide.more() end); local took=now()-from
    assert(took>=1.5 and took<1.7,'closed after '..took); update(b,1,discard(b,4)); settled('update',b); assert(guide.plan()==plan)
    finish(b,'deadline',discard(b,4)); settled('end',b); steady(plan); note('void','after the limit',took)
    -- Five seconds more without an end is a failure.
    a=fresh(); immediate(a,play(a,1)); thinking(a); from=heard.immediate; kit.pace()
    wait('failed',function() return service.reason end,10); took=now()-from
    local longest,drawn=kit.pace()
    assert(service.reason=='推理包推演超时' and took>=6.5 and took<6.8 and longest<.5 and drawn>60,'failed after '..took)
    assert(not guide.plan()); note('failed after',took); shot('failed')
    wait('ready',kit.connected,60); a=question(a.id)
    assert(record.page.counts,'the counts were lost')
    -- A page after a long rollout gets no more time than any other.
    immediate(a,play(a,1)); modes.set('manual','strategy','deep'); a=fresh(); assert(a.budget_ms==60000)
    immediate(a,play(a,1)); thinking(a); full.silent(true); pages=kit.count.page; input('key','F4')
    wait('page',function() return kit.count.page>pages end); from=now()
    wait('failed',function() return service.reason end,70); took=now()-from; note('failed after',took,service.reason)
    assert(service.reason=='推理包读取局面超时' and took>=19.8 and took<20.5,'failed after '..took)
    -- The third failure: the rollout that the player's hand cut short never ended either. So it waits for the player.
    full.silent(false); modes.set('manual','strategy','balanced'); input('key','F4'); wait('ready',kit.connected,60); a=question(a.id)
    -- The button: from the next question on.
    immediate(a,play(a,1)); thinking(a); plan=guide.plan()
    turn(); assert(modes.manual.strategy=='deep' and modes.auto.strategy=='balanced' and advice.point.strategy=='balanced')
    steady(plan); finish(a,'complete',play(a,1)); settled('end',a)
    a=fresh(); assert(a.think==true and a.budget_ms==60000 and advice.point.strategy=='deep')
    turn(); assert(modes.manual.strategy=='fast')
    a=fresh(); assert(a.think==false and not asking:find('budget_ms',1,true),asking); immediate(a,play(a,1)); assert(not guide.more())
    finish(a,'off',play(a,1),0); settled('end',a); assert(not advice.point.rollout and guide.plan())
    turn(); assert(modes.manual.strategy=='balanced')
    assert(record.made.step==2 and record.made.auto==0 and record.made.player==2)
end

-- Full auto waits for the end or the limit by the clock, at any speed, and then does the best there is.
function cases.Limit()
    full.inHand(); full.calm(); kit.advice(full.question(),play(full.question(),1)); kit.advised()
    for _,rate in ipairs({1,4}) do
        local function begin()
            local a
            if auto.on() then a=question() else a=fresh(); full.on() end
            assert(a.think and a.budget_ms==1500 and JimboPilot.speed.current()==rate)
            return a,#grants,{waited(),sentAt}
        end
        local function acted(a,g,want,low,high,label,before)
            wait('granted',function() return #grants>g end,10)
            local took=grants[g+1]-heard.immediate
            wait('done',function() return full.done()==want and question(a.id) end,60)
            note('acted',rate,label,took,want); assert(took>=low and took<high,label..' after '..took)
            assert(#grants==g+1); if before then counted(g+1,before[1],before[2]) end
        end
        full.setting(0,rate)
        -- To the limit, with two stages in time and one too late.
        local a,g,before=begin()
        immediate(a,play(a,1)); thinking(a); frames(8); assert(#grants==g and says('推演中'))
        update(a,1,play(a,2)); settled('update',a); update(a,2,play(a,3)); settled('update',a)
        wait('limit',function() return not guide.more() end,5); update(a,3,play(a,4)); finish(a,'deadline',play(a,4))
        acted(a,g,'play 4',1.5,1.75,'at the limit',before)
        -- The same with nothing better in all that time.
        a,g,before=begin(); immediate(a,play(a,1)); thinking(a); local same=guide.plan()
        wait('limit',function() return not guide.more() or #grants>g end,5); assert(#grants>g or guide.plan()==same)
        finish(a,'deadline',play(a,1)); acted(a,g,'play 1',1.5,1.75,'at the limit, the same',before)
        -- To the end, which changes it or not.
        a,g,before=begin(); immediate(a,play(a,1)); thinking(a); local plan=guide.plan(); frames(10); assert(#grants==g)
        update(a,1,play(a,1)); finish(a,'complete',play(a,1)); settled('end',a); assert(guide.plan()==plan or #grants>g)
        acted(a,g,'play 1',.3,1.2,'confirmed',before)
        a,g=begin(); immediate(a,play(a,1)); thinking(a); frames(10); update(a,1,play(a,5)); finish(a,'complete',play(a,5))
        acted(a,g,'play 16',.3,1.2,'revised')
        -- No rollout, no wait.
        for _,reason in ipairs({'forced','not_triggered'}) do
            a,g=begin(); say('immediate',a,{action=action(play(a,1)),ms=10}); finish(a,reason,play(a,1),0)
            acted(a,g,'play 1',0,.25,reason)
        end
        -- The gap comes after the thinking.
        full.setting(1); a,g=begin(); immediate(a,play(a,1)); thinking(a); frames(10); finish(a,'complete',play(a,1)); settled('end',a)
        local from=heard['end']; acted(a,g,'play 1',1.2,2.6,'with a gap'); assert(grants[g+1]-from>=.95); full.setting(0)
        input('key','F10'); full.calm()
    end
    -- At the limit it goes on. The package that never ended the question still has to show a sign of life.
    full.setting(0,4); local a=fresh(); full.on(); immediate(a,play(a,1)); thinking(a)
    local from,g,n=heard.immediate,#grants,made()
    full.silent(true); wait('done',function() return made()==n+1 end,10); assert(#grants==g+1 and grants[g+1]-from<1.75)
    wait('held',function() return auto.on() and not auto.running() end,10); local took=now()-from
    assert(took>=6.5 and took<6.8,'failed after '..took); told('推理包推演超时','正在重新启动'); note('failed after',took)
    full.silent(false); a=question(a.id); immediate(a,play(a,1)); finish(a,'complete',play(a,1)); quiet(2,'after the failure'); assert(made()==n+1)
    told('推理包推演超时','按 F7 继续'); input('key','F7'); wait('goes on',function() return made()==n+2 end,20); input('key','F10')
end

-- The longest rollout is no standstill, whatever was waited for before it. What follows the click still is.
function cases.Minute()
    full.inHand(); kit.advice(full.question(),play(full.question(),1)); kit.advised()
    modes.set('auto','strategy','deep'); full.setting(0,4); full.silent(true)
    local pages=kit.count.page
    full.on(); wait('page',function() return kit.count.page>pages end)
    local from,n,g,before=sentAt,made(),#grants,waited()
    quiet(17,'registering'); full.silent(false); kit.say('page',{game=G.GAME.jimbopilot,n=record.page.n,counts={kept=true}})
    local a=question(); assert(a.budget_ms==60000 and a.think); quiet(17,'asked')
    immediate(a,play(a,1)); thinking(a); quiet(30,'thinking'); shot('deep')
    local function sale(a) return {{op='sell_joker',zone='jokers',ref=ref(a,'jokers',1)}} end
    update(a,1,sale(a)); settled('update',a); quiet(28,'thinking on')
    assert(auto.running() and now()-from>90,'only '..now()-from)
    wait('granted',function() return #grants>g end,5); local took=grants[g+1]-heard.immediate
    assert(took>=60 and took<60.3,'granted after '..took)
    finish(a,'deadline',sale(a)); wait('sold',function() return made()==n+1 end,10)
    -- The balance does not show the sale, so nothing tells that it is over. That is given up after ninety seconds.
    local sold=now(); G.GAME.dollars=G.GAME.dollars+1
    wait('held',function() return auto.on() and not auto.running() end,120); local there=now()-sold
    note('thought for',took,'gave up after',there); assert(there>88 and there<92); told('结果待确认','核对牌桌，请勿重复提交')
    assert(made()==n+1 and #grants==g+1); G.GAME.dollars=G.GAME.dollars-1
    wait('settled',function() return waited()>before end,20); counted(g+1,before,from)
end

-- Everything that ends or halts it, while the package thinks. What the package says then does nothing by itself.
function cases.Halt()
    full.inHand(); kit.advice(full.question(),play(full.question(),1)); kit.advised(); full.setting(0,4)
    local function think()
        local a=auto.running() and question()
        if not a then a=fresh(); full.on() end
        immediate(a,play(a,1)); thinking(a); frames(4); assert(auto.running() and guide.more()=='rollout')
        return a,full.count(),kit.spent(),#grants
    end
    -- An update and the end, and then time enough to act on them.
    local function late(a,label)
        update(a,1,play(a,2)); finish(a,'complete',play(a,2)); settled('end',a); quiet(1.5,label)
    end
    for _,how in ipairs({'F10','F6','table'}) do
        local a,n,spent,g=think()
        if how=='table' then toggle(G.hand.cards[3]) else input('key',how) end
        assert(not auto.on()); told(how=='table' and '你已接管，自动停止' or '自动已停止')
        late(a,how..' while it thinks'); assert(full.count()==n and kit.spent()==spent and #grants==g)
        -- It is the player's table again: better advice may come, but not in place of what the player has begun.
        assert(#guide.plan().targets==1 and guide.plan().targets[1]==G.hand.cards[how=='table' and 1 or 2])
        if how=='table' then toggle(G.hand.cards[3]) end
        note('stopped',how)
    end
    -- Begun by the player and handed over at once: what it still thinks would be void, so it is asked anew.
    local a,n,spent,g=think()
    toggle(G.hand.cards[3]); assert(not auto.on()); input('key','F6'); assert(auto.running())
    local b=question(a.id); finish(a,'complete',play(a,2)); frames(8); assert(full.count()==n and #grants==g)
    immediate(b,play(b,1)); thinking(b); finish(b,'complete',play(b,1)); did(n+1,'play 1'); note('handed over')
    a,n,spent,g=think()
    input('key','F7'); assert(auto.on() and not auto.running()); told('已暂停','按 F7 继续'); quiet(1,'paused'); shot('paused')
    -- It still thinks, so going on waits for that and does not ask anew.
    a=full.question(); input('key','F4'); a=question(a.id); immediate(a,play(a,1)); thinking(a); local asks=kit.count.ask
    input('key','F7'); assert(auto.running() and guide.more()=='rollout'); frames(8); assert(full.count()==n and #grants==g and kit.count.ask==asks)
    finish(a,'complete',play(a,1)); did(n+1,'play 1'); note('paused')
    a,n,spent,g=think()
    input('key','F7'); late(a,'paused while it thinks'); assert(full.count()==n and #grants==g and auto.on()); input('key','F7')
    did(n+1,'play 2')
    a,n,spent,g=think()
    input('key','F8'); assert(not auto.on() and not guide.enabled); late(a,'closed while it thinks'); assert(full.count()==n and not guide.plan())
    guide.toggle(); question(a.id); note('closed')
    -- Away from the table and back: it is read and asked about anew, and only that answer counts.
    for label,way in pairs(full.ways) do
        a,n,spent,g=think(); way[1](); quiet(1,label..' while it thinks'); late(a,label..' with the end'); way[2]()
        local b=question(a.id); update(a,2,play(a,3)); finish(a,'complete',play(a,3)); quiet(1,'back from '..label)
        assert(full.count()==n and #grants==g and auto.running()); immediate(b,play(b,1)); finish(b,'not_triggered',play(b,1),0)
        did(n+1,'play 1'); note('away',label)
    end
    -- The package leaves.
    a,n,spent,g=think(); kit.line('exit'); wait('held',function() return auto.on() and not auto.running() end); told('推理包意外退出')
    wait('ready',kit.connected,60); a=question(a.id); immediate(a,play(a,1)); thinking(a); finish(a,'complete',play(a,1)); quiet(2,'after the restart')
    assert(full.count()==n and #grants==g and kit.spent()==spent and record.page.counts); input('key','F7')
    did(n+1,'play 1'); note('cut off')
    -- Another run.
    a,n,spent,g=think(); G.FUNCS.go_to_menu(); wait('main menu',function() return G.STAGE==G.STAGES.MAIN_MENU end,60); assert(not auto.on())
    update(a,1,play(a,2)); finish(a,'complete',play(a,2)); kit.menu(); assert(#grants==g and kit.spent()==spent); kit.run(8); quiet(2,'another run')
    assert(#grants==g and not auto.on() and not guide.plan())
end

-- Each side has its own strategy. A change counts from the next decision, is no takeover and shows in the results.
function cases.Strategy()
    local results,tally=JimboPilot.results,assert(SMODS.load_file('tally.lua','JimboPilot'))()
    local function load() return assert(SMODS.load_file('modes.lua','JimboPilot'))() end
    -- The file as the version before wrote it, then with something that no version writes.
    love.filesystem.write('jimbopilot-modes','auto 1 2.5 01101 1\n')
    local old=load()
    assert(old.auto.speed==1 and old.auto.gap==2.5 and old.auto.fields=='01101' and old.auto.unfocused and old.auto.strategy=='balanced' and old.manual.strategy=='balanced')
    old.turn('auto'); old=load()
    assert(old.auto.speed==1 and old.auto.gap==2.5 and old.auto.fields=='01101' and old.auto.unfocused and old.auto.strategy=='deep' and old.manual.strategy=='balanced')
    love.filesystem.append('jimbopilot-modes','strategy auto slow\nstrategy other fast\n'); old=load(); assert(old.auto.strategy=='deep' and not old.other)
    love.filesystem.remove('jimbopilot-modes')
    modes.set('manual','strategy','deep'); modes.set('auto','strategy','fast')
    full.inHand(); full.setting(0,4)
    local a=full.question(); assert(a.budget_ms==60000); immediate(a,play(a,1)); thinking(a)
    -- The one who plays now has another strategy: asked anew, and the old answer is void.
    full.on(); local b=question(a.id); assert(not b.think and advice.point.strategy=='fast'); finish(a,'complete',play(a,2)); quiet(1,'asked with the old strategy')
    local n=full.count(); immediate(b,play(b,1)); finish(b,'off',play(b,1),0); did(n+1,'play 1')
    -- Turned on its page while a question is open.
    a=question(b.id); assert(not a.think); input('key','F1'); kit.tab(60); frames(2); assert(says('策略 快速')); kit.inPanel(169,169); frames(2)
    assert(modes.auto.strategy=='balanced' and modes.manual.strategy=='deep' and says('策略 均衡') and auto.running()); shot('strategy'); input('key','F1')
    assert(full.question()==a); immediate(a,play(a,1)); finish(a,'off',play(a,1),0); did(n+2,'play 1')
    b=question(a.id); assert(b.think and b.budget_ms==1500); immediate(b,play(b,1)); finish(b,'not_triggered',play(b,1),0); did(n+3,'play 1')
    a=question(b.id); immediate(a,play(a,1)); thinking(a); finish(a,'complete',play(a,1)); did(n+4,'play 1')
    question(a.id); frames(3)
    local rows=results.entries(); local one=rows[#rows]
    note('entry',JSON.encode(one.strategies),one.rollouts,one.decisions,one.waited)
    -- The single step into the blind was asked for by hand.
    assert(one.decisions==5 and one.strategies.deep==1 and one.strategies.fast==2 and one.strategies.balanced==2 and one.rollouts==1 and tally.strategy(one)=='mixed')
    assert(one.made.auto==4 and one.made.step==1 and not one.made.player)
    -- Turned between a page and the question about it: that one is asked as its page was.
    a=full.question(); paged=function() modes.set('auto','strategy','fast'); advice.update() end
    immediate(a,play(a,1)); finish(a,'off',play(a,1),0); did(n+5,'play 1'); b=question(a.id)
    assert(not paged and b.budget_ms==1500 and advice.point.strategy=='balanced'); modes.set('auto','strategy','balanced')
    -- On the page of controls it is that of whoever plays.
    turn(); assert(modes.auto.strategy=='deep' and modes.manual.strategy=='deep' and auto.running())
    input('key','F10'); frames(2); turn(); assert(modes.auto.strategy=='deep' and modes.manual.strategy=='fast')
    input('key','F1'); kit.tab(124); frames(3); shot('results'); input('key','F1')
    old=load(); assert(old.auto.strategy=='deep' and old.manual.strategy=='fast' and old.auto.speed==4 and old.auto.gap==0)
end

-- The new words and the button in every shape of the panel.
function cases.Show()
    full.inHand(); G.GAME.stake=7; full.setting(5,4)
    local function all(label)
        shot(label); input('key','F2'); shot(label..'-hidden'); input('key','F2')
        input('key','F1'); shot(label..'-controls'); kit.tab(60); frames(2); shot(label..'-page'); input('key','F1')
    end
    local function look(label)
        all(label)
        kit.resize(1024,768); all(label..'-narrow'); kit.resize(640,360); all(label..'-small'); kit.resize(960,540)
    end
    modes.set('manual','strategy','deep'); modes.set('auto','strategy','deep')
    local a=fresh(); immediate(a,play(a,1,2)); thinking(a); look('manual')
    full.on(); wait('told',function() return not auto.lines() end); look('auto')
    finish(a,'complete',play(a,1,2)); settled('end',a); shot('auto-over'); input('key','F10')
end

-- The real package, deep. What it thought and what came of it stands in `timing`.
function cases.Deep() modes.set('auto','strategy','deep'); cases.Play() end

-- Every page calls locked what the game has locked, no more and no less. This takes it from the lists the collection is
-- drawn from, and the page from the table of everything there is.
local function compared()
    local pages=0
    local read=JimboPilot.page.read
    local function same(list,want,what)
        local seen={}
        for _,key in ipairs(list) do assert(want[key],key..' is called locked among the '..what); assert(not seen[key],key..' twice'); seen[key]=true end
        for key in pairs(want) do assert(seen[key],key..' is not called locked among the '..what) end
    end
    function JimboPilot.page.read(...)
        local view,reason=read(...)
        if view then
            local cards,tags={},{}
            for _,set in ipairs({'Joker','Voucher','Tarot','Planet','Spectral'}) do
                for _,center in ipairs(G.P_CENTER_POOLS[set]) do if center.unlocked==false then cards[center.key]=true end end
            end
            for _,tag in ipairs(G.P_CENTER_POOLS.Tag) do
                if tag.requires and not G.P_CENTERS[tag.requires].discovered then tags[tag.key]=true end
            end
            same(view.locked,cards,'cards'); same(view.tags_locked,tags,'tags')
            pages=pages+1; note('locked',#view.locked,#view.tags_locked)
        end
        return view,reason
    end
    return function() return pages end
end

-- A few decisions of the real package in such a profile, with a card unlocked and an edition found on the way.
function cases.Locked()
    local pages=compared()
    G.FUNCS.start_run(nil,{stake=1})
    wait('blind',function() return G.STATE==G.STATES.BLIND_SELECT and G.blind_select and not G.screenwipe end)
    wait('advice',kit.answered,95); assert(not G.GAME.seeded and pages()>0)
    local function facts() local view=assert(JimboPilot.page.read('blind')); return #view.locked,#view.tags_locked end
    local cards,tags=facts(); assert(cards>0 and tags==5)
    unlock_card(G.P_CENTERS.j_ring_master); discover_card(G.P_CENTERS.e_foil); discover_card(G.P_CENTERS.j_blueprint)
    local fewer,less=facts(); assert(fewer==cards-1 and less==tags-2)
    full.setting(0,4); full.on(); local n=made(); wait('plays',function() return made()>n+5 end,120); note('pages',pages()); input('key','F10')
end

-- The real package on White Stake in a profile that has unlocked nothing, in a run without a seed of the player's. The
-- game does not unlock anything in a run with one. What a run unlocks the game shows when the next run begins, so here it
-- is made to show it as soon as it has noted it, with its own call. The last ones are left for the next run.
function cases.White()
    local unlocked,shown,closed={},0,0
    local unlock,create=unlock_card,create_unlock_overlay
    function unlock_card(card)
        local was=card.unlocked
        unlock(card)
        if was==false and card.unlocked then unlocked[#unlocked+1]=card.key; note('unlocked',card.key,G.GAME.round_resets.ante) end
    end
    function create_unlock_overlay(key) if G.P_CENTERS[key] then shown=shown+1; note('shown',key,made()) end return create(key) end
    local pages=compared()
    local function prompt()
        local node=G.OVERLAY_MENU and G.OVERLAY_MENU:get_UIE_by_ID('overlay_menu_back_button')
        return node and node.config.button=='continue_unlock' and node
    end
    local overlay,told
    full.gate.also=function()
        if auto.running() and not step.busy() and guide.plan() and not prompt()
            and love.filesystem.getInfo(G.SETTINGS.profile..'/unlock_notify.jkr') then unlock_notify() end
        if auto.running() and prompt() and not overlay then
            overlay,told=now(),made(); love.graphics.captureScreenshot('unlock'..shown..'.png')
        elseif overlay and not prompt() then
            closed=closed+1; note('closed after',now()-overlay,'by itself',auto.running(),'commands meanwhile',made()-told); assert(made()==told)
            overlay=nil
        end
    end
    local function blind() return G.STATE==G.STATES.BLIND_SELECT and G.blind_select and not G.screenwipe end
    G.FUNCS.start_run(nil,{stake=1}); wait('blind',blind); wait('ready',JimboPilot.speed.ready); frames(5)
    assert(G.GAME.stake==1 and not G.GAME.seeded)
    full.whole()
    assert(JimboPilot.speed.result(),'the time was over first')
    assert(record.made.player==0 and record.made.step==0)
    kit.save('unlocked',('%d pages, unlocked %s, shown %d, closed by full auto %d\n'):format(pages(),table.concat(unlocked,' '),shown,closed))
    assert(closed>0,'nothing was unlocked on the way')
    -- The next run begins with what is left. Full auto is off, so that is the player's to close.
    local before=closed
    -- The game breaks if a run begins just as it tells of an achievement.
    wait('achievements',function() return not G.achievement_notification and #G.E_MANAGER.queues.achievement==0 end,120)
    G.FUNCS.start_run(nil,{stake=1}); wait('next run',function() return prompt() or blind() end)
    if prompt() then
        frames(60); assert(prompt() and not auto.on() and closed==before); shot('unlock-next-run')
        while prompt() do local node=prompt(); kit.press(node,function() return prompt()~=node end); frames(20) end
        wait('blind',blind)
    end
    wait('advice',kit.answered,60); assert(service.experimental); full.on(); local n=made(); wait('goes on',function() return made()>n end,60)
end

-- The real package is stopped, taken over and ended while it thinks, in blinds and shops as they come.
function cases.Amid()
    kit.run(8); wait('connected',kit.connected,95); full.setting(0.2,4); modes.set('auto','strategy','deep')
    wait('advice',kit.answered)
    local function card() return G.STATE==G.STATES.SELECTING_HAND and G.hand.cards[1] or G.jokers.cards[1] or G.consumeables.cards[1] end
    -- It is not started again by itself after the third time.
    local cuts=0
    for _,how in ipairs({'F10','table','F7','quit','kill','menu',full.ways.blur and 'blur' or 'minimized'}) do
        local hit
        local cut,way=how=='quit' or how=='kill',full.ways[how]
        for try=1,12 do
            -- Where there is no card to touch, it plays on to where there is one. Later in a run it may not think for minutes,
            -- so that one is left for a new one.
            local thinks,from
            repeat
                if thinks==false then
                    note('another run'); G.FUNCS.go_to_menu(); wait('main menu',function() return G.STAGE==G.STAGES.MAIN_MENU end,60)
                    kit.menu(); kit.run(8); wait('advice',kit.answered,60)
                end
                if not auto.running() then if auto.on() then input('key','F7') else full.on() end end
                from=now()
                wait('thinking',function()
                    thinks=heard.last and heard.last.event=='thinking' and guide.more()=='rollout' and (how~='table' or card()) and true or false
                    return thinks or JimboPilot.speed.result() or now()-from>120
                end,130)
            until thinks
            local n,g,spent,id=made(),#grants,kit.spent(),heard.last.id
            if cut then
                if how=='quit' then send('{"v":1,"op":"quit"}') else kit.kill() end
                wait('held',function() return not auto.running() end)
            elseif how=='table' then input('tap',card()) elseif how=='menu' then G.FUNCS.options(); wait('menu',function() return G.OVERLAY_MENU end)
            elseif way then way[1]() else input('key',how) end
            local over=heard.over==id or not cut and heard.last.id~=id
            if way then assert(auto.running()) else assert(not auto.running(),how..' did nothing') end
            quiet(way and 1 or 7,'after '..how); hit=hit or not over
            note('halted',how,'while it thought',not over); assert(#grants==g or over); assert(kit.spent()==spent or over)
            if way then way[2]() end
            if cut then
                cuts=cuts+1; if cuts==3 then input('key','F4'); cuts=0 end
                wait('advice again',kit.answered,90); quiet(2,'after the restart')
            end
            if hit then break end
            -- It thought too briefly about this table, and would again.
            if not auto.running() then if auto.on() then input('key','F7') else full.on() end end
            local done=made(); wait('goes on',function() return made()>done end,90)
        end
        assert(hit,'never came in time: '..how)
        if not auto.running() then if auto.on() then input('key','F7') else full.on() end end
        local n=made(); wait('goes on',function() return made()>n end,90)
    end
end

local look=love.update
function love.update(dt)
    look(dt)
    if full.gate.also then full.gate.also() end
end
