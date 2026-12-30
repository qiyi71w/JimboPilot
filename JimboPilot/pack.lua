local cardView,revealed,shop,submitted = ...
local effect = assert(SMODS.load_file('effect.lua'))()
local pack,executor = {},{}
local open,selectCard,use,pass = {gate='can_open'},{gate='can_select_card'},{gate='can_use_consumeable'},{gate='can_skip_booster'}

local function visible(area)
    if not area or area.REMOVED or not area.states.visible then return false end
    for _,card in ipairs(area.cards) do
        if card.REMOVED or not card.states.visible or card.pinch.x or card.VT.w<=0 then return false end
    end
    return true
end

function pack.ready()
    return not G.booster_pack.REMOVED and not G.booster_pack.alignment.offset.py
        and visible(G.pack_cards) and visible(G.hand)
end

local function restriction(point,card)
    local a = card.ability
    if a.consumeable then
        local min,max = effect.limits(point,card)
        if not min then return '不能使用' end
        return nil,min,max
    end
    if a.set=='Joker' then
        if #G.jokers.cards>=G.jokers.config.card_limit+a.card_limit-a.extra_slots_used then return '小丑牌已满' end
    elseif a.set~='Enhanced' and a.set~='Default' then return '不能选取' end
end

-- Match the public booster tooltip without creating or inspecting its contents.
local function quote(card)
    local a,mods=card.ability,G.GAME.modifiers
    local size=math.max(1,a.extra+(mods.booster_size_mod or 0))
    return size,math.min(size,a.choose+(mods.booster_choice_mod or 0))
end

local function hasStickers(name)
    return name=='pack_cards' or name=='jokers' or name=='consumeables'
end

function pack.capture(point)
    if point.shop then
        for _,card in ipairs(point.areas.shop_booster) do
            local face=point.offers[card]
            if not face.unknown then
                face.control=card.children.buy_button
                face.size,face.choices=quote(card)
                face.canOpen=card.ability.set=='Booster' and shop.affordable(face.cost)
                if not face.canOpen then face.reason='余额不足' end
            end
        end
        return
    end
    point.pack,point.choices,point.offers = G.booster_pack,G.GAME.pack_choices,{}
    point.skip,point.skipShown=shop.locate(point.pack.UIRoot,pass,point.pack.states.visible)
    for name,list in pairs(point.areas) do
        list.limit,list.highlightLimit=list.area.config.card_limit,list.area.config.highlighted_limit
        for _,card in ipairs(list) do
            local face=cardView(card)
            if hasStickers(name) and not face.unknown then shop.stickers(face,card) end
            if name=='pack_cards' and not face.unknown then
                local reason,min,max=restriction(point,card)
                face.reason,face.rule=reason,min and effect.describe(card,min,max)
                face.slots,face.extra=card.ability.card_limit,card.ability.extra_slots_used
                face.control=card.children.use_button
            end
            point.offers[card]=face
        end
    end
end

function pack.current(point)
    if point.shop then
        for _,card in ipairs(point.areas.shop_booster) do
            local face=point.offers[card]
            if not face.unknown then
                if not revealed(card) then return false end
                local size,choices=quote(card)
                if face.size~=size or face.choices~=choices then return false end
            end
        end
        return true
    end
    if point.pack~=G.booster_pack or point.pack.REMOVED or point.choices~=G.GAME.pack_choices
        or point.skip~=shop.locate(point.pack.UIRoot,pass,true) then return false end
    for name,list in pairs(point.areas) do
        if list.area~=G[name] or list.area.REMOVED or list.limit~=list.area.config.card_limit
            or list.highlightLimit~=list.area.config.highlighted_limit then return false end
        for _,card in ipairs(list) do
            local face=point.offers[card]
            if card.REMOVED or point.members[card]~=revealed(card) or face.forced~=(name=='hand' and card.ability.forced_selection or nil) then return false end
            if face.selected~=not not card.highlighted or card==G.CONTROLLER.dragging.target then point.started=true end
            if not face.unknown then
                if face.key~=card.config.center.key or face.seal~=card.seal or face.debuff~=not not card.debuff
                    or face.edition~=(card.edition and card.edition.key) then return false end
                if face.key~='m_stone' and card.base and (face.rank~=card.base.value or face.suit~=card.base.suit) then return false end
                if hasStickers(name) and not shop.sameStickers(face,card) then return false end
                if name=='pack_cards' then
                    local reason,min,max=restriction(point,card)
                    local rule,a=face.rule,card.ability
                    if reason~=face.reason or min~=(rule and rule.min) or max~=(rule and rule.max)
                        or face.slots~=a.card_limit or face.extra~=a.extra_slots_used then return false end
                    if rule and (face.key=='c_fool' and rule.creates~=G.GAME.last_tarot_planet
                        or face.key=='c_ectoplasm' and rule.handLoss~=(G.GAME.ecto_minus or 1)) then return false end
                end
            end
        end
    end
    return true
end

