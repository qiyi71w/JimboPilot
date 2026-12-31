-- An explicit 1x is a choice even if the native setting happens to be 1x.
-- All pending choices belong to the current run; there is no deferred event.
local speed = {}
local run
local major, minor = love.getVersion()
local verifiedVersion = G.VERSION == '1.0.1o-FULL' and major == 11 and minor == 5
    and tostring(SMODS.version) == '1.0.0~BETA-1503a'
    and tostring(SMODS.Mods.Lovely.version) == '0.9.0'
    and love.system.getOS() == 'Linux' and jit.arch == 'x64'

-- mod_list is still being built while the entry file runs. Mods already
-- contains the full dependency resolution, including later priorities.
local function verifiedMods()
    for id, mod in pairs(SMODS.Mods) do
        if mod ~= SMODS.current_mod and mod ~= SMODS and id ~= 'Balatro' and id ~= 'Lovely'
            and not mod.disabled and (mod.can_load or mod.lovely) then return false end
    end
    return true
end
local supported = verifiedVersion and verifiedMods()

local function playing()
    return G.STAGE == G.STAGES.RUN and G.GAME and not G.GAME.challenge
        and G.STATE ~= G.STATES.GAME_OVER and not G.GAME.win_notified
end

function speed.visible()
    return playing() and not (G.SETTINGS.paused or G.OVERLAY_MENU or G.OVERLAY_TUTORIAL or G.screenwipe)
end

function speed.current()
    return speed.override or G.SETTINGS.GAMESPEED
end

local function button(box, id, callback)
    if not box or box.REMOVED or not box.states.visible then return false end
    local node = box:get_UIE_by_ID(id)
    return node and node.states.visible and node.config.button == callback
end

function speed.idle()
    local c = G.CONTROLLER
    if not speed.visible() or not G.STATE_COMPLETE or c.locked or c.lock_input
        or c.locks.frame_set or c.locks.frame or c.dragging.target or (G.GAME.STOP_USE or 0) > 0 then return false end
    for _, queue in pairs(G.E_MANAGER.queues) do
        for _, event in ipairs(queue) do
            -- Two events outlive a settled decision in this build: the background
            -- spin, and the pulse of a Joker that is ready to trigger.
            if event.blocking then return false end
            local src = debug.getinfo(event.func, 'S')
            local spin = src.linedefined == 2360 and src.short_src:match('game.lua$')
            local pulse = src.linedefined == 1317 and src.short_src:match('functions/common_events.lua$')
            if not spin and not (pulse and not event.blockable) then return false end
        end
    end
    return true
end

function speed.ready()
    if not speed.idle() then return false end
    local state, states = G.STATE, G.STATES
    if state == states.BLIND_SELECT then
        local name = G.GAME.blind_on_deck
        return name and G.blind_select and G.blind_select_opts and
            button(G.blind_select_opts[name:lower()], 'select_blind_button', 'select_blind')
    elseif state == states.SELECTING_HAND then
        -- Play/discard are normally disabled until a card is selected. Selection itself is legal.
        return G.buttons and G.buttons.states.visible and G.hand and #G.hand.cards > 0
    elseif state == states.ROUND_EVAL and G.round_eval then
        -- Cash out lives in its own UIBox, not under G.round_eval.
        for _, box in ipairs(G.I.UIBOX) do
            if button(box, 'cash_out_button', 'cash_out') then return true end
        end
    elseif state == states.SHOP then
        return button(G.shop, 'next_round_button', 'toggle_shop')
    elseif G.booster_pack and G.booster_pack.states.visible and G.pack_cards and G.pack_cards.cards then
        return #G.pack_cards.cards > 0 and G.GAME.pack_choices > 0
    end
    return false
end

local function apply(value)
    speed.pending = nil
    if value == 'native' then value = nil end
    speed.override = value
    G.JIMBOPILOT_SPEED = value
end

function speed.update()
    local current = G.STAGE == G.STAGES.RUN and G.GAME or nil
    if run ~= current then
        run = current
        apply(nil)
    elseif current and not playing() then
        -- win_notified precedes the actual victory overlay. Keep the clock
        -- through the remaining scoring events and release at the paused result.
        speed.pending = nil
        local overlay, controller = G.OVERLAY_MENU, G.CONTROLLER
        if speed.override and overlay and overlay.config.no_esc and G.SETTINGS.paused
            and not controller.locked and not controller.lock_input
            and not controller.locks.frame and not controller.locks.frame_set
            and (G.STATE == G.STATES.GAME_OVER or G.STATE == G.STATES.ROUND_EVAL and current.win_notified)
            and overlay:get_UIE_by_ID('jimbo_spot') then apply(nil) end
    elseif speed.pending and speed.ready() then
        apply(speed.pending)
    end
end

function speed.request(value)
    if value ~= 'native' and value ~= 1 and value ~= 4 then return false end
    if value ~= 'native' and not JimboPilot.guidance.enabled then return false end
    if not supported or not playing() or run ~= G.GAME then return false end
    if value == (speed.override or 'native') then
        speed.pending = nil
    elseif speed.ready() then
        apply(value)
    else
        speed.pending = value
    end
    return true
end

function speed.restore()
    return speed.request('native')
end

speed.supported = supported
if not supported then speed.reason = verifiedVersion and '模组未验证' or '版本未验证' end
return speed
