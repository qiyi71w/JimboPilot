-- The results: one entry for every ordinary run that the assistant was on in, by profile.
-- A run being played has a file of its own. Its state is added there after every command, so that it can go on from a
-- saved game. Once the run is settled, one line goes to the list of its profile, and its own file goes.
-- Files are only ever added to. Whatever breaks off a write leaves the earlier lines as they were, and a line that
-- cannot be read is passed over and stays where it is.
local record, guidance, advice, service, environment, encode = ...
local now, utf8 = love.timer.getTime, require('utf8')
local folder, version, RETRY = 'JimboPilot/records', 1, 5
-- `change` goes up whenever an entry does. `failed`: something could not be written yet.
local results = {change=0}
local books = {}
-- Settled entries that the list of their profile does not have yet.
local waiting = {}
-- The run being played: its entry, its book, its game table and whether the entry has news for its file.
local current, book, game, news
local clock, spent, retry

local function list(profile) return folder..'/'..profile..'.jsonl' end
local function own(profile, id) return folder..'/'..profile..'-'..id..'.jsonl' end

local texts = {'id','deck','seed'}
local numbers = {'stake','started','at','seconds','ante','round','best','decisions','timed','waited','rollouts'}
local outcomes = {win=true,loss=true,broken=true}
-- Dates past this are more than every system can tell.
local function time(t) return t >= 0 and t < 2^32 end
local function counts(t)
    if type(t) ~= 'table' then return false end
    for name,count in pairs(t) do if type(name) ~= 'string' or type(count) ~= 'number' then return false end end
    return true
end
-- The entry of a line, or nil if the line is not one that this version can read.
local function parse(line)
    if not utf8.len(line) then return end
    local ok, one = pcall(JSON.decode,line)
    if not ok or type(one) ~= 'table' or one.v ~= version then return end
    for _,name in ipairs(texts) do if type(one[name]) ~= 'string' then return end end
    for _,name in ipairs(numbers) do if type(one[name]) ~= 'number' then return end end
    if not one.id:match('^%x+$') or #one.id ~= 16 or not counts(one.made) or not counts(one.strategies)
        or type(one.packages) ~= 'table' or not time(one.started) or not time(one.at)
        or one.result ~= nil and (not outcomes[one.result] or type(one.ended) ~= 'number' or not time(one.ended))
        or one.blind ~= nil and type(one.blind) ~= 'string' then return end
    for _,p in ipairs(one.packages) do
        if type(p) ~= 'table' or type(p.package) ~= 'string' or type(p.engine) ~= 'string' or type(p.sha256) ~= 'string' then return end
    end
    return one
end

