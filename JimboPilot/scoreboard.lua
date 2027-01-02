-- The page of results in the full panel, and the line of results in both views.
local results, tally = ...
local scoreboard = {}
local paper,grey = {1,1,0.97},{0.77,0.86,0.86}
-- The colors of the panel. Its buttons know them by identity.
local colors
-- What is open: the sums, the filters, the values of one filter, the list of runs or a single run.
local view, aspect, at = 'sums', nil, 1
local one
local filter = {kind='auto'}
-- What the values in use are called, for as long as they are in use.
local titles = {}
-- Whose entries are on the page, and who has been told of the lines that cannot be read.
local owner
local acknowledged = setmetatable({},{__mode='k'})

local function name(set,key) return localize{type='name_text',set=set,key=key} end
scoreboard.name = name
local ranges = {{value='series'},{value='launch'},{value=10},{value=50},{value=100}}
local kinds = {auto='纯自动',mixed='混合',manual='手动'}
local strategies = {fast='快速',balanced='均衡',deep='深度',mixed='混合策略',none='未记录策略'}
scoreboard.strategies = strategies
-- By aspect: what it is called while it is not used, and what a value is called. `entry` is one that has the value.
local aspects = {
    {id='range',all='全部对局',label=function(v)
        return v=='series' and '本次持续运行' or v=='launch' and '本次启动' or '最近 '..v..' 局'
    end},
    {id='kind',all='全部类型',label=function(v) return kinds[v] end},
    {id='deck',all='全部牌组',label=function(v) return name('Back',v) end},
    {id='stake',all='全部难度',label=function(v)
        local stake = G.P_CENTER_POOLS.Stake[v]
        return stake and name('Stake',stake.key) or '难度 '..v
    end},
    {id='package',all='全部版本',label=function(v,entry)
        if v=='none' then return '未用推理包' elseif v=='mixed' then return '多个版本' end
        return entry.packages[1].package
    end},
    {id='strategy',all='全部策略',label=function(v) return strategies[v] or v end}}
for _,a in ipairs(aspects) do aspects[a.id] = a end

-- Sums and lists are made anew only when an entry or the filter has changed.
local made, chosen, sum, auto
local function refresh()
    local rows, lost, whose = results.entries()
    -- Nothing of one profile stays for the next.
    if owner ~= whose then owner, view, at, one, filter, titles = whose, 'sums', 1, nil, {kind='auto'}, {} end
    if made ~= rows then
        made, chosen = rows, nil
        auto = tally.sum(tally.select(rows,{kind='auto'}))
    end
    if not chosen then
        chosen = tally.select(rows,filter)
        sum = tally.sum(chosen)
    end
    return rows, lost
end

