local cardView, revealed = ...
local hand = {}
local executor = {}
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
    point.discardCost = G.GAME.modifiers.discard_cost
    point.score, point.required = G.GAME.chips, G.GAME.blind.chips
    local blind = G.GAME.blind
    point.rule, point.disabled = blind.config.blind.key, not not blind.disabled
    point.faces = {}
    for _,card in ipairs(point.areas.hand) do point.faces[card] = cardView(card) end
end

-- A permutation is still the same decision. Only the request's original
-- ordered list may resolve a slot; subsequent checks use the bound objects.
function hand.current(point, area)
    local play, discard = limits()
    if play ~= point.play or discard ~= point.discard then return false end
    if point.discardCost ~= G.GAME.modifiers.discard_cost then return false end
    if point.score ~= G.GAME.chips or point.required ~= G.GAME.blind.chips then return false end
    local blind = G.GAME.blind
    if point.rule ~= blind.config.blind.key or point.disabled ~= not not blind.disabled then return false end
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
    return {kind=kind,label=kinds[kind].label,targets=targets,wanted=wanted,marks={},executor=executor}
end

-- Search the current tree even through hidden parents. Visibility can return;
-- membership and a previously bound node's identity cannot be substituted.
local function locate(node, id, visible)
    if node.REMOVED then return end
    visible = visible and node.states.visible
    local found, shown
    if node.config.id == id then found, shown = node, visible end
    for _,child in pairs(node.children) do
        local match, showing = locate(child,id,visible)
        if match == false or (match and found) then return false end
        if match then found, shown = match, showing end
    end
    return found, shown
end

local function confirm(action, ready)
    local spec, box = kinds[action.kind], G.buttons
    if not box or box.REMOVED or not box.UIRoot then return '确认按钮已失效' end
    local node, visible = locate(box.UIRoot,spec.id,box.states.visible)
    if node == false then return '目标不唯一' end
    if not node or node.UIBox ~= box or (action.confirm and action.confirm ~= node)
        or node.config.func ~= 'can_'..action.kind
        or (node.config.button ~= nil and node.config.button ~= spec.button) then return '确认按钮已失效' end
    action.confirm = node
    -- The native can_* updater clears the callback while selection changes.
    if ready and visible and node.config.button and box.states.collide.can and node.states.click.can
        and node.states.collide.can and not node.disable_button and not node.under_overlay
        and (not node.last_clicked or node.last_clicked+0.1 < G.TIMERS.REAL) then
        action.node, action.ready = node, true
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
        -- Bind the real control while correcting, even when its callback
        -- is temporarily disabled. Only a complete selection can expose it.
        if action.confirm or ready then
            local reason = confirm(action,false)
            if reason then action.ready = false; return reason end
        end
        local states = nextCard.states
        action.ready = ready and states.visible and states.click.can and states.collide.can and G.hand:can_highlight(nextCard)
        return
    end
    action.ready = false
    if #G.hand.highlighted ~= selected or G.play.cards[1] then return end
    for _,card in ipairs(G.hand.highlighted) do if not action.wanted[card] then return end end
    return confirm(action,ready)
end

-- A manual plan follows permutations; a grant does not. Change the expected
-- selection by just the one click we issue, never by accepting a new snapshot.
function executor.begin()
    local state = {selected={}, order={}, inventory={}}
    for _,area in ipairs({G.jokers,G.consumeables}) do
        for _,card in ipairs(area.cards) do state.inventory[card] = not not card.highlighted end
    end
    for i,card in ipairs(G.hand.cards) do
        state.order[i], state.selected[card] = card, not not card.highlighted
    end
    return state
end

function executor.matches(state)
    for card,selected in pairs(state.inventory) do
        if selected ~= not not card.highlighted then return false end
    end
    local count = 0
    for i,card in ipairs(state.order) do
        if G.hand.cards[i] ~= card or state.selected[card] ~= not not card.highlighted then return false end
        if card.highlighted then count = count+1 end
    end
    if count ~= #G.hand.highlighted then return false end
    for i,card in ipairs(G.hand.highlighted) do
        if not state.selected[card] then return false end
        for j=1,i-1 do if G.hand.highlighted[j] == card then return false end end
    end
    return true
end

function executor.send(state, action)
    local card = action.cancel or action.pick
    if card then
        state.selected[card] = not state.selected[card]
        card:click()
        return
    end
    local play = action.kind == 'play'
    local score = G.GAME.round_scores[play and 'cards_played' or 'cards_discarded']
    local round = G.GAME.current_round
    local counter = play and 'hands_played' or 'discards_used'
    local count, used = score.amt+#action.targets, round[counter]+1
    G.FUNCS[kinds[action.kind].button](action.node)
    local accepted = score.amt == count
    -- The callback writes the card count synchronously, but a hand isn't
    -- counted as played until scoring. A callback return is not a receipt.
    return function()
        return accepted and round[counter] == used
    end
end
return hand