-- Calls `f(entry, line)` for each line that can be read. Returns how many cannot, and the last line if it is one of
-- them. The beginning of a line that was written in full right after is no loss.
local function each(path, f)
    local text = love.filesystem.read(path)
    if not text then return 1 end
    local lost, cut = 0, nil
    for line in text:gmatch('[^\n]+') do
        if cut and line:sub(1,#cut) ~= cut then lost = lost+1 end
        local one = parse(line)
        if one then f(one,line) end
        cut = not one and line or nil
    end
    return cut and lost+1 or lost, cut
end

-- Every line brings its own line break, so that it never joins what an interrupted write left.
local function add(path, line)
    love.filesystem.createDirectory(folder)
    return (love.filesystem.append(path,'\n'..line))
end

local function changed() results.change = results.change+1 end

-- The run that the profile could go on with. The second value is false if that cannot be told.
local function saved(profile)
    local path = profile..'/save.jkr'
    if not love.filesystem.getInfo(path) then return nil, true end
    local text = get_compressed(path)
    if not text then return nil, false end
    return text:match('%["jimbopilot"%]="(%x+)"'), true
end

-- The first result of a run is its only one.
local function settle(b, one, result, ended)
    one.result, one.ended, one.at = result, ended, ended
    for i,other in ipairs(b.open) do if other == one then table.remove(b.open,i); break end end
    b.done[#b.done+1] = one
    waiting[#waiting+1] = {profile=b.profile,id=one.id,line=results.line(one)}
    retry = nil
    changed()
end

function results.line(one)
    local out = {v=version}
    for name,value in pairs(one) do if name ~= 'here' and name ~= 'unsure' then out[name] = value end end
    return encode(out)
end

local function open(profile)
    local b = books[profile]
    if b then return b end
    b = {profile=profile,done={},open={},known={},damaged=0}
    books[profile] = b
    local cut
    if love.filesystem.getInfo(list(profile)) then
        local stray = 0
        b.damaged, cut = each(list(profile),function(one)
            if not one.result then stray = stray+1
            elseif not b.known[one.id] then b.known[one.id] = one; b.done[#b.done+1] = one end
        end)
        b.damaged = b.damaged+stray
    end
    for _,name in ipairs(love.filesystem.getDirectoryItems(folder)) do
        local id = name:match('^'..profile..'%-(%x+)%.jsonl$')
        if id and b.known[id] then love.filesystem.remove(own(profile,id))
        elseif id then
            local one, line
            local lost = each(own(profile,id),function(a,text) if a.id == id then one, line = a, text end end)
            if not one then b.damaged = b.damaged+lost
            else
                b.known[id] = one
                if one.result then
                    -- It was settled, but the client ended before the list had it, or had more than its beginning.
                    if cut and line:sub(1,#cut) == cut then b.damaged, cut = b.damaged-1, nil end
                    b.done[#b.done+1] = one
                    waiting[#waiting+1] = {profile=profile,id=id,line=line}
                else
                    b.open[#b.open+1] = one
                    local kept, sure = saved(profile)
                    if sure and kept ~= id then settle(b,one,'broken',one.at) else one.unsure = not sure or nil end
                end
            end
        end
    end
    changed()
    return b
end

-- What the entry says about the table of its run.
local function look()
    local g = game
    current.ante, current.round = g.round_resets.ante, g.round
    -- The game's numbers can run out of range, which JSON has no word for.
    current.best = math.min(g.round_scores.hand.amt,1e308)
    current.at = os.time()
    news = true
end

local function flush()
    results.failed, retry = nil, nil
    while waiting[1] do
        local w = waiting[1]
        -- Its own file has the result first. If the client ends within the next line, the result is still known.
        if not w.noted then w.noted = add(own(w.profile,w.id),w.line) end
        if not add(list(w.profile),w.line) then results.failed = true; break end
        love.filesystem.remove(own(w.profile,w.id))
        table.remove(waiting,1)
    end
    if news then
        if add(own(book.profile,current.id),results.line(current)) then news = nil else results.failed = true end
    end
    if results.failed then retry = now()+RETRY end
end

-- A new run takes the place of the one before, which is lost unless it was won. A saved run goes on with its entry.
local function begin(continued)
    local id = G.GAME.jimbopilot
    local b = open(G.SETTINGS.profile)
    if current and b.known[current.id] == current then look() end
    current, news, book, game, clock, spent = nil, nil, b, G.GAME, nil, advice.point
    for _,one in ipairs({unpack(b.open)}) do
        if one.id ~= id then
            -- What cannot be gone on with was not given up by the player.
            if continued or one.unsure then settle(b,one,'broken',one.at)
            else one.left = true; settle(b,one,'loss',os.time()) end
        end
    end
    local one = b.known[id]
    if game.challenge or not environment.supported or one and one.result or not one and game.win_notified then return end
    current = one or {id=id,deck=game.selected_back.effect.center.key,stake=game.stake,seed=game.pseudorandom.seed,started=os.time(),
        seconds=0,made={},decisions=0,timed=0,waited=0,rollouts=0,strategies={},packages={},joined=continued or nil}
    current.here, current.unsure = true, nil
    if one then changed() end
end

local start = Game.start_run
function Game:start_run(args, ...)
    start(self,args,...)
    begin(args ~= nil and args.savetext ~= nil)
end

-- Cards that change places are no decision of their own.
local function decides(command)
    return command and not command:find('^move_') and not command:find('^sort ')
end

record.onAccept(function(entry)
    if not current or game ~= G.GAME then return end
    current.made[entry.by] = (current.made[entry.by] or 0)+1
    if decides(entry.command) then
        -- What stood behind it, unless an earlier decision has used that up.
        local point = advice.point ~= spent and advice.point or nil
        spent = advice.point
        local strategy = point and point.strategy or advice.strategy
        current.decisions = current.decisions+1
        current.strategies[strategy] = (current.strategies[strategy] or 0)+1
        if point then
            if point.rollout then current.rollouts = current.rollouts+1 end
            if point.seconds then current.timed, current.waited = current.timed+1, current.waited+point.seconds end
            local p, last = service.identity, current.packages
            for _,other in ipairs(last) do
                if other.engine == p.engine and other.sha256 == p.sha256 and other.package == p.package then p = nil; break end
            end
            last[#last+1] = p
        end
    end
    look()
end)

local function watch()
    local t = now()
    local playing = G.STAGE == G.STAGES.RUN and G.GAME == game
    if playing then
        current.seconds = current.seconds+t-(clock or t)
        clock = t
    elseif clock then
        -- The run was left for the menu.
        clock = nil
        look()
    end
    local noted = book.known[current.id] ~= nil
    if not noted and playing and guidance.enabled then
        book.known[current.id], book.open[#book.open+1], noted = current, current, true
        look()
    end
    -- `won` is also set when the last Boss wins. `win_notified` is not.
    local result = playing and (game.win_notified and 'win' or G.STATE == G.STATES.GAME_OVER and 'loss')
    if result then
        look()
        if result == 'win' then current.ante = math.min(current.ante,game.win_ante)
        else
            local blind = game.blind.config.blind
            current.blind = blind and blind.key
        end
        if noted then settle(book,current,result,os.time()) end
        current, news = nil, nil
    elseif news then
        if noted then changed() else news = nil end
    end
end

function results.update()
    open(G.SETTINGS.profile)
    if current then watch() end
    if (news or waiting[1]) and (not retry or now() >= retry) then flush() end
end

-- The entries of the profile in use, oldest first, and how many lines of its files could not be read.
function results.entries()
    local b = open(G.SETTINGS.profile)
    if b.seen ~= results.change then
        b.seen, b.rows = results.change, {}
        for _,part in ipairs({b.done,b.open}) do
            for _,one in ipairs(part) do b.rows[#b.rows+1] = one end
        end
    end
    return b.rows, b.damaged
end

local quit = love.quit
function love.quit(...)
    if current and clock and book.known[current.id] then look() end
    if news or waiting[1] then flush() end
    return quit and quit(...)
end

return results
