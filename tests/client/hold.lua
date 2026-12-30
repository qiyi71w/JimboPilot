-- Shared shop and pack gestures. Observe the controller after its own update,
-- not the raw mouse event, so a miss cannot masquerade as a refused reply.
return function(gate,requests,reply,refresh,input,wait,shot,note,order,alternative)
    local guide,step=JimboPilot.guidance,JimboPilot.step
    local calls,sends=gate.calls,gate.sends
    local req=requests[#requests]
    assert(reply(req,order)); wait('button',guide.target)
    local node=guide.target()
    input(5,5)
    assert(reply(req,alternative,2) and guide.plan().kind==alternative.kind)
    assert(reply(req,order,3) and guide.target()==node)
    local function press(cancel)
        local count,held=#requests,0
        gate.observe=function()
            local controller=G.CONTROLLER
            if not controller.is_cursor_down then return end
            local down=controller.cursor_down.target
            assert((down.config.button_UIE or down)==node)
            held=held+1
            assert(#requests==count and gate.calls==calls)
            if held==1 then
                assert(not reply(req,alternative,4) and not step.start())
                note('late refused',node.ID,count,guide.status)
            elseif held==2 then
                love.graphics.captureScreenshot('held-'..count..(cancel and '-cancel' or '-accept')..'.png')
            end
        end
        input(node,nil,cancel)
        gate.observe=nil
        note('held frames',node.ID,held,cancel and 'cancel' or 'accept')
        assert(held>=2 and not G.CONTROLLER.is_cursor_down and not reply(req,alternative,5))
        if cancel then assert(gate.calls==calls) end
    end
    local plan=guide.plan()
    press(true)
    assert(requests[#requests]==req and guide.plan()==plan and guide.target()==node)
    shot('retained')
    req=refresh()
    local count=#requests
    press(true)
    wait('one fresh request',function() return #requests>count end)
    assert(#requests==count+1 and not guide.plan())
    req=requests[#requests]
    assert(reply(req,order) and guide.target()==node)
    gate.hold='first'; input('F9'); wait('armed',function() return gate.blocked end)
    local old=gate.ticket
    press(true)
    gate.hold=false; gate.release(old)
    assert(step.status=='已停止' and gate.sends==sends and guide.target()==node)
    press(false)
    wait('manual acceptance',function() return gate.calls>calls end)
    wait('new decision',function() return requests[#requests]~=req and JimboPilot.speed.ready() end)
    gate.release(old)
    assert(gate.calls==calls+1 and gate.sends==sends and not guide.plan())
    shot('manual-settled')
    return requests[#requests].view
end
