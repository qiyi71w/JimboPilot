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
-- one file named. `short`: the next write stops after so many bytes, and tells so.
local files, left, full, clock, short = {}, nil, false, 0, nil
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
    if short then
        files[path] = (files[path] or '')..text:sub(1,short)
        short = nil
        return nil, 'no space'
    end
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
-- Enough to tell one text from another.
local function hash(_, text)
    local n = 7
    for i=1,#text do n = (n*31+text:byte(i))%2^31 end
    return ('%08x'):format(n)
end
love = {timer={getTime=function() return clock end},filesystem=disk,data={hash=hash,encode=function(_,_,text) return text end}}
-- The saved game of a profile, as text. `false` stands for a file that cannot be read. `played` has the hands that
-- were played in it.
local saves, played = {}, {}
local info = disk.getInfo
function disk.getInfo(path)
    local profile = path:match('^(%d)/save%.jkr$')
    if profile then return saves[tonumber(profile)] ~= nil and {type='file'} or nil end
    return info(path)
end
function get_compressed(path) return saves[tonumber(path:match('^%d'))] or nil end

local tally = assert(loadfile(root..'/tally.lua'))()
local results, command, guidance, advice, service
local STAGES, STATES = {RUN=1,MENU=2}, {PLAY=1,GAME_OVER=2,BLIND_SELECT=3}
local function launch(profile)
    love.quit, clock = nil, clock+1000
    Game = {start_run=function(_,args)
        local name = args.name
        G.STAGE, G.STATE = STAGES.RUN, STATES.PLAY
        G.GAME = {jimbopilot=name,stake=8,round=args.hands==0 and 0 or 1,skips=0,hands_played=args.hands or 0,dollars=4,starting_params={dollars=4},consumeable_usage={},win_ante=8,round_resets={ante=1},round_scores={hand={amt=0}},challenge=args.challenge,
            win_notified=args.won,selected_back={effect={center={key='b_red'}}},pseudorandom={seed='SEED'},blind={config={blind={key='bl_hook'}}}}
        if args.change then args.change(G.GAME,args.savetext) end
    end}
    G = {PROFILES={{},{},{}},FUNCS={delete_profile=function(sure)
        if not sure then return end
        saves[G.focused_profile], G.PROFILES[G.focused_profile] = nil, {}
    end},SETTINGS={profile=profile or 1},STAGES=STAGES,STATES=STATES,STAGE=STAGES.MENU,STATE=0,GAME={}}
    guidance, advice, service = {enabled=true}, {strategy='fast'}, {identity={package='p',engine='e',sha256='s'}}
    results = assert(loadfile(root..'/results.lua'))({onAccept=function(f) command = f end},guidance,advice,service,{supported=true},encode)
    results.update()
end
local function frames(n) for _=1,n or 1 do clock = clock+1/60; results.update() end end
local function save(id)
    local profile = G and G.SETTINGS.profile or 1
    played[profile] = G and G.GAME.hands_played
    saves[profile] = 'return {["GAME"]={["jimbopilot"]="'..id..'",},}'
end
local function start(id, args)
    args = args or {}
    args.name = id
    Game:start_run(args)
    frames(2)
end
local function go(id) start(id,{savetext={STATE=STATES.BLIND_SELECT},hands=played[G.SETTINGS.profile] or 1}) end
local function act(by, text)
    G.GAME.hands_played = G.GAME.hands_played+1
    command({by=by or 'player',command=text or 'play 1'})
    frames()
end
local function delete(profile) G.focused_profile = profile; G.FUNCS.delete_profile(true); frames() end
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
local function fresh() files, saves, played, left, full, short = {}, {}, {}, nil, false, nil; launch() end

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

