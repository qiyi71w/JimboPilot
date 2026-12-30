local cardView, revealed = ...
local hand = {}
local kinds = {
    play={label='出牌',id='play_button',button='play_cards_from_highlighted'},
    discard={label='弃牌',id='discard_button',button='discard_cards_from_highlighted'}
}

local function limits()
    local g, max = G.GAME, G.hand.config.highlighted_limit
    local play = not g.blind.block_play and g.current_round.hands_left > 0
    local discard = g.current_round.discards_left > 0
    return play and math.min(max,math.max(1,g.starting_params.play_limit)) or 0,
        discard and math.min(max,math.max(0,g.starting_params.discard_limit)) or 0
end

function hand.capture(point)
    point.play, point.discard = limits()
    point.score, point.required = G.GAME.chips, G.GAME.blind.chips
    point.faces = {}
    for _,card in ipairs(point.areas.hand) do point.faces[card] = cardView(card) end
end

-- A permutation is still the same decision. Only the request's original
-- ordered list may resolve a slot; subsequent checks use the bound objects.
function hand.current(point, area)
    local play, discard = limits()
    if play ~= point.play or discard ~= point.discard then return false end
    if point.score ~= G.GAME.chips or point.required ~= G.GAME.blind.chips then return false end
    if point.faces[G.CONTROLLER.dragging.target] then point.started = true end
    point.visit = (point.visit or 0)+1
    for i,card in ipairs(area.cards) do
        local face = point.faces[card]
        if not face or face.visit == point.visit or card.area ~= area or card.REMOVED then return false end
        if point.members[card] ~= revealed(card) then return false end
        face.visit = point.visit
        if card ~= point.areas.hand[i] or face.selected ~= not not card.highlighted then point.started = true end
        if face.forced ~= (card.ability.forced_selection or nil) then return false end
        if not face.unknown then
            if face.key ~= card.config.center.key or face.seal ~= card.seal or face.debuff ~= not not card.debuff
                or face.edition ~= (card.edition and card.edition.key) then return false end
            if face.key ~= 'm_stone' and (face.rank ~= card.base.value or face.suit ~= card.base.suit) then return false end
        end
    end
    return true
end

function hand.bind(point, suggestion)
    local kind, slots = suggestion.kind, suggestion.cards
    if not kinds[kind] or type(slots) ~= 'table' then return end
    local n = #slots
    if n == 0 or n > point[kind] then return end
    for i in pairs(slots) do
        if type(i) ~= 'number' or i%1 ~= 0 or i<1 or i>n then return end
    end
    local targets, wanted = {}, {}
    for i=1,n do
        local slot = slots[i]
        local card = type(slot)=='number' and point.areas.hand[slot]
        if not card or wanted[card] then return end
        targets[i], wanted[card] = card, true
    end
    for card,face in pairs(point.faces) do if face.forced and not wanted[card] then return end end
    return {kind=kind,label=kinds[kind].label,targets=targets,wanted=wanted,marks={}}
end

local function locate(node, id, action)
    if node.REMOVED or not node.states.visible then return end
    if node.config.id == id then
        if action.node then return '目标不唯一' end
        action.node = node
    end
    for _,child in pairs(node.children) do
        local reason = locate(child,id,action)
        if reason then return reason end
    end
end

-- Refresh in place. A visible marker is not permission to dispatch. Only the
-- current correction step is usable, and only while ready is true.
function hand.refresh(action, ready)
    action.node, action.cancel, action.pick = nil, nil, nil
    local selected, extra = 0, 0
    for _,card in ipairs(G.hand.cards) do
        local mark
        if action.wanted[card] then
            if card.highlighted then selected, mark = selected+1, 'selected'
            else action.pick, mark = action.pick or card, 'pick' end
        elseif card.highlighted then
            extra, action.cancel, mark = extra+1, action.cancel or card, 'cancel'
        end
        action.marks[card] = mark
    end
    action.selected, action.extra = selected, extra
    local nextCard = action.cancel or action.pick
    if nextCard then
        local states = nextCard.states
        action.ready = ready and states.visible and states.click.can and states.collide.can and G.hand:can_highlight(nextCard)
        return
    end
    action.ready = false
    if not ready or G.buttons.REMOVED or #G.hand.highlighted ~= selected or G.play.cards[1] then return end
    for _,card in ipairs(G.hand.highlighted) do if not action.wanted[card] then return end end
    local spec = kinds[action.kind]
    local reason = locate(G.buttons.UIRoot,spec.id,action)
    if reason then return reason end
    local node = action.node
    if not node or node.UIBox ~= G.buttons or node.config.button ~= spec.button
        or not node.states.click.can or not node.states.collide.can or node.disable_button or node.under_overlay
        or (node.last_clicked and node.last_clicked+0.1 >= G.TIMERS.REAL) then action.node = nil; return end
    action.ready = true
end

return hand
