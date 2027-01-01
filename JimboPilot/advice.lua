-- Advice from the inference package: registers each page, asks about it once and puts the answer into the terms
-- of guidance. Nothing here acts on the game. Guidance decides whether an answer still applies.
local guidance, service, page, record, modes = ...
local now, null = love.timer.getTime, page.null
-- Seconds for a registration, and again for the advice. A rollout may take so much longer than it was given.
local WAIT, GRACE = 20, 5
-- Milliseconds for a rollout, from the immediate advice on. Without them there is none.
local budgets = {balanced=1500,deep=60000}
-- `strategy` is the one in effect. `point` is what stands behind the newest decision, for the results: the strategy it
-- was asked with, whether the package itself told that it began a rollout, and the seconds until its newest advice.
local advice = {strategy='fast'}
local zones = {'hand','jokers','consumables','shop_jokers','shop_vouchers','shop_booster','pack_cards'}
local run, game
local asks = 0
-- `held` is the page of the record that the package was told of last, `lost` why it has none. Once it has answered,
-- the page keeps its `counts`, as the text they came in. Pages in `line` are still to be told.
local held, lost = nil, 'restart'
local line = {}
-- The question about the newest page. It has an `id` once it was asked. Once it is `told` the immediate advice, it stays
-- for what a rollout makes of that, until `limit`. What comes later is void, and the question only waits for its end.
local pending
-- When the newest message is late; `earlier` is the soonest of those before it, until the package shows a sign of life.
local due, earlier

-- What the package calls a command, and what guidance calls it.
local commands = {
    select={kind='select'}, skip={kind='skip'}, cash_out={kind='cash'}, end_shop={kind='leave'}, reroll={kind='reroll'},
    skip_pack={kind='pass'}, play={kind='play'}, discard={kind='discard'}, reroll_boss={kind='reroll_boss'},
    buy={kind='buy',zone='shop_jokers'}, buy_use={kind='buy_use',zone='shop_jokers'}, redeem={kind='redeem',zone='shop_vouchers'},
    open={kind='open',zone='shop_booster'}, pick={kind='pick',zone='pack_cards'}, use={kind='use',zone='consumables'},
    sell_joker={kind='sell',zone='jokers'}, sell_consumable={kind='sell',zone='consumables'}}

local function find(row, ref)
    for i,other in ipairs(row) do if other == ref then return i end end
end

-- Cards go by their places on the page, whatever moves before they are needed. Only `to` is a place in the order that
-- the moves so far have left.
local function translate(p, answer)
    local steps = type(answer) == 'table' and answer.steps
    if type(steps) ~= 'table' then return end
    local rows, moves = {}, {}
    local last
    for i,step in ipairs(steps) do
        if type(step) ~= 'table' then return end
        -- One command ends the action; the package reads the table again before it says more.
        if step.op ~= 'move' then last = step; break end
        local zone = step.zone
        if zone ~= 'hand' and zone ~= 'jokers' then return end
        local row = rows[zone] or {unpack(p.targets[zone])}
        rows[zone] = row
        local from, to = find(row,step.ref), find(row,step.anchor)
        if not from or not to or from == to or step.side ~= (to < from and 'before' or 'after') then return end
        table.insert(row,to,table.remove(row,from))
        moves[i] = {area=zone,card=find(p.targets[zone],step.ref),to=to}
    end
    if not moves[1] then moves = nil end
    if not last then return moves and {kind='reorder',moves=moves} end
    local command = commands[last.op]
    if not command then return end
    local kind, zone = command.kind, command.zone
    local action = {kind=kind,moves=moves}
    if last.cards ~= nil then
        if type(last.cards) ~= 'table' then return end
        for i,ref in ipairs(last.cards) do
            action.cards = action.cards or {}
            action.cards[i] = find(p.targets.hand,ref)
            if not action.cards[i] then return end
        end
    end
    if zone then
        local slot = find(p.targets[zone],last.ref)
        if not slot then return end
        if kind == 'use' then action.item = slot
        else action.slot, action.area = slot, zone == 'consumables' and 'consumeables' or zone end
    elseif kind == 'select' or kind == 'skip' then action.blind = p.view.blind_on_deck end
    return action
