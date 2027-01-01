local cardView, revealed, record = ...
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

function reorder.facts(point)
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

local function index(n,limit)
    return type(n)=='number' and n%1==0 and n>=1 and n<=limit
end

local function move(cards,from,to)
    table.insert(cards,to,table.remove(cards,from))
end

-- Resolve every card against the request, never against a later occupant.
-- Destinations are ranks after each successive insertion. Every step keeps the
-- whole order that it leads to, and `rows` has what each row comes to in the end.
function reorder.bind(point,a)
    local moves = a.moves
    if type(moves)~='table' or #moves==0 or not point.orderFaces then return end
    for key in pairs(moves) do if not index(key,#moves) then return end end
    if not reorder.facts(point) or point.started then return end
    local steps, rows = {}, {}
    for i=1,#moves do
        local m = moves[i]
        local name = type(m)=='table' and (m.area or a.area)
        local list = labels[name] and point.areas[name]
        if not list or not list.reorder or not index(m.card,#list) or not index(m.to,#list) then return end
        local row = rows[name]
        if not row then
            row = {list=list,known={},order=list,steps={},behind=0}
            for _,card in ipairs(list) do row.known[card]=true end
            rows[name] = row
        end
        local card, from = list[m.card], 1
        while row.order[from]~=card do from=from+1 end
        if from==m.to then return end
        row.order = {unpack(row.order)}
        move(row.order,from,m.to)
        local step = {name=name,card=card,row=row,order=row.order,place=#row.steps+1}
        steps[i], row.steps[step.place] = step, step
    end
    local plan = {kind='reorder',label=labels[steps[1].name],steps=steps,rows=rows,index=1,executor=executor,areas=point.areas}
    plan.moves, point.moves = plan, plan
    return plan
end

-- Only the bound rows may change order. Verify the full permutation, including
-- cards not named by the provider, even during a lock or a manual drag.
function reorder.current(point,area,row)
    if area.REMOVED then return false end
    for i,card in ipairs(area.cards) do
        if not row.known[card] or card.area~=area or card.REMOVED or point.members[card]~=revealed(card) then return false end
        if card.rank~=i and not G.CONTROLLER.dragging.target then return false end
        if row.list[i]~=card or G.CONTROLLER.dragging.target==card then point.started=true end
    end
    return true
end

-- Before a suggestion arrives, changing a selection supersedes the request.
-- A bound suggestion instead follows its objects through manual interaction.
function reorder.selectionChanged(point)
    if not point.orderFaces then return false end
    for card,face in pairs(point.orderFaces) do
        if face.selected~=not not card.highlighted then return true end
    end
    return false
end

-- Whether two orders of the same cards agree, apart from the place of one.
local function agree(cards,order,loose)
    local j = 1
    for _,card in ipairs(cards) do
        if card~=loose then
            if order[j]==loose then j=j+1 end
            if order[j]~=card then return false end
            j = j+1
        end
    end
    return true
end

local function stands(row,i,loose)
    local step = row.steps[i]
    return agree(row.list.area.cards,step and step.order or row.list,loose and step.card)
end

-- How many of its steps a row has behind it. Only the order it is in tells,
-- as the player can take a move back. The card of the next step may lie
-- anywhere. Nil if the row is on no way to the advised order. Some advice comes
-- by the same order twice, so going on from the last look is tried first.
local function progress(row)
    local behind, last = row.behind, #row.steps
    if stands(row,behind) then return behind end
    if behind<last and stands(row,behind+1) then return behind+1 end
    for i=last,0,-1 do if stands(row,i) then return i end end
    if behind<last and stands(row,behind+1,true) then return behind end
    for i=last,1,-1 do if stands(row,i,true) then return i-1 end end
end

-- True as long as every row is in its advised order, until what follows the
-- moves is given to the game. `lost` says that there is no way there any more.
function reorder.refresh(a,ready)
    a.ready = false
    if not ready then return a.done end
    for _,row in pairs(a.rows) do
        if not available(row.list) then return a.done end
        for i,c in ipairs(row.list.area.cards) do if c.rank~=i then return a.done end end
    end
    for _,row in pairs(a.rows) do
        local behind = progress(row)
        if not behind then a.lost = true; return end
        row.behind = behind
    end
    local nextMove, left = nil, 0
    for i,step in ipairs(a.steps) do
        if step.place>step.row.behind then
            left = left+1
            if not nextMove then nextMove, a.index = step, i end
        end
    end
    a.done, a.last = not nextMove, left==1
    if a.done then return true end
    local cards, to = nextMove.row.list.area.cards, 1
    while nextMove.order[to]~=nextMove.card do to=to+1 end
    a.label,a.cards = labels[nextMove.name],cards
    a.card,a.from,a.to = nextMove.card,nextMove.card.rank,to
    -- The array and ranks change before the sprites slide into place. A
    -- destination marker on a card still crossing the row points the wrong way.
    for _,c in ipairs(cards) do if math.abs(c.VT.x-c.T.x)>.12 then return end end
    a.ready = true
end

-- One grant covers the moves and the action they are for. To the very end, the
-- moved rows have to stand just as the grant itself left them.
function executor.begin(action)
    local selected, orders = {}, {}
    for _,list in pairs(action.moves.areas) do
        orders[list.area] = {unpack(list.area.cards)}
        for _,card in ipairs(list) do selected[card]=not not card.highlighted end
    end
    return {selected=selected,orders=orders}
end

function executor.matches(state,action)
    local a = action.moves
    for _,row in pairs(a.rows) do
        if not record.placed(state.orders[row.list.area],row.list.area) then return false end
    end
    if state.final then return action.final.matches(state.final,action) end
    for _,list in pairs(a.areas) do
        local count = 0
        local order, cards = state.orders[list.area], list.area.cards
        if #order~=#cards then return false end
        for i,card in ipairs(order) do
            if cards[i]~=card or state.selected[card]~=not not card.highlighted then return false end
            if card.highlighted then count=count+1 end
        end
        local highlighted = list.area.highlighted
        if #highlighted~=count then return false end
        for i,c in ipairs(highlighted) do
            if not state.selected[c] or c.area~=list.area then return false end
            for j=1,i-1 do if highlighted[j]==c then return false end end
        end
    end
    -- Hand over in the same look at the table, so that no change slips in between.
    if a.done and action.final and action.ready then state.final = action.final.begin(action) end
    return true
end

function executor.send(state,action)
    if state.final then return action.final.send(state.final,action) end
    local a = action.moves
    local area = a.card.area
    local before = state.orders[area]
    local order = {unpack(before)}
    state.orders[area] = order
    -- From here on the advice stands or falls with this grant.
    action.moved = action.final ~= nil
    move(order,a.from,a.to)
    move(area.cards,a.from,a.to)
    area:set_ranks()
    area:align_cards()
    local confirm = record.moved(area,before,a.card)
    if confirm() and (action.final or not a.last) then
        a.ready, action.ready = false, false
        return
    end
    -- Returning a receipt also ends a multi-step grant when evidence is
    -- incomplete. Rechecking it can never resume or repeat the movement.
    return confirm
end

reorder.executor = executor
return reorder
