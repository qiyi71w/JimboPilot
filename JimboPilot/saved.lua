-- What a saved run carries so that its public counts go on. When and how often the game saves is its own affair.
-- The game's file takes plain values only, so pages and counts are kept as the JSON text that the package gets.
local record, page = ...
-- Dice of our own, so that the game's never notice.
local dice = love.math.newRandomGenerator(os.time(), math.floor(love.timer.getTime()*1e6)%2^32)

-- This part stands beside the run, not in it: saved without the assistant it is gone, and can never belong to an
-- older table than the rest of the file.
local save = save_run
function save_run(...)
    local before = G.culled_table
    save(...)
    -- The game leaves its last table as it is when it does not save.
    if G.culled_table == before then return end
    local p, one = record.kept()
    if not p then return end
    local turned = one and one.turned
    if type(turned) == 'table' then turned = page.encode(turned) end
    G.culled_table.JimboPilot = {page=p.text,counts=p.counts,command=one and one.command,turned=turned}
end

-- One line of JSON that holds a table.
local function whole(text)
    if type(text) ~= 'string' or text:find('%c') then return false end
    local ok, value = pcall(JSON.decode,text)
    return ok and type(value) == 'table'
end

local start = Game.start_run
function Game:start_run(args, ...)
    start(self,args,...)
    -- The name of this run for the package and the records. It stays with the run, whatever becomes of the counts.
    local name = G.GAME.jimbopilot
    if type(name) ~= 'string' or #name ~= 16 or name:find('%X') then
        G.GAME.jimbopilot = ('%08x%08x'):format(dice:random(0,2^32-1),dice:random(0,2^32-1))
    end
    local kept = args and args.savetext and args.savetext.JimboPilot
    if type(kept) ~= 'table' or not whole(kept.page) or not whole(kept.counts) then return record.begin() end
    if kept.command == nil then return record.begin(kept.page,kept.counts) end
    if type(kept.command) ~= 'string' or kept.command:find('[^%w_ ]') or not whole(kept.turned) then return record.begin() end
    record.begin(kept.page,kept.counts,{n=0,command=kept.command,turned=kept.turned,loaded=true})
end