end

-- A rollout has longer than any message after it.
local function sooner(a, b)
    if not a or b and b.at < a.at then return b end
    return a
end

-- `raw` is JSON that goes in front as it is.
local function send(message, late, raw)
    message.v = service.protocol
    earlier, due = sooner(earlier,due), {at=now()+WAIT,reason=late}
    local text = page.encode(message)
    service.send(raw and '{'..raw..','..text:sub(2) or text)
end

local function answer(p, result)
    p.revision = (p.revision or 0)+1
    result.protocol, result.revision = 1, p.revision
    local taken = p.reply(result)
    -- What the results count is what the panel shows.
    if taken and not result.refused then advice.point.seconds = guidance.elapsed end
    return taken
end

-- Whatever the package calls it, there is no advice for this page and no second question about it.
local reasons = {terminal='推理包没有找到可选动作', unsupported='推理包不支持这个局面', page='推理包不支持这个局面',
    action='推理包的动作无法识别'}
local function refuse(p, code)
    pending, due = nil, nil
    local known = type(code) == 'string' and #code <= 24 and code:match('^[%w_-]+$')
    answer(p,{refused=known and reasons[code] or '推理包未能分析'..(known and '（'..code..'）' or '')})
end

-- The counts are text of the package's own and go back as they came. So does what a saved run held.
local function register(p, command, counts)
    held = p
    local turned = command and p.turned or '[]'
    if type(turned) == 'table' then turned = page.encode(turned) end
    send({op='page',game=game,n=p.n,command=command or null},'推理包读取局面超时',
        ('"counts":%s,"turned":%s,"visible":%s'):format(counts or 'null',turned,p.text))
end

-- Registers what stands in line. The counts go on from the page before, through the one command in between. With
-- no command they are handed back unchanged, which has to wait until the package has told them.
local function tell()
    while line[1] do
        local p = line[1]
        local before, command, counts = p.before, nil, nil
        if before then
            local here = held == before
            if not here and not before.counts then
                record.refused(p)
                p.after, p.command, p.reason = nil, nil, lost
            elseif p.command then
                -- A new package has to be told of the page that the command was given on.
                if not here then
                    before.tried = true
                    register(before,nil,before.counts)
                    if held ~= before then return end
                end
                command = p.command
            elseif before.counts then
                counts = before.counts
                before.tried = before.tried or not here
            else return end
        end
        table.remove(line,1)
        register(p,command,counts)
    end
end

-- The strategy goes with whoever plays.
local function choose()
    advice.strategy = service.rollout and modes[JimboPilot.auto.mode()].strategy or 'fast'
end

-- Whether the newest question will do for the one who plays from now on. Not if it was asked with another strategy, or
-- if the package still thinks about a table that the player has begun to play on.
function advice.serves()
    choose()
    local p = advice.point
    return not p or p.strategy == advice.strategy and not (pending and pending.limit and not guidance.more())
end

