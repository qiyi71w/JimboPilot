-- The results: one entry for every ordinary run that the assistant was on in, by profile.
-- A run being played has a file of its own. Its state is added there after every command, so that it can go on from a
-- saved game. Once the run is settled, one line goes to the list of its profile, and its own file goes.
-- Files are only ever added to. Whatever breaks off a write leaves the earlier lines as they were, and a line that
-- cannot be read is passed over and stays where it is. What was lost by it is told, and its file is never removed.
local record, guidance, advice, service, environment, encode = ...
local now, utf8 = love.timer.getTime, require('utf8')
local folder, version, RETRY = 'JimboPilot/records', 1, 5
-- `change` goes up whenever an entry does. `failed`: something could not be written yet.
local results = {change=0}
-- By profile:
--   done, open  entries with a result and without one
--   known       both, by the name of their run
--   past        names of the runs that belong to a deleted profile. They are in no list and get no entry again.
--   waiting     lines that the list does not have yet, in their order
--   news        open entries that changed since their own file was written
--   kept        runs whose own file has lines that cannot be read
--   owner       another table after the profile was deleted
local books = {}
-- What a failed write may have left the beginning of, by file. It is written in full before anything else.
local torn = {}
-- The run being played: its entry, its book and its game table.
local current, book, game
-- `pending`: there is something to write.
local clock, spent, retry, pending

local function list(profile) return folder..'/'..profile..'.jsonl' end
local function own(profile, id) return folder..'/'..profile..'-'..id..'.jsonl' end

local texts = {'id','deck','seed'}
local numbers = {'stake','started','at','seconds','ante','round','best','decisions','timed','waited','rollouts'}
local outcomes = {win=true,loss=true,broken=true}
-- A damaged exponent makes a number that JSON has no word for.
local function finite(value)
    if type(value) == 'number' then return value > -math.huge and value < math.huge end
    if type(value) == 'table' then
        for _,item in pairs(value) do if not finite(item) then return false end end
    end
    return true
end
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
    if not ok or type(one) ~= 'table' or one.v ~= version or not finite(one) then return end
    for _,name in ipairs(texts) do if type(one[name]) ~= 'string' then return end end
    for _,name in ipairs(numbers) do if type(one[name]) ~= 'number' then return end end
    if not one.id:match('^%x+$') or #one.id ~= 16 or not counts(one.made) or not counts(one.strategies)
        or type(one.packages) ~= 'table' or not time(one.started) or not time(one.at)
        or one.result ~= nil and (not outcomes[one.result] or type(one.ended) ~= 'number' or not time(one.ended))
        or one.blind ~= nil and type(one.blind) ~= 'string' or one.origin ~= nil and type(one.origin) ~= 'string'
        or one.plan ~= nil and type(one.plan) ~= 'string' then return end
    for _,p in ipairs(one.packages) do
        if type(p) ~= 'table' or type(p.package) ~= 'string' or type(p.engine) ~= 'string' or type(p.sha256) ~= 'string' then return end
    end
    return one
end

