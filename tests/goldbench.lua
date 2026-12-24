-- Black deck, gold stake sweep of the whole-run search. Prints win/deepest/attempts per seed.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local seconds=tonumber(os.getenv('LIMIT') or 45)
local seeds={}
local list=os.getenv('SEEDS') or 'GOLDB01 GOLDB02 GOLDB03 GOLDB04 SOLVE004 TEST1234'
for s in (list:gsub('%s+',' ')):gmatch('%S+') do seeds[#seeds+1]=s end
for _,seed in ipairs(seeds) do
    local s=prep(seed,8,'b_black')
    local start=os.clock()
    local st,result=mod('search')(E,state,s,{},mod,function(stats)
        return os.clock()-start>seconds
    end)
    local d={}
    for a,c in pairs(st.deaths or {}) do d[#d+1]=a..':'..c end
    table.sort(d)
    print('GOLD',seed,st.status,'attempts',st.attempts,'nodes',st.nodes,'deepest',st.deepest,
        'plans',st.plans,'retries',st.retries,'previews',st.previews,'maxPool',st.maxPool or 0,'width',st.width,
        'sec',string.format('%.1f',os.clock()-start),'errors',st.errors,'repairs',st.repairs or 0,
        'deaths['..table.concat(d,' ')..']','depth',result.first and result.first.depth or 0)
    io.flush()
end
