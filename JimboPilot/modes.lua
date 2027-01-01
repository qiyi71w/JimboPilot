-- What each way of playing remembers. All have a strategy, in a line of its own: how long the package may think. Those
-- that play by themselves also have a line with the speed, the seconds between two actions, the fields of the compact
-- panel, and whether they go on without the focus. Playing by hand takes its speed from the game's own settings, and its
-- fields stand with the layout of the panel.
local file = 'jimbopilot-modes'
local modes = {manual={strategy='balanced'},auto={strategy='balanced',speed=4,gap=0.5,fields='11111',unfocused=false}}
local LONGEST = 5
-- Each strategy, and the one that its button turns to.
local following = {fast='balanced',balanced='deep',deep='fast'}

local speeds = {native='native',['1']=1,['4']=4}
for line in (love.filesystem.read(file) or ''):gmatch('[^\n]+') do
    local name, speed, gap, fields, unfocused = line:match('^(%l+) (%w+) ([%d.]+) ([01]+) ([01])$')
    local mode = modes[name]
    gap = tonumber(gap)
    if mode and speeds[speed] and gap and gap <= LONGEST and #fields == 5 then
        mode.speed, mode.gap, mode.fields, mode.unfocused = speeds[speed], gap, fields, unfocused == '1'
    end
    local whose, strategy = line:match('^strategy (%l+) (%l+)$')
    if modes[whose] and following[strategy] then modes[whose].strategy = strategy end
end

local function save()
    local lines = {}
    for name,mode in pairs(modes) do
        if type(mode) == 'table' then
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
    if key == 'gap' then value = math.max(0,math.min(LONGEST,value)) end
    modes[name][key] = value
    save()
end

function modes.turn(name)
    modes.set(name,'strategy',following[modes[name].strategy])
end

return modes
