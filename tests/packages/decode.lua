-- See decode.py. The mod's own advice, guidance and single step at a table laid out from a recorded page. What stands
-- for the game here only keeps cards, buttons and the few values that show that a click was taken.
local root, cases = ...
local centers = dofile('centers.lua')
local clock = 0
local function none() end
local function yes() return true end

-- The little of the engine that the mod reads.
package.preload.utf8 = function() return {len=function(s) return #s end} end
love = {timer={getTime=function() return clock end}, math={newRandomGenerator=function() return {random=function() return 1 end} end},
    filesystem={read=none,write=yes}, window={hasFocus=yes,isMinimized=none}, mouse={isDown=none}}
SMODS = {load_file=function(name) return loadfile(root..'/JimboPilot/'..name) end, is_eternal=function(card) return card.ability.eternal end}
function localize(x) return type(x) == 'table' and tostring(x.key) or tostring(x) end
format_ui_value = tostring
Controller = {L_cursor_press=none}
Card = {remove_from_area=none, drag=none}
function Card:highlight(on) self.highlighted = on or nil end
function Card:flip() self.facing, self.sprite_facing = 'front', 'front' end
function Card:can_sell_card() return not self.ability.eternal end
function Card:can_use_consumeable(_, skip) return skip or not self.ability.consumeable.max_highlighted or #G.hand.highlighted > 0 end
function Card:click()
    local area = self.area
    if self.highlighted then
        for i,card in ipairs(area.highlighted) do if card == self then table.remove(area.highlighted,i) end end
        self:highlight(false)
    else
        if #area.highlighted >= area.config.highlighted_limit then area.highlighted[1]:click() end
        area.highlighted[#area.highlighted+1] = self
        self:highlight(true)
    end
    self.children.use_button = self.highlighted and self.held and self.held() or nil
end

local function names(list) local out = {}; for name in list:gmatch('%S+') do out[name] = name end; return out end
local function can() return {can=true} end
local function element(config, children)
    local node = {config=config or {}, children=children or {}, states={visible=true,click=can(),collide=can(),drag=can()},
        VT={x=0,y=0,w=1,h=1}, T={x=0,y=0,w=1,h=1}}
    function node:click() G.FUNCS[self.config.button](self) end
    return node
end
local function box(parent, nodes, config)
    local b = element(config)
    b.UIRoot, b.parent = element(nil,nodes), parent
    b.alignment, b.velocity, b.get_UIE_by_ID = {offset={x=0,y=0},prev_offset={y=0}}, {y=0}, none
    local function own(node) node.UIBox = b; for _,child in pairs(node.children) do own(child) end end
    own(b.UIRoot)
    return b
end

local function row(kind, limit, highlighted)
    local area = element()
    area.cards, area.highlighted = {}, {}
    area.config = {type=kind,card_limit=limit,highlighted_limit=highlighted}
    area.can_highlight, area.unhighlight_all = yes, none
    function area:set_ranks() for i,card in ipairs(self.cards) do card.rank = i end end
    function area:align_cards() for i,card in ipairs(self.cards) do card.T.x, card.VT.x = i, i end end
    return area
end
local function lay(area, faces, hidden)
    local unseen = 0
    for i,face in ipairs(faces) do
        local card = setmetatable(element(),{__index=Card})
        card.click = nil
        local down = face.unknown
        if down then
            unseen = unseen+1
            face = hidden and hidden[unseen] or {key='c_base',ability={set='Default'},rank=2,suit='Spades'}
        end
        card.facing, card.sprite_facing = down and 'back' or 'front', down and 'back' or 'front'
        card.config.center = {key=face.key,set=face.ability.set}
        card.ability = {set=face.ability.set,card_limit=face.edition == 'negative' and 1 or 0,extra_slots_used=0,eternal=face.ability.eternal or nil,
            perishable=face.ability.perishable or nil,rental=face.ability.rental or nil,perish_tally=face.ability.perish_tally,
            forced_selection=face.forced_selection or nil,extra=face.key:match('^p_') and 3 or nil,choose=1}
        if centers[face.key] then
            card.ability.consumeable = setmetatable({},{__index=centers[face.key]})
            card.ability.extra = centers[face.key].extra
            local most = card.ability.consumeable.max_highlighted
            card.ability.consumeable.mod_num = most and math.min(5,most)
        end
        card.base = face.rank and {value=face.rank,suit=face.suit,id=face.rank}
        card.edition, card.seal, card.debuff = face.edition and {key=face.edition,type=face.edition}, face.seal, face.debuff
        card.cost, card.sell_cost, card.area, card.pinch = face.cost, face.sell_cost, area, {}
        area.cards[i] = card
        if face.highlighted then area.highlighted[face.highlighted] = card; card.highlighted = true end
    end
    area:set_ranks(); area:align_cards()
    return area
end
local function gate(card, func, button, id) return element({func=func,button=button,id=id,ref_table=card,one_press=true}) end

-- The table of a page, with every button in its own box.
local function set(view)
    local g = {round=view.round,dollars=view.dollars,bankrupt_at=view.bankrupt_at,blind_on_deck=view.blind_on_deck,skips=view.skips,
        chips=view.chips,rental_rate=view.rental_rate,ecto_minus=view.ecto_minus,last_tarot_planet=view.last_tarot_planet,
        pack_choices=view.pack_choices or 0,hands_played=0,unused_discards=0,tags={},consumeable_usage={},used_vouchers={},modifiers={},
        starting_params={play_limit=5,discard_limit=5,ante_scaling=1},facing_blind=false,
        blind={chips=view.blind.chips,config={blind={key=view.blind.name}},disabled=view.blind.disabled},
        round_scores={cards_played={amt=0},cards_discarded={amt=0},cards_purchased={amt=0},times_rerolled={amt=0}},
        current_round={hands_left=view.hands_left,discards_left=view.discards_left,discards_used=0,hands_played=0,
            reroll_cost=view.reroll_cost,dollars=view.round_dollars},
        round_resets={ante=view.ante,blind_ante=view.ante,blind_states=view.blind_states,blind_choices=view.blind_choices,
            blind_tags=view.blind_tags,boss_rerolled=view.boss_rerolled}}
    for _,key in ipairs(view.used_vouchers) do g.used_vouchers[key] = true end
    G.GAME, G.STATE = g, view.state
    G.CONTROLLER.locks, G.E_MANAGER = {}, {queues={}}
    G.hand = lay(row('hand',view.hand_limit,5),view.hand)
    G.hand.config.sort = view.sort_mode
    G.jokers = lay(row('joker',view.joker_limit,1),view.jokers,view.hidden_jokers)
    G.consumeables = lay(row('joker',view.consumable_limit,1),view.consumables)
    G.play, G.deck = row('play',5,0), row('deck',52,0)
    for _,card in ipairs(G.jokers.cards) do card.held = function() return box(card,{gate(card,'can_sell_card','sell_card')}) end end
    for _,card in ipairs(G.consumeables.cards) do
        card.held = function() return box(card,{gate(card,'can_sell_card','sell_card'),gate(card,'can_use_consumeable','use_card')}) end
    end
    G.shop, G.booster_pack, G.pack_cards, G.round_eval, G.blind_select, G.blind_select_opts, G.blind_prompt_box = nil, nil, nil, nil, nil, nil, nil
    G.shop_jokers, G.shop_vouchers, G.shop_booster, G.I = nil, nil, nil, {UIBOX={}}
    G.buttons = box(nil,{element{id='play_button',func='can_play',button='play_cards_from_highlighted'},
        element{id='discard_button',func='can_discard',button='discard_cards_from_highlighted'}})
    if view.state == 'SHOP' then
        G.shop = box(nil,{element{id='next_round_button',button='toggle_shop'},element{func='can_reroll',button='reroll_shop'}})
        G.shop_jokers = lay(row('shop',2,1),view.shop_jokers)
        G.shop_vouchers = lay(row('shop',1,1),view.shop_vouchers)
        G.shop_booster = lay(row('shop',2,1),view.shop_booster)
        for _,card in ipairs(G.shop_jokers.cards) do
            card.children.buy_button = box(card,{gate(card,'can_buy','buy_from_shop')})
            if card.ability.consumeable then card.children.buy_and_use_button = box(card,{gate(card,'can_buy_and_use','buy_from_shop','buy_and_use')}) end
        end
        for _,card in ipairs(G.shop_vouchers.cards) do card.children.buy_button = box(card,{gate(card,'can_redeem','use_card')}) end
        for _,card in ipairs(G.shop_booster.cards) do card.children.buy_button = box(card,{gate(card,'can_open','use_card')}) end
    elseif view.pack_choices then
        G.booster_pack = box(nil,{element{func='can_skip_booster',button='skip_booster'}})
        G.pack_cards = lay(row('consumeable',5,1),view.pack_cards)
        for _,card in ipairs(G.pack_cards.cards) do
            card.held = function() return box(card,{gate(card,card.ability.consumeable and 'can_use_consumeable' or 'can_select_card','use_card')}) end
        end
    elseif view.state == 'BLIND_SELECT' then
        G.blind_select, G.blind_select_opts = element(), {}
        local name = view.blind_on_deck
        local holder = element()
        holder.UIBox = G.blind_select
        local nodes = {element{id='select_blind_button',button='select_blind',one_press=true,ref_table=G.P_BLINDS[view.blind_choices[name]]}}
        if name ~= 'Boss' then
            local tag = {key=view.blind_tags[name],ability={},config={}}
            nodes[2] = element({id='tag_container',ref_table=tag},{element{button='skip_blind',one_press=true,ref_table=tag}})
        end
        holder.config.object = box(holder,nodes)
        G.blind_select_opts[name:lower()] = holder.config.object
        G.blind_select_opts.boss = G.blind_select_opts.boss or box(nil,{},{})
        if g.used_vouchers.v_directors_cut or g.used_vouchers.v_retcon then
            G.blind_prompt_box = box(nil,{element{func='reroll_boss_button',button='reroll_boss'}})
        end
    elseif view.state == 'ROUND_EVAL' then
        G.round_eval = element()
        local b = box(nil,{element{id='cash_out_button',button='cash_out',one_press=true}})
        b.config.major = G.round_eval
        G.I.UIBOX[1] = b
    end
end

G = {STAGE='RUN',STAGES={RUN='RUN'},STATES=names('BLIND_SELECT SELECTING_HAND ROUND_EVAL SHOP GAME_OVER TAROT_PACK PLANET_PACK '
    ..'SPECTRAL_PACK STANDARD_PACK BUFFOON_PACK'),SETTINGS={profile=1},TIMERS={REAL=1},FUNCS={},
    P_BLINDS=setmetatable({},{__index=function(t,key) t[key] = {dollars=3,mult=1}; return t[key] end}),
    CONTROLLER={locks={},dragging={},cursor_down={},held_keys={},HID={}}}
G.GAME = {}
local F = G.FUNCS
local function taken(node) local card = node.config.ref_table; card.area = nil end
function F.play_cards_from_highlighted() local s = G.GAME.round_scores.cards_played; s.amt = s.amt+#G.hand.highlighted end
function F.discard_cards_from_highlighted() local s = G.GAME.round_scores.cards_discarded; s.amt = s.amt+#G.hand.highlighted end
function F.select_blind() G.GAME.round = G.GAME.round+1 end
function F.skip_blind() G.GAME.skips = G.GAME.skips+1 end
function F.cash_out(node) node.config.button = nil end
function F.reroll_shop() G.CONTROLLER.locks.shop_reroll = true end
function F.toggle_shop() G.CONTROLLER.locks.toggle_shop = true end
function F.reroll_boss() G.CONTROLLER.locks.boss_reroll, G.GAME.round_resets.boss_rerolled = true, true end
function F.skip_booster() G.GAME.STOP_USE = 1 end
function F.sell_card() G.CONTROLLER.locks.selling_card = true end
F.use_card, F.buy_from_shop = taken, taken
F.sort_hand_value, F.sort_hand_suit = none, none

JSON = dofile('json.lua')
local function file(name) return assert(loadfile(root..'/JimboPilot/'..name)) end
local speed = {playing=yes,visible=yes,idle=yes,ready=yes,restore=none}
local environment = {supported=true}
local scene = file('scene.lua')(speed)
local record, commands, view = scene.record, {}, nil
function scene.page.read() return view end
local guidance = file('guidance.lua')(scene,speed,environment)
JimboPilot = {guidance=guidance,auto={running=none,stop=none}}
JimboPilot.step = file('step.lua')(guidance,speed,record)
local step = JimboPilot.step
-- The package says what was recorded, in the recorded names.
local answer, hear
local service = {protocol=1,onMessage=function(f) hear = f end,onFault=none,member=function() return '{}' end}
local waiting = {}
function service.send(line) waiting[#waiting+1] = JSON.decode(line) end
local advice = file('advice.lua')(guidance,service,scene.page,record)
guidance.setSource(advice.request,none,advice.follow)
local function speak()
    while waiting[1] do
        local m = table.remove(waiting,1)
        if m.op == 'page' then hear({event='page',game=m.game,n=m.n,counts={}},'')
        elseif answer then hear({event='immediate',game=m.game,point=m.point,id=m.id,action=answer},'') end
    end
end
local read = record.read
function record.read(...)
    for _,entry in ipairs(record.commands) do commands[#commands+1] = entry.command end
    return read(...)
end

local done, failed = 0, {}
local function frame()
    clock = clock+.2
    G.TIMERS.REAL = clock
    record.update(); guidance.update(); speak(); step.update()
end

-- Cards are moved by hand, at some point of an answer that moves cards first. Whatever is given to the game after that
-- has to find the rows in the advised order. The answer is given once, so another table is left without advice.
local function put(row, from, to)
    table.insert(row.cards,to,table.remove(row.cards,from))
    row:set_ranks(); row:align_cards()
end
local function advised(wanted)
    local rows = {joker={unpack(G.jokers.cards)},hand={unpack(G.hand.cards)}}
    for _,command in ipairs(wanted) do
        local name, from, to = command:match('^move_(%a+) (%d+) (%d+)$')
        if name then table.insert(rows[name],to+1,table.remove(rows[name],from+1)) end
    end
    return function()
        for i,card in ipairs(rows.joker) do if G.jokers.cards[i] ~= card then return false end end
        for i,card in ipairs(rows.hand) do if G.hand.cards[i] ~= card then return false end end
        return true
    end
end
local function settle() for _=1,4 do frame() end end
local strays = {}
-- Nothing else is done to the rows.
local function finish(right)
    local sent = record.sent
    if guidance.plan() then assert(step.start(), 'not granted') end
    for _=1,200 do
        frame()
        if record.sent ~= sent then assert(right(), 'given to the game in another order'); return true end
        if not step.status and not guidance.plan() then return false end
    end
end
-- The first move is made, taken back, and then a single step is asked for.
function strays.undone(right)
    local m = guidance.plan().moves
    local card, from, to = m.card, m.from, m.to
    put(card.area,from,to); settle()
    put(card.area,to,from); settle()
    assert(guidance.plan() and finish(right), 'not carried out')
end
-- All moves are made by hand. Then the row is turned around.
local function byHand()
    for _=1,40 do
        local m = guidance.plan().moves
        if m.done then return end
        put(m.card.area,m.from,m.to); settle()
    end
    error('the moves did not end')
end
function strays.byHand(right) byHand(); assert(right() and finish(right), 'not carried out') end
function strays.scattered(right)
    local row = guidance.plan().moves.card.area
    byHand()
    for i=1,math.floor(#row.cards/2) do row.cards[i], row.cards[#row.cards+1-i] = row.cards[#row.cards+1-i], row.cards[i] end
    row:set_ranks(); row:align_cards()
    settle()
    local plan = guidance.plan()
    assert(not guidance.target() and (not plan or not plan.moves.done), 'the action is still shown')
    finish(right)
end
-- A single step has made all the moves and has picked or dropped the first card of the rest.
function strays.late(right)
    local row = guidance.plan().moves.card.area
    local sent, clicks, click = record.sent, 0, Card.click
    function Card:click() clicks = clicks+1; click(self) end
    assert(step.start(), 'not granted')
    for _=1,200 do
        frame()
        if clicks > 0 or record.sent ~= sent then break end
    end
    Card.click = click
    assert(right() and record.sent == sent and step.status == '单步执行', 'no time left')
    row.cards[1], row.cards[2] = row.cards[2], row.cards[1]
    row:set_ranks(); row:align_cards()
    frame()
    assert(step.status ~= '单步执行', 'the grant outlived the order')
    for _=1,40 do frame() end
    assert(record.sent == sent, 'given to the game in another order')
end
-- A list of moves with a hole in it is no list, wherever the hole is. The same card may well be moved twice.
function strays.holed()
    local area = guidance.plan().moves.card.area == G.hand and 'hand' or 'jokers'
    for hole=0,3 do
        local taken
        guidance.setSource(function(_,reply)
            local moves = {}
            for i=1,4 do moves[i] = {area=area,card=1,to=i%2+1} end
            moves[hole] = nil
            taken = reply{protocol=1,revision=1,action={kind='reorder',moves=moves}}
        end)
        settle()
        assert(taken == (hole == 0), 'a list without its step '..hole..' came to '..tostring(taken))
        assert((guidance.plan() ~= nil) == (hole == 0))
    end
end

for line in io.lines(cases) do
    local case = JSON.decode(line)
    view, answer, commands = case.view, case.action, {}
    if case.stray then guidance.setSource(advice.request,none,advice.follow) end
    set(view)
    local ok, err = pcall(function()
        for _=1,4 do frame() end
        local plan = guidance.plan()
        assert(plan, 'no plan: '..tostring(guidance.status)..' '..tostring(guidance.reason))
        -- A card that lies face down shows no price.
        if plan.card and plan.card.facing == 'back' then assert(not plan.label:find('$',1,true) and not plan.price and not plan.terms) end
        if case.stray then
            answer = nil
            return strays[case.stray](advised(case.commands))
        end
        assert(step.start(), 'not granted')
        local sent = record.sent
        for _=1,200 do
            frame()
            if record.sent ~= sent or not step.status then break end
        end
        for _,entry in ipairs(record.commands) do commands[#commands+1] = entry.command end
        local got, want = table.concat(commands,', '), table.concat(case.commands,', ')
        assert(got == want, 'did '..got..' instead of '..want..' '..tostring(guidance.status))
    end)
    if ok then done = done+1 else failed[#failed+1] = case.name..': '..tostring(err) end
end
local out = assert(io.open('result.json','w'))
out:write(JSON.encode{done=done,failed=failed}); out:close()