-- The values to choose from. A value in use stays on offer even if no run has it any more.
local function choices(a)
    local list = {{label=a.all}}
    local found = a.id=='range' and ranges or a.id=='kind' and {{value='auto'},{value='mixed'},{value='manual'}} or tally.values(made,a.id)
    local used = filter[a.id]
    local offered = used == nil
    for _,v in ipairs(found) do
        list[#list+1] = {value=v.value,label=a.label(v.value,v.one),one=v.one}
        offered = offered or v.value == used
    end
    if not offered then list[#list+1] = {value=used,label=titles[a.id]} end
    if a.id~='package' then return list end
    -- Two packages of the same name are told apart by their contents.
    local named = {}
    for _,c in ipairs(list) do named[c.label] = (named[c.label] or 0)+1 end
    for _,c in ipairs(list) do
        local p = named[c.label] > 1 and c.one and c.one.packages[1]
        if p then
            c.label = c.label..' '..p.engine:sub(1,4)..p.sha256:sub(1,4)
        end
    end
    return list
end
local function label(a)
    if filter[a.id] == nil then return a.all end
    for _,c in ipairs(choices(a)) do if c.value == filter[a.id] then return c.label end end
end

local function percent(rate) return ('%.1f%%'):format(100*rate) end

-- All automatic runs of the profile, whatever the page is filtered by.
function scoreboard.line()
    refresh()
    return scoreboard.told('纯自动',auto)
end
function scoreboard.told(label, s)
    if not s.rate then return label..'战绩 暂无' end
    return ('%s %d胜%d负 %s 连胜%d 最高%d'):format(label,s.won,s.lost,percent(s.rate),s.wins,s.mostWins)
end

function scoreboard.unsaved() return results.failed and '战绩未保存，会自动重试' end
-- What went wrong with the files. That some lines cannot be read is said until the page was opened, and on the page.
function scoreboard.trouble(open)
    local _, lost = refresh()
    if results.failed then return scoreboard.unsaved() end
    if lost == 0 then return end
    if open then acknowledged[owner] = true end
    if open or not acknowledged[owner] then return '部分战绩读不出，原文件未改动' end
end

function scoreboard.open() view, at = 'sums', 1 end

local function nav(button, text, back, count)
    button('board:'..back,'返回',10,252,44)
    if count > 1 then
        button('board:less','上一页',58,252,48,nil,at==1)
        text(at..'/'..count,107,265,45,16)
        button('board:more','下一页',154,252,48,nil,at==count)
    end
end

local function sums(text, button)
    local used, only = 0, nil
    for _,a in ipairs(aspects) do if filter[a.id] ~= nil then used, only = used+1, a end end
    button('board:filters','筛选 '..(used==0 and '无' or used==1 and label(only) or used..' 项'),10,156,122)
    button('board:runs','逐局',136,156,66,nil,not chosen[1])
    if not chosen[1] then
        text(made[1] and '没有符合筛选的对局' or '暂无战绩',12,208,188,17)
        text(made[1] and '其他对局共 '..#made..' 局' or '开着助手打的对局会记在这里',12,232,188,16,grey)
        return
    end
    local function row(y, left, right, color)
        text(left,14,y,92,17,color,true)
        text(right,112,y,88,17,color,true)
    end
    row(197,'胜率 '..(sum.rate and percent(sum.rate) or '暂无'),sum.won..' 胜 '..sum.lost..' 负')
    row(221,'开始 '..sum.started..' 局','中断 '..sum.broken..' 局',grey)
    row(245,'连胜 '..sum.wins,'最高 '..sum.mostWins,grey)
    row(269,'连败 '..sum.losses,'最高 '..sum.mostLosses,grey)
end

local function filters(text, button)
    for i,a in ipairs(aspects) do
        local on = filter[a.id] ~= nil
        button('board:aspect:'..a.id,label(a),10+(i-1)%2*98,156+math.floor((i-1)/2)*32,94,on and colors.mint)
    end
    button('board:sums','返回',10,252,44)
    button('board:default','恢复默认',118,252,84)
end

local options = {}
local function values(text, button)
    local a = aspects[aspect]
    local list = choices(a)
    local count = math.ceil(#list/6)
    at = math.min(at,count)
    for i=1,6 do
        local c = list[(at-1)*6+i]
        if c then
            local id = 'board:value:'..tostring(c.value)
            options[id] = c
            button(id,c.label,10+(i-1)%2*98,156+math.floor((i-1)/2)*32,94,filter[aspect]==c.value and colors.mint)
        end
    end
    nav(button,text,'filters',count)
end

local outcomes = {win='胜',loss='负',broken='中断'}
local tints = {win='mint',loss='red',broken='gold'}
local function runs(text, button)
    local count = math.max(1,math.ceil(#chosen/3))
    at = math.min(at,count)
    for i=1,3 do
        -- The newest comes first.
        local r = chosen[#chosen-(at-1)*3-i+1]
        if r then
            local _, y = button('board:run:'..r.id,nil,10,124+i*32,192)
            text(outcomes[r.result] or '进行中',15,y+12,38,16,colors[tints[r.result]] or paper,true)
            text(os.date('%m-%d',r.started),56,y+12,38,16,paper,true)
            text(name('Back',r.deck),97,y+12,60,16,paper,true)
            text('底注 '..r.ante,160,y+12,38,16,paper,true)
        end
    end
    nav(button,text,'sums',count)
end

local function span(seconds)
    local m = math.floor(seconds/60)
    if m >= 60 then return ('%d 小时 %d 分'):format(math.floor(m/60),m%60) end
    return ('%d 分 %d 秒'):format(m,math.floor(seconds%60))
end
-- One fact to a line. What was never there is said to be missing.
local function facts(r)
    local player, helper = r.made.player or 0, 0
    for by,count in pairs(r.made) do if by ~= 'player' then helper = helper+count end end
    local result = r.result=='win' and '胜利' or r.result=='broken' and '中断，没有胜负' or r.result and (r.left and '失败：重开或放弃'
        or '失败：'..(r.blind and name('Blind',r.blind) or '盲注暂无')) or '进行中'
    local day, over = '%Y-%m-%d', r.ended and os.date('%H:%M',r.ended)
    if over and os.date(day,r.ended) ~= os.date(day,r.started) then over = os.date('%m-%d %H:%M',r.ended) end
    local lines = {
        result,
        name('Back',r.deck)..'  '..aspects.stake.label(r.stake),
        '底注 '..r.ante..'  回合 '..r.round,
        '最高单手 '..(r.best>0 and number_format(r.best) or '暂无'),
        os.date(day..' %H:%M',r.started)..' 至 '..(over or '暂无'),
        '用时 '..span(r.seconds),
        kinds[tally.kind(r)]..'  玩家 '..player..' 次  助手 '..helper..' 次',
        '决策 '..r.decisions..' 次  平均 '..(r.timed>0 and ('%.2f 秒'):format(r.waited/r.timed) or '暂无'),
        '策略 '..(r.decisions>0 and aspects.strategy.label(tally.strategy(r)) or '暂无')..'  推演 '..r.rollouts..' 次',
        '种子 '..r.seed}
    if r.joined then table.insert(lines,7,'中途开始记录，此前算玩家操作') end
    if not r.packages[1] then lines[#lines+1] = '推理包 暂无'; lines[#lines+1] = '权重 暂无' end
    for _,p in ipairs(r.packages) do
        lines[#lines+1] = '推理包 '..p.package
        lines[#lines+1] = '权重 '..p.sha256:sub(1,12)
    end
    return lines
end
local function single(text, button)
    local lines = facts(one)
    local count = math.ceil(#lines/4)
    at = math.min(at,count)
    for i=1,4 do
        local line = lines[(at-1)*4+i]
        if line then text(line,14,145+i*23,184,16,paper,true) end
    end
    nav(button,text,'list',count)
end

local views = {sums=sums,filters=filters,values=values,runs=runs,run=single}
-- `text` and `button` are those of the panel, `palette` has its colors.
function scoreboard.draw(text, button, palette)
    colors = palette
    refresh()
    views[view](text,button)
end

-- Where the list was left for a single run.
local place = 1
function scoreboard.press(id)
    local what = type(id) == 'string' and id:match('^board:(.*)$')
    if not what then return false end
    local run, which = what:match('^run:(.*)$'), what:match('^aspect:(.*)$')
    if what == 'less' then at = at-1
    elseif what == 'more' then at = at+1
    elseif what == 'default' then filter, chosen = {kind='auto'}, nil
    elseif which then view, aspect, at = 'values', which, 1
    elseif options[id] then filter[aspect], titles[aspect], chosen, view = options[id].value, options[id].label, nil, 'filters'
    elseif run then
        for _,r in ipairs(made) do if r.id == run then one, view, place, at = r, 'run', at, 1 end end
    elseif what == 'list' then view, at = 'runs', place
    else view, at = what, 1 end
    return true
end

return scoreboard
