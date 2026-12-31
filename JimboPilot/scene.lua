local speed = ...
local scene = {page=assert(SMODS.load_file('page.lua'))()}
local areas = {'jokers','consumeables','hand','shop_jokers','shop_vouchers','shop_booster','pack_cards'}

function scene.phase()
    local t, s = G.STATE, G.STATES
    if t == s.BLIND_SELECT and not G.GAME.facing_blind then return 'blind' end
    if t == s.SELECTING_HAND then return 'hand' end
    if t == s.ROUND_EVAL then return 'cash' end
    if t == s.SHOP then return 'shop' end
    if G.booster_pack and G.pack_cards and G.GAME.pack_choices > 0 then return 'pack' end
end

local function revealed(card)
    return card.facing == 'front' and card.sprite_facing == 'front'
end

-- The visible facts a suggestion depends on. They stay here, beside the
-- cards themselves, and only decide whether the suggestion still applies.
local function cardView(card, shop, held)
    local result = {selected=not not card.highlighted}
    if card.area == G.hand then result.forced = card.ability.forced_selection or nil end
    if shop then result.cost = card.cost end
    if not revealed(card) then
        result.unknown = true
        return result
    end
    result.key = card.config.center.key
    if held then
        result.sell = card.sell_cost
        scene.shop.stickers(result,card)
    end
    if result.key ~= 'm_stone' and card.base then
        result.rank, result.suit = card.base.value, card.base.suit
    end
    result.seal = card.seal
    result.edition = card.edition and card.edition.key
    result.debuff = not not card.debuff
    return result
end

scene.hand = assert(SMODS.load_file('hand.lua'))(cardView,revealed)
scene.round = assert(SMODS.load_file('round.lua'))()
scene.consume = assert(SMODS.load_file('consume.lua'))(revealed)
local observed
local function observation() return observed end
scene.shop = assert(SMODS.load_file('shop.lua'))(cardView,revealed,observation)
scene.pack = assert(SMODS.load_file('pack.lua'))(cardView,revealed,scene.shop,observation)

-- The game counts the cards as soon as it accepts them. That ends the
-- decision, before any of them leaves the hand.
local function observeSubmission(kind, counter)
    local key = kind..'_cards_from_highlighted'
    local submit = G.FUNCS[key]
    G.FUNCS[key] = function(e, hook)
        local point = observed
        if not point or hook or G.STATE ~= G.STATES.SELECTING_HAND then return submit(e,hook) end
        local score = G.GAME.round_scores[counter]
        local before = score.amt
        local result = submit(e,hook)
        if score.amt > before then point.submitted = true end
        return result
    end
end
observeSubmission('play','cards_played')
observeSubmission('discard','cards_discarded')

local function displayed(name, phase)
    if name == 'hand' then return phase == 'hand' or phase == 'pack' end
    if name == 'pack_cards' then return phase == 'pack' end
    if name:sub(1,5) == 'shop_' then return phase == 'shop' end
    return true
end

-- Retire an observation even if the very same card is put back between frames.
local remove = Card.remove_from_area
function Card:remove_from_area(...)
    scene.reorder.leave(self)
    if observed and observed.members[self] ~= nil then observed.expired = true end
    return remove(self,...)
end

local highlight = Card.highlight
function Card:highlight(value)
    if observed and (observed.faces and observed.faces[self] or observed.uses and observed.uses[self]
        or observed.useItem and self.area==G.hand or (observed.shop or observed.pack) and observed.members[self] ~= nil)
        and (not not self.highlighted) ~= (not not value) then
        observed.started = true
    end
    return highlight(self,value)
end

function scene.release()
    observed = nil
end

local function scan(node, found)
    if node.REMOVED or not node.states.visible then return end
    local key = node.config.button
    if node.config.id == 'tag_container' then found.container = node end
    if key == 'select_blind' or key == 'skip_blind' then
        if found[key] then found.duplicate = true end
        found[key] = node
    end
    for _, child in pairs(node.children) do scan(child, found) end
