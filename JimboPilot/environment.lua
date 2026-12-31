-- What guidance, single steps and speeds were checked with. 1x and 4x passed
-- their comparison with the native game on both platforms listed here.
local environment = {}
local major, minor = love.getVersion()
local verifiedVersion = G.VERSION == '1.0.1o-FULL' and major == 11 and minor == 5
    and tostring(SMODS.version) == '1.0.0~BETA-1503a'
    and tostring(SMODS.Mods.Lovely.version) == '0.9.0'
    and (jit.os == 'Linux' or jit.os == 'Windows') and jit.arch == 'x64'

-- mod_list is still being built while the entry file runs. Mods already
-- contains the full dependency resolution, including later priorities.
local function verifiedMods()
    for id, mod in pairs(SMODS.Mods) do
        if mod ~= SMODS.current_mod and mod ~= SMODS and id ~= 'Balatro' and id ~= 'Lovely'
            and not mod.disabled and (mod.can_load or mod.lovely) then return false end
    end
    return true
end

environment.supported = verifiedVersion and verifiedMods()
if not environment.supported then environment.reason = verifiedVersion and '模组未验证' or '版本未验证' end
return environment
