-- The one record of what was done at the table. A command is taken down where the game accepts it, whoever gave it:
-- what the inference package calls it, when it was accepted, who acted and which cards it turned over. Whether the
-- game also settled it is kept apart. Pages are read here too, so that each one knows the command it came from.
local scene = ...
local page = scene.page
local now = love.timer.getTime
-- `page` is the table as it was read last, `commands` what was accepted since. `sent` goes up with every command
-- that ends a decision. `made` tells how many commands each side gave in this run, whatever became of the counts.
-- `agent` is on whose grant the assistant acts: 'step' or 'auto'.
local record = {agent='step'}
local zones = {'hand','jokers','consumeables'}
local pages, clicks, actor = 0, 0, 'player'
-- `trying`: clicks that the game takes a moment later. `last`: the newest command. `held`: the card being dragged.
local run, trying, last, held, closed
-- The button whose own code is running.
local pressed
local listener
local departures = {hand=0,jokers=0}

local function reset()
    run, trying, last, held, closed = G.GAME, {}, nil, nil, nil
    record.page, record.commands, record.sent, record.made = nil, {}, 0, {player=0,step=0,auto=0}
end
reset()

local function place(row, card)
    for i,other in ipairs(row) do if other == card then return i end end
end

function record.contains(area, card)
    return place(area.cards,card) ~= nil
end

local function same(a, b)
    if #a ~= #b then return false end
    for i,card in ipairs(a) do if b[i] ~= card then return false end end
    return true
end

-- Slots count in the order of the page. Consumables can change places without a command.
local function slot(zone, card)
    local known = record.page and not record.commands[1] and record.page.rows[zone]
    return (known and place(known,card) or place(G[zone].cards,card))-1
end

local function mask(cards)
    local bits = 0
    for _,card in ipairs(cards) do bits = bits+2^slot('hand',card) end
    return ('%d'):format(bits)
end

-- Whether the rows that only commands can change are still those of the page.
local function sound()
    local known = record.page
    return not known or same(known.rows.hand,G.hand.cards) and same(known.rows.jokers,G.jokers.cards)
end

-- What a click is about to be. The face-down cards of `shown` are turned over if the game accepts it.
local function open(spec)
    clicks = clicks+1
    local entry = {n=clicks,command=spec.command,by=actor,turned={},down={},lost=not record.commands[1] and not sound()}
    for _,card in ipairs(spec.shown or {}) do
        if card.facing == 'back' then entry.down[card] = slot('hand',card) end
    end
    return entry
end