-- What one profile cannot write holds up no other, and nothing of it is lost.
function parts.queue()
    fresh(); start(id(1)); act('step'); full = 'JimboPilot/records/1.jsonl'; win()
    menu(); G.SETTINGS.profile = 2; frames(); start(id(2)); clock = clock+6; act('step'); lose(); love.quit()
    full = false; launch(2); expect('the other profile keeps its loss','1 0 1 0')
    launch(1); expect('and the first its win','1 1 0 0')

    fresh(); start(id(1)); act('step'); save(id(1)); full = true; act('player'); assert(results.failed)
    menu(); G.SETTINGS.profile = 2; frames(); start(id(2)); act('step'); save(id(2)); expect('not written either','1 0 0 0')
    full = false; clock = clock+6; frames(); assert(not results.failed)
    local was = files['JimboPilot/records/1-'..id(1)..'.jsonl']
    clock = clock+20; frames(5); assert(files['JimboPilot/records/1-'..id(1)..'.jsonl'] == was,'written again')
    launch(1); assert(tally.kind(expect('what was done before the change','1 0 0 0')) == 'mixed')
    launch(2); assert(tally.kind(expect('and after it','1 0 0 0')) == 'auto')

    -- The list is held while several runs end. All of them are known in the next launch.
    fresh(); full = 'JimboPilot/records/1.jsonl'
    start(id(1)); act('step'); win(); start(id(2)); act('step'); win(); start(id(3)); act('step'); lose()
    launch(); expect('three in a row','3 2 1 0'); full = false; launch(); launch(); expect('once each','3 2 1 0')
    full = 'JimboPilot/records/1.jsonl'; start(id(4)); act('step'); win(); start(id(5)); act('step'); save(id(5)); act('player')
    clock = clock+6; frames()
    launch(); assert(tally.kind(expect('and the one being played','5 3 1 0')) == 'mixed')

    -- A write that stops halfway is made good before anything else follows.
    fresh(); start(id(1)); act('step'); short = 200; act('player'); assert(results.failed); act('step')
    clock = clock+6; frames(); save(id(1)); launch(); local one, lost = expect('half a state','1 0 0 0')
    assert(lost == 0 and one.made.step == 2 and one.made.player == 1)
    print('queue ok')
end