end

local function bound(node,box)
    return node and node.UIBox == box and node.config.one_press and not node.disable_button
end

-- Look inside the *current* blind only. Other columns carry the same IDs.
local function buttons(point)
    local name = point.blind
    local box = G.blind_select_opts and G.blind_select_opts[name:lower()]
    if not box or box.REMOVED or not box.UIRoot or not box.states.visible or not box.parent
        or box.parent.REMOVED or not box.parent.states.visible or box.parent.config.object ~= box
        or box.parent.UIBox ~= G.blind_select
        or not G.blind_select or G.blind_select.REMOVED or not G.blind_select.states.visible
        or G.GAME.round_resets.blind_states[name] ~= 'Select' then return '盲注已失效' end
    local found = point.buttons
    found.select_blind, found.skip_blind, found.duplicate, found.container = nil, nil, nil, nil
    scan(box.UIRoot, found)
    if found.duplicate then return '目标不唯一' end
    local select, skip = found.select_blind, found.skip_blind
    local r = G.GAME.round_resets
    if not bound(select,box) or select.config.id ~= 'select_blind_button'
        or select.config.ref_table ~= G.P_BLINDS[r.blind_choices[name]] then
        return '选择按钮已失效'
    end
    -- The first shop unlocks the tag row before the tutorial ends.
    if name ~= 'Boss' and (found.container or skip) then
        local tag = found.container and found.container.config.ref_table
        if not bound(skip,box) or not tag or tag ~= skip.config.ref_table
            or not tag.hide_ability and tag.key ~= r.blind_tags[name] then return '跳过按钮已失效' end
    else skip = nil end
    if point.select and (point.select ~= select or point.skip ~= skip or point.box ~= box
        or point.board ~= G.blind_select) then return '目标已更换' end
    point.select, point.skip, point.box, point.board = select, skip, box, G.blind_select
end

-- A native action starts on press, even before release changes the board.
-- Match the active control or its owner, never just the mouse button.
local function pressed(point)
    local c = G.CONTROLLER
    local down = c.is_cursor_down and c.cursor_down.target
    if not down or not down.config then return false end
    local node = down.config.button_UIE or down
    if node==point.select or node==point.skip or node==point.cash then return true end
    local button = node.config.button
    if point.shop and node.UIBox==point.shop then
        return button==scene.shop.kinds.reroll.button or button==scene.shop.kinds.leave.button
    end
    if point.faces and G.buttons and node.UIBox==G.buttons then
        return button=='play_cards_from_highlighted' or button=='discard_cards_from_highlighted'
    end
    local card = node.config.ref_table
    return point.members[card]~=nil and node.UIBox and node.UIBox.parent==card
        and (button=='use_card' or button==scene.shop.kinds.buy.button or button==scene.shop.kinds.sell.button)
end

function scene.capture(phase)
    local game, r, round = G.GAME, G.GAME.round_resets, G.GAME.current_round
    local point = {phase=phase,blind=game.blind_on_deck,ante=r.ante,round=game.round,
        dollars=game.dollars,hands=round.hands_left,discards=round.discards_left,areas={},members={}}
    if phase == 'blind' then
        point.buttons = {}
        local reason = buttons(point)
        if reason then return nil,reason end
        point.name = localize{type='name_text',key=r.blind_choices[point.blind],set='Blind'}
    end
    if phase == 'blind' or phase == 'cash' then
        local reason = scene.round.capture(point)
        if reason then return nil,reason end
    end
    for _, name in ipairs(areas) do
        local area = G[name]
        if displayed(name,phase) and area and area.cards then
            local list = {area=area}
            -- Shop and pack already retain these facts in their offer snapshots.
            local inventory = name=='jokers' or name=='consumeables'
            if inventory and phase~='shop' and phase~='pack' then list.terms={} end
            for i, card in ipairs(area.cards) do
                list[i] = card
                point.members[card] = revealed(card)
                if list.terms and point.members[card] then
                    local terms={}
                    scene.shop.stickers(terms,card)
                    list.terms[card]=terms
                end
            end
            point.areas[name] = list
        end
    end
    if phase == 'hand' then scene.hand.capture(point) end
    scene.consume.capture(point)
    if phase == 'shop' then scene.shop.capture(point) end
    if phase == 'shop' or phase == 'pack' then scene.pack.capture(point) end
    if pressed(point) then return nil,'等待就绪' end
    scene.reorder.capture(point)
    observed = point
    return point
