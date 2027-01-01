-- Filters and sums over the entries of results.lua, oldest first. Nothing here reads the game or a file.
local tally = {}

-- Who made the moves: `auto` if the assistant made them all, `manual` if the player did, `mixed` if both. What happened
-- before the entry was begun is put down to the player.
function tally.kind(one)
    local player, helper = one.joined, false
    for by,count in pairs(one.made) do
        if count > 0 then
            if by == 'player' then player = true else helper = true end
        end
    end
    return helper and (player and 'mixed' or 'auto') or 'manual'
end

-- The only one, `mixed` for several, and `none` if there was none.
function tally.strategy(one)
    local found = 'none'
    for name,count in pairs(one.strategies) do
        if count > 0 then
            if found ~= 'none' then return 'mixed' end
            found = name
        end
    end
    return found
end

function tally.package(one)
    local first = one.packages[1]
    if one.packages[2] then return 'mixed' end
    return first and first.package..' '..first.engine..' '..first.sha256 or 'none'
end

function tally.deck(one) return one.deck end
function tally.stake(one) return one.stake end
-- The continuous run that it was part of.
function tally.plan(one) return one.plan end

local aspects = {'kind','deck','stake','package','strategy','plan'}

-- The entries with all the values that `filter` names. Then `filter.range` takes those of this launch, those of the newest
-- continuous run, or the last so many.
function tally.select(rows, filter)
    local out, plan = {}, nil
    if filter.range == 'series' then
        for i=#rows,1,-1 do if rows[i].plan then plan = rows[i].plan; break end end
        if not plan then return out end
    end
    for _,one in ipairs(rows) do
        local fits = (filter.range ~= 'launch' or one.here) and (not plan or one.plan == plan)
        for _,aspect in ipairs(aspects) do
            if filter[aspect] ~= nil and tally[aspect](one) ~= filter[aspect] then fits = false; break end
        end
        if fits then out[#out+1] = one end
    end
    local excess = type(filter.range) == 'number' and #out-filter.range or 0
    if excess <= 0 then return out end
    return {unpack(out,excess+1)}
end

-- The values of one aspect that occur, each once, with one entry that has it.
function tally.values(rows, aspect)
    local list, seen = {}, {}
    for _,one in ipairs(rows) do
        local value = tally[aspect](one)
        if not seen[value] then seen[value] = true; list[#list+1] = {value=value,one=one} end
    end
    return list
end

-- Interrupted runs and the one still being played count as started only: they neither enter the rate nor end a row of
-- wins. `rate` is nil until a run was won or lost.
function tally.sum(rows)
    local sum = {started=#rows,won=0,lost=0,broken=0,wins=0,mostWins=0,losses=0,mostLosses=0}
    for _,one in ipairs(rows) do
        if one.result == 'win' then
            sum.won, sum.wins, sum.losses = sum.won+1, sum.wins+1, 0
            sum.mostWins = math.max(sum.mostWins,sum.wins)
        elseif one.result == 'loss' then
            sum.lost, sum.losses, sum.wins = sum.lost+1, sum.losses+1, 0
            sum.mostLosses = math.max(sum.mostLosses,sum.losses)
        elseif one.result == 'broken' then sum.broken = sum.broken+1 end
    end
    if sum.won+sum.lost > 0 then sum.rate = sum.won/(sum.won+sum.lost) end
    return sum
end

return tally
