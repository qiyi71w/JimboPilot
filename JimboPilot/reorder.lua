local cardView, revealed = ...
local reorder, executor = {}, {}
local labels = {hand='移动手牌',jokers='移动小丑牌'}

local function available(list)
    local area = list.area
    if #list < 2 or area.REMOVED or not area.states.visible then return false end
    for _,card in ipairs(list) do
        local s = card.states
        if card.REMOVED or card.area ~= area or not s.visible or not s.drag.can or s.drag.is
            or not s.collide.can or card.under_overlay or card.pinch.x or card.VT.w ~= card.T.w then return false end
    end
    return true
end

function reorder.capture(point)
    local movable
    for name in pairs(labels) do
        local list = point.areas[name]
        if list and available(list) then list.reorder, movable = true, true end
    end
    if not movable then return end
    local faces = {}
    for name,list in pairs(point.areas) do
        -- In the hand phase the existing hand verifier already covers every
        -- public face, the active blind and the selection constraints.
        if name~='hand' or not point.faces then
            local shop, held = name:sub(1,5)=='shop_', name=='jokers' or name=='consumeables'
            for _,card in ipairs(list) do faces[card]=cardView(card,shop,held) end
        end
    end
    point.orderFaces = faces
    if point.phase=='pack' then point.orderChoices=G.GAME.pack_choices end
    if point.phase=='shop' then point.orderCost=G.GAME.current_round.reroll_cost end
end

local function facts(point)
    if point.orderChoices and point.orderChoices~=G.GAME.pack_choices then return false end
    if point.orderCost and point.orderCost~=G.GAME.current_round.reroll_cost then return false end
    for card,face in pairs(point.orderFaces) do
        if card.REMOVED or face.cost and face.cost~=card.cost then return false end
        if not face.unknown then
            if face.sell and face.sell~=card.sell_cost or face.key~=card.config.center.key
                or face.debuff~=not not card.debuff or face.seal~=card.seal
                or face.edition~=(card.edition and card.edition.key) then return false end
            if face.key~='m_stone' and card.base and (face.rank~=card.base.value or face.suit~=card.base.suit) then return false end
        end
        if face.selected~=not not card.highlighted or G.CONTROLLER.dragging.target==card then point.started=true end
    end
    return true
end

function reorder.view(point,view,history)
    local movable
    for name in pairs(labels) do
        local list = point.areas[name]
        if list and list.reorder then
            view.areas[name].reorder, movable = true, true
        end
    end
    if movable then view.actions[#view.actions+1] = 'reorder' end
    if history.orders then
        view.orders = {}
        for i,entry in ipairs(history.orders) do
            view.orders[i] = {area=entry.area,round=entry.round,order={unpack(entry.order)}}
        end
    end
end

local function index(n,limit)
    return type(n)=='number' and n%1==0 and n>=1 and n<=limit
end

local function move(cards,from,to)
    table.insert(cards,to,table.remove(cards,from))
end

-- Resolve every source against the request, never against a later occupant.
-- Destinations are ranks after each successive insertion.
function reorder.bind(point,a,history)
    local name, moves = a.area, a.moves
    local list = labels[name] and point.areas[name]
    if not list or not list.reorder or type(moves)~='table' or #moves==0 or #moves>#list then return end
    for key in pairs(moves) do if not index(key,#moves) then return end end
    if not facts(point) or point.started then return end
    local steps, used, order = {}, {}, {unpack(list)}
    for i=1,#moves do
        local m = moves[i]
        if type(m)~='table' or not index(m.card,#list) or not index(m.to,#list) then return end
        local card = list[m.card]
        if used[card] then return end
        local from = 1
        while order[from]~=card do from=from+1 end
        if from==m.to then return end
        move(order,from,m.to)
        used[card], steps[i] = true, {card=card,to=m.to}
    end
    local slots = {}
    for i,card in ipairs(list) do slots[card]=i end
    local action = {kind='reorder',label=labels[name],name=name,list=list,slots=slots,steps=steps,
        index=1,executor=executor,history=history,round=point.round,areas=point.areas}
    point.reorder = action
    return action
end

-- Only the bound row may change order. Verify the full permutation, including
-- cards not named by the provider, even during a lock or a manual drag.
function reorder.current(point,area)
    local a = point.reorder
    if area.REMOVED or not facts(point) then return false end
    for i,card in ipairs(area.cards) do
        if not a.slots[card] or card.area~=area or card.REMOVED or point.members[card]~=revealed(card) then return false end
        if card.rank~=i and not G.CONTROLLER.dragging.target then return false end
        if a.list[i]~=card or G.CONTROLLER.dragging.target==card then point.started=true end
    end
    return true
end

-- A settled permutation records only relative positions, never native IDs or
-- concealed faces. A wobble mid-drag is not an accepted move.
local function record(a)
    local cards, previous = a.list.area.cards, a.previous or a.list
    for i,card in ipairs(cards) do
        if previous[i]~=card then
            local order = {}
            for j,c in ipairs(cards) do order[j]=a.slots[c] end
            local history = a.history
            history.orders = history.orders or {}
            history.orders[#history.orders+1] = {area=a.name,round=a.round,order=order}
            a.previous = {unpack(cards)}
            return
        end
    end
end

function reorder.refresh(a,ready)
    a.ready = false
    local cards = a.list.area.cards
    if not ready or not available(a.list) then return end
    for i,c in ipairs(cards) do if c.rank~=i then return end end
    record(a)
    local nextMove = a.steps[a.index]
    while nextMove and cards[nextMove.to]==nextMove.card do
        a.index = a.index+1
        nextMove = a.steps[a.index]
    end
    if not nextMove then return true end
    a.card,a.from,a.to = nextMove.card,nextMove.card.rank,nextMove.to
    -- The array and ranks change before the sprites slide into place. A
    -- destination marker on a card still crossing the row points the wrong way.
    for _,c in ipairs(cards) do if math.abs(c.VT.x-c.T.x)>.12 then return end end
    a.ready = true
end

function executor.begin(a)
    local selected = {}
    for _,area in pairs(a.areas) do
        for _,card in ipairs(area) do selected[card]=not not card.highlighted end
    end
    return {selected=selected,order={unpack(a.list.area.cards)}}
end

local function placed(order,area)
    if area.REMOVED or not area.cards or #area.cards~=#order then return false end
    for i,c in ipairs(order) do
        if c.REMOVED or c.area~=area or area.cards[i]~=c or c.rank~=i then return false end
    end
    return true
end

function executor.matches(state,a)
    for _,list in pairs(a.areas) do
        local count = 0
        for _,card in ipairs(list) do
            if state.selected[card]~=not not card.highlighted then return false end
            if card.highlighted then count=count+1 end
        end
        local highlighted = list.area.highlighted
        if #highlighted~=count then return false end
        for i,c in ipairs(highlighted) do
            if not state.selected[c] or c.area~=list.area then return false end
            for j=1,i-1 do if highlighted[j]==c then return false end end
        end
    end
    return placed(state.order,a.list.area)
end

function executor.send(state,a)
    local area = a.list.area
    move(state.order,a.from,a.to)
    move(area.cards,a.from,a.to)
    area:set_ranks()
    area:align_cards()
    local accepted = placed(state.order,area)
    if accepted then
        record(a)
        -- Consume this landing synchronously. A takeover may move this card
        -- again before the next update; never send it back to the old slot.
        if a.index<#a.steps then
            a.index, a.ready = a.index+1, false
            return
        end
    end
    -- A different order after native alignment is not grounds for a retry.
    return function()
        return accepted and G[a.name]==area and placed(state.order,area)
    end
end

return reorder
