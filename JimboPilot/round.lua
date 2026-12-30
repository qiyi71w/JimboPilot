local round = {}
local executor = {}

-- Defeat clears the active blind before the cash button appears. Keep the
-- public score requirement and paid blind bonus with the board that shows them.
local evaluation = setmetatable({},{__mode='k'})
local evaluate = G.FUNCS.evaluate_round
function G.FUNCS.evaluate_round(...)
    local g = G.GAME
    local won = g.chips >= g.blind.chips
    evaluation[G.round_eval] = {required=won and g.blind.chips or nil,reward=won and g.blind.dollars or 0}
    return evaluate(...)
end

local function clickable(node)
    return node.UIBox.states.collide.can and node.states.click.can and node.states.collide.can and not node.under_overlay
        and (not node.last_clicked or node.last_clicked + 0.1 < G.TIMERS.REAL)
end

-- The cash button is in a separate box attached to this specific evaluation.
local function cashButton(point)
    local board, found = G.round_eval, nil
    if not board or board.REMOVED or not board.states.visible then return '结算已失效' end
    for _,box in ipairs(G.I.UIBOX) do
        if not box.REMOVED and box.states.visible and box.config.major == board and box.UIRoot
            and not box.UIRoot.REMOVED and box.UIRoot.states.visible then
            for _,node in pairs(box.UIRoot.children) do
                if node.config.id == 'cash_out_button' and not node.REMOVED and node.states.visible then
                    if found then return '目标不唯一' end
                    if node.UIBox ~= box or node.config.button ~= 'cash_out' or not node.config.one_press or node.disable_button then
                        return '收款按钮已失效'
                    end
                    found = node
                end
            end
        end
    end
    if not found then return '收款按钮已失效' end
    if point.cash and (point.cash ~= found or point.box ~= found.UIBox or point.board ~= board) then
        return '目标已更换'
    end
    point.cash, point.box, point.board = found, found.UIBox, board
end

local function reward(name,blind)
    local disabled = G.GAME.modifiers.no_blind_reward
    return disabled and disabled[name] and 0 or blind.dollars
end

local function publicTag(tag)
    if tag then return tag.hide_ability and 'unknown' or tag.key end
end

local function orbital(tag)
    if publicTag(tag) == 'tag_orbital' then return tag.ability.orbital_hand end
end

function round.capture(point)
    if point.phase == 'cash' then
        point.payout = G.GAME.current_round.dollars
        point.score = G.GAME.chips
        local result = evaluation[G.round_eval]
        if result then point.required, point.reward = result.required, result.reward end
        local reason = cashButton(point)
        if reason then return reason end
        if not clickable(point.cash) then return '等待就绪' end
        return
    end
    if not clickable(point.select) or point.skip and not clickable(point.skip) then return '等待就绪' end
    local g, r = G.GAME, G.GAME.round_resets
    point.choices = {}
    point.blindAnte, point.scaling = r.blind_ante, g.starting_params.ante_scaling
    local amount = get_blind_amount(point.blindAnte)
    for name,state in pairs(r.blind_states) do
        if state ~= 'Hide' then
            local key = r.blind_choices[name]
            local blind = G.P_BLINDS[key]
            point.choices[name] = {key=key,state=state,rule=blind,mult=blind.mult,
                required=amount*blind.mult*point.scaling,reward=reward(name,blind)}
        end
    end
    point.tag = point.skip and point.skip.config.ref_table
    point.tagKey, point.orbital = publicTag(point.tag), orbital(point.tag)
    point.skips = g.skips or 0
end

function round.current(point)
    local c = G.CONTROLLER
    local down = c.is_cursor_down and c.cursor_down.target
    if down and down.config then down = down.config.button_UIE or down end
    point.pressed = down and (down == point.select or down == point.skip or down == point.cash)
    if point.pressed then point.started = true end
    local g, r = G.GAME, G.GAME.round_resets
    if point.cash then
        return point.payout == g.current_round.dollars and point.score == g.chips
    end
    if point.skips ~= (g.skips or 0) or point.blindAnte ~= r.blind_ante or point.scaling ~= g.starting_params.ante_scaling
        or point.tagKey ~= publicTag(point.tag) or point.orbital ~= orbital(point.tag) then return false end
    for name,choice in pairs(point.choices) do
        if choice.state ~= r.blind_states[name] or choice.key ~= r.blind_choices[name]
            or choice.rule ~= G.P_BLINDS[choice.key] or choice.mult ~= choice.rule.mult
            or choice.reward ~= reward(name,choice.rule) then return false end
    end
    return true
end

function round.validate(point)
    if point.cash then return cashButton(point) end
    if point.skip and point.skip.config.ref_table ~= point.tag then
        return '目标已更换'
    end
end

function round.owns(kind)
    return kind == 'select' or kind == 'skip' or kind == 'cash'
end

function round.bind(point,a)
    local label
    if point.cash then
        if a.kind ~= 'cash' or a.blind ~= nil and a.blind ~= point.blind then return end
        label = localize('b_cash_out')..' '..localize('$')..format_ui_value(point.payout)
    elseif a.blind == point.blind then
        if a.kind == 'select' then label = '选择'..point.name
        elseif a.kind == 'skip' and point.skip then
            local name = point.tag.hide_ability and '未知标签' or localize{type='name_text',key=point.tag.key,set='Tag'}
            label = '跳过'..point.name..'·'..name
        end
    end
    if label then return {kind=a.kind,label=label,executor=executor} end
end

function round.refresh(point,action,ready)
    local node = point[action.kind]
    action.ready = ready and not point.pressed and clickable(node)
    action.node = action.ready and node or nil
end

function executor.begin(action)
    return action.node
end

function executor.matches(node,action)
    return not action.ready or action.node == node
end

function executor.send(node,action)
    local game, resets = G.GAME, G.GAME.round_resets
    local blind, number = game.blind_on_deck, game.round
    if action.kind == 'cash' then
        local total = game.dollars + game.current_round.dollars
        node:click()
        return function()
            return G.STATE == G.STATES.SHOP and not G.round_eval and game.dollars == total
                and game.previous_round.dollars == total
        end
    end
    local target = node.config.ref_table
    if action.kind == 'skip' then
        local count = (game.skips or 0) + 1
        local nextBlind = blind == 'Small' and 'Big' or 'Boss'
        node:click()
        -- A tag may spend itself on the very next event. Observe the actual
        -- transfer synchronously, not just the later list of remaining tags.
        local added = game.tags[#game.tags] == target
        return function()
            return added and game.skips == count and game.blind_on_deck == nextBlind
                and resets.blind_states[blind] == 'Skipped' and resets.blind_states[nextBlind] == 'Select'
        end
    end
    node:click()
    return function()
        return game.round == number+1 and resets.blind == target and resets.blind_states[blind] == 'Current'
    end
end

return round
