local cardView, revealed = ...
local effect = assert(SMODS.load_file('effect.lua'))()
local consume, executor = {}, {}

local function usage(key)
    local entry = G.GAME.consumeable_usage[key]
    return entry and entry.count or 0
end

-- Only previously observed inventory uses belong in this run's history.
local history
function consume.track(log) history=log end
local nativeUse = Card.use_consumeable
function Card:use_consumeable(area,copier)
    if not history or area~=G.consumeables or copier or not revealed(self) then
        return nativeUse(self,area,copier)
    end
    local key = self.config.center.key
    local entry = {kind='use',key=key,round=G.GAME.round,cards={}}
    if self.ability.consumeable.max_highlighted or key=='c_aura' then
        for i,target in ipairs(G.hand.highlighted) do entry.cards[i]=cardView(target) end
    end
    local before = usage(key)
    local result = nativeUse(self,area,copier)
    if usage(key)==before+1 then history[#history+1]=entry end
    return result
end

function consume.capture(point)
    local inventory = point.areas.consumeables
    if not inventory or #inventory==0 then return end
    point.uses = {}
    point.capacity,point.itemLimit = G.consumeables.config.card_limit,G.consumeables.config.highlighted_limit
    for _,item in ipairs(inventory) do
        if revealed(item) then
            local min,max = effect.limits(point,item)
            local key = item.config.center.key
            point.uses[item] = {key=key,selected=not not item.highlighted,used=usage(key),
                rule=min and effect.describe(item,min,max)}
        end
    end
end

-- Once bound, a manual plan follows the item, even among identical copies.
-- The grant separately requires its own exact order on every wake.
function consume.inventory(point,area,list)
    point.inventoryVisit = (point.inventoryVisit or 0)+1
    for i,item in ipairs(area.cards) do
        local info = point.uses[item]
        if item.area~=area or point.members[item]~=revealed(item) then return false end
        if not info then
            if item~=list[i] then return false end
        else
            if info.visit==point.inventoryVisit then return false end
            info.visit=point.inventoryVisit
            if item~=list[i] then point.started=true end
        end
    end
    return true
end

function consume.current(point)
    if not point.uses then return true end
    if point.capacity~=G.consumeables.config.card_limit or point.itemLimit~=G.consumeables.config.highlighted_limit then return false end
    for item,info in pairs(point.uses) do
        if item.REMOVED or item.config.center.key~=info.key or usage(info.key)~=info.used then return false end
        if info.selected~=not not item.highlighted or G.CONTROLLER.dragging.target==item then point.started=true end
        local min,max = effect.limits(point,item)
        local rule = info.rule
        if rule then
            if min~=rule.min or max~=rule.max then return false end
            if info.key=='c_ectoplasm' and rule.handLoss~=(G.GAME.ecto_minus or 1) then return false end
            if rule.creates and rule.creates~=G.GAME.last_tarot_planet then return false end
        elseif min then return false end
    end
    return true
end

function consume.view(point,view)
    if not point.uses then return end
    local available = false
    for i,item in ipairs(point.areas.consumeables) do
        local info = point.uses[item]
        if info and info.rule then
            local rule = {}
            for k,v in pairs(info.rule) do rule[k]=v end
            view.areas.consumeables.cards[i].use = rule
            available = true
        end
    end
    if available then view.actions[#view.actions+1]='use' end
end

function consume.bind(point,suggestion)
    local slot = suggestion.item
    local item = point.uses and type(slot)=='number' and point.areas.consumeables[slot]
    local info = item and point.uses[item]
    if not info or not info.rule or suggestion.area~=nil and suggestion.area~=info.rule.area then return end
    local targets,wanted = effect.bind(point,item,info.rule,suggestion.cards)
    if not targets then return end
    local right
    if info.rule.copyRight then
        right = targets[suggestion.cards[1]>suggestion.cards[2] and 1 or 2]
    end
    local name = localize{type='name_text',key=info.key,set=item.ability.set}
    return {kind='use',item=item,label='耗用'..name,targets=targets,wanted=wanted,marks={},
        warning=effect.warning(info.rule,#targets),right=right,executor=executor}
end

-- The inventory control exists only while the item is selected. Never look
-- in a shop UI or use a global button search; a sibling is the Sell button.
local function locate(node,visible)
    if node.REMOVED then return end
    visible = visible and node.states.visible
    local found,shown
    if node.config.func=='can_use_consumeable' or node.config.button=='use_card' then found,shown=node,visible end
    for _,child in pairs(node.children) do
        local match,showing = locate(child,visible)
        if match==false or (match and found) then return false end
        if match then found,shown=match,showing end
    end
    return found,shown
end

function consume.refresh(plan,ready)
    local item = plan.item
    plan.node,plan.ready = nil,false
    if plan.right then
        local other = plan.targets[1]==plan.right and plan.targets[2] or plan.targets[1]
        if plan.right.T.x<=other.T.x then return '复制方向已改变' end
    end
    local complete = effect.selection(plan)
    if not item.highlighted then
        plan.confirm,plan.box = nil,nil
        plan.pick = plan.pick or item
    else
        local box = item.children.use_button
        if box and box.UIRoot and not box.REMOVED then
            local node,visible = locate(box.UIRoot,box.states.visible)
            if node==false then return '目标不唯一' end
            if not node or box.parent~=item or node.UIBox~=box or node.config.ref_table~=item or node.config.func~='can_use_consumeable'
                or node.config.button and node.config.button~='use_card'
                or plan.confirm and (node~=plan.confirm or box~=plan.box) then return '使用按钮已失效' end
            plan.confirm,plan.box = node,box
            if complete and ready and visible and item.states.visible and node.config.button and not node.disable_button
                and node.VT.w>0 and node.VT.h>0
                and box.states.collide.can and node.states.click.can and node.states.collide.can and not node.under_overlay
                and (not node.last_clicked or node.last_clicked+0.1<G.TIMERS.REAL)
                and #G.consumeables.highlighted==1 and G.consumeables.highlighted[1]==item and item:can_use_consumeable() then
                plan.node,plan.ready = node,true
            end
        elseif plan.confirm or box and box.REMOVED then return '使用按钮已失效' end
    end
    local nextCard = plan.cancel or plan.pick
    if nextCard then
        local states = nextCard.states
        plan.ready = ready and states.visible and states.click.can and states.collide.can and nextCard.area:can_highlight(nextCard)
    end
end

function executor.begin(action)
    local state={areas={},selected={},confirm=action.confirm}
    for _,area in ipairs({G.hand,G.consumeables,G.jokers}) do
        local order = {}
        for i,card in ipairs(area.cards) do order[i],state.selected[card]=card,not not card.highlighted end
        state.areas[area]=order
    end
    return state
end

function executor.matches(state,plan)
    if state.confirm and state.confirm~=plan.confirm then return false end
    state.confirm = plan.confirm
    for area,order in pairs(state.areas) do
        local count = 0
        if #order~=#area.cards then return false end
        for i,card in ipairs(order) do
            if area.cards[i]~=card or state.selected[card]~=not not card.highlighted then return false end
            if card.highlighted then count=count+1 end
        end
        if count~=#area.highlighted then return false end
        for i,card in ipairs(area.highlighted) do
            if not state.selected[card] or card.area~=area then return false end
            for j=1,i-1 do if area.highlighted[j]==card then return false end end
        end
    end
    return true
end

function executor.send(state,plan)
    local card = plan.cancel or plan.pick
    if card then
        if card==plan.item and #G.consumeables.highlighted>=G.consumeables.config.highlighted_limit then
            state.selected[G.consumeables.highlighted[1]]=false
        end
        state.selected[card]=not state.selected[card]
        card:click()
        return
    end
    local item,inventory = plan.item,G.consumeables
    local key = item.config.center.key
    local before = usage(key)
    G.FUNCS.use_card(plan.node)
    -- Both side effects are synchronous in the supported build. A later
    -- manual use of a duplicate can never complete this particular receipt.
    local accepted = G.CONTROLLER.locks.use and item.area~=inventory and usage(key)==before+1
    return function() return accepted and item.area~=inventory end
end

return consume
