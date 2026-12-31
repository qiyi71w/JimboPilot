-- Advice from the inference package: registers each page, asks about it once and puts the answer into the terms
-- of guidance. Nothing here acts on the game. Guidance decides whether an answer still applies.
local guidance, service, page = ...
local now, null = love.timer.getTime, page.null
-- Seconds for a registration, and again for the advice.
local WAIT = 20
local advice = {}
local zones = {'hand','jokers','consumables','shop_jokers','shop_vouchers','shop_booster','pack_cards'}
-- Dice of our own, so that the game's never notice.
local dice = love.math.newRandomGenerator(os.time(), math.floor(now()*1e6)%2^32)
local run, game
local pages, asks = 0, 0
-- The page last handed over. It has an `id` once it was asked about. `due` is when its answer is late; `earlier`
-- the same for a page the player has left since, until the package shows a sign of life.
local pending

-- What the package calls a command, and what guidance calls it. Without a `kind` it can only be put into words.
local commands = {
    select={kind='select'}, skip={kind='skip'}, cash_out={kind='cash'}, end_shop={kind='leave'}, reroll={kind='reroll'},
    skip_pack={kind='pass'}, play={kind='play'}, discard={kind='discard'}, reroll_boss={},
    buy={kind='buy',zone='shop_jokers'}, buy_use={zone='shop_jokers'}, redeem={zone='shop_vouchers'},
    open={kind='open',zone='shop_booster'}, pick={kind='pick',zone='pack_cards'}, use={kind='use',zone='consumables'},
    sell_joker={kind='sell',zone='jokers'}, sell_consumable={kind='sell',zone='consumables'}}

local function find(row, ref)
    for i,other in ipairs(row) do if other == ref then return i end end
end

local ranks = {[11]='Jack',[12]='Queen',[13]='King',[14]='Ace'}
local function name(face)
    if face.unknown then return '背面牌' end
    if face.rank then
        return localize(face.suit,'suits_singular')..localize(ranks[face.rank] or tostring(face.rank),'ranks')
    end
    local set, key = face.ability.set, face.key
    -- Pack art variants share one localized name in the Other collection.
    if set == 'Booster' then set, key = 'Other', key:sub(1,-3) end
    return localize{type='name_text',set=set,key=key}
end

local function say(op, face, view)
    local card = face and name(face)
    if op == 'select' then return '选择盲注'
    elseif op == 'skip' then return localize('b_skip_blind')
    elseif op == 'cash_out' then return localize('b_cash_out')
    elseif op == 'end_shop' then return '离开商店'
    elseif op == 'reroll' then return '重掷 $'..view.reroll_cost
    elseif op == 'skip_pack' then return '跳过卡包'
    elseif op == 'play' then return '出牌'
    elseif op == 'discard' then return '弃牌'
    elseif op == 'reroll_boss' then return localize('b_reroll_boss')..' $10'
    elseif op == 'buy' then return '购买'..card..' $'..face.cost
    elseif op == 'buy_use' then return '购买并使用'..card..' $'..face.cost
    elseif op == 'redeem' then return '兑换'..card..' $'..face.cost
    elseif op == 'open' then return '打开'..card..' $'..face.cost
    elseif op == 'use' or op == 'pick' and (face.ability.set == 'Tarot' or face.ability.set == 'Planet'
        or face.ability.set == 'Spectral') then return '使用'..card
    elseif op == 'pick' then return '选取'..card end
    return '售出'..card..' +$'..face.sell_cost
end

