-- The visible-v2 page: the table as the player can see it now. The order of
-- the deck and the places of face-down cards end in this file. Counts that
-- need earlier pages belong to the reader of the page.
local page = {null=newproxy()}
local null = page.null
-- Marks a table of named values that can be empty. A bare {} is a list.
local named_values = {}

-- Keys in order, so that equal pages are equal bytes.
function page.encode(value)
    if value == null then return 'null' end
    if type(value) ~= 'table' then return JSON.encode(value) end
    local row = {}
    if value[1] ~= nil or next(value) == nil and getmetatable(value) ~= named_values then
        for i,item in ipairs(value) do row[i] = page.encode(item) end
        return '['..table.concat(row,',')..']'
    end
    for key in pairs(value) do row[#row+1] = key end
    table.sort(row)
    for i,key in ipairs(row) do row[i] = JSON.encode(key)..':'..page.encode(value[key]) end
    return '{'..table.concat(row,',')..'}'
end

local function copy(source,fields,out)
    out = out or {}
    for key in fields:gmatch('%S+') do out[key] = source[key] end
    return out
end

local function flags(source,fields,out)
    for key in fields:gmatch('%S+') do out[key] = not not source[key] end
end

local function keys(source,accept)
    local list = {}
    for key,value in pairs(source) do
        if value and (not accept or accept(value)) then list[#list+1] = key end
    end
    table.sort(list)
    return list
end

-- Counters that a Joker shows in its own description.
local extra = {j_runner='chips',j_ice_cream='chips',j_square='chips',j_castle='chips',j_wee='chips',
    j_rocket='dollars',j_turtle_bean='h_size'}
local tally = {j_invisible='invis_rounds',j_yorick='yorick_discards',j_caino='caino_xmult',
    j_loyalty_card='loyalty_remaining',j_steel_joker='steel_tally',j_stone='stone_tally',
    j_drivers_license='driver_tally',j_cloud_9='nine_tally',j_selzer='extra'}

-- An owned playing card has no price on show. Whether it was played this
-- ante must not leave: it would tell apart cards that look the same.
local function describe(card,owned)
    local a, key = card.ability, card.config.center.key
    local ability = {set=a.set}
    local face = {key=key,ability=ability,debuff=not not card.debuff,edition=card.edition and card.edition.type or null}
    if not owned then
        copy(card,'base_cost extra_cost cost sell_cost',face)
        ability.couponed = not not a.couponed
    end
    if a.set == 'Default' or a.set == 'Enhanced' then
        if key ~= 'm_stone' then face.rank, face.suit = card.base.id, card.base.suit end
        face.seal, face.perma_bonus = card.seal or null, a.perma_bonus
    elseif a.set == 'Joker' then
        copy(a,'mult x_mult extra_value',ability)
        flags(a,'eternal perishable rental',ability)
        if a.perishable then ability.perish_tally = a.perish_tally end
        if extra[key] then ability.extra = {[extra[key]]=a.extra[extra[key]]} end
        if tally[key] then ability[tally[key]] = a[tally[key]] end
        if key == 'j_todo_list' then ability.to_do_poker_hand = a.to_do_poker_hand or null end
    elseif a.set == 'Booster' then ability.booster_pos = a.booster_pos
    elseif a.set ~= 'Voucher' then ability.extra_value = a.extra_value end
    return face
end

page.describe = describe

-- What nobody can tell apart leaves as one list, ordered by content alone.
local function inventory(cards)
    local text = {}
    for _,face in ipairs(cards) do text[face] = page.encode(face) end
    table.sort(cards,function(a,b) return text[a] < text[b] end)
    return cards
end

local function hand(view)
    local place = {}
    for i,card in ipairs(G.hand.highlighted) do place[card] = i end
    for i,card in ipairs(G.hand.cards) do
        local face, forced = describe(card,true), not not card.ability.forced_selection
        if card.facing == 'back' then
            view.unseen.cards[#view.unseen.cards+1] = face
            face = {unknown=true,forced_selection=forced}
        else face.ability.forced_selection = forced end
        face.highlighted = place[card] or false
        view.hand[i] = face
    end
end

local function offered(area)
    local list = {}
    if area then for i,card in ipairs(area.cards) do list[i] = describe(card) end end
    return list
end

local function cards(view)
    view.unseen = {cards={},draw=#G.deck.cards,discarded=0}
    view.discard, view.hidden_jokers, view.hand, view.jokers = {}, {}, {}, {}
    local unseen = view.unseen
    for i,card in ipairs(G.deck.cards) do unseen.cards[i] = describe(card,true) end
    hand(view)
    -- A card discarded face down keeps this mark until it is turned over.
    for _,card in ipairs(G.discard.cards) do
        local list = view.discard
        if card.ability.wheel_flipped then
            list, unseen.discarded = unseen.cards, unseen.discarded+1
        end
        list[#list+1] = describe(card,true)
    end
    for i,card in ipairs(G.jokers.cards) do
        local face = describe(card)
        if card.facing == 'back' then
            view.hidden_jokers[#view.hidden_jokers+1] = face
            face = {unknown=true}
        end
        view.jokers[i] = face
    end
    inventory(unseen.cards); inventory(view.discard); inventory(view.hidden_jokers)
    view.consumables = offered(G.consumeables)
    view.shop_jokers = offered(view.shop_open and G.shop_jokers)
    view.shop_vouchers = offered(view.shop_open and G.shop_vouchers)
    view.shop_booster = offered(view.shop_open and G.shop_booster)
    view.pack_cards = offered(view.pack_choices ~= null and G.pack_cards)
end

-- Defeating the Boss draws the next voucher before the shop shows it. The
-- first one of a run stays unseen until the first shop.
local function voucherSeen(view)
    if view.state == 'ROUND_EVAL' and view.blind_states.Boss == 'Defeated' then return false end
    return view.round >= 2 or view.round == 1 and view.state ~= 'SELECTING_HAND' and view.state ~= 'ROUND_EVAL'
end

-- A Voucher Tag adds a second card to the shelf, but never to this offer.
-- Redeeming either card can end it, which only the game's own list records.
local function shelf(view)
    local offer = G.GAME.current_round.voucher
    local key = offer[1]
    view.voucher = key and offer.spawn[key] and voucherSeen(view) and key or null
    view.used_packs = {}
    if view.shop_open then
        view.used_packs = {'USED','USED'}
        for _,card in ipairs(view.shop_booster) do view.used_packs[card.ability.booster_pos] = card.key end
    end
end

-- These cards are named by Jokers. Without one on show, nobody sees them.
local function named(view)
    local shown, round = {}, G.GAME.current_round
    for _,name in ipairs({'jokers','hidden_jokers','shop_jokers','pack_cards'}) do
        for _,card in ipairs(view[name]) do if card.key then shown[card.key] = true end end
    end
    if shown.j_ancient then view.ancient = round.ancient_card.suit end
    if shown.j_castle then view.castle = round.castle_card.suit end
    if shown.j_idol then view.idol_card = copy(round.idol_card,'rank suit') end
    if shown.j_mail then view.mail_card = copy(round.mail_card,'rank') end
end

local function blinds(view)
    local g, r, b = G.GAME, G.GAME.round_resets, G.GAME.blind
    local name = b.name or ''
    view.blind = copy(b,'chips dollars mult',{name=name,
        hands=name == 'The Eye' and keys(b.hands) or {},
        only_hand=name == 'The Mouth' and b.only_hand or null,
        discards_sub=name == 'The Water' and b.discards_sub or null,
        hands_sub=name == 'The Needle' and b.hands_sub or null})
    flags(b,'disabled prepped',view.blind)
    view.blind_selected, view.blind_on_deck = r.blind and r.blind.name or null, g.blind_on_deck or null
    view.blind_states, view.blind_choices = copy(r.blind_states,'Small Big Boss'), copy(r.blind_choices,'Small Big Boss')
    view.bosses_used = {}
    for key,count in pairs(g.bosses_used) do view.bosses_used[key] = count end
    view.blind_tags, view.orbital_choices = {}, {}
    -- The tutorial offers neither tags nor skipping before its first shop.
    local tags = G.SETTINGS.tutorial_complete or G.SETTINGS.tutorial_progress.completed_parts.shop_1
    local orbital = g.orbital_choices and g.orbital_choices[r.ante]
    for _,slot in ipairs({'Small','Big'}) do
        local tag = tags and r.blind_tags[slot]
        view.blind_tags[slot] = tag or null
        if tag == 'tag_orbital' and orbital then
            view.orbital_choices[1] = view.orbital_choices[1] or {ante=r.ante}
            view.orbital_choices[1][slot] = orbital[slot] or null
        end
    end
    view.tag_info = {}
    for i,tag in ipairs(g.tags) do
        view.tag_info[i] = {key=tag.key,triggered=not not tag.triggered,
            orbital=tag.key == 'tag_orbital' and tag.ability.orbital_hand or null}
    end
end

local function progress(view)
    local g = G.GAME
    view.hands = {}
    for name,level in pairs(g.hands) do
        view.hands[name] = copy(level,'level chips mult played played_this_round visible')
    end
    view.used_vouchers = keys(g.used_vouchers)
    view.planets_used = keys(g.consumeable_usage,function(use) return use.set == 'Planet' end)
    local pools = {Tarot=true,Planet=true,Spectral=true,Joker=true,Voucher=true}
    view.locked = keys(G.P_CENTERS,function(center) return center.unlocked == false and pools[center.set] end)
    view.tags_locked = keys(G.P_TAGS,function(tag) return tag.requires and not G.P_CENTERS[tag.requires].discovered end)
    local usage = g.consumeable_usage_total
    view.consumeable_usage_total = {tarot=usage and usage.tarot or 0,planet=usage and usage.planet or 0,
        spectral=usage and usage.spectral or 0}
    view.last_tarot_planet, view.last_hand_played = g.last_tarot_planet or null, g.last_hand_played or null
    view.most_played = g.current_round.most_played_poker_hand
    view.round_bonus = copy(g.round_bonus,'next_hands discards')
end

local rules = {scaling=true,money_per_hand=true,money_per_discard=true,no_interest=true,
    enable_eternals_in_shop=true,enable_perishables_in_shop=true,enable_rentals_in_shop=true}

local function unsupported()
    local g, p = G.GAME, G.GAME.starting_params
    if g.challenge or g.won or g.win_ante ~= 8 or g.round_resets.ante > 8 then return '仅支持普通模式底注 1～8' end
    if p.play_limit ~= 5 or p.discard_limit ~= 5 then return '不支持改动过的选牌上限' end
    if p.vouchers_in_shop ~= 1 or p.boosters_in_shop ~= 2 then return '不支持改动过的商店' end
    for name,value in pairs(g.modifiers) do
        if name == 'no_blind_reward' then
            for blind in pairs(value) do if blind ~= 'Small' then return '不支持改动过的规则' end end
        elseif not rules[name] then return '不支持改动过的规则' end
    end
end

local states = {blind='BLIND_SELECT',hand='SELECTING_HAND',cash='ROUND_EVAL',shop='SHOP'}
local packs = {arcana='TAROT_PACK',celestial='PLANET_PACK',spectral='SPECTRAL_PACK',standard='STANDARD_PACK',buffoon='BUFFOON_PACK'}

-- Read one settled decision. Returns nil and what to tell the player when
-- the rules in play have no place on the page.
function page.read(phase)
    local reason = unsupported()
    if reason then return nil,reason end
    local g, r, round = G.GAME, G.GAME.round_resets, G.GAME.current_round
    local booster = phase == 'pack' and SMODS.OPENED_BOOSTER
    local state = states[phase] or packs[booster.config.center.key:match('^p_(%l+)_')]
    if not state then return nil,'不支持这种卡包' end
    local view = {state=state,back=g.selected_back.effect.center.key,sort_mode=G.hand.config.sort,ante=r.ante,
        probabilities=g.probabilities.normal,round_dollars=round.dollars,hands_played_round=round.hands_played,
        rr_hands=r.hands,rr_discards=r.discards,rr_reroll_cost=r.reroll_cost,shop_joker_max=g.shop.joker_max,
        last_blind_boss=not not (g.last_blind and g.last_blind.boss),shop_open=G.shop ~= nil,
        temp_handsize=r.temp_handsize or null,temp_reroll_cost=r.temp_reroll_cost or null,
        pack_interrupt=booster and (g.PACK_INTERRUPT == G.STATES.SHOP and 'SHOP' or 'BLIND_SELECT') or null,
        pack_choices=booster and g.pack_choices or null,pack_size=booster and booster.ability.extra or 0}
    copy(g,[[stake win_ante round starting_deck_size dollars interest_cap interest_amount bankrupt_at rental_rate
        perishable_rounds ecto_minus skips hands_played unused_discards chips discount_percent edition_rate
        joker_rate tarot_rate planet_rate spectral_rate playing_card_rate]],view)
    copy(round,'hands_left discards_left discards_used reroll_cost reroll_cost_increase free_rerolls',view)
    flags(g,'facing_blind gros_michel_extinct shop_free shop_d6ed first_shop_buffoon',view)
    flags(r,'boss_rerolled',view)
    for name,area in pairs({hand=G.hand,joker=G.jokers,consumable=G.consumeables}) do
        view[name..'_limit'], view[name..'_real_limit'] = area.config.card_limit, area.config.real_card_limit or null
    end
    view.starting_params = copy(g.starting_params,'ante_scaling no_faces erratic_suits_and_ranks',
        {play_limit=null,discard_limit=null})
    view.modifiers = setmetatable({},named_values)
    for name,value in pairs(g.modifiers) do
        if name == 'no_blind_reward' then view.modifiers['no_blind_reward.Small'] = value.Small
        else view.modifiers[name] = value end
    end
    progress(view)
    blinds(view)
    cards(view)
    shelf(view)
    named(view)
    return view
end

return page
