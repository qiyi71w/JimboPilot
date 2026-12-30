local cardView,submitted = ...
local executor = {}
local kinds = {
    buy={label='购买',button='buy_from_shop',gate='can_buy'},
    sell={label='售出',button='sell_card',gate='can_sell_card'},
    reroll={label='重掷',button='reroll_shop',gate='can_reroll'},
    leave={label='下一个回合',button='toggle_shop',id='next_round_button'}
}
local shop = {kinds=kinds}

local function affordable(cost)
    return cost == 0 or cost <= G.GAME.dollars-G.GAME.bankrupt_at
end

local function destination(card)
    if card.ability.set=='Joker' then return G.jokers end
    if card.ability.consumeable then return G.consumeables end
    if card.ability.set=='Default' or card.ability.set=='Enhanced' then return G.deck end
end

-- check_for_buy_space posts an alert even when only asking for advice.
local function restriction(card,buy)
    if buy then
        local area = destination(card)
        if not area then return '无法入库' end
        if not affordable(card.cost) then return '余额不足' end
        if area~=G.deck and #area.cards+1+card.ability.extra_slots_used>area.config.card_limit+card.ability.card_limit then
            return area==G.jokers and '小丑牌已满' or '消耗牌已满'
        end
    elseif not card:can_sell_card() then
        return card.ability.eternal and '永恒牌不能卖出' or '不能卖出'
    end
end

local function stickers(face,card)
    local a=card.ability
    face.eternal,face.perishable,face.rental=a.eternal,a.perishable,a.rental
    if a.perishable then face.perishTally=a.perish_tally end
    if a.rental then face.rentalRate=G.GAME.rental_rate end
end

function shop.sameStickers(face,card)
    local a=card.ability
    return face.eternal==a.eternal and face.perishable==a.perishable and face.rental==a.rental
        and (not face.perishable or face.perishTally==a.perish_tally)
        and (not face.rental or face.rentalRate==G.GAME.rental_rate)
end

function shop.terms(face)
    local terms
    if face.perishable then terms='易腐 '..face.perishTally..' 轮' end
    if face.rental then terms=(terms and terms..'  ' or '')..'每轮租金 $'..face.rentalRate end
    return terms
end

function shop.capture(point)
    point.shop, point.offers = G.shop, {}
    point.floor, point.rerollCost = G.GAME.bankrupt_at, G.GAME.current_round.reroll_cost
    point.rerolls = G.GAME.round_scores.times_rerolled.amt
    point.purchases = G.GAME.round_scores.cards_purchased.amt
    for name,list in pairs(point.areas) do
        local held = name=='jokers' or name=='consumeables'
        list.limit = list.area.config.card_limit
        for _,card in ipairs(list) do
            local face = cardView(card,not held,held)
            if not face.unknown then
                if held or name=='shop_jokers' then face.reason=restriction(card,not held) end
                if not held then stickers(face,card) end
                face.slots = card.ability.card_limit
                face.extra = card.ability.extra_slots_used
            end
            point.offers[card] = face
        end
    end
end

function shop.current(point)
    -- A manual sale takes this lock and removes its button immediately,
    -- before either the balance or the inventory changes.
    if G.CONTROLLER.locks.selling_card then return false end
    if G.shop~=point.shop or point.shop.REMOVED or point.floor~=G.GAME.bankrupt_at
        or point.rerollCost~=G.GAME.current_round.reroll_cost
        or point.rerolls~=G.GAME.round_scores.times_rerolled.amt
        or point.purchases~=G.GAME.round_scores.cards_purchased.amt then return false end
    for _,list in pairs(point.areas) do
        if list.limit~=list.area.config.card_limit then return false end
    end
    for card,face in pairs(point.offers) do
        if card.REMOVED or face.cost and face.cost~=card.cost or face.sell and face.sell~=card.sell_cost then return false end
        if face.selected~=not not card.highlighted or card==G.CONTROLLER.dragging.target then point.started=true end
        if not face.unknown then
            if face.key~=card.config.center.key or face.edition~=(card.edition and card.edition.key)
                or not shop.sameStickers(face,card) or face.slots~=card.ability.card_limit or face.extra~=card.ability.extra_slots_used
                or face.debuff~=not not card.debuff or face.seal~=card.seal then return false end
            if face.key~='m_stone' and card.base and (face.rank~=card.base.value or face.suit~=card.base.suit) then return false end
        end
    end
    return true
end