-- Lines that went bad in the file of a run that is being played.
function parts.journal()
    local path, list = 'JimboPilot/records/1-'..id(1)..'.jsonl', 'JimboPilot/records/1.jsonl'
    fresh(); start(id(1)); act('step'); save(id(1)); act('player')
    files[path] = files[path]:sub(1,-2)..'#'
    local bad = files[path]
    launch(); local _, lost = expect('told','1 0 0 0'); assert(lost == 1)
    go(id(1)); act('step'); lose(); expect('settled','1 0 1 0'); assert(files[path]:sub(1,#bad) == bad,'the file with the bad line is gone')
    local was, listed = files[path], files[list]
    for _=1,2 do launch(); _, lost = expect('once','1 0 1 0'); assert(lost == 1 and files[path] == was and files[list] == listed) end
    -- The same with the bad line in the middle, and with no line left.
    fresh(); start(id(1)); act('step'); act('step'); save(id(1)); files[path] = files[path]:gsub('{','#',1); bad = files[path]
    launch(); _, lost = expect('in the middle','1 0 0 0'); assert(lost == 1)
    saves[1] = nil; launch(); _, lost = expect('and without its saved game','1 0 0 1'); assert(lost == 1 and files[path]:sub(1,#bad) == bad)
    fresh(); start(id(1)); act('step'); save(id(1)); files[path] = files[path]:gsub('{','#'); bad = files[path]
    launch(); _, lost = expect('nothing left','0 0 0 0'); assert(lost > 0); go(id(1)); act('step'); lose(); expect('goes on','1 0 1 0')
    assert(files[path]:sub(1,#bad) == bad); launch(); expect('still once','1 0 1 0')
    print('journal ok')
end

-- Numbers that JSON reads as infinite. They must not get as far as the next write.
function parts.overflow()
    local path, list = 'JimboPilot/records/1-'..id(1)..'.jsonl', 'JimboPilot/records/1.jsonl'
    for _,name in ipairs({'seconds','best','step','more'}) do
        fresh(); start(id(1)); clock = clock+1.5; act('step'); save(id(1))
        local text, n = files[path], 1
        if name == 'more' then text = text..'\n'..text:match('[^\n]+$'):gsub('}$',',"more":[1e999]}') else text, n = text:gsub('"'..name..'":[%d.]+','"'..name..'":1e999') end
        assert(n > 0); files[path] = text
        launch(); local _, _, lost = state(); assert(lost > 0,name..' was accepted')
        go(id(1)); act('step'); lose(); expect('goes on after '..name,'1 0 1 0')
        text = files[list]; files[list] = text..'\n'..text:sub(2):gsub(id(1),id(2)):gsub('"ended":%d+','"ended":1e999')
        launch(); _, lost = expect('in the list','1 0 1 0'); assert(lost > 0)
    end
    print('overflow ok')
end

-- A run from before the mod has no name in its file until the game saves it again.
function parts.legacy()
    local old = 'return {["GAME"]={["round"]=3,},["STATE"]=5,}'
    fresh(); saves[1] = old; go(id(1)); menu(); love.quit()
    launch(); expect('nothing done','1 0 0 0'); go(id(2)); local one = expect('continued','1 0 0 0')
    assert(G.GAME.jimbopilot == one.id and one.joined); menu(); go(id(3)); expect('in one sitting','1 0 0 0')
    launch(); launch(); go(id(4)); act('step'); save(G.GAME.jimbopilot); launch(); expect('with its name','1 0 0 0')
    go(one.id); lose(); expect('lost','1 0 1 0'); launch(); expect('once','1 0 1 0')
    -- Once more from a copy of that file.
    saves[1] = old; go(id(5)); act('step'); win(); expect('from a copy','1 0 1 0')
    -- Another one is another run.
    fresh(); saves[1] = old; go(id(1)); menu(); saves[1] = old..' '; launch(); expect('another file','1 0 0 1')
    go(id(2)); expect('and its run','2 0 0 1')
    print('legacy ok')
end

-- What the table says changes well after the command.
function parts.scores()
    fresh(); start(id(1)); act('step'); save(id(1)); G.GAME.round_scores.hand.amt = 16; frames(5)
    assert(expect('scored','1 0 0 0').best == 16)
    local was = files['JimboPilot/records/1-'..id(1)..'.jsonl']
    clock = clock+20; frames(300); assert(files['JimboPilot/records/1-'..id(1)..'.jsonl'] == was,'written in every frame')
    launch(); assert(expect('in the file','1 0 0 0').best == 16)
    print('scores ok')
end

-- Saved before anything was done: nobody has played yet.
function parts.untouched()
    fresh(); guidance.enabled = false; start(id(1)); save(id(1)); menu(); launch(); go(id(1)); act('step'); act('step'); win()
    local one = expect('nothing done before','1 1 0 0'); assert(tally.kind(one) == 'auto' and not one.joined)
    for name,change in pairs({skipped=function(g) g.skips = 1 end,sold=function(g) g.dollars = 5 end,used=function(g) g.consumeable_usage.c_fool = {} end,
        later=function(g) g.round = 1 end,pack=function(_,save) save.ACTION = {} end,hand=function(_,save) save.STATE = STATES.PLAY end}) do
        fresh(); guidance.enabled = false; start(id(1)); save(id(1)); launch()
        local saving = {STATE=STATES.BLIND_SELECT}
        change({consumeable_usage={}},saving)
        start(id(1),{savetext=saving,hands=0,change=change}); act('step'); win()
        one = expect(name,'1 1 0 0'); assert(tally.kind(one) == 'mixed',name)
    end
    print('untouched ok')
end

-- A deleted profile takes its results out of sight. They stay in the files.
function parts.deleted()
    local list = 'JimboPilot/records/1.jsonl'
    fresh(); start(id(1)); act('step'); win(); start(id(2)); act(); save(id(2)); menu()
    G.focused_profile = 1; G.FUNCS.delete_profile(); frames(); expect('first click','2 1 0 0')
    local was = files[list]
    local _, _, before = results.entries()
    delete(1); expect('gone','0 0 0 0'); assert(files[list]:sub(1,#was) == was and select(3,results.entries()) ~= before)
    assert(files['JimboPilot/records/1-'..id(2)..'.jsonl'],'the run being played is gone')
    launch(); expect('after a launch','0 0 0 0')
    start(id(3)); act('step'); lose(); expect('the next profile','1 0 1 0'); launch(); expect('and its launch','1 0 1 0')
    -- Runs of the profile before get no entry again.
    for n=1,2 do save(id(n)); launch(); go(id(n)); act(); win(); expect('from a copy','1 0 1 0') end
    delete(1); launch(); expect('deleted again','0 0 0 0'); assert(files[list]:sub(1,#was) == was)

    -- Another profile than the one in use.
    fresh(); start(id(1)); act('step'); win(); menu(); G.SETTINGS.profile = 2; frames(); start(id(2)); act('step'); win(); menu()
    delete(1); expect('the one in use','1 1 0 0'); G.SETTINGS.profile = 1; frames(); expect('the deleted one','0 0 0 0')
    launch(2); expect('kept','1 1 0 0'); launch(1); expect('still deleted','0 0 0 0')

    -- Not everything was written yet.
    fresh(); start(id(1)); act('step'); full = true; win(); start(id(2)); act('step'); save(id(2)); menu(); delete(1)
    expect('before it is written','0 0 0 0'); assert(results.failed); start(id(3)); act('step'); save(id(3)); expect('new run','1 0 0 0')
    full = false; clock = clock+6; frames(); assert(not results.failed); expect('written','1 0 0 0'); assert(files[list]:find(id(1),1,true))
    launch(); expect('read again','1 0 0 0'); assert(expect('the new run','1 0 0 0').id == id(3))

    -- Damage of the profile before is none of the next one.
    fresh(); start(id(1)); act(); win(); files[list] = files[list]..'\n{"ante":1,"be'; launch(); delete(1)
    local _, lost = expect('no damage','0 0 0 0'); assert(lost == 0); launch(); _, lost = expect('nor later','0 0 0 0'); assert(lost == 0)

    -- The client ends after each single byte of it.
    fresh(); start(id(1)); act('step'); win(); start(id(2)); act('step'); save(id(2)); menu(); was = files[list]
    local base, hidden = {}, 0
    for k,v in pairs(files) do base[k] = v end
    for at=0,1e6 do
        files, left = {}, nil
        for k,v in pairs(base) do files[k] = v end
        save(id(2)); launch(); left = at
        local done = pcall(delete,1)
        left = nil; assert(files[list]:sub(1,#was) == was)
        launch(); local got = state()
        -- Before its first byte there is no trace of it, and the saved game is missing.
        assert(got == (at > 1 and '0 0 0 0' or '2 1 0 1'),at..': '..got); if at > 1 then hidden = hidden+1 end
        start(id(3)); act('step'); lose(); launch(); assert(state() == (at > 1 and '1 0 1 0' or '3 1 1 1'),at..': '..state())
        if done then break end
    end
    assert(hidden > 20)
    print('deleted ok')
end

-- What the page shows.
local function board()
    G.P_CENTER_POOLS = {Stake={}}
    function localize(a) return a.key end
    number_format = tostring
    local b = assert(loadfile(root..'/scoreboard.lua'))(results,tally)
    return b, function()
        local seen = {}
        local function text(s) seen[#seen+1] = s end
        b.draw(text,function(_,s,_,y) if s then text(s) end return nil, y end,{mint={},red={},gold={}})
        return table.concat(seen,' | ')
    end
end
function parts.page()
    fresh(); start(id(1)); act('step'); win()
    local b, show = board()
    local function open() show(); b.press('board:runs'); show(); b.press('board:run:'..id(1)); assert(show():find('胜利',1,true)) end
    open(); menu(); G.SETTINGS.profile = 2; frames(); start(id(2)); local s = show()
    assert(not s:find('胜利',1,true) and not s:find('SEED',1,true),'the other profile: '..s)
    menu(); G.SETTINGS.profile = 1; frames(); open(); delete(1); s = show(); assert(not s:find('胜利',1,true),'the deleted profile: '..s)

    fresh(); start(id(1)); b, show = board(); show()
    b.press('board:aspect:kind'); show(); b.press('board:value:nil'); b.press('board:aspect:strategy'); show(); b.press('board:value:none')
    b.press('board:sums'); act('player'); s = show()
    assert(s:find('筛选 未记录策略',1,true) and s:find('没有符合筛选',1,true),s)
    b.press('board:filters'); s = show(); assert(s:find('未记录策略',1,true) and not s:find('全部策略',1,true),s)
    b.press('board:aspect:strategy'); s = show(); assert(s:find('未记录策略',1,true) and s:find('快速',1,true),s)
    b.press('board:value:nil'); b.press('board:sums'); show(); b.press('board:runs'); show(); b.press('board:run:'..id(1)); show()
    b.press('board:more'); s = show(); assert(s:find('至 暂无',1,true),s); b.press('board:more'); s = show(); assert(s:find('权重 暂无',1,true),s)
    print('page ok')
end

-- A result that could not be written is told where no panel stands, and only as long as it is so.
function parts.notice()
    for _,case in ipairs({'result','hidden','off','open'}) do
        fresh(); start(id(1)); act('step')
        local lines = {}
        love.graphics = setmetatable({print=function(s) lines[#lines+1] = s end,getDimensions=function() return 1280,720 end,getHeight=function() return 720 end},
            {__index=function() return function() end end})
        -- Full auto has just ended with the run. What it says stands beside the warning.
        local function ended() if case == 'result' then return '本局已打完','下一步由你选择' end end
        local function no() return false end
        love.mouse, love.event, love.draw, Controller = {getPosition=function() return 0,0 end}, {}, function() end, {}
        JimboPilot = {step={},auto={lines=ended,aside=ended,on=no,running=no,waiting=no,drawn=no}}
        love.keypressed, love.window = function() end, {hasFocus=function() return true end}
        SMODS = {load_file=function(name) return loadfile(root..'/'..name) end}
        G.LANG = {font={FONT={getWidth=function() return 100 end,getHeight=function() return 16 end}}}
        guidance.plan, guidance.more, guidance.waitingLabel, guidance.visible = no, no, function() end, true
        local env, b = {supported=true}, board()
        local speed = {visible=function() return case ~= 'result' end,current=function() return 1 end}
        local step = JimboPilot.step
        local panel
        SMODS.load_file = function(name)
            local f = loadfile(root..'/'..name)
            return name ~= 'panel.lua' and f or function(...) panel = f(...); return panel end
        end
        assert(loadfile(root..'/controls.lua'))(speed,guidance,env,service,{auto={fields='11111'}},b)
        if case == 'hidden' then panel.press('hide') elseif case == 'off' then guidance.enabled = false end
        local function told()
            lines = {}; love.draw()
            local s = table.concat(lines,' ')
            assert(case ~= 'result' or s:find('本局已打完',1,true) and s:find('下一步由你选择',1,true),s)
            local _, n = s:gsub('战绩未保存','')
            return n
        end
        assert(told() == 0,case); full = true
        if case == 'result' then lose() else act('step') end
        assert(results.failed and told() == 1,case..' does not tell'); full = false; clock = clock+6; frames(); assert(told() == 0,case..' goes on telling')
        launch(); assert(state():match('^1 0 [01] [01]$'))
    end
    print('notice ok')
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