-- Places count from 1 in the order the row has at that step: the page's own, then what each move leaves.
local function translate(p, answer)
    local steps = type(answer) == 'table' and answer.steps
    if type(steps) ~= 'table' then return end
    local rows, moves = {}, {}
    local function row(zone)
        if not rows[zone] and p.targets[zone] then rows[zone] = {unpack(p.targets[zone])} end
        return rows[zone] or {}
    end
    local function face(zone, ref) return p.view[zone][find(p.targets[zone],ref)] end
    local last
    for i,step in ipairs(steps) do
        if type(step) ~= 'table' then return end
        -- One command ends the action; the package reads the table again before it says more.
        if step.op ~= 'move' then last = step; break end
        local zone = step.zone
        if zone ~= 'hand' and zone ~= 'jokers' then return end
        local list = row(zone)
        local from, to = find(list,step.ref), find(list,step.anchor)
        if not from or not to or from == to or step.side ~= (to < from and 'before' or 'after') then return end
        table.insert(list,to,table.remove(list,from))
        moves[i] = {zone=zone,ref=step.ref,from=from,to=to}
    end

    if not last then
        local area, list = moves[1] and moves[1].zone, {}
        for i,m in ipairs(moves) do
            if m.zone ~= area then return end
            list[i] = {card=find(p.targets[area],m.ref),to=m.to}
        end
        return area and {action={kind='reorder',area=area,moves=list}}
    end
    local command = commands[last.op]
    if not command then return end
    local zone = command.zone
    local slot = zone and find(row(zone),last.ref)
    if zone and not slot then return end
    local cards
    if last.cards ~= nil then
        if type(last.cards) ~= 'table' then return end
        for i,ref in ipairs(last.cards) do
            cards = cards or {}
            cards[i] = find(row('hand'),ref)
            if not cards[i] then return end
        end
    end
    local kind = command.kind
    -- Guidance can lead a sale only through the shop.
    if kind and not moves[1] and (kind ~= 'sell' or p.view.state == 'SHOP') then
        local action = {kind=kind,cards=cards}
        if kind == 'select' or kind == 'skip' then action.blind = p.view.blind_on_deck
        elseif kind == 'use' then action.item = slot
        else action.slot = slot end
        if kind == 'buy' or kind == 'sell' then action.area = zone == 'consumables' and 'consumeables' or zone end
        return {action=action}
    end

    local text = say(last.op,zone and face(zone,last.ref),p.view)
    if not moves[1] then return {manual={label=text}} end
    -- One step to a row of the details page. Only cards that lie face down need to be told apart by their place.
    local lines = {}
    for i,m in ipairs(moves) do
        local card = face(m.zone,m.ref)
        local called = card.unknown and (m.zone == 'hand' and '背面手牌' or '背面小丑牌') or name(card)
        lines[i] = i..'. '..called..' 第 '..m.from..'→'..m.to..' 位'
    end
    if cards then table.sort(cards) end
    lines[#lines+1] = (#moves+1)..'. '..text..(cards and '：第 '..table.concat(cards,'、')..' 张' or '')
    return {manual={label='先移 '..#moves..' 张牌，再'..text,lines=lines}}
end

local function send(message, late)
    message.v, pending.due = service.protocol, {at=now()+WAIT,reason=late}
    service.send(page.encode(message))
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
    pending = nil
    local known = type(code) == 'string' and #code <= 24 and code:match('^[%w_-]+$')
    answer(p,{refused=known and reasons[code] or '推理包未能分析'..(known and '（'..code..'）' or '')})
end

-- The boundary of guidance: `view` is the settled page, `reply` takes what the package says about it.
function advice.request(view, reply)
    if run ~= G.GAME then
        run, game = G.GAME, ('%08x%08x'):format(dice:random(0,2^32-1),dice:random(0,2^32-1))
    end
    local targets = {}
    for _,zone in ipairs(zones) do
        targets[zone] = {}
        for i=1,#view[zone] do targets[zone][i] = zone..':'..i end
    end
    pages = pages+1
    pending = {view=view,reply=reply,targets=targets,game=game,n=pages,earlier=pending and (pending.earlier or pending.due)}
    send({op='page',game=game,n=pages,command=null,turned={},visible=view,counts=null},'推理包读取局面超时')
end

local function ask(p)
    asks = asks+1
    p.id, p.point = asks, tostring(p.n)
    send({op='ask',game=p.game,point=p.point,id=p.id,page=p.n,targets=p.targets,previous=null,ready=true,think=false},
        '推理包给出建议超时')
end

-- Anything not about the last page is late or meant for nobody, and changes nothing.
service.onMessage(function(m)
    local p, event = pending, m.event
    if not p then return end
    p.earlier = nil
    local here = m.game == p.game and m.n == p.n
    -- A page it could not even read is rejected without its address.
    if event == 'page-error' and here or event == 'reject' and not p.id and m.id == nil then return refuse(p,m.code) end
    if not p.id then
        if event == 'page' and here then ask(p) end
        return
    end
    if m.game ~= p.game or m.id ~= p.id or m.point ~= p.point then return end
    if event == 'error' or event == 'reject' then refuse(p,m.code)
    elseif event == 'immediate' and p.due then
        p.due = nil
        local result = translate(p,m.action)
        if result then answer(p,result) else refuse(p,'action') end
    elseif event == 'end' then
        if p.due then refuse(p,m.reason) else pending = nil end
    end
end)

service.onFault(function()
    pending = nil
    guidance.withdraw(advice.request)
end)

function advice.update()
    local due = pending and (pending.earlier or pending.due)
    if due and now() >= due.at then service.fault(due.reason) end
end

return advice
