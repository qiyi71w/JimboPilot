-- Advice from the inference package: registers each page, asks about it once and puts the answer into the terms
-- of guidance. Nothing here acts on the game. Guidance decides whether an answer still applies.
local guidance, service, page, record = ...
local now, null = love.timer.getTime, page.null
-- Seconds for a registration, and again for the advice.
local WAIT = 20
local advice = {}
local zones = {'hand','jokers','consumables','shop_jokers','shop_vouchers','shop_booster','pack_cards'}
-- Dice of our own, so that the game's never notice.
local dice = love.math.newRandomGenerator(os.time(), math.floor(now()*1e6)%2^32)
local run, game
local asks = 0
-- `held` is the page of the record that the package has or is being told of, `lost` why it has none. Once it has
-- answered, the page keeps its `counts`, as the text they came in. Pages in `line` are still to be told.
local held, lost = nil, 'restart'
local line = {}
-- The question about the newest page. It has an `id` once it was asked.
local pending
-- When the newest message is late; `earlier` the same for one before it, until the package shows a sign of life.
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

-- `counts` is text of the package's own. It goes back as it came.
local function send(message, late, counts)
    message.v = service.protocol
    earlier, due = earlier or due, {at=now()+WAIT,reason=late}
    local text = page.encode(message)
    service.send(counts and '{"counts":'..counts..','..text:sub(2) or text)
end

local function answer(p, result)
    p.revision = (p.revision or 0)+1
    result.protocol, result.revision = 1, p.revision
    p.reply(result)
end

-- Whatever the package calls it, there is no advice for this page and no second question about it.
local reasons = {terminal='推理包没有找到可选动作', unsupported='推理包不支持这个局面', page='推理包不支持这个局面',
    action='推理包的动作无法识别'}
local function refuse(p, code)
    pending, due = nil, nil
    local known = type(code) == 'string' and #code <= 24 and code:match('^[%w_-]+$')
    answer(p,{refused=known and reasons[code] or '推理包未能分析'..(known and '（'..code..'）' or '')})
end

-- Registers what stands in line. The counts go on from the page before, through the one command in between. With
-- no command they are handed back unchanged, which has to wait until the package has told them.
local function tell()
    while line[1] do
        local p = line[1]
        local command, counts = null, nil
        if p.after then
            if not held or held.n ~= p.after then p.after, p.reason = nil, lost
            elseif p.command then command = p.command
            elseif held.counts then counts = held.counts
            else return end
        end
        table.remove(line,1)
        held = p
        send({op='page',game=game,n=p.n,command=command,turned=command ~= null and p.turned or {},visible=p.view,
            counts=not counts and null or nil},'推理包读取局面超时',counts)
    end
end

-- The advice still stands, but the table it is for has a new page.
function advice.follow()
    line[#line+1] = record.page
    tell()
end

-- The boundary of guidance: `view` is the settled page, `reply` takes what the package says about it.
function advice.request(view, reply)
    if run ~= G.GAME then
        run, game, line = G.GAME, ('%08x%08x'):format(dice:random(0,2^32-1),dice:random(0,2^32-1)), {}
    end
    local targets = {}
    for _,zone in ipairs(zones) do
        targets[zone] = {}
        for i=1,#view[zone] do targets[zone][i] = zone..':'..i end
    end
    pending = {page=record.page,view=view,reply=reply,targets=targets}
    advice.follow()
end

local function ask(p)
    asks = asks+1
    p.id, p.point = asks, tostring(p.page.n)
    send({op='ask',game=game,point=p.point,id=p.id,page=p.page.n,targets=p.targets,previous=p.page.previous or null,
        ready=true,think=false},'推理包给出建议超时')
end

-- Anything not about the last page is late or meant for nobody, and changes nothing.
service.onMessage(function(m, text)
    local p, event = pending, m.event
    earlier = nil
    if held and not held.counts then
        local here = m.game == game and m.n == held.n
        if event == 'page' and here then
            held.counts, due = service.member(text,'counts'), nil
            tell()
            if p and p.page == held then ask(p) end
        -- A page it could not even read is rejected without its address.
        elseif event == 'page-error' and here or event == 'reject' and m.id == nil then
            local refused = held
            held, lost, due = nil, 'refused', nil
            tell()
            if p and p.page == refused then refuse(p,m.code) end
        end
        return
    end
    if not p or not p.id or m.game ~= game or m.id ~= p.id or m.point ~= p.point then return end
    if event == 'error' or event == 'reject' then refuse(p,m.code)
    elseif event == 'immediate' and not p.told then
        p.told, due = true, nil
        local action = translate(p,m.action)
        if action then answer(p,{action=action}) else refuse(p,'action') end
    elseif event == 'end' then
        if not p.told then refuse(p,m.reason) else pending = nil end
    end
end)

service.onFault(function()
    pending, held, lost, line, due, earlier = nil, nil, 'restart', {}, nil, nil
    guidance.withdraw(advice.request)
end)

function advice.update()
    local first = earlier or due
    if first and now() >= first.at then service.fault(first.reason) end
end

return advice
