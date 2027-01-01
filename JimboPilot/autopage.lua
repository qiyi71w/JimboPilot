-- The page of the full panel for full auto. Why it stopped stands above on every page.
local modes = ...
local auto = JimboPilot.auto
local autopage = {}
local speeds = {{'native','原版'},{1,'1×'},{4,'4×'}}
local gaps = {0,0.2,0.5,1,2}

-- The panel lends how it writes and how it makes a button. `strategy` makes the one for the strategy of a mode.
function autopage.draw(text, button, strategy, mint, blue, grey)
    local own, running = modes.auto, auto.running()
    if auto.on() then button('hold',running and '暂停' or '继续',10,156,66,blue,not running and not auto.resumable())
    else button('mode','开始自动',10,156,66,blue) end
    button('stop','停止',80,156,52,nil,not auto.on())
    strategy('auto',136,156,66)
    text('倍率',10,201,34,16,grey,true)
    for i,choice in ipairs(speeds) do
        button('speed '..choice[1],choice[2],-3+51*i,188,49,own.speed == choice[1] and mint,not JimboPilot.speed.supported)
    end
    text('间隔',10,233,34,16,grey,true)
    for i,seconds in ipairs(gaps) do
        button('gap '..seconds,('%g'):format(seconds),17+31*i,220,29,own.gap == seconds and mint)
    end
    button('less','-',10,252,24,nil,own.gap == 0)
    text(('%g 秒'):format(own.gap),36,265,44,16)
    button('more','+',82,252,24,nil,own.gap == 5)
    button('unfocused','失焦继续'..(own.unfocused and ' 开' or ' 关'),110,252,92,own.unfocused and mint)
end

function autopage.press(id)
    local gap = modes.auto.gap
    if id == 'less' then modes.set('auto','gap',math.floor(gap*10-(gap > 1 and 5 or 1)+0.5)/10)
    elseif id == 'more' then modes.set('auto','gap',math.floor(gap*10+(gap >= 1 and 5 or 1)+0.5)/10)
    elseif id == 'unfocused' then modes.set('auto','unfocused',not modes.auto.unfocused)
    else
        local what, value = id:match('^(%l+) (.+)$')
        if what == 'gap' then modes.set('auto','gap',tonumber(value))
        elseif what == 'speed' then auto.prefer(tonumber(value) or value)
        elseif what == 'strategy' then modes.turn(value)
        else return false end
    end
    return true
end

return autopage
