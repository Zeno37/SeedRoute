-- Run-mode profiler: where do trials die, and how fast does the frontier move.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local seed=os.getenv('SEED') or 'TEST1234'
local seconds=tonumber(os.getenv('LIMIT') or 25)
local s=prep(seed,1)
local start,last=os.clock(),0
local function snapshot(stats)
    local d={}
    for a,c in pairs(stats.deaths or {}) do d[#d+1]=a..':'..c end
    table.sort(d)
    print(string.format('t=%.0fs attempts=%d nodes=%d dead=%d fail=%d roll=%d back=%d width=%d frontier=%d deepest=%d hits=%d reused=%d deaths[%s]',
        os.clock()-start,stats.attempts,stats.nodes,stats.deadends or 0,stats.failures or 0,
        stats.rollouts or 0,stats.backtracks or 0,stats.width or 0,stats.frontier or 0,
        stats.deepest or 0,stats.hits or 0,stats.reused or 0,table.concat(d,' ')))
    io.flush()
end
local st,result=mod('search')(E,state,s,{},mod,function(stats)
    if os.clock()-start>seconds then return true end
    if os.clock()-last>=5 then last=os.clock(); snapshot(stats) end
    return false
end)
snapshot(st)
print('FINAL',seed,st.status,st.errors,result.first and result.first.depth)
