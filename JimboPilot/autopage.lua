-- The page of the full panel for full auto: for this run, and for one run after the other. Why it stopped stands above on
-- every page.
local modes, scoreboard = ...
local auto, series = JimboPilot.auto, JimboPilot.series
local autopage = {}
local speeds = {{'native','原版'},{1,'1×'},{4,'4×'}}
local gaps = {0,0.2,0.5,1,2}
-- 'auto' for this run, 'plan' and 'pace' for continuous play, 'warning' before the first one, and 'missing' for the decks
-- that could come up although they cannot be played.
local view = 'auto'
local colors, text, button, strategy

-- Whose speed and gap stand on the page.
local function whose() return view == 'pace' and 'series' or 'auto' end

local function rhythm()
    local own = modes[whose()]
    text('倍率',10,201,34,16,colors.grey,true)
    for i,choice in ipairs(speeds) do
        button('speed '..choice[1],choice[2],-3+51*i,188,49,own.speed == choice[1] and colors.mint,not JimboPilot.speed.supported)
    end
    text('间隔',10,233,34,16,colors.grey,true)
    for i,seconds in ipairs(gaps) do
        button('gap '..seconds,('%g'):format(seconds),17+31*i,220,29,own.gap == seconds and colors.mint)
    end
    button('less','-',10,252,24,nil,own.gap == 0)
    text(('%g 秒'):format(own.gap),36,265,44,16)
    button('more','+',82,252,24,nil,own.gap == 5)
    button('unfocused','失焦继续'..(own.unfocused and ' 开' or ' 关'),110,252,92,own.unfocused and colors.mint)
end

local views = {}
function views.auto()
    local running = auto.running()
    if auto.on() then
        button('hold',running and '暂停' or '继续',10,156,66,colors.blue,not running and not auto.resumable())
        button('stop','停止',80,156,52)
    else
        button('mode','开始自动',10,156,66,colors.blue)
        button('page plan','持续运行',80,156,52)
    end
    strategy('auto',136,156,66)
    rhythm()
end

function views.plan()
    local running, plan = auto.running(), series.plan()
    if auto.on() then
        button('hold',running and '暂停' or '继续',10,156,50,colors.blue,not running and not auto.resumable())
        button('stop','停止',63,156,44)
        button('finish','打完本局停止',110,156,92,plan.last and colors.mint)
    elseif plan then
        button('go on','继续运行',10,156,66,colors.blue)
        button('page auto','返回',80,156,52)
        button('give up','放弃',136,156,66)
    else
        button('series','开始持续',10,156,66,colors.blue)
        button('page auto','返回',80,156,52)
        strategy('series',136,156,66)
    end
    local own = modes.plan
    local goal = own.goal
    local endless = own.endless
    -- A plan that was begun keeps its number.
    if plan then goal, endless = plan.goal, plan.goal == 0 end
    local fixed = plan ~= nil or endless
    button('goal -10','-10',10,188,30,nil,fixed or goal == 1)
    button('goal -1','-',42,188,22,nil,fixed or goal == 1)
    text(endless and '不限' or goal..' 局',66,201,40,16)
    button('goal 1','+',108,188,22,nil,fixed or goal == 999)
    button('goal 10','+10',132,188,30,nil,fixed or goal == 999)
    button('endless','不限',164,188,38,endless and colors.mint,plan ~= nil)
    button('deck same','沿用当前牌组',10,220,94,own.deck == 'same' and colors.mint)
    button('deck random','随机牌组',108,220,94,own.deck == 'random' and colors.mint)
    text('结果页停',10,265,46,16,colors.grey,true)
    button('rest -1','-',58,252,22,nil,own.rest == 0)
    text(own.rest == 0 and '立即' or own.rest..' 秒',82,265,34,16)
    button('rest 1','+',118,252,22,nil,own.rest == 60)
    button('page pace','倍率间隔',144,252,58)
end

function views.pace()
    button('page plan','返回',10,156,44)
    text('胜利再停',60,169,52,16,colors.grey,true)
    button('extra -1','-',116,156,24,nil,modes.plan.extra == 0)
    text(modes.plan.extra..' 秒',142,169,34,16)
    button('extra 1','+',178,156,24,nil,modes.plan.extra == 60)
    rhythm()
end

function views.warning()
    text('会用当前档案连续开新局',12,168,188,17)
    text('胜负统计、连胜和解锁都会改变',12,192,188,17)
    text('想分开，就先换一个档案',12,216,188,16,colors.grey)
    button('page plan','返回',10,252,66)
    button('agree','开始',80,252,122,colors.blue)
end

function views.missing()
    text('抽到这些牌组会停下，难度还不能自动打',12,166,188,16,colors.gold)
    for i,deck in ipairs(series.missing()) do
        text(scoreboard.name('Back',deck.key),12+(i-1)%3*64,184+math.floor((i-1)/3)*16,60,15)
    end
    button('page plan','知道了',136,252,66)
end

-- The panel lends how it writes, how it makes a button and its colors. `turner` makes the button for the strategy of a mode.
function autopage.draw(write, make, turner, palette)
    text, button, strategy, colors = write, make, turner, palette
    local kind = auto.kind()
    -- What is played or waits for an answer comes first.
    if kind == 'auto' then view = 'auto'
    elseif kind and view ~= 'pace' and view ~= 'missing' then view = 'plan' end
    views[view]()
end

-- A plan that waits for an answer comes first. What the panel told of a broken one has been seen by then.
function autopage.open() view, series.damaged = auto.asking() and 'plan' or 'auto', nil end

function autopage.press(id)
    if type(id) ~= 'string' then return false end
    local mode, plan = whose(), modes.plan
    local gap = modes[mode].gap
    if id == 'less' then modes.set(mode,'gap',math.floor(gap*10-(gap > 1 and 5 or 1)+0.5)/10)
    elseif id == 'more' then modes.set(mode,'gap',math.floor(gap*10+(gap >= 1 and 5 or 1)+0.5)/10)
    elseif id == 'unfocused' then modes.set(mode,'unfocused',not modes[mode].unfocused)
    elseif id == 'series' then
        if plan.warned then auto.start('series') else view = 'warning' end
    elseif id == 'agree' then
        modes.set('plan','warned',true)
        view = 'plan'
        auto.start('series')
    elseif id == 'finish' then if auto.kind() == 'series' then series.finish() end
    elseif id == 'go on' then auto.answer(true)
    elseif id == 'give up' then auto.answer(false)
    elseif id == 'endless' then modes.set('plan','endless',not plan.endless)
    else
        local what, value = id:match('^(%l+) (.+)$')
        if what == 'gap' then modes.set(mode,'gap',tonumber(value))
        elseif what == 'speed' then auto.prefer(tonumber(value) or value,mode)
        elseif what == 'strategy' then modes.turn(value)
        elseif what == 'page' then view = value
        elseif what == 'goal' or what == 'rest' or what == 'extra' then modes.set('plan',what,plan[what]+tonumber(value))
        elseif what == 'deck' then
            modes.set('plan','deck',value)
            if value == 'random' and series.missing()[1] then view = 'missing' end
        else return false end
    end
    return true
end

return autopage