-- Two commands without a page in between cannot be counted, so no more than two are kept: the first and the newest.
-- A purchase can be accepted after what was clicked next.
local function accept(entry)
    local row = record.commands
    entry.at = now()
    record.made[entry.by] = record.made[entry.by]+1
    if not JimboPilot.guidance.enabled then closed = true end
    row[#row+1] = entry
    table.sort(row,function(a,b) return a.n < b.n end)
    if row[3] then table.remove(row,2) end
    if listener then listener(entry) end
end

-- `f(entry)` gets every command in the moment it is accepted, also while the assistant is off.
function record.onAccept(f)
    listener = f
end

-- Takes down the clicks that the game has come to accept.
local function accepted()
    while trying[1] and trying[1].taken() do accept(table.remove(trying,1)) end
end

local function settled(entry)
    if not entry.settled and entry.at and entry.proof and entry.proof() then entry.settled = now() end
    return entry.settled ~= nil
end

-- `describe` tells what a button is about to do:
--   command  its text for the inference package
--   shown    the cards of the hand it works on
--   taken    whether the game accepted it
--   begun    whether it will, where the game accepts it a moment later
--   prove    called as soon as the game returns; gives what shows that the command was settled, or nil if something
--            that had to be there at once was missing
-- The game also opens packs and rerolls the Boss by itself. Then there is no button, and no command.
local function observe(button, describe)
    local native = G.FUNCS[button]
    G.FUNCS[button] = function(node,...)
        local spec = node and node.UIBox and G.STAGE == G.STAGES.RUN and describe(node)
        if not spec then return native(node,...) end
        local entry = open(spec)
        pressed = entry
        local result = native(node,...)
        pressed = nil
        if spec.taken() then accept(entry)
        elseif spec.begun and spec.begun(result) then
            entry.taken = spec.taken
            trying[#trying+1] = entry
        else return result end
        entry.proof = spec.prove and spec.prove()
        last, record.sent = entry, record.sent+1
        return result
    end
end

local function usage(key)
    local use = G.GAME.consumeable_usage[key]
    return use and use.count or 0
end

local function locked(name)
    return function() return G.CONTROLLER.locks[name] end
end

function record.destination(card)
    if card.ability.set == 'Joker' then return G.jokers end
    if card.ability.consumeable then return G.consumeables end
    if card.ability.set == 'Default' or card.ability.set == 'Enhanced' then return G.deck end
end

-- The cards are counted at once, but a hand isn't counted as played until scoring.
local function handed(op, total, counter)
    return function()
        local cards, score, round = G.hand.highlighted, G.GAME.round_scores[total], G.GAME.current_round
        local before, count, used = score.amt, score.amt+#cards, round[counter]+1
        return {command=op..' '..mask(cards),shown=op == 'play' and cards,
            taken=function() return score.amt > before end,
            prove=function()
                return score.amt == count and function() return round[counter] == used end
            end}
    end
end
observe('play_cards_from_highlighted',handed('play','cards_played','hands_played'))
observe('discard_cards_from_highlighted',handed('discard','cards_discarded','discards_used'))

observe('select_blind',function(node)
    local game, resets = G.GAME, G.GAME.round_resets
    local target, blind, number = node.config.ref_table, game.blind_on_deck, game.round+1
    return {command='select',taken=function() return game.round == number end,
        begun=function() return game.facing_blind end,
        prove=function()
            return function()
                return game.round == number and resets.blind == target and resets.blind_states[blind] == 'Current'
            end
        end}
end)

observe('skip_blind',function(node)
    local game, resets = G.GAME, G.GAME.round_resets
    local target, blind, count = node.config.ref_table, game.blind_on_deck, (game.skips or 0)+1
    local nextBlind = blind == 'Small' and 'Big' or 'Boss'
    return {command='skip',taken=function() return game.skips == count end,
        prove=function()
            -- A tag may spend itself on the very next event. Look for the
            -- transfer now, not in the later list of remaining tags.
            return game.tags[#game.tags] == target and function()
                return game.skips == count and game.blind_on_deck == nextBlind
                    and resets.blind_states[blind] == 'Skipped' and resets.blind_states[nextBlind] == 'Select'
            end
        end}
end)

observe('cash_out',function(node)
    local game = G.GAME
    local total = game.dollars+game.current_round.dollars
    return {command='cash_out',taken=function() return not node.config.button end,
        prove=function()
            return function()
                return G.STATE == G.STATES.SHOP and not G.round_eval and game.dollars == total
                    and game.previous_round.dollars == total
            end
        end}
end)

observe('buy_from_shop',function(node)
    local card, game, scores = node.config.ref_table, G.GAME, G.GAME.round_scores
    local area = card.area
    if area ~= G.shop_jokers then return end
    local use = node.config.id == 'buy_and_use'
    local to, count, after = record.destination(card), scores.cards_purchased.amt+1, game.dollars-card.cost
    local key = card.config.center.key
    local used = use and usage(key)+1
    return {command=use and 'buy_use '..place(area.cards,card)-1 ..' 0' or 'buy '..place(area.cards,card)-1,
        taken=function() return card.area ~= area end,
        begun=function(result) return result ~= false end,
        prove=function()
            return function()
                if scores.cards_purchased.amt ~= count then return false end
                -- The effect can change the balance again, so the use itself has to show that it is over.
                if use then return usage(key) == used and card.area ~= area and not G.CONTROLLER.locks.use and G.STATE == G.STATES.SHOP end
                return card.area == to and record.contains(to,card) and game.dollars == after
            end
        end}
end)

observe('sell_card',function(node)
    local card, game = node.config.ref_table, G.GAME
    local area, after = card.area, game.dollars+card.sell_cost
    if area ~= G.jokers and area ~= G.consumeables then return end
    return {command=area == G.jokers and 'sell_joker '..slot('jokers',card) or 'sell_consumable '..slot('consumeables',card),
        taken=locked('selling_card'),
        prove=function()
            return function() return game.dollars == after and card.area ~= area and not record.contains(area,card) end
        end}
end)

observe('reroll_shop',function()
    local game, rolled, area = G.GAME, G.GAME.round_scores.times_rerolled, G.shop_jokers
    local count, after, stock = rolled.amt+1, game.dollars-game.current_round.reroll_cost, {unpack(area.cards)}
    return {command='reroll',taken=locked('shop_reroll'),
        prove=function()
            return function()
                if rolled.amt ~= count or game.dollars ~= after then return false end
                if G.shop_jokers ~= area or #area.cards ~= game.shop.joker_max then return false end
                for _,card in ipairs(stock) do
                    if card.area == area or record.contains(area,card) then return false end
                end
                return true
            end
        end}
end)

observe('toggle_shop',function()
    local shop = G.shop
    return {command='end_shop',taken=locked('toggle_shop'),
        prove=function()
            return function() return not G.shop and shop.REMOVED and G.STATE == G.STATES.BLIND_SELECT end
        end}
end)

observe('reroll_boss',function()
    local game, shown = G.GAME, G.blind_select_opts.boss
    local after = game.dollars-10
    return {command='reroll_boss',
        taken=function() return G.CONTROLLER.locks.boss_reroll and game.round_resets.boss_rerolled end,
        prove=function()
            return function()
                local boss = G.blind_select_opts and G.blind_select_opts.boss
                return game.dollars == after and boss and boss ~= shown and not boss.REMOVED and not G.CONTROLLER.locks.boss_reroll
            end
        end}
end)

-- After a pick the pack waits for the next one, or the table it was opened at comes back.
local function packed(box, area, choices, picked)
    local game = G.GAME
    local back = game.PACK_INTERRUPT
    return function()
        if picked and choices > 1 then
            return G.booster_pack == box and G.pack_cards == area and game.pack_choices == choices-1
        end
        return box.REMOVED and not G.booster_pack and G.STATE == back and not game.PACK_INTERRUPT
    end
end

observe('skip_booster',function()
    local box = G.booster_pack
    local taken = function() return box and (G.GAME.STOP_USE or 0) > 0 end
    return {command='skip_pack',taken=taken,prove=function() return packed(box) end}
end)

-- What a consumable works on in the hand, and with it whatever lies there face down.
local function effect(card)
    local spec, key = card.ability.consumeable, card.config.center.key
    if not spec then return ' 0' end
    if key == 'c_sigil' or key == 'c_ouija' then return ' 0', G.hand.cards end
    local cards = (spec.max_highlighted or key == 'c_aura') and G.hand.highlighted or {}
    return ' '..mask(cards), cards
end

local uses = {}
function uses.shop_booster(card, area)
    local game, box, pack = G.GAME, G.booster_pack, G.pack_cards
    local bought = game.round_scores.cards_purchased
    local count, after = bought.amt+1, game.dollars-card.cost
    return {command='open '..place(area.cards,card)-1,
        prove=function()
            return card.opening and bought.amt == count and function()
                return game.dollars == after and bought.amt == count
                    and G.booster_pack and G.booster_pack ~= box and G.pack_cards and G.pack_cards ~= pack
                    and game.pack_choices > 0 and G.pack_cards.cards and #G.pack_cards.cards > 0 and scene.pack.ready()
            end
        end}
end
function uses.shop_vouchers(card, area)
    local game, key = G.GAME, card.config.center.key
    local bought = game.round_scores.cards_purchased
    local count, after = bought.amt+1, game.dollars-card.cost
    return {command='redeem '..place(area.cards,card)-1,
        prove=function()
            return game.used_vouchers[key] and bought.amt == count and function()
                return game.dollars == after and bought.amt == count and card.area ~= area
            end
        end}
end
function uses.consumeables(card, area)
    local key, chosen, shown = card.config.center.key, effect(card)
    local count = usage(key)+1
    return {command='use '..slot('consumeables',card)..chosen,shown=shown,
        prove=function()
            -- Both effects are there at once. A later use of a duplicate can never stand in for this one.
            return G.CONTROLLER.locks.use and usage(key) == count and function() return card.area ~= area end
        end}
end
function uses.pack_cards(card, area)
    local key, chosen, shown = card.ability.consumeable and card.config.center.key, effect(card)
    local count, to = key and usage(key)+1, not key and record.destination(card)
    local done = packed(G.booster_pack,area,G.GAME.pack_choices,true)
    local function there() return not to or card.area == to and record.contains(to,card) end
    return {command='pick '..place(area.cards,card)-1 ..chosen,shown=shown,
        prove=function()
            return G.CONTROLLER.locks.use and (not key or usage(key) == count) and there() and function()
                return there() and done()
            end
        end}
end
observe('use_card',function(node)
    local card = node.config.ref_table
    local area = card.area
    for zone,use in pairs(uses) do
        if area and area == G[zone] then
            local spec = use(card,area)
            spec.taken = function() return card.area ~= area end
            return spec
        end
    end
end)

-- Only a missing rank can be supplied by a later native alignment. A
-- conflicting order, identity or rank breaks continuity permanently.
function record.placed(order, area)
    if area.REMOVED or not area.cards or #area.cards ~= #order then return false end
    local complete = true
    for i,c in ipairs(order) do
        if c.REMOVED or c.area ~= area or area.cards[i] ~= c then return false end
        if c.rank == nil then complete = nil elseif c.rank ~= i then return false end
    end
    return complete
end

-- A card that left and came back breaks the continuity of its row.
function record.leave(card)
    for zone,count in pairs(departures) do
        if card.area and card.area == G[zone] then departures[zone] = count+1 end
    end
end

-- From where to where this card went, if nothing else happened to the row. The order alone could not tell which of
-- two neighbours was moved.
local function shift(before, after, card)
    local from, to = place(before,card), place(after,card)
    if not from or not to or #before ~= #after then return end
    local i = 0
    for _,other in ipairs(before) do
        if other ~= card then
            i = i+1
            if i == to then i = i+1 end
            if after[i] ~= other then return end
        end
    end
    return from, to
end

-- Whether the cards that are still there follow each other in another order.
local function reordered(before, after)
    local where, at = {}, 0
    for i,card in ipairs(after) do where[card] = i end
    for _,card in ipairs(before) do
        local i = where[card]
        if i then
            if i < at then return true end
            at = i
        end
    end
    return false
end

-- Takes down what was done to the order of a row: `text` for one of the sort buttons, else `card` was moved.
-- Without a name for it the next page starts from empty counts. Returns what tells when the move is settled.
local function arranged(area, before, by, card, text)
    local after, zone = area.cards, area == G.hand and 'hand' or 'jokers'
    local from, to
    if card then from, to = shift(before,after,card) end
    local known = record.page and not record.commands[1]
    clicks = clicks+1
    local entry = {n=clicks,by=by,turned={},
        lost=known and not same(record.page.rows[zone],before) or not text and not from,
        command=text or from and ('%s %d %d'):format(zone == 'hand' and 'move_hand' or 'move_joker',from-1,to-1)}
    local order, left, phase, round = {unpack(after)}, departures[zone], G.STATE, G.GAME.round
    local landed
    function entry.proof()
        -- The game puts the ranks right only after it has sorted.
        if text then return record.placed(order,area) end
        if landed == false or G[zone] ~= area or departures[zone] ~= left or G.STATE ~= phase
            or G.GAME.round ~= round or G.CONTROLLER.dragging.target then
            landed = false
            return false
        end
        landed = record.placed(order,area)
        return landed
    end
    accept(entry)
    last = entry
    return function() return settled(entry) end
end

-- The assistant has just moved this card in its row.
function record.moved(area, before, card)
    return arranged(area,before,record.agent,card)
end

for button,text in pairs({sort_hand_value='sort 0',sort_hand_suit='sort 1'}) do
    local native = G.FUNCS[button]
    G.FUNCS[button] = function(...)
        local before, mode = {unpack(G.hand.cards)}, G.hand.config.sort
        local result = native(...)
        -- The page tells how the hand is sorted, and the next cards fall into place by it.
        if G.hand.config.sort ~= mode or reordered(before,G.hand.cards) then arranged(G.hand,before,'player',nil,text) end
        return result
    end
end

-- The order changes while the card is still held. Only where it ends up counts.
local drag = Card.drag
function Card:drag(...)
    if not held and self == G.CONTROLLER.dragging.target and self.area and (self.area == G.hand or self.area == G.jokers) then
        held = {card=self,area=self.area,before={unpack(self.area.cards)}}
    end
    return drag(self,...)
end

-- Read a card as it is turned over, before the game can change it.
local flip = Card.flip
function Card:flip(...)
    if self.facing == 'back' then
        for _,entry in ipairs(record.commands) do
            local at = entry.down and entry.down[self]
            if at then
                entry.down[self] = nil
                entry.turned[#entry.turned+1] = {slot=at,card=page.describe(self,true)}
            end
        end
    end
    return flip(self,...)
end

local function unconfirmed() return false end

-- Gives a command of the assistant. Returns what tells when the game has settled it. A click that the game did not
-- take stays unconfirmed, and the second value is true.
function record.commit(click, node)
    local before = last
    actor = record.agent
    click(node)
    actor = 'player'
    local entry = last
    if entry == before then return unconfirmed, true end
    return function() return settled(entry) end
end

-- The newest page whose counts the package has told, and what was accepted since.
local function known()
    local p, since = record.page, {unpack(record.commands)}
    while p and not p.counts do
        if p.command then table.insert(since,1,{n=0,command=p.command,turned=p.turned,loaded=p.loaded}) end
        p = p.before
    end
    return p, since
end

-- Nothing can go on from this page. A command that came out of a saved run goes with it: nobody can vouch for it
-- until the package has counted it.
function record.refused(p)
    p.before, p.counts = nil, nil
    if p.loaded then p.previous = nil end
end

-- The package was replaced. The next page goes on from the last one whose counts are known. Counts that were handed
-- to a new package before and did not get past that table are not tried again: they may be what ended it.
function record.resume()
    local p, since = known()
    if not p or p.tried then
        if p then p.counts = nil end
        if record.page then record.refused(record.page) end
        return
    end
    pages = pages+1
    p.n, p.rows = pages, record.page.rows
    record.page, record.commands = p, since
end

local function standing()
    local rows = {}
    for _,zone in ipairs(zones) do rows[zone] = {unpack(G[zone].cards)} end
    return rows
end

-- What a saved run needs for its counts to go on: the page, its counts and the command accepted since. Nil if the
-- next page would start from empty counts anyway.
function record.kept()
    accepted()
    local p, since = known()
    -- The game saves in the middle of this click, before it counts as accepted, and opens the pack once more when it
    -- goes on with that run. Like all that is done while the assistant is off, it then leads to empty counts.
    if G.action then
        if not JimboPilot.guidance.enabled then return end
        since[#since+1] = pressed or {lost=true}
    end
    local one = since[1]
    if not p or closed or since[2] or one and one.lost or held and reordered(held.before,held.area.cards) then return end
    return p, one
end

-- A run begins, or goes on after page `text` with its `counts` and the `command` accepted since. Without a command
-- the first page has to be the `saved` one.
function record.begin(text, counts, command)
    reset()
    if not text then return end
    pages = pages+1
    record.page = {n=pages,text=text,counts=counts,turned={},rows=standing(),saved=true}
    record.commands[1] = command
end

-- Whether a new page is due before anything else may be counted.
function record.changed()
    return record.commands[1] ~= nil or trying[1] ~= nil
        or record.page ~= nil and not same(record.page.rows.consumeables,G.consumeables.cards)
end

-- Reads the settled table. `after` is the number of the page whose counts go on, through `command` if there was
-- one. `before` is that page itself, until the package has told the counts of this one. Without it the counts start
-- empty, and `reason` tells why:
--   start    the first page of a run, or the first after the assistant joined it
--   closed   something was done while the assistant was off
--   hurried  more than one command since the last page
--   unknown  a change that is none of the commands
function record.read(phase)
    local view, refusal = page.read(phase)
    local before, commands, off = record.page, record.commands, closed
    record.page, record.commands, closed = nil, {}, nil
    if not view then return nil, refusal end
    local one, newest = commands[1], commands[2] or commands[1]
    pages = pages+1
    local p = {n=pages,view=view,text=page.encode(view),rows=standing(),turned={}}
    if newest then p.previous = newest.command elseif before then p.previous = before.previous end
    if not before then p.reason = 'start'
    elseif off then p.reason = 'closed'
    elseif commands[2] then p.reason = 'hurried'
    elseif one and one.lost or not one and not (same(before.rows.hand,p.rows.hand) and same(before.rows.jokers,p.rows.jokers))
        or not one and before.saved and before.text ~= p.text then
        p.reason = 'unknown'
    else
        p.after, p.before, before.saved = before.n, before, nil
        -- Whether `previous` is known from a saved run only.
        p.loaded = (one or before).loaded
        if one then p.command, p.turned = one.command, one.turned end
    end
    record.page = p
    return view
end

function record.update()
    if run ~= G.GAME then return reset() end
    accepted()
    if held and G.CONTROLLER.dragging.target ~= held.card then
        local was = held
        held = nil
        if reordered(was.before,was.area.cards) then arranged(was.area,was.before,'player',was.card) end
    end
    if last then settled(last) end
end

return record