local function copy(t)
    local result={}
    for k,v in pairs(t) do result[k]=type(v)=='table' and copy(v) or v end
    return result
end

function pack.view(point,view)
    local name=point.shop and 'shop_booster' or 'pack_cards'
    local any=false
    for i,card in ipairs(point.areas[name]) do
        local face,item=point.offers[card],view.areas[name].cards[i]
        if not face.unknown then
            if point.shop then
                item.size,item.choices=face.size,face.choices
                item.canOpen=face.canOpen and not not face.control
                any=any or item.canOpen
            else
                shop.stickers(item,card)
                item.blocked,item.canPick=face.reason,not face.reason
                if face.rule then item.use=copy(face.rule) end
                any=any or item.canPick
            end
        end
    end
    if any then view.actions[#view.actions+1]=point.shop and 'open' or 'pick' end
    if point.pack then
        for area,list in pairs(point.areas) do
            if area=='jokers' or area=='consumeables' then
                for i,card in ipairs(list) do
                    if point.members[card] then shop.stickers(view.areas[area].cards[i],card) end
                end
            end
        end
        view.choices=point.choices
        if point.skipShown and point.skip.config.button=='skip_booster' then view.actions[#view.actions+1]='pass' end
    end
end

function pack.bind(point,a)
    local plan={kind=a.kind,pack=point,executor=executor}
    if a.kind=='pass' then
        if a.slot or a.cards or a.area or not point.skipShown or point.skip.config.button~='skip_booster' then return end
        plan.label,plan.gate,plan.confirm='跳过卡包',pass,point.skip
        plan.warning='放弃剩余 '..point.choices..' 次选择'
        return plan
    end
    local buying=a.kind=='open'
    local area=buying and 'shop_booster' or 'pack_cards'
    local card=type(a.slot)=='number' and point.areas[area][a.slot]
    if not card or not point.members[card] or a.area and a.area~=area then return end
    local face=point.offers[card]
    if buying and not face.control then return nil,'卡包按钮已失效' end
    plan.item,plan.box=card,face.control
    if buying then
        -- Pack art variants share one localized name in the Other collection.
        local name=localize{type='name_text',set='Other',key=face.key:sub(1,-3)}
        plan.label='打开'..name..' $'..face.cost
    else plan.label=(face.rule and '使用' or '选取')..shop.nameOf(card) end
    if face.reason then return nil,plan.label..' '..face.reason end
    if face.rule then
        local targets,wanted=effect.bind(point,card,face.rule,a.cards)
        if not targets then return end
        plan.targets,plan.wanted,plan.marks=targets,wanted,{}
        if face.rule.copyRight then plan.right=targets[a.cards[1]>a.cards[2] and 1 or 2] end
        plan.warning=effect.warning(face.rule,#targets)
    elseif a.cards~=nil then return
    elseif not buying then plan.warning=shop.terms(face) end
    plan.gate=buying and open or face.rule and use or selectCard
    return plan
end

local function control(plan,box,ready)
    if not box or box.REMOVED or not box.UIRoot or plan.box and box~=plan.box then return '卡包按钮已失效' end
    local node,shown=shop.locate(box.UIRoot,plan.gate,box.states.visible)
    local button=plan.kind=='pass' and 'skip_booster' or 'use_card'
    if node==false then return '目标不唯一' end
    if not node or node.UIBox~=box or plan.confirm and plan.confirm~=node
        or plan.item and (box.parent~=plan.item or node.config.ref_table~=plan.item)
        or node.config.button and node.config.button~=button then return '卡包按钮已失效' end
    plan.box,plan.confirm=box,node
    if ready and shown and node.config.button and node.VT.w>0 and node.VT.h>0 and not node.disable_button
        and box.states.collide.can and node.states.click.can and node.states.collide.can and not node.under_overlay
        and (not node.last_clicked or node.last_clicked+0.1<G.TIMERS.REAL)
        and (plan.gate~=use or plan.item:can_use_consumeable()) then plan.node,plan.ready=node,true end
end

function pack.refresh(plan,ready)
    plan.ready,plan.node,plan.cancel,plan.pick=false,nil,nil,nil
    ready=ready and not G.CONTROLLER.locks.use
    local item=plan.item
    if not item then return control(plan,G.booster_pack,ready) end
    local area=item.area
    ready=ready and area.states.visible and item.states.visible and item.VT.w>0
    if plan.right then
        local other=plan.targets[1]==plan.right and plan.targets[2] or plan.targets[1]
        if plan.right.T.x<=other.T.x then return '复制方向已改变' end
    end
    local complete=not plan.targets or effect.selection(plan)
    local other=area.highlighted[1]
    plan.wrong=other~=item and other or nil
    if plan.wrong then plan.cancel=plan.wrong end
    if not item.highlighted then plan.pick=plan.pick or item end
    local nextCard=plan.cancel or plan.pick
    local buying=plan.kind=='open'
    if buying or item.highlighted then
        local reason=control(plan,item.children[buying and 'buy_button' or 'use_button'],
            ready and complete and not nextCard and #area.highlighted==1 and other==item)
        if reason then return reason end
    else plan.box,plan.confirm=nil,nil end
    if nextCard then
        if plan.pack.members[nextCard]==nil or nextCard==plan.wrong and nextCard.area~=area then return '选择已失效' end
        local states=nextCard.states
        plan.ready=ready and states.visible and states.click.can and states.collide.can and nextCard.area:can_highlight(nextCard)
    end
end

function executor.begin(plan)
    local state={confirm=plan.confirm,selected={}}
    for card in pairs(plan.pack.members) do state.selected[card]=not not card.highlighted end
    if plan.pack.pack then
        state.hand={}
        for i,card in ipairs(G.hand.cards) do state.hand[i]=card end
    end
    return state
end

function executor.matches(state,plan)
    if state.confirm and state.confirm~=plan.confirm then return false end
    state.confirm=plan.confirm
    if state.hand then
        for i,card in ipairs(state.hand) do if G.hand.cards[i]~=card then return false end end
    end
    for _,list in pairs(plan.pack.areas) do
        local count=0
        for _,card in ipairs(list) do
            if state.selected[card]~=not not card.highlighted then return false end
            if card.highlighted then count=count+1 end
        end
        if #list.area.highlighted~=count then return false end
        for i,card in ipairs(list.area.highlighted) do
            if not state.selected[card] or card.area~=list.area then return false end
            for j=1,i-1 do if list.area.highlighted[j]==card then return false end end
        end
    end
    return true
end

-- Observe the same accepted actions for window clicks and grants. Only
-- detached public values survive settlement, never native IDs or controls.
local log,pending
function pack.track(entries)
    if log~=entries then log,pending=entries,nil end
    if pending and pending.confirm() then log[#log+1]=pending.entry; pending=nil end
end
pack.history=copy

local function usage(key)
    local record=G.GAME.consumeable_usage[key]
    return record and record.count or 0
end

local function observe(button)
    local native=G.FUNCS[button]
    G.FUNCS[button]=function(node,...)
        local card=node.config.ref_table
        local kind=button=='skip_booster' and 'pass' or card.area==G.shop_booster and G.shop_booster and 'open'
            or card.area==G.pack_cards and G.pack_cards and 'pick'
        if not log or not kind or kind~='pass' and not revealed(card) then return native(node,...) end
        local game,box,area=G.GAME,G.booster_pack,G.pack_cards
        local entry={kind=kind,round=game.round,ante=game.round_resets.ante}
        local buying=kind=='open'
        local choices=game.pack_choices
        if not buying then entry.choices=choices end
        local count,balance=game.round_scores.cards_purchased.amt,game.dollars
        local dest,used
        if kind~='pass' then
            entry.card=cardView(card,buying)
            if buying then entry.price=card.cost
            elseif card.ability.consumeable then
                used=usage(entry.card.key)
                if card.ability.consumeable.max_highlighted or entry.card.key=='c_aura' then
                    entry.targets={}
                    for i,target in ipairs(G.hand.highlighted) do entry.targets[i]=cardView(target) end
                end
            else
                dest=card.ability.set=='Joker' and G.jokers or G.deck
                shop.stickers(entry.card,card)
            end
        end
        local result=native(node,...)
        local confirm
        if buying then
            if not card.opening or card.area==G.shop_booster or game.round_scores.cards_purchased.amt~=count+1 then return result end
            confirm=function()
                return game.dollars==balance-entry.price and game.round_scores.cards_purchased.amt==count+1
                    and G.booster_pack and G.booster_pack~=box and G.pack_cards and G.pack_cards~=area
                    and game.pack_choices>0 and G.pack_cards.cards and #G.pack_cards.cards>0 and pack.ready()
            end
        else
            if kind=='pick' then
                if not G.CONTROLLER.locks.use or card.area==area or used and usage(entry.card.key)~=used+1
                    or dest and (card.area~=dest or not shop.contains(dest,card)) then return result end
            elseif not box or (game.STOP_USE or 0)<=0 then return result end
            local back=game.PACK_INTERRUPT
            confirm=function()
                if dest and (card.area~=dest or not shop.contains(dest,card)) then return false end
                if kind=='pick' and choices>1 then
                    return G.booster_pack==box and G.pack_cards==area and game.pack_choices==choices-1
                end
                return box.REMOVED and not G.booster_pack and G.STATE==back and not game.PACK_INTERRUPT
            end
        end
        submitted()
        pending={node=node,entry=entry,confirm=confirm}
        return result
    end
end
observe('use_card')
observe('skip_booster')

local function unknown() return false end
function executor.send(state,plan)
    local card=plan.cancel or plan.pick
    if card then
        state.selected[card]=not state.selected[card]
        card:click()
        return
    end
    local previous=pending
    plan.pack.submitted=true
    plan.node:click()
    if pending and previous~=pending and pending.node==plan.node then return pending.confirm end
    return unknown
end
return pack
