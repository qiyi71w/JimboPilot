-- See results.py. Runs the mod's own results.lua and tally.lua over files that are kept in memory, with a game that
-- does no more than begin and end runs. Each launch loads the module anew, as a new client would.
local root, part, input, output = ...
JSON = dofile(input..'/json.lua')
package.preload.utf8 = function() return {len=function(text) return not text:find('[\254\255]') and #text or nil end} end
local function encode(value)
    if type(value) ~= 'table' then return JSON.encode(value) end
    local row = {}
    if value[1] ~= nil or next(value) == nil then
        for i,item in ipairs(value) do row[i] = encode(item) end
        return '['..table.concat(row,',')..']'
    end
    for key in pairs(value) do row[#row+1] = key end
    table.sort(row)
    for i,key in ipairs(row) do row[i] = JSON.encode(key)..':'..encode(value[key]) end
    return '{'..table.concat(row,',')..'}'
end

-- `left`: how many more bytes reach the disk before the client is gone. `full`: nothing can be written, or not to the
-- one file named.
local files, left, full, clock = {}, nil, false, 0
local disk = {}
function disk.read(path) return files[path] end
function disk.getInfo(path) return files[path] and {type='file'} end
function disk.createDirectory() return true end
function disk.remove(path)
    if left == 0 then error('gone',0) end
    files[path] = nil
    return true
end
function disk.append(path, text)
    if full == true or full == path then return nil, 'no space' end
    if left and left < #text then
        files[path] = (files[path] or '')..text:sub(1,left)
        left = 0
        error('gone',0)
    end
    if left then left = left-#text end
    files[path] = (files[path] or '')..text
    return true
end
function disk.getDirectoryItems(folder)
    local names = {}
    for path in pairs(files) do names[#names+1] = path:match('^'..folder..'/(.+)$') end
    table.sort(names)
    return names
end
love = {timer={getTime=function() return clock end},filesystem=disk}
-- The saved game of a profile, as text. `false` stands for a file that cannot be read.
local saves = {}
local info = disk.getInfo
function disk.getInfo(path)
    local profile = path:match('^(%d)/save%.jkr$')
    if profile then return saves[tonumber(profile)] ~= nil and {type='file'} or nil end
    return info(path)
end
function get_compressed(path) return saves[tonumber(path:match('^%d'))] or nil end

local tally = assert(loadfile(root..'/tally.lua'))()
local results, command, guidance, advice, service
local STAGES, STATES = {RUN=1,MENU=2}, {PLAY=1,GAME_OVER=2}
local function launch(profile)
    love.quit, clock = nil, clock+1000
    Game = {start_run=function(_,args)
        local name = args.name
        G.STAGE, G.STATE = STAGES.RUN, STATES.PLAY
        G.GAME = {jimbopilot=name,stake=8,round=1,win_ante=8,round_resets={ante=1},round_scores={hand={amt=0}},challenge=args.challenge,
            win_notified=args.won,selected_back={effect={center={key='b_red'}}},pseudorandom={seed='SEED'},blind={config={blind={key='bl_hook'}}}}
    end}
    G = {SETTINGS={profile=profile or 1},STAGES=STAGES,STATES=STATES,STAGE=STAGES.MENU,STATE=0,GAME={}}
    guidance, advice, service = {enabled=true}, {strategy='fast'}, {identity={package='p',engine='e',sha256='s'}}
    results = assert(loadfile(root..'/results.lua'))({onAccept=function(f) command = f end},guidance,advice,service,{supported=true},encode)
    results.update()
end
local function frames(n) for _=1,n or 1 do clock = clock+1/60; results.update() end end
local function save(id) saves[G and G.SETTINGS.profile or 1] = 'return {["GAME"]={["jimbopilot"]="'..id..'",},}' end
local function start(id, args)
    args = args or {}
    args.name = id
    Game:start_run(args)
    frames(2)
end
local function go(id) start(id,{savetext={}}) end
local function act(by, text) command({by=by or 'player',command=text or 'play 1'}); frames() end
local function lose() G.STATE = STATES.GAME_OVER; frames(); saves[G.SETTINGS.profile] = nil end
local function win() G.GAME.win_notified = true; frames() end
local function menu() G.STAGE = STAGES.MENU; G.GAME = {}; frames() end
local function id(n) return ('%016x'):format(n) end
-- `started won lost broken` of the profile in use, then the newest entry.
local function state()
    local rows, lost = results.entries()
    local s = tally.sum(rows)
    return ('%d %d %d %d'):format(s.started,s.won,s.lost,s.broken), rows[#rows], lost
end
local function expect(label, wanted)
    local got, one, lost = state()
    assert(got == wanted,label..': '..got..', not '..wanted)
    return one, lost
end
local function fresh() files, saves, left, full = {}, {}, nil, false; launch() end

local parts = {}

-- Entries and filters from results.py. The sums go back to be compared.
function parts.sums()
    local function text(path) local f = assert(io.open(path,'rb')); local s = f:read('*a'); f:close(); return s end
    local began = os.clock()
    for name in text(input..'/names'):gmatch('%S+') do files['JimboPilot/records/'..name] = text(input..'/'..name) end
    save(id(tonumber(text(input..'/open'))))
    launch()
    local rows, lost = results.entries()
    for _,one in ipairs(rows) do one.here = one.seed == 'HERE' end
    print(#rows..' entries, '..lost..' lines passed over, read in '..('%.3f s'):format(os.clock()-began))
    local out = assert(io.open(output,'w'))
    for line in text(input..'/filters'):gmatch('[^\n]+') do
        local s = tally.sum(tally.select(rows,JSON.decode(line)))
        out:write(table.concat({s.started,s.won,s.lost,s.broken,s.rate and ('%.6f'):format(s.rate) or '-',s.wins,s.mostWins,s.losses,s.mostLosses},' '),'\n')
    end
    out:close()
end

-- Every way for a run to end, once each.
function parts.rules()
    fresh(); start(id(1)); act('step'); lose(); frames(5)
    local one = expect('lost','1 0 1 0'); assert(one.blind == 'bl_hook' and tally.kind(one) == 'auto' and not one.left)
    launch(); expect('after a launch','1 0 1 0')
    -- The same run once more from a copy of its saved game.
    go(id(1)); act(); win(); expect('played again','1 0 1 0')

    fresh(); start(id(1)); act('step'); G.GAME.round_resets.ante = 8; win()
    one = expect('won','1 1 0 0'); assert(one.ante == 8)
    G.GAME.round_resets.ante = 9; act(); lose(); expect('lost afterwards','1 1 0 0')
    launch(); start(id(2)); one = expect('next run','2 1 0 0'); assert(one.id == id(2))

    -- Given up: restarted at once, or from the menu, or in a later launch.
    fresh(); start(id(1)); act(); start(id(2)); save(id(2)); expect('restarted','2 0 1 0'); assert(results.entries()[1].left)
    menu(); start(id(3)); save(id(3)); expect('new run from the menu','3 0 2 0')
    launch(); expect('still there','3 0 2 0'); start(id(4)); expect('new run after a launch','4 0 3 0')
    -- A challenge takes the same place, and is no entry itself.
    start(id(5),{challenge='c'}); act(); lose(); expect('challenge','4 0 4 0')

    -- The client ends by force.
    fresh(); start(id(1)); act('step'); save(id(1)); act('step'); launch(); expect('still open','1 0 0 0')
    go(id(1)); act('step'); one = expect('goes on','1 0 0 0'); assert(one.made.step == 3 and one.decisions == 3)
    act('player'); launch(); go(id(1)); act('step'); lose(); one = expect('ends','1 0 1 0')
    assert(tally.kind(one) == 'mixed' and one.made.step == 4 and one.made.player == 1)
    fresh(); start(id(1)); act(); launch(); one = expect('no saved game','1 0 0 1'); start(id(2)); expect('then a new run','2 0 0 1')
    fresh(); start(id(1)); act(); save(id(9)); launch(); expect('another saved game','1 0 0 1')
    fresh(); start(id(1)); act(); saves[1] = false; launch(); expect('saved game cannot be read','1 0 0 0')
    start(id(2)); expect('and is replaced','2 0 0 1')

    -- Who played.
    fresh(); start(id(1)); act('player'); act('player','move_hand 0 1'); one = expect('by hand','1 0 0 0')
    assert(tally.kind(one) == 'manual' and one.made.player == 2 and one.decisions == 1)
    act('step'); assert(tally.kind(one) == 'mixed')
    fresh(); guidance.enabled = false; start(id(1)); act('player'); expect('never on','0 0 0 0')
    guidance.enabled = true; frames(); act('step'); one = expect('turned on late','1 0 0 0'); assert(tally.kind(one) == 'mixed' and not one.joined)
    fresh(); guidance.enabled = false; start(id(1)); act('player'); save(id(1)); launch(); go(id(1)); act('step')
    one = expect('turned on in a later launch','1 0 0 0'); assert(tally.kind(one) == 'mixed' and one.joined)
    fresh(); guidance.enabled = false; start(id(1)); lose(); guidance.enabled = true; frames(); expect('turned on too late','0 0 0 0')

    -- What stood behind the decisions: counted once for each, and never guessed.
    fresh(); start(id(1)); advice.point = {strategy='balanced',rollout=true,seconds=1.5}; act('step'); act('step')
    advice.point = {strategy='balanced',rollout=false,seconds=.5}; act('step','move_hand 0 1'); act('step')
    one = expect('decisions','1 0 0 0')
    assert(one.decisions == 3 and one.rollouts == 1 and one.timed == 2 and one.waited == 2 and #one.packages == 1)
    assert(one.strategies.balanced == 2 and one.strategies.fast == 1 and tally.strategy(one) == 'mixed')
    service.identity = {package='p',engine='e2',sha256='s'}; advice.point = {strategy='fast',rollout=false}; act('step')
    assert(#one.packages == 2 and one.timed == 2 and tally.package(one) == 'mixed')

    -- Profiles.
    fresh(); start(id(1)); act(); save(id(1)); menu(); G.SETTINGS.profile = 2; frames(); expect('other profile','0 0 0 0')
    start(id(2)); save(id(2)); lose(); expect('its own run','1 0 1 0'); menu(); G.SETTINGS.profile = 1; frames(); expect('back','1 0 0 0')
    launch(); expect('first','1 0 0 0'); G.SETTINGS.profile = 2; frames(); expect('second','1 0 1 0')
    print('rules ok')
end

-- Years of automatic runs.
function parts.many()
    fresh(); start(id(1)); act('step'); lose()
    local line, lines = files['JimboPilot/records/1.jsonl']:sub(2), {}
    for i=1,20000 do lines[i] = (line:gsub(id(1),id(i))) end
    files['JimboPilot/records/1.jsonl'] = '\n'..table.concat(lines,'\n')
    local began = os.clock()
    launch(); expect('many','20000 0 20000 0')
    local read = os.clock()-began
    start(id(30000)); began = os.clock()
    for _=1,100 do act('step'); state() end
    print(('many ok: 20000 entries of %d bytes read in %.2f s, %.1f ms after each command'):format(#line,read,(os.clock()-began)*10))
end

-- The disk is full for a while, or for good.
function parts.full()
    fresh(); start(id(1)); act(); lose(); start(id(2)); act(); save(id(2))
    local before = files['JimboPilot/records/1.jsonl']
    full = true; act('step'); assert(results.failed); lose(); expect('kept in memory','2 0 2 0')
    start(id(3)); act(); start(id(4)); act(); expect('and more','4 0 3 0')
    assert(files['JimboPilot/records/1.jsonl'] == before and results.failed)
    full = false; frames(20); assert(results.failed,'tried again in every frame')
    clock = clock+6; frames(); assert(not results.failed); save(id(4))
    launch(); expect('all there','4 0 3 0'); assert(files['JimboPilot/records/1.jsonl']:sub(1,#before) == before)
    -- Another program holds the list until the client has ended. The result is still known in the next launch.
    fresh(); start(id(1)); act(); full = 'JimboPilot/records/1.jsonl'; win(); assert(results.failed)
    launch(); expect('list held','1 1 0 0'); assert(results.failed and not files['JimboPilot/records/1.jsonl'])
    full = false; launch(); expect('list free','1 1 0 0'); assert(files['JimboPilot/records/1.jsonl'] and not results.failed)
    launch(); expect('once','1 1 0 0')
    print('full ok')
end

-- The client ends after each single byte it could write. What was there stays as it was, and what was settled before
-- is settled the same way after. A run that had ended is never shown as won and lost, or twice.
function parts.cuts()
    local list = 'JimboPilot/records/1.jsonl'
    fresh(); start(id(1)); act('step'); lose(); start(id(2)); act(); win()
    local good = files[list]
    local base = {}
    for k,v in pairs(files) do base[k] = v end
    local tried, kept, open = 0, 0, 0
    for at=0,1e6 do
        files, saves, left = {}, {}, nil
        for k,v in pairs(base) do files[k] = v end
        launch(); save(id(3)); left = at
        local done = pcall(function()
            start(id(3)); act('step'); act('step'); saves[1] = nil; lose()
        end)
        local over = G.STATE == STATES.GAME_OVER
        left = nil
        assert(files[list]:sub(1,#good) == good,'earlier lines changed at '..at)
        if not over and next(G.GAME) then save(id(3)) end
        launch()
        local got, one, lost = state()
        tried = tried+1
        assert(got:match('^[23] 1 [12] [01]$'),at..': '..got)
        -- From the moment its result is whole in either file, it is the result.
        if got == '3 1 2 0' then
            kept = kept+1
            assert(lost == 0,'a loss told at '..at..' where nothing was lost')
        else assert(got == '2 1 1 0' or got == '3 1 1 0' or got == '3 1 1 1',at..': '..got) end
        if got == '3 1 1 0' then open = open+1 end
        frames(); launch(); assert(state() == got,'another result the next time at '..at)
        assert(files[list]:sub(1,#good) == good)
        if done then break end
    end
    assert(kept > 0 and open > 0)
    -- Any one byte of the list that goes bad costs no more than its own line.
    for at=1,#good do
        files, saves = {[list]=good:sub(1,at-1)..'\255'..good:sub(at+1)}, {}
        local was = files[list]
        launch()
        local got, _, lost = state()
        assert(got == '1 1 0 0' or got == '1 0 1 0' or got == '2 1 1 0' and at == 1 or got == '0 0 0 0' and good:sub(at,at) == '\n',at..': '..got)
        assert(lost > 0 or at == 1)
        start(id(4)); act(); lose(); assert(files[list]:sub(1,#was) == was,'rewritten')
    end
    print(('cuts ok: ended after each of %d bytes, %d with the result kept'):format(tried,kept))
end

parts[part]()