-- The advice still stands, but the table it is for has a new page. With that the package ends the question.
function advice.follow()
    if pending and pending.told then pending = nil end
    line[#line+1] = record.page
    tell()
end

-- The boundary of guidance: `view` is the settled page, `reply` takes what the package says about it.
function advice.request(view, reply)
    if run ~= G.GAME then run, game, line = G.GAME, G.GAME.jimbopilot, {} end
    local targets = {}
    for _,zone in ipairs(zones) do
        targets[zone] = {}
        for i=1,#view[zone] do targets[zone][i] = zone..':'..i end
    end
    pending = {page=record.page,view=view,reply=reply,targets=targets}
    advice.point = {strategy=advice.strategy,rollout=false,start=now()}
    advice.follow()
end

local function ask(p)
    asks = asks+1
    p.id, p.point, p.budget = asks, tostring(p.page.n), budgets[advice.point.strategy]
    send({op='ask',game=game,point=p.point,id=p.id,page=p.page.n,targets=p.targets,previous=p.page.previous or null,
        ready=true,think=p.budget ~= nil,budget_ms=p.budget},'推理包给出建议超时')
end

-- What the package advises now. Advice that is the same as before stays as it is. `more` as in guidance.
local function advise(p, m, text, more, details)
    local action = service.member(text,'action')
    local steps = action and service.member(action,'steps')
    if p.told and steps == p.steps then
        answer(p,{kept=true,more=more,details=details})
        return
    end
    action = translate(p,m.action)
    if not action then return refuse(p,'action') end
    answer(p,{action=action,more=more,details=details})
    -- Advice that came too late for the player was waited for all the same.
    advice.point.seconds = advice.point.seconds or now()-advice.point.start
    p.steps = steps
end

-- What a rollout came to, in the package's own numbers.
local function outcome(p, m)
    if not m.triggered or type(m.ms) ~= 'number' or type(p.ms) ~= 'number' then return end
    return {seconds=math.floor((m.ms-p.ms)/10+0.5)/100,change=p.steps == p.first and '无' or '推演后改选'}
end

-- The counts of a page belong to it even if the player has gone on since.
local function counted(n, counts)
    local p = held
    while p and p.n ~= n do p = p.before end
    if not p or p.counts then return end
    -- Without a command these are the counts of the page before.
    p.tried = not p.command and p.before and p.before.tried
    p.counts, p.before, p.loaded = counts, nil, nil
end

-- The package holds no page any more. One that went on from earlier counts is registered anew without them, and
-- what was said before is void along with its grant. One that started empty has no advice.
local function refused(code)
    local p, last = pending, held
    local fresh = not last.before
    record.refused(last)
    held, lost, due = nil, 'refused', nil
    if p and p.page.n > last.n then tell()
    elseif fresh and p and p.page == last then refuse(p,code)
    else
        pending, line = nil, {}
        guidance.withdraw(advice.request)
    end
end

-- Anything not about the last page is late or meant for nobody, and changes nothing but what is known of that page.
service.onMessage(function(m, text)
    local p, event = pending, m.event
    earlier = nil
    if held and not held.counts then
        local here = m.game == game and m.n == held.n
        if event == 'page' and m.game == game then
            counted(m.n,service.member(text,'counts'))
            if not here then return end
            due = nil
            tell()
            if p and p.page == held then ask(p) end
        -- A page it could not even read is rejected without its address.
        elseif event == 'page-error' and here or event == 'reject' and m.id == nil then refused(m.code) end
        return
    end
    if not p or not p.id or m.game ~= game or m.id ~= p.id or m.point ~= p.point then return end
    if event == 'error' or event == 'reject' then refuse(p,m.code)
    elseif event == 'immediate' and not p.told then
        due = nil
        if p.budget then
            p.limit = now()+p.budget/1000
            due = {at=p.limit+GRACE,reason='推理包推演超时'}
        end
        advise(p,m,text,p.budget and 'open')
        p.told, p.first, p.ms = true, p.steps, m.ms
    elseif event == 'end' then
        if not p.told then return refuse(p,m.reason) end
        -- Broken off by whatever ends the question or the package itself. That tells nothing about the advice.
        if not m.action then return end
        pending, due = nil, nil
        if p.limit then advise(p,m,text,nil,outcome(p,m)) end
    elseif p.limit then
        if event == 'thinking' then
            advice.point.rollout = true
            answer(p,{kept=true,more='rollout'})
        elseif event == 'update' then advise(p,m,text,'rollout') end
    end
end)

service.onFault(function()
    pending, held, lost, line, due, earlier = nil, nil, 'restart', {}, nil, nil
    record.resume()
    guidance.withdraw(advice.request)
end)

function advice.update()
    choose()
    local first, p = sooner(earlier,due), pending
    if first and now() >= first.at then service.fault(first.reason)
    elseif p and p.limit and now() >= p.limit then
        p.limit = nil
        answer(p,{kept=true})
    end
end

return advice
