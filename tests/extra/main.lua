local start = Game.start_run
function Game:start_run(args)
    start(self,args)
    G.GAME.round_resets.hands = G.GAME.round_resets.hands + 1
end
