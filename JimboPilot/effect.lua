-- A consumable's effect targets are separate from the card offering the
-- effect. Slots are relative to the observation, not the current fan.
local effect = {}

local function eligible(point,card,target)
    if card.config.center.key ~= 'c_aura' then return true end
    -- Aura requires a visibly editionless card. Don't probe a concealed face.
    return point.members[target] and not target.edition
end

function effect.limits(point,card)
    local spec, key = card.ability.consumeable, card.config.center.key
    if not spec or card.debuff then return end
    if not spec.max_highlighted and key ~= 'c_aura' then
        -- Native eligibility pools include face-down Jokers. A visible
        -- candidate proves availability without querying those pools.
        if key=='c_wheel_of_fortune' or key=='c_ectoplasm' or key=='c_hex' then
            for _,joker in ipairs(point.areas.jokers) do
                if point.members[joker] and not joker.edition then return 0,0 end
            end
            return
        end
        -- The Joker row's occupancy is public. Ankh also needs a free slot.
        if key=='c_ankh' then
            local count = #point.areas.jokers
            if count>0 and count<G.jokers.config.card_limit then return 0,0 end
            return
        end
        if card:can_use_consumeable(false,true) then return 0,0 end
        return
    end
    local hand = point.areas.hand
    if not hand then return end
    local count, forced = 0, 0
    for _,target in ipairs(hand) do
        local valid = eligible(point,card,target)
        if target.ability.forced_selection then
            if not valid then return end
            forced = forced+1
        end
        if valid then count = count+1 end
    end
    local min = math.max(forced,spec.min_highlighted or 1)
    local max = math.min(count,G.hand.config.highlighted_limit,key=='c_aura' and 1 or spec.mod_num or 0)
    if max >= min then return min,max end
end

function effect.describe(card,min,max)
    local spec, key = card.ability.consumeable, card.config.center.key
    local rule = {area=max>0 and 'hand' or 'none',min=min,max=max}
    if key=='c_aura' then rule.editionless=true end
    if key=='c_fool' then rule.creates=G.GAME.last_tarot_planet end
    if spec.remove_card then
        rule.remove = max>0 and 'selected' or 'random'
        if max==0 then rule.count=math.min(#G.hand.cards,key=='c_immolate' and card.ability.extra.destroy or 1) end
    elseif key=='c_hex' or key=='c_ankh' then rule.remove='otherJokers'
    elseif key=='c_wraith' then rule.resetMoney=true
    elseif key=='c_ouija' then rule.handLoss=1
    elseif key=='c_ectoplasm' then rule.handLoss=G.GAME.ecto_minus or 1
    elseif key=='c_death' then rule.copyRight=true end
    return rule
end

function effect.warning(rule,count)
    if rule.remove=='selected' then return '永久移除 '..count..' 张手牌' end
    if rule.remove=='random' then return '随机永久移除 '..rule.count..' 张手牌' end
    if rule.remove=='otherJokers' then return '永久移除其他非永恒小丑牌' end
    if rule.handLoss then return '手牌上限减少 '..rule.handLoss end
    if rule.resetMoney then return '余额归零' end
    if rule.copyRight then return '左牌变为右牌的复制' end
end

function effect.bind(point,card,rule,slots)
    if slots==nil and rule.max==0 then slots={} end
    if type(slots)~='table' or #slots<rule.min or #slots>rule.max then return end
    for i in pairs(slots) do
        if type(i)~='number' or i%1~=0 or i<1 or i>#slots then return end
    end
    local targets,wanted = {},{}
    for i=1,#slots do
        local slot = slots[i]
        local target = type(slot)=='number' and point.areas.hand[slot]
        if not target or wanted[target] or not eligible(point,card,target) then return end
        targets[i],wanted[target] = target,true
    end
    -- Which one lies on the right once the cards have been moved.
    local right
    if rule.copyRight then
        local row = point.moves and point.moves.rows.hand
        for _,target in ipairs(row and row.order or point.areas.hand) do if wanted[target] then right = target end end
    end
    if rule.max>0 then
        for _,target in ipairs(point.areas.hand) do
            if target.ability.forced_selection and not wanted[target] then return end
        end
    end
    return targets,wanted,right
end

function effect.selection(plan)
    plan.pick,plan.cancel,plan.selected,plan.extra = nil,nil,0,0
    if #plan.targets==0 then return true end
    for _,card in ipairs(G.hand.cards) do
        local mark
        if plan.wanted[card] then
            if card.highlighted then plan.selected,mark = plan.selected+1,'selected'
            else plan.pick,mark = plan.pick or card,'pick' end
        elseif card.highlighted then
            plan.extra,plan.cancel,mark = plan.extra+1,plan.cancel or card,'cancel'
        end
        plan.marks[card] = mark
    end
    if plan.pick or plan.cancel or #G.hand.highlighted~=plan.selected then return false end
    for i,card in ipairs(G.hand.highlighted) do
        if not plan.wanted[card] then return false end
        for j=1,i-1 do if G.hand.highlighted[j]==card then return false end end
    end
    return true
end

return effect
