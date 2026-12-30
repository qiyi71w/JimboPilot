-- Trace only. No diagnostic values are returned to the route selector.
local dir=...
local out=assert(io.open(dir..'trace','w'))
local line,active,offset,waits=0,false,0,0
local function val(x)
    if type(x)=='number' then return ('%.17g'):format(x) end
    if type(x)=='table' then return x.sort_id and '@'..(x.sort_id-offset) or x.key or x.name or '{}' end
    if type(x)=='function' then return 'callback' end
    return tostring(x)
end
local function flat(t,depth)
    local keys,res={},{}
    for k,v in pairs(t or {}) do
        if type(k)~='table' and type(v)~='function' then keys[#keys+1]=k end
    end
    table.sort(keys,function(a,b) return tostring(a)<tostring(b) end)
    for _,k in ipairs(keys) do
        local v=t[k]
        res[#res+1]=tostring(k)..'='..(type(v)=='table' and depth>0 and not v.sort_id and flat(v,depth-1) or val(v))
    end
    return '{'..table.concat(res,',')..'}'
end
local function emit(...)
    if not active then return end
    local row={}
    for i=1,select('#',...) do row[i]=val(select(i,...)) end
    local text=table.concat(row,'|'):gsub('\n','\\n')
    line=line+1
    out:write(text,'\n')
end
local areas={'hand','deck','play','discard','jokers','consumeables','shop_jokers','shop_booster','shop_vouchers','pack_cards'}
local function area(a)
    if not a then return '-' end
    for _,n in ipairs(areas) do if a==G[n] then return n end end
    return a.config and a.config.type or '?'
end
local function ids(t)
    local r={}; for i,c in ipairs(t or {}) do r[i]=val(c) end; return table.concat(r,',')
end
local function origin(f)
    local inf=debug.getinfo(f,'S'); return inf.short_src:match('([^/]+)$')..':'..inf.linedefined
end
local function pending()
    local r={}
    for q,events in pairs(G.E_MANAGER.queues) do
        if #events>0 then
            local a={}; for i,e in ipairs(events) do a[i]=origin(e.func)..':'..e.trigger end
            r[q]=table.concat(a,',')
        end
    end
    return flat(r,0)
end
local function snapshot(i,name,allowed)
    local g=G.GAME; local r=g.round_resets; local c=g.current_round; local b=g.blind
    emit('boundary',i,name,G.STATE,g.round,r.ante,g.blind_on_deck,g.won,g.win_notified,g.skips,g.chips,g.dollars,g.bankrupt_at,allowed)
    emit('blind',b and b.name,b and b.chips,b and b.disabled,b and b.in_blind,flat(r.blind_states,0),flat(r.blind_tags,0),flat(r.blind_choices,0))
    emit('round',c.hands_left,c.discards_left,c.hands_played,c.discards_used,c.dollars,c.reroll_cost,c.jokers_purchased,g.pack_choices,g.consumeable_buffer,g.joker_buffer,g.STOP_USE,flat(g.round_bonus,1),flat(g.used_vouchers,0))
    emit('rng',flat(g.pseudorandom,0)); emit('pending',pending()); emit('playing',ids(G.playing_cards)); emit('waits',waits)
    for _,t in ipairs(g.tags) do emit('tag',t.key,t.triggered,flat(t.ability,1)) end
    emit('hands',flat(g.hands,1))
    for _,n in ipairs(areas) do
        local a=G[n]
        if a and not a.cards then
            emit('removed',n)
        elseif a then
            emit('area',n,#a.cards,a.config.card_limit,a.config.highlighted_limit,ids(a.highlighted))
            for _,x in ipairs(a.cards) do
                emit('card',x,x.config.center.key,x.base.suit,x.base.value,x.seal,x.debuff,x.facing,x.cost,x.sell_cost,x.added_to_deck,flat(x.edition,1),flat(x.ability,2))
            end
        end
    end
    out:flush()
end
local function hook(obj,k,before,after)
    local old=assert(obj[k],k)
    obj[k]=function(...)
        if not active then return old(...) end
        if before then before(...) end
        if not after then return old(...) end
        local function finish(...) after(...); return ... end
        return finish(old(...))
    end
end
local function setup()
    local rawElement=pseudorandom_element
    for _,k in ipairs({'pseudoseed','pseudorandom','pseudorandom_element','pseudoshuffle','get_pack'}) do
        hook(_G,k,function(a,b,c) emit(k,type(a)=='table' and #a or a,b,c) end,function(a,b) emit('return.'..k,a,b) end)
    end
    local element=pseudorandom_element
    local visual=assert(io.open(dir..'visual','w'))
    local locks=assert(io.open(dir..'controls','w'))
    local cosmetic=false
    function pseudorandom_element(t,seed,...)
        if active and not seed then
            local info=debug.getinfo(2,'Sl')
            local source=info.short_src..':'..info.currentline
            if source:find('particles.lua',1,true) or source:find('moveable.lua:258',1,true) or source:find('button_callbacks.lua:3114',1,true) then
                cosmetic=true
                local x,k=rawElement(t,seed,...)
                cosmetic=false; visual:write(source,'|',val(k),'\n'); return x,k
            end
            emit('unseeded',source)
        end
        return element(t,seed,...)
    end
    local random=math.random
    math.random=function(...)
        local r=random(...)
        if active and not cosmetic then
            local s=debug.getinfo(2,'Sl')
            if s and (s.short_src:find('misc_functions.lua',1,true) or s.short_src:find('overrides.lua',1,true) and s.currentline==2429 or s.short_src:find('tag.lua',1,true) and (s.currentline==232 or s.currentline==247) or s.short_src:find('card.lua',1,true) and s.currentline==1161) then
                local a,b=...; emit('random',s.currentline,a,b,r)
            end
        end
        return r
    end
    hook(SMODS,'pseudorandom_probability',function(o,s,a,b,key) emit('chance',o,s,a,b,key) end,function(r) emit('chance.result',r) end)
    hook(CardArea,'shuffle',function(a,s) emit('shuffle',area(a),s,ids(a.cards)) end)
    for _,k in ipairs({'emplace','remove_card','change_size'}) do hook(CardArea,k,function(a,c,p) emit(k,area(a),c,p) end) end
    for _,k in ipairs({'set_seal','set_edition','change_suit','set_base','set_ability','add_to_deck','remove_from_deck','sell_card','use_consumeable','open'}) do
        hook(Card,k,function(c,x) emit(k,c,c.config.center and c.config.center.key,x) end)
    end
    for _,k in ipairs({'set_blind','debuff_hand','modify_hand','press_play','drawn_to_hand','defeat'}) do
        hook(Blind,k,function(b,x) emit('blind.'..k,b.name,x) end,function(a,b,c) emit('blind.result',a,b,c) end)
    end
    for _,k in ipairs({'mod_chips','mod_mult','ease_dollars','ease_hands_played','ease_discard','ease_ante','end_round','win_game','new_round'}) do
        hook(_G,k,function(x) emit(k,x) end,function(x) emit('return.'..k,x) end)
    end
    for _,k in ipairs({'evaluate_play','evaluate_round','cash_out','play_cards_from_highlighted','discard_cards_from_highlighted','select_blind','skip_blind','reroll_shop','toggle_shop','use_card','buy_from_shop','skip_booster','sell_card'}) do
        hook(G.FUNCS,k,function(e) emit('call',k,type(e)=='table' and e.config and e.config.ref_table) end)
    end
    hook(_G,'add_round_eval_row',function(t) emit('reward',t.name,t.dollars,t.bonus,t.card) end)
    local score=SMODS.calculate_round_score
    function SMODS.calculate_round_score(flames)
        local x=score(flames)
        if not flames then emit('score',x) end
        return x
    end
    hook(SMODS,'calculate_individual_effect',function(e,c,k,v,ed) emit('effect',e.card or e.focus,c,k,v,ed) end,function(x) emit('effect.result',x,hand_chips,mult) end)
    local function context(label,c,t)
        local fields={}
        for k,v in pairs(t) do if type(v)~='table' then fields[k]=v end end
        emit(label,c,area(t.cardarea),t.other_card,t.card,t.debuff_card,t.blueprint_card,ids(t.scoring_hand),ids(t.full_hand),flat(fields,0))
    end
    hook(SMODS,'calculate_context',function(t) context('context',nil,t) end,function(x) emit('flags',flat(x,1)) end)
    hook(_G,'eval_card',function(c,t) context('eval',c,t) end,function(v) if v and next(v) then emit('eval.result',flat(v,2)) end end)
    hook(SMODS,'calculate_repetitions',function(c,t) context('repeat',c,t) end)
    hook(SMODS,'score_card',function(c,t) context('score_card',c,t) end)
    hook(Tag,'apply_to_run',function(t,c) emit('apply_tag',t.key,c.type) end,function(v) emit('tag.result',v) end)
    -- Pinned Lovely dump: particle fades, audio, HUD offset and dissolve interpolation only.
    -- Keep hover unlock (2548), actual removal (2484) and blind reset (361) in order.
    local presentation={['blind.lua:327']=true,['blind.lua:333']=true,['blind.lua:346']=true,['blind.lua:352']=true,
        ['card.lua:2460']=true,['card.lua:2465']=true,['card.lua:2478']=true,
        ['card.lua:2522']=true,['card.lua:2533']=true,['card.lua:2542']=true}
    local handle=Event.handle
    function Event:handle(result)
        local done=self.complete
        handle(self,result)
        if active and self.blocking and not done and result.completed then
            local src=origin(self.func)
            if src=='card.lua:2548' or src=='button_callbacks.lua:2291' or src=='button_callbacks.lua:2294' or src=='card.lua:2484' then
                locks:write(line+1,' ',src,' state=',G.STATE,' use=',tostring(G.CONTROLLER.locks.use),
                    ' locked=',tostring(G.CONTROLLER.locked),' stop=',G.GAME.STOP_USE or 0,'\n')
                locks:flush()
            end
            if src=='common_events.lua:366' then waits=waits+1
            elseif presentation[src] then visual:write(line,'|',src,'\n')
            else emit('callback',self.trigger,src) end
        end
    end
end
return {setup=setup,emit=emit,snapshot=snapshot,pending=pending,ids=ids,
    start=function() offset=G.playing_cards[1].sort_id; active=true end,
    finish=function() out:close() end}