-- Calls `take(line)` for each line. It returns whether the line could be read, or `over` if nothing before it counts.
-- Returns how many could not, and the last line if it is one of them. The beginning of a line that was written in full
-- right after is no loss.
local function each(path, take)
    local text = love.filesystem.read(path)
    if not text then return 1 end
    local lost, cut = 0, nil
    for line in text:gmatch('[^\n]+') do
        local good = take(line)
        if good == 'over' then lost = 0 elseif cut and line:sub(1,#cut) ~= cut then lost = lost+1 end
        cut = not good and line or nil
    end
    return cut and lost+1 or lost, cut
end

-- Every line brings its own line break, so that it never joins what an interrupted write left.
local function add(path, line)
    love.filesystem.createDirectory(folder)
    local first = torn[path]
    if first and first ~= line and not love.filesystem.append(path,'\n'..first) then return false end
    local good = love.filesystem.append(path,'\n'..line)
    torn[path] = not good and line or nil
    return good
end

local function changed() results.change = results.change+1 end

-- The run that the profile could go on with, and the text it is saved as. The second value is false if that cannot
-- be told. A run from before the mod was there has no name until the game saves it again.
local function saved(profile)
    local path = profile..'/save.jkr'
    if not love.filesystem.getInfo(path) then return nil, true end
    local text = get_compressed(path)
    if not text then return nil, false end
    return text:match('%["jimbopilot"%]="(%x+)"'), true, text
end
-- What such a saved run is known by instead. It stays in the file of its entry.
local function mark(text)
    return love.data.encode('string','hex',love.data.hash('sha256',text))
end

-- The entry has something new for its file, or for the list once it is settled.
local function touch(b, one)
    b.news[one.id], pending = one, true
    changed()
end

-- The first result of a run is its only one.
local function settle(b, one, result, ended)
    one.result, one.ended, one.at = result, ended, ended
    for i,other in ipairs(b.open) do if other == one then table.remove(b.open,i); break end end
    b.done[#b.done+1] = one
    b.waiting[#b.waiting+1] = {id=one.id,line=results.line(one)}
    b.news[one.id], pending, retry = nil, true, nil
    changed()
end

function results.line(one)
    local out = {v=version}
    for name,value in pairs(one) do if name ~= 'here' and name ~= 'unsure' then out[name] = value end end
    return encode(out)
end

-- The names of the runs that have a file of their own.
local function files(profile)
    local ids = {}
    for _,name in ipairs(love.filesystem.getDirectoryItems(folder)) do
        local id = name:match('^'..profile..'%-(%x+)%.jsonl$')
        if id and #id == 16 then ids[#ids+1] = id end
    end
    return ids
end

-- Everything known so far belongs to a profile that was deleted.
local function forget(b)
    for id in pairs(b.known) do b.past[id] = true end
    b.done, b.open, b.known, b.kept, b.damaged, b.owner, b.rows = {}, {}, {}, {}, 0, {}, nil
end
-- One line in the list parts a deleted profile from the next one in its place. It names the runs that the list does
-- not have yet, as their lines may still follow.
local BORDER = '["deleted"'
local function part(b)
    local ids = files(b.profile)
    for _,w in ipairs(b.waiting) do ids[#ids+1] = w.id end
    for id in pairs(b.news) do ids[#ids+1] = id end
    forget(b)
    local names = {}
    for _,id in ipairs(ids) do
        if not names[id] then names[id] = true; names[#names+1] = '"'..id..'"' end
        b.past[id] = true
    end
    table.insert(b.waiting,1,{line=('%s,%d,%d,[%s]]'):format(BORDER,version,os.time(),table.concat(names,','))})
    pending, retry = true, nil
    changed()
end

-- Returns the last line of the list if it cannot be read.
local function readList(b)
    local lost, cut = each(list(b.profile),function(line)
        if line:sub(1,#BORDER) == BORDER then
            forget(b)
            local ids = line:match('^%["deleted",'..version..',%d+,%[([%x",]*)%]%]$')
            for id in (ids or ''):gmatch('%x+') do b.past[id] = true end
            return ids and 'over'
        end
        local one = parse(line)
        if not one or not one.result then return false end
        if not b.known[one.id] and not b.past[one.id] then b.known[one.id] = one; b.done[#b.done+1] = one end
        return true
    end)
    b.damaged = lost
    return cut
end

local function open(profile)
    local b = books[profile]
    if b then return b end
    b = {profile=profile,past={},waiting={},news={},known={}}
    books[profile] = b
    forget(b)
    local cut = love.filesystem.getInfo(list(profile)) and readList(b)
    -- The client ended while it parted the profiles.
    if cut and cut:sub(1,#BORDER) == BORDER:sub(1,#cut) and not cut:find('[^%[%]%w,"]') then part(b); cut = nil end
    for _,id in ipairs(files(profile)) do
        if not b.past[id] then
            local one, line
            local lost = each(own(profile,id),function(text)
                local a = parse(text)
                if not a or a.id ~= id then return false end
                one, line = a, text
                return true
            end)
            b.damaged = b.damaged+lost
            b.kept[id] = lost > 0 or nil
            if b.known[id] then
                if lost == 0 then love.filesystem.remove(own(profile,id)) end
            elseif one then
                b.known[id] = one
                if one.result then
                    -- It was settled, but the client ended before the list had it, or had more than its beginning.
                    local begun = cut and line:sub(1,#cut) == cut
                    if begun then b.damaged, cut = b.damaged-1, nil end
                    b.done[#b.done+1] = one
                    table.insert(b.waiting,begun and 1 or #b.waiting+1,{id=id,line=line})
                    pending = true
                else
                    b.open[#b.open+1] = one
                    local name, sure, text = saved(profile)
                    if sure and name ~= id and not (text and not name and one.origin and one.origin == mark(text)) then
                        settle(b,one,'broken',one.at)
                    else one.unsure = not sure or nil end
                end
            end
        end
    end
    changed()
    return b
end

-- The game's numbers can run out of range, which JSON has no word for.
local function best() return math.min(game.round_scores.hand.amt,1e308) end
-- What the entry says about the table of its run.
local function look()
    current.ante, current.round, current.best, current.at = game.round_resets.ante, game.round, best(), os.time()
    if book.known[current.id] == current then touch(book,current) end
end

-- What one profile cannot write does not hold up another.
local function write(b)
    local good = true
    -- Its own file has the result first. If the client ends within the next line, the result is still known.
    for _,w in ipairs(b.waiting) do
        if w.id and not w.noted then w.noted = add(own(b.profile,w.id),w.line) end
    end
    while b.waiting[1] do
        local w = b.waiting[1]
        if not add(list(b.profile),w.line) then good = false; break end
        if w.id and not b.kept[w.id] then love.filesystem.remove(own(b.profile,w.id)) end
        table.remove(b.waiting,1)
    end
    for id,one in pairs(b.news) do
        if add(own(b.profile,id),results.line(one)) then b.news[id] = nil else good = false end
    end
    return good
end
local function flush()
    results.failed = nil
    for _,b in pairs(books) do if not write(b) then results.failed = true end end
    pending, retry = results.failed, results.failed and now()+RETRY or nil
end

-- Whether a saved run is still as it was dealt. Everything that can be done before the first blind either leaves that
-- screen or shows in one of these.
local function untouched(save)
    return save.STATE == G.STATES.BLIND_SELECT and not save.ACTION and game.round == 0 and game.skips == 0
        and game.hands_played == 0 and game.dollars == game.starting_params.dollars and not next(game.consumeable_usage)
end

-- A new run takes the place of the one before, which is lost unless it was won. A saved run goes on with its entry.
local function begin(save)
    local b = open(G.SETTINGS.profile)
    if current then look() end
    current, book, game, clock, spent = nil, b, G.GAME, nil, advice.point
    local origin
    if save then
        local name, _, text = saved(b.profile)
        if text and not name then
            origin = mark(text)
            for id,one in pairs(b.known) do if one.origin == origin then game.jimbopilot = id; break end end
        end
    end
    local id = game.jimbopilot
    for _,one in ipairs({unpack(b.open)}) do
        if one.id ~= id then
            -- What cannot be gone on with was not given up by the player.
            if save or one.unsure then settle(b,one,'broken',one.at)
            else one.left = true; settle(b,one,'loss',os.time()) end
        end
    end
    local one = b.known[id]
    if game.challenge or not environment.supported or b.past[id] or one and one.result or not one and game.win_notified then return end
    current = one or {id=id,deck=game.selected_back.effect.center.key,stake=game.stake,seed=game.pseudorandom.seed,started=os.time(),
        seconds=0,made={},decisions=0,timed=0,waited=0,rollouts=0,strategies={},packages={},joined=save and not untouched(save) or nil,origin=origin}
    current.here, current.unsure = true, nil
    if one then changed() end
end

local start = Game.start_run
function Game:start_run(args, ...)
    start(self,args,...)
    begin(args and args.savetext)
end

-- The game lets go of a profile only on the second click.
local delete = G.FUNCS.delete_profile
function G.FUNCS.delete_profile(...)
    local profile = G.focused_profile
    local b, was = open(profile), G.PROFILES[profile]
    delete(...)
    if G.PROFILES[profile] == was then return end
    if current and book == b then current = nil end
    part(b)
    flush()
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
    -- The game scores a hand and moves on well after it took the command.
    if noted and playing and (best() ~= current.best or game.round ~= current.round or game.round_resets.ante ~= current.ante) then look() end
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
        current = nil
    end
end

function results.update()
    open(G.SETTINGS.profile)
    if current then watch() end
    if pending and (not retry or now() >= retry) then flush() end
end

-- The run being played is part of this continuous run. A run that had its result before has no entry to come.
function results.join(plan)
    if not current or current.plan == plan then return end
    current.plan = plan
    if book.known[current.id] == current then touch(book,current) end
end

-- The entries of the profile in use, oldest first, how many lines of its files could not be read, and a table that is
-- another one for every profile, also for one that took the place of a deleted one.
function results.entries()
    local b = open(G.SETTINGS.profile)
    if b.seen ~= results.change then
        b.seen, b.rows = results.change, {}
        for _,part in ipairs({b.done,b.open}) do
            for _,one in ipairs(part) do b.rows[#b.rows+1] = one end
        end
    end
    return b.rows, b.damaged, b.owner
end

local quit = love.quit
function love.quit(...)
    if current and clock then look() end
    if pending then flush() end
    return quit and quit(...)
end

return results