end

function scene.current(point,action)
    local game, round = G.GAME, G.GAME.current_round
    if scene.phase() ~= point.phase or game.blind_on_deck ~= point.blind or point.ante ~= game.round_resets.ante
        or game.round ~= point.round or game.dollars ~= point.dollars or point.hands ~= round.hands_left
        or point.discards ~= round.discards_left or point.expired or point.submitted then return false end
    point.pressed = pressed(point)
    if point.pressed then point.started = true end
    if (point.select or point.cash) and not scene.round.current(point) then return false end
    if point.shop and not scene.shop.current(point) then return false end
    if (point.shop or point.pack) and not scene.pack.current(point) then return false end
    for name,list in pairs(point.areas) do
        local area = G[name]
        if area ~= list.area or not area.cards or #area.cards ~= #list then return false end
        if list.terms then
            for card,terms in pairs(list.terms) do
                if not revealed(card) or not scene.shop.sameStickers(terms,card) then return false end
            end
        end
        if name == 'hand' and point.faces then
            if not scene.hand.current(point,area) then return false end
        end
        if point.reorder and point.reorder.name == name then
            if not scene.reorder.current(point,area) then return false end
        elseif name == 'consumeables' and point.useItem then
            if not scene.consume.inventory(point,area,list) then return false end
        elseif action and (action.shop and action.kind=='sell' and action.inventory==area
            or point.pack and name=='hand' and (action.pack or action.kind=='use')) then
            for i,card in ipairs(list) do
                if card.area~=area or point.members[card]~=revealed(card) then return false end
                if area.cards[i]~=card then
                    if not scene.shop.contains(area,card) then return false end
                    point.started=true
                end
            end
        elseif name ~= 'hand' or not point.faces or point.reorder then
            for i,card in ipairs(list) do
                if area.cards[i] ~= card or card.area ~= area or point.members[card] ~= revealed(card) then return false end
            end
        end
    end
    return scene.consume.current(point)
end

-- While cards are played from the hand, scene.current follows them to any
-- place. An answer in words names places, so it ends with the order it names.
function scene.moved(point)
    for i,card in ipairs(point.areas.hand or {}) do if G.hand.cards[i] ~= card then return true end end
end

-- A flip changes the face at once and the picture halfway through.
local function turning()
    for _,name in ipairs(areas) do
        local area = G[name]
        for _,card in ipairs(area and area.cards or {}) do
            if card.facing ~= card.sprite_facing then return true end
        end
    end
end

function scene.ready(phase)
    if turning() then return false end
    if phase == 'blind' then return speed.idle() and G.GAME.blind_on_deck and not G.CONTROLLER.locks.skip_blind end
    if not speed.ready() then return false end
    if phase == 'pack' then return scene.pack.ready() end
    if phase == 'hand' then
        -- During a flip the sprite changes face at zero width, before a
        -- player can actually hit the card at its displayed position.
        for _,card in ipairs(G.hand.cards) do
            if not card.states.visible or card.pinch.x or card.VT.w ~= card.T.w then return false end
        end
    end
    return true
end

scene.reorder = assert(SMODS.load_file('reorder.lua'))(cardView,revealed)

function scene.validate(point)
    if point.select then return buttons(point) or scene.round.validate(point) end
    if point.cash then return scene.round.validate(point) end
end

return scene
