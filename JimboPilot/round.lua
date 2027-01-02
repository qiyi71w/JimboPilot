local shop, record = ...
local round = {}
local executor = {}

-- The Boss is drawn again from the prompt beside the board, whichever blind is next.
local REROLL = {gate='reroll_boss_button'}
local function rerollButton()
    local box = G.blind_prompt_box
    if box and not box.REMOVED and box.UIRoot then return shop.locate(box.UIRoot,REROLL,box.states.visible) end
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

-- Match the amount in the native tooltip, including the prospective skip.
local function tagDollars(row)
    if not row or row.REMOVED or not row.states.visible or not row.UIBox.states.visible then return end
    local tag, g = row.config.ref_table, G.GAME
    local key = publicTag(tag)
    if key == 'tag_handy' then return tag.config.dollars_per_hand*(g.hands_played or 0) end
    if key == 'tag_garbage' then return tag.config.dollars_per_discard*(g.unused_discards or 0) end
    if key == 'tag_skip' then return tag.config.skip_bonus*((g.skips or 0)+1) end
end

function round.capture(point)
    if point.phase == 'cash' then
        point.payout = G.GAME.current_round.dollars
        point.score = G.GAME.chips
        local reason = cashButton(point)
        if reason then return reason end
        if not clickable(point.cash) then return '等待就绪' end
        return
    end
    if not clickable(point.select) or point.skip and not clickable(point.skip) then return '等待就绪' end
    local g, r = G.GAME, G.GAME.round_resets
    point.choices = {}
    point.blindAnte, point.scaling = r.blind_ante, g.starting_params.ante_scaling
    for name,state in pairs(r.blind_states) do
        if state ~= 'Hide' then
            local key = r.blind_choices[name]
            local blind = G.P_BLINDS[key]
            local box = G.blind_select_opts[name:lower()]
            -- Passed rows slide off the board even though the container lives on.
            local row = (state == 'Select' or state == 'Upcoming') and box and not box.REMOVED
                and box:get_UIE_by_ID('tag_container')
            point.choices[name] = {key=key,state=state,rule=blind,mult=blind.mult,
                row=row,tagDollars=tagDollars(row),reward=reward(name,blind)}
        end
    end
    point.tag = point.skip and point.skip.config.ref_table
    point.tagKey, point.orbital = publicTag(point.tag), orbital(point.tag)
    point.skips = g.skips or 0
    point.reroll_boss, point.rerolled = rerollButton() or nil, r.boss_rerolled
end

function round.current(point)
    local g, r = G.GAME, G.GAME.round_resets
    if point.cash then
        -- A manual cash-out consumes the button and dismisses this board
        -- synchronously. Balance and shop arrive later, in separate events.
        if G.round_eval == point.board and point.cash.disable_button and not point.cash.config.button
            and point.board.alignment.offset.y == G.ROOM.T.y+15 then return false end
        return point.payout == g.current_round.dollars and point.score == g.chips
    end
    if point.skips ~= (g.skips or 0) or point.rerolled ~= r.boss_rerolled
        or point.blindAnte ~= r.blind_ante or point.scaling ~= g.starting_params.ante_scaling
        or point.tagKey ~= publicTag(point.tag) or point.orbital ~= orbital(point.tag) then return false end
    for name,choice in pairs(point.choices) do
        if choice.state ~= r.blind_states[name] or choice.key ~= r.blind_choices[name]
            or choice.rule ~= G.P_BLINDS[choice.key] or choice.mult ~= choice.rule.mult
            or choice.reward ~= reward(name,choice.rule) or choice.tagDollars ~= tagDollars(choice.row) then return false end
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
    return kind == 'select' or kind == 'skip' or kind == 'cash' or kind == 'reroll_boss'
end

local function reroll(point)
    local unlimited = G.GAME.used_vouchers.v_retcon
    local label = localize('b_reroll_boss')..' $10'
    local reason = not point.reroll_boss and '没有重掷资格' or point.rerolled and not unlimited and '本底注已重掷'
        or not shop.affordable(10) and '余额不足'
    if reason then return nil,label..' '..reason end
    return {kind='reroll_boss',label=label,terms=unlimited and '重掷次数不限' or '本底注仅可重掷 1 次',executor=executor}
end

function round.bind(point,a)
    local label
    if point.cash then
        if a.kind ~= 'cash' or a.blind ~= nil and a.blind ~= point.blind then return end
        label = localize('b_cash_out')..' '..localize('$')..format_ui_value(point.payout)
    elseif a.kind == 'reroll_boss' then return reroll(point)
    elseif a.blind == point.blind then
        if a.kind == 'select' then label = '选择'..point.name
        elseif a.kind == 'skip' and point.skip then
            local name = point.tag.hide_ability and '未知标签' or localize{type='name_text',key=point.tag.key,set='Tag'}
            label = '跳过'..point.name..'·'..name
            local dollars = point.choices[point.blind].tagDollars
            if dollars then label = label..' '..localize('$')..format_ui_value(dollars) end
        end
    end
    if label then return {kind=a.kind,label=label,executor=executor} end
end

function round.refresh(point,action,ready)
    local node = point[action.kind]
    if action.kind == 'reroll_boss' then
        if rerollButton() ~= node then return '重掷按钮已失效' end
        ready = ready and node.config.button
    end
    action.ready = ready and not point.pressed and clickable(node)
    action.node = action.ready and node or nil
end

function executor.begin(action)
    return action.node
end

function executor.matches(node,action)
    return not action.ready or action.node == node
end

function executor.send(node)
    return record.commit(node.click,node)
end

return round