-- A buy-and-use button can be legal when there is no room to buy. Do not
-- expose either that shortcut or voucher redemption as an inventory order.
function shop.view(point,view)
    view.rerollCost,view.balanceFloor = point.rerollCost,point.floor
    view.purchases,view.rerolls = point.purchases,point.rerolls
    view.actions[#view.actions+1]='leave'
    if affordable(point.rerollCost) then view.actions[#view.actions+1]='reroll' end
    local buy,sell = false,false
    for name,list in pairs(point.areas) do
        for i,card in ipairs(list) do
            local item,face = view.areas[name].cards[i],point.offers[card]
            if not face.unknown then
                item.blocked = face.reason
                if name:sub(1,5)=='shop_' then stickers(item,card) end
                if name=='shop_jokers' then
                    item.canBuy = not face.reason
                    buy = buy or item.canBuy
                    if card.ability.consumeable then item.canBuyAndUse=affordable(card.cost) and not not card:can_use_consumeable() end
                elseif name=='jokers' or name=='consumeables' then
                    item.canSell = not face.reason
                    sell = sell or item.canSell
                elseif name=='shop_vouchers' then
                    item.canRedeem = card.cost<=point.dollars-point.floor
                end
            end
        end
    end
    if buy then view.actions[#view.actions+1]='buy' end
    if sell then view.actions[#view.actions+1]='sell' end
end

local function nameOf(card)
    local center = card.config.center
    if destination(card)==G.deck and center.key~='m_stone' then
        return localize(card.base.suit,'suits_singular')..localize(card.base.value,'ranks')
    end
    return localize{type='name_text',set=center.set,key=center.key}
end

function shop.bind(point,a)
    local kind = a.kind
    local action = {kind=kind,shop=point,executor=executor,buttonLabel=kinds[kind].label}
    if kind=='buy' or kind=='sell' then
        local buy = kind=='buy'
        if buy and a.area~='shop_jokers' or not buy and a.area~='jokers' and a.area~='consumeables' then return end
        local list = point.areas[a.area]
        local card = list and type(a.slot)=='number' and list[a.slot]
        if not card or not point.members[card] then return nil,'目标不可用' end
        local face = point.offers[card]
        action.card, action.price = card,buy and face.cost or face.sell
        if not buy then action.inventory=list.area end
        action.terms=shop.terms(face)
        action.label = action.buttonLabel..nameOf(card)..(buy and ' $' or ' +$')..action.price
        if face.reason then return nil,action.label..' '..face.reason end
    elseif kind=='reroll' then
        action.price = point.rerollCost
        action.label = action.buttonLabel..' $'..action.price
        if not affordable(action.price) then return nil,action.label..' 余额不足' end
    else action.label = '离开商店' end
    return action
end

local function locate(node,spec,visible)
    if node.REMOVED then return end
    visible = visible and node.states.visible
    local found,shown
    if spec.id and node.config.id==spec.id or spec.gate and node.config.func==spec.gate then found,shown=node,visible end
    for _,child in pairs(node.children) do
        local match,showing = locate(child,spec,visible)
        if match==false or match and found then return false end
        if match then found,shown=match,showing end
    end
    return found,shown
end

local function button(action,box,ready)
    if not box or box.REMOVED or not box.UIRoot then return '商店按钮已失效' end
    local spec = kinds[action.kind]
    local node,visible = locate(box.UIRoot,spec,box.states.visible)
    if node==false then return '目标不唯一' end
    if not node or node.UIBox~=box or action.confirm and node~=action.confirm
        or action.kind=='leave' and node.config.button~=spec.button
        or action.card and (node.config.ref_table~=action.card or box.parent~=action.card)
        or node.config.id=='buy_and_use' or node.config.button and node.config.button~=spec.button then
        return '商店按钮已失效'
    end
    action.confirm = node
    if ready and visible and node.config.button and box.states.collide.can and node.states.click.can
        and node.states.collide.can and not node.disable_button and not node.under_overlay
        and (not node.last_clicked or node.last_clicked+0.1<G.TIMERS.REAL) then
        action.node,action.ready=node,true
    end
end

function shop.refresh(action,ready)
    action.ready,action.node,action.cancel,action.pick = false,nil,nil,nil
    local locks = G.CONTROLLER.locks
    ready = ready and not (locks.selling_card or locks.shop_reroll or locks.toggle_shop)
    local card = action.card
    if not card then return button(action,G.shop,ready) end
    local buy = action.kind=='buy'
    if ready then
        local reason = restriction(card,buy)
        if reason then return reason end
    end
    local area = card.area
    for _,other in ipairs(area.highlighted) do
        if other~=card then action.cancel=other; break end
    end
    if not card.highlighted then action.pick=card end
    local nextCard = action.cancel or action.pick
    ready = ready and card.states.visible and card.VT.w>0 and area.states.visible and not area.REMOVED
    if buy or card.highlighted then
        local box = card.children[buy and 'buy_button' or 'use_button']
        local reason = button(action,box,ready and not nextCard and #area.highlighted==1 and area.highlighted[1]==card)
        if reason then return reason end
    else
        -- Deselecting a held card destroys its button. Only a new selection
        -- of this exact card may create the next confirmation control.
        action.confirm = nil
    end
    if nextCard then
        if not action.shop.members[nextCard] or nextCard.area~=area then return '选择已失效' end
        local states=nextCard.states
        action.ready=ready and states.visible and states.click.can and states.collide.can
            and area:can_highlight(nextCard)
    end
end

function executor.begin(action)
    local selected={}
    if action.inventory then
        selected.order={}
        for i,card in ipairs(action.inventory.cards) do selected.order[i]=card end
    end
    for card in pairs(action.shop.members) do selected[card]=not not card.highlighted end
    return selected
end

function executor.matches(selected,action)
    if selected.order then
        for i,card in ipairs(selected.order) do if action.inventory.cards[i]~=card then return false end end
    end
    for _,list in pairs(action.shop.areas) do
        local count=0
        for _,card in ipairs(list) do
            if selected[card]~=not not card.highlighted then return false end
            if card.highlighted then count=count+1 end
        end
        if count~=#list.area.highlighted then return false end
        for _,card in ipairs(list.area.highlighted) do
            if card.area~=list.area or not selected[card] then return false end
        end
    end
    return true
end

function shop.contains(area,target)
    for _,card in ipairs(area.cards) do if card==target then return true end end
    return false
end

-- Observe the same native boundary for a player click and a single step.
-- Keep native references only in the outstanding proof, never in the log.
local log,pending
function shop.track(entries)
    if log~=entries then log,pending=entries,nil end
    if pending and pending.confirm() then
        log[#log+1]=pending.entry
        pending=nil
    end
end

function shop.transactions(entries)
    local copy={}
    for i,entry in ipairs(entries) do
        local item={kind=entry.kind,round=entry.round,ante=entry.ante,price=entry.price,area=entry.area}
        if entry.card then
            item.card={}
            for k,v in pairs(entry.card) do item.card[k]=v end
        end
        copy[i]=item
    end
    return copy
end

local function proof(kind,card,price)
    local game=G.GAME
    local scores=game.round_scores
    local after=game.dollars+(kind=='sell' and price or -price)
    if kind=='buy' then
        local area,count=destination(card),scores.cards_purchased.amt+1
        return function()
            return card.area==area and shop.contains(area,card) and scores.cards_purchased.amt==count and game.dollars==after
        end
    elseif kind=='sell' then
        local old=card.area
        return function() return game.dollars==after and card.area~=old and not shop.contains(old,card) end
    elseif kind=='reroll' then
        local count,area,stock=scores.times_rerolled.amt+1,G.shop_jokers,{}
        for i,item in ipairs(area.cards) do stock[i]=item end
        return function()
            if scores.times_rerolled.amt~=count or game.dollars~=after then return false end
            if G.shop_jokers~=area or #area.cards~=game.shop.joker_max then return false end
            for _,item in ipairs(stock) do if item.area==area or shop.contains(area,item) then return false end end
            return true
        end
    end
    local old=G.shop
    return function() return not G.shop and old.REMOVED and G.STATE==G.STATES.BLIND_SELECT end
end

local function observe(kind,lock)
    local key=kinds[kind].button
    local native=G.FUNCS[key]
    G.FUNCS[key]=function(e,...)
        if not log or G.STATE~=G.STATES.SHOP or not G.shop then return native(e,...) end
        local game,locks=G.GAME,G.CONTROLLER.locks
        local entry={kind=kind,round=game.round,ante=game.round_resets.ante,price=0}
        local card
        if kind=='buy' or kind=='sell' then
            local buy=kind=='buy'
            card=e.config.ref_table
            if buy then
                if e.config.id=='buy_and_use' or card.area~=G.shop_jokers then return native(e,...) end
                entry.area='shop_jokers'
            elseif card.area==G.jokers then entry.area='jokers'
            elseif card.area==G.consumeables then entry.area='consumeables'
            else return native(e,...) end
            entry.card=cardView(card,buy,not buy)
            if entry.card.unknown or buy and not destination(card) then return native(e,...) end
            stickers(entry.card,card)
            entry.price=buy and card.cost or card.sell_cost
        elseif kind=='reroll' then entry.price=game.current_round.reroll_cost end
        local confirm=proof(kind,card,entry.price)
        local result=native(e,...)
        if result~=false and (not lock or locks[lock]) then
            submitted()
            pending={entry=entry,confirm=confirm,node=e}
        end
        return result
    end
end
observe('buy')
observe('sell','selling_card')
observe('reroll','shop_reroll')
observe('leave','toggle_shop')

local function unconfirmed() return false end
function executor.send(selected,action)
    local nextCard = action.cancel or action.pick
    if nextCard then
        selected[nextCard]=not selected[nextCard]
        -- Native deselection also releases the shelf when a held card
        -- affects buy space. Predict only this effect, not the post-click UI.
        if action.cancel and nextCard.area.config.type=='joker'
            and (nextCard.ability.consumeable or nextCard.ability.set=='Joker')
            and (#G.jokers.cards>=G.jokers.config.card_limit or nextCard.edition and nextCard.edition.negative)
            and G.shop_jokers then
            for _,card in ipairs(G.shop_jokers.highlighted) do selected[card]=false end
        end
        nextCard:click()
        return
    end
    action.shop.submitted=true
    local previous=pending
    action.node:click()
    if pending and previous~=pending and pending.node==action.node then return pending.confirm end
    return unconfirmed
end
-- Pack offers use the same balance floor, public terms and native controls.
shop.affordable,shop.stickers,shop.nameOf,shop.locate = affordable,stickers,nameOf,locate
return shop
