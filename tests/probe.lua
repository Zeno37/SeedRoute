-- Development diagnostic. This intentionally screens seeds, not a pass-rate benchmark.
local E,state,prep,module=dofile('SeedRoute/tests/common.lua')
local search=module('search')
local runs=tonumber(os.getenv('NSEEDS') or '20')
for i=1,runs do
    local seed=string.format('GOLD%04d',i)
    local s=prep(seed,8)
    local start=os.clock()
    local stats,result=search(E,state,s,{},module,function(st)
        return st.attempts>1 or os.clock()-start>4
    end)
    if stats.deepest>=6 or stats.errors>0 then
        print(seed,stats.status,stats.deepest,stats.nodes,stats.errors,stats.error or '')
        io.flush()
    end
end
