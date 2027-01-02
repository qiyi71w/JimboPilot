-- What each way of playing remembers. All have a strategy, in a line of its own: how long the package may think. Those
-- that play by themselves also have a line with the speed, the seconds between two actions, the fields of the compact
-- panel, and whether they go on without the focus. Playing by hand takes its speed from the game's own settings, and its
-- fields stand with the layout of the panel. `plan` is what the next continuous run begins with: how many runs or no
-- end, the deck, the seconds on the page that ends a run and how many more after a win, and whether the player was told
-- what it does to the profile.
local file = 'jimbopilot-modes'
local modes = {manual={strategy='balanced'},auto={strategy='balanced',speed=4,gap=0.5,fields='11111',unfocused=false},
    series={strategy='balanced',speed=4,gap=0,fields='11111',unfocused=false}}
local plan = {goal=5,endless=false,deck='same',rest=3,extra=0,warned=false}
modes.plan = plan
-- The least and the most of each number.
local limits = {gap={0,5},goal={1,999},rest={0,60},extra={0,60}}
-- Each strategy, and the one that its button turns to.
local following = {fast='balanced',balanced='deep',deep='fast'}

local speeds = {native='native',['1']=1,['4']=4}
for line in (love.filesystem.read(file) or ''):gmatch('[^\n]+') do
    local name, speed, gap, fields, unfocused = line:match('^(%l+) (%w+) ([%d.]+) ([01]+) ([01])$')
    local mode = modes[name]
    gap = tonumber(gap)
    if mode and speeds[speed] and gap and gap <= limits.gap[2] and #fields == 5 then
        mode.speed, mode.gap, mode.fields, mode.unfocused = speeds[speed], gap, fields, unfocused == '1'
    end
    local whose, strategy = line:match('^strategy (%l+) (%l+)$')
    if modes[whose] and following[strategy] then modes[whose].strategy = strategy end
    local goal, endless, deck, rest, extra, warned = line:match('^plan (%d+) ([01]) (%l+) (%d+) (%d+) ([01])$')
    goal, rest, extra = tonumber(goal), tonumber(rest), tonumber(extra)
    if goal and goal >= 1 and goal <= limits.goal[2] and (deck == 'same' or deck == 'random') and rest <= limits.rest[2] and extra <= limits.extra[2] then
        plan.goal, plan.endless, plan.deck, plan.rest, plan.extra, plan.warned = goal, endless == '1', deck, rest, extra, warned == '1'
    end
end

local function save()
    local lines = {('plan %d %d %s %d %d %d\n'):format(plan.goal,plan.endless and 1 or 0,plan.deck,plan.rest,plan.extra,plan.warned and 1 or 0)}
    for name,mode in pairs(modes) do
        if type(mode) == 'table' and mode ~= plan then
            if mode.speed then
                lines[#lines+1] = ('%s %s %g %s %d\n'):format(name,mode.speed,mode.gap,mode.fields,mode.unfocused and 1 or 0)
            end
            lines[#lines+1] = ('strategy %s %s\n'):format(name,mode.strategy)
        end
    end
    modes.failed = not love.filesystem.write(file,table.concat(lines))
end

-- Changes one thing for one mode and writes it down.
function modes.set(name, key, value)
    local limit = limits[key]
    if limit then value = math.max(limit[1],math.min(limit[2],value)) end
    modes[name][key] = value
    save()
end

function modes.turn(name)
    modes.set(name,'strategy',following[modes[name].strategy])
end

return modes
