-- Fresh ordinary run. Only the launch is scripted in-process. All actions
-- (including the speed change during the discard) come from the X window.
local speed = JimboPilot.speed
local dir = os.getenv('HOME')..'/evidence/'
local log = assert(io.open(dir..'timing','w'))
local now = love.timer.getTime
local stage, deadline, stable, card, discards = 0, now()+60, 0
local count = 0
local function click(label, x, y)
    stage, deadline, stable = stage+1, now()+15, 0
    count = count+1
    local f = assert(io.open(dir..'click'..count,'w'))
    f:write(JSON.encode({choice=label, x=x, y=y, DISPLAY=os.getenv('DISPLAY'), XAUTHORITY=os.getenv('XAUTHORITY')}))
    f:close()
    log:write(now(),' click ',label,' ',x,' ',y,' speed=',speed.current(),'\n'); log:flush()
end
local function center(node)
    local g = love.graphics
    g.push(); g.origin(); node:translate_container(); prep_draw(node,1)
    local x,y = g.transformPoint(node.VT.w/2,node.VT.h/2)
    g.pop(); g.pop()
    return x,y
end
local function step()
    assert(now()<deadline,'timeout at window stage '..stage..' game state '..tostring(G.STATE))
    assert(G.SETTINGS.GAMESPEED==2)
    if stage==0 then
        if G.STATE==G.STATES.MENU and not G.screenwipe and G.MAIN_MENU_UI then
            stage=-1
            G.FPS_CAP=24
            love.window.updateMode(1264,719,{fullscreen=false,vsync=0}); love.resize(1264,719)
            G.FUNCS.start_run(nil,{stake=1})
        end
        return
    end
    if G.STAGE~=G.STAGES.RUN then return end
    local state = G.STATE
    if stage==4 and state==G.STATES.DRAW_TO_HAND then
        click('4x',1103,443)
    elseif stage==5 and speed.pending==4 then
        assert(speed.current()==2)
        love.graphics.captureScreenshot('pending.png')
        log:write(now(),' deferred during draw, speed=2\n'); log:flush()
        stage=6
    end
    if not G.STATE_COMPLETE or G.CONTROLLER.locked or G.CONTROLLER.lock_input or (G.GAME.STOP_USE or 0)>0 then
        stable=0; return
    end
    stable=stable+1
    if stable<18 then return end
    if stage==-1 and state==G.STATES.BLIND_SELECT and G.blind_select then
        click('expand',1217,235)
        stage=1
    elseif stage==1 and state==G.STATES.BLIND_SELECT and G.blind_select then
        assert(not speed.override and not speed.pending)
        click('blind',center(G.blind_select_opts.small:get_UIE_by_ID('select_blind_button')))
    elseif state==G.STATES.SELECTING_HAND then
        if stage==2 then
            card=G.hand.cards[3]
            discards=G.GAME.current_round.discards_left
            click('card',center(card))
        elseif stage==3 and card.highlighted then
            assert(speed.current()==2 and #G.hand.highlighted==1)
            click('discard',center(G.buttons:get_UIE_by_ID('discard_button')))
        elseif stage==6 and speed.override==4 then
            assert(card.area~=G.hand and G.GAME.current_round.discards_left==discards-1 and not speed.pending)
            click('restore',1150,443)
        elseif stage==7 and not speed.override then
            local captured = io.open(dir..'captured')
            if not captured then return end
            captured:close()
            assert(not speed.pending and speed.current()==2 and G.GAME.current_round.discards_left==discards-1)
            log:write(now(),' restored 2x; discards=',discards,' -> ',discards-1,'\n'); log:flush()
            return true
        end
    end
end
local update = love.update
function love.update(dt)
    update(dt)
    local ok,result = xpcall(step,debug.traceback)
    if not ok or result then
        local f=assert(io.open(dir..'result','w')); f:write(ok and 'ok' or result); f:close()
        love.event.quit()
    end
end
