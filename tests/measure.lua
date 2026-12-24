local E,state,prep,loadmod=dofile('SeedRoute/tests/common.lua')
local search=loadmod('search')
local stake=tonumber(os.getenv('STAKE') or 1)
local seconds=tonumber(os.getenv('LIMIT') or 30)
for _,seed in ipairs({'SOLVE004','TEST1234','SOLVE001','SOLVE002','SOLVE003'}) do
    local s=prep(seed,stake)
    local start=os.clock()
    local stats,result=search(E,state,s,{},loadmod,function(st) return os.clock()-start>seconds end)
    print('RUN',stake,seed,stats.status,stats.attempts,stats.nodes,stats.deepest,os.clock()-start,stats.errors,stats.error or '',result.first and result.first.depth)
    io.flush()
end
