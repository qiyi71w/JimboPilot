-- What the game saves, when and how often, with the assistant (R-With) or without any trace of it (R-Bare). Both play
-- the same few blinds through the game's own buttons. A run that is there already goes on. tests/saved.py compares.
local dir,fps=os.getenv('HOME')..'/evidence/',tonumber(os.getenv('PROBE_FPS'))
local now=love.timer.getTime
local pilot=JimboPilot
local log=assert(io.open(dir..'timing','w'))
local frame,turn,doing=0,0,'start'
local function note(...)
    log:write(frame,'\t',now())
    for i=1,select('#',...) do log:write('\t',tostring(select(i,...))) end
    log:write('\n'); log:flush()
end
local function save(name,text) local f=assert(io.open(dir..name,'wb')); f:write(text); f:close() end
local function wait(label,test,seconds)
    local t=now()
    while not test() do assert(now()-t<(seconds or 60),'timeout '..label..' '..tostring(G.STATE)); coroutine.yield() end
end
local function frames(n) for _=1,n do coroutine.yield() end end

-- Every value of a saved table on a line of its own, in order.
local function flat(t,at,rows)
    local keys={}
    for k in pairs(t) do keys[#keys+1]=k end
    table.sort(keys,function(a,b) if type(a)==type(b) then return a<b end; return type(a)=='number' end)
    for _,k in ipairs(keys) do
        local v=t[k]
        if type(v)=='table' then flat(v,at..'/'..tostring(k),rows)
        else rows[#rows+1]=('%s/%s=%s'):format(at,tostring(k),type(v)=='number' and ('%.14g'):format(v) or ('%q'):format(tostring(v))) end
    end
    return rows
end
local saves=assert(io.open(dir..'saves.jsonl','w'))
local count=0
local native=save_run
function save_run(...)
    local before=G.culled_table
    native(...)
    local written=G.culled_table~=before
    -- Who asked: the line of the game, past the other layers around this one.
    local from='?'
    for level=2,12 do
        local at=debug.getinfo(level,'Sl')
        if at and (at.source..at.short_src):match('game%.lua') or at and at.short_src:match('button_callbacks') or at and at.short_src:match('card%.lua') then
            from=at.short_src:match('[%w_]+%.lua')..':'..at.currentline; break
        end
    end
    count=count+1
    local row={turn=turn,doing=doing,state=G.STATE,action=G.action and G.action.type or '',from=from,written=written}
    if written then
        local function size(t) local text=STR_PACK(t); return #text,#love.data.compress('string','deflate',text,1) end
        local all=G.culled_table
        row.raw,row.packed=size(all)
        save('save'..count..'.lua',STR_PACK(all)); save('save'..count..'.txt',table.concat(flat(all,'',{}),'\n'))
        local part,name=all.JimboPilot,all.GAME.jimbopilot
        all.JimboPilot,all.GAME.jimbopilot=nil,nil
        row.bareRaw,row.barePacked=size(all)
        all.JimboPilot,all.GAME.jimbopilot=part,name
        row.carries,row.name=part and (part.command or 'page') or '',name or ''
    end
    saves:write(JSON.encode(row),'\n'); saves:flush()
    note('save',count,turn,doing,G.STATE,from,written,row.carries,row.raw,row.packed)
end
-- What goes to the thread that writes the file.
local channel=G.SAVE_MANAGER.channel
G.SAVE_MANAGER.channel={push=function(_,m)
    if m.type=='save_run' then note('written',turn,doing) end
    return channel:push(m)
end}

local function find(box,name)
    local function scan(node)
        if node.config.button==name then return node end
        for _,child in pairs(node.children) do local found=scan(child); if found then return found end end
    end
    return box and not box.REMOVED and scan(box.UIRoot)
end
local function anywhere(name)
    for _,box in ipairs(G.I.UIBOX) do local node=box.states.visible and find(box,name); if node then return node end end
end
local function calm()
    local c=G.CONTROLLER
    if not G.STATE_COMPLETE or c.locked or c.lock_input or (G.GAME.STOP_USE or 0)>0 or G.screenwipe then return false end
    for _,held in pairs(c.locks) do if held then return false end end
    for _,queue in pairs(G.E_MANAGER.queues) do for _,event in ipairs(queue) do if event.blocking then return false end end end
    local s=G.STATES
    return G.STATE==s.SELECTING_HAND and #G.hand.cards>0 and G.buttons or G.STATE==s.BLIND_SELECT and G.blind_select
        or G.STATE==s.ROUND_EVAL and anywhere('cash_out') or G.STATE==s.SHOP and anywhere('toggle_shop')
        or G.booster_pack and G.pack_cards and G.pack_cards.cards and #G.pack_cards.cards>0 and find(G.booster_pack,'skip_booster')
end
local function settled()
    local t,still=now(),0
    while still<12 do
        assert(now()-t<90,'never settled '..tostring(G.STATE))
        still=calm() and still+1 or 0
        -- A lock may hold for no longer than a frame that hides it.
        coroutine.yield()
    end
    -- The assistant gets its page and its counts, as it does when a player thinks for a moment.
    local record=pilot and pilot.record
    if record then
        wait('page',function() return record.page and record.page.view and record.page.counts and not record.changed() end,95)
        note('page',record.page.n,record.page.command,record.page.reason,G.GAME.jimbopilot)
    end
end
local function click(node) assert(node,'no button for '..doing); frames(4); node:click() end
local function raise(card) if not card.highlighted then card.area:add_to_highlighted(card) end; frames(4) end

-- One decision. In the shop: roll, open a pack, leave.
local visits=0
local function decide()
    turn=turn+1
    local s=G.STATES
    if G.STATE==s.BLIND_SELECT then
        visits=0; doing='select'; click(find(G.blind_select_opts[G.GAME.blind_on_deck:lower()],'select_blind'))
    elseif G.STATE==s.SELECTING_HAND then
        doing='play'
        if G.GAME.current_round.hands_played>0 then G.GAME.blind.chips=1 end
        -- Five cards, or the Boss would not count them.
        for i=1,5 do raise(G.hand.cards[i]) end
        click(find(G.buttons,'play_cards_from_highlighted'))
    elseif G.STATE==s.ROUND_EVAL then doing='cash out'; click(anywhere('cash_out'))
    elseif G.STATE==s.SHOP then
        visits=visits+1
        if visits==1 then doing='reroll'; click(anywhere('reroll_shop'))
        elseif visits==2 and G.shop_booster.cards[1] then
            doing='open'; local pack=G.shop_booster.cards[1]; raise(pack); click(find(pack.children.buy_button,'use_card'))
        else doing='leave'; click(anywhere('toggle_shop')) end
    else doing='pass'; click(find(G.booster_pack,'skip_booster')) end
    note('did',turn,doing)
    frames(6)
end

local co=coroutine.create(function()
    wait('menu',function() return G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI end,90); frames(5)
    G.FPS_CAP=fps
    love.window.updateMode(960,540,{fullscreen=false,vsync=0}); love.resize(960,540); frames(8)
    note('client',jit.os,G.VERSION,pilot and 'with' or 'without')
    local path=G.SETTINGS.profile..'/save.jkr'
    local saved=get_compressed(path)
    local first=saved and not G.P_CENTERS.j_throwback.unlocked
    if saved then
        doing='continue'
        -- The game's own reader, without the safeguards that the loader adds to it.
        local plain=assert(loadstring(saved))()
        note('goes on',plain.GAME.jimbopilot,type(plain.JimboPilot),plain.STATE,plain.GAME.round)
        G.FUNCS.start_run(nil,{savetext=STR_UNPACK(saved)})
    else
        local start=Game.start_run
        function Game:start_run(...) start(self,...); Game.start_run=start; G.GAME.dollars=60 end
        G.FUNCS.start_run(nil,{stake=8,seed=os.getenv('PROBE_SEED')})
    end
    wait('run',function() return G.STAGE==G.STAGES.RUN and not G.screenwipe end)
    if first then
        -- To go on with a saved run unlocks a joker the first time. Its card is put up piece by piece.
        wait('unlocked',function() return G.OVERLAY_MENU and find(G.OVERLAY_MENU,'continue_unlock') end); frames(60)
        find(G.OVERLAY_MENU,'continue_unlock'):click()
        wait('closed',function() return not G.OVERLAY_MENU end)
    end
    for _=1,14 do settled(); decide() end
    settled()
    love.graphics.captureScreenshot('end.png'); frames(3)
    -- The pause has the game write what it has saved.
    G.SETTINGS.paused=true; wait('written',function() return not G.FILE_HANDLER.run end); frames(20)
    note('ends',G.STATE,G.GAME.round,G.GAME.dollars,#get_compressed(path))
end)
local update=love.update
function love.update(dt)
    update(dt)
    frame=frame+1
    local ok,err=coroutine.resume(co)
    if not ok or coroutine.status(co)=='dead' then
        save('result',ok and 'ok' or debug.traceback(co,tostring(err)))
        love.event.quit()
    end
end
