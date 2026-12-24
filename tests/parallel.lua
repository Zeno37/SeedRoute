-- Measures parallel worker speedup of the whole-run search: time to first verified win.
local lib=(os.getenv('BALATRO_DIR') or [[C:\Program Files (x86)\Steam\steamapps\common\Balatro]])..'\\love.dll'
local init=assert(package.loadlib(lib,'luaopen_love'))
love=init()
love.filesystem=require('love.filesystem')
love.thread=require('love.thread')
love.timer=require('love.timer')
local function read(path)
    local f=assert(io.open('SeedRoute/'..path..'.lua','rb'))
    local s=f:read('*a')
    f:close()
    return s
end
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
state.mount(prep(os.getenv('SEED') or 'SOLVE004'),true)
local snap=mod('snapshot').read(E.G,E.SMODS,E)
local files,_,_=dofile('SeedRoute/tests/fixture.lua')
local mods={}
for _,key in ipairs({'bootstrap','runtime','state','engine','actions','results','guide','search','planner','memo','check','strategy','campaign','transitions','blind','limits','tree','rescue','fastcalc','hscore','aim','foresight','exact','quick','fast','oracle','planrun','relay','deal','siege','routes'}) do mods[key]=read(key) end
local function run(n,cap)
    local jobs={}
    for i=1,n do
        local out,control=love.thread.newChannel(),love.thread.newChannel()
        local th=love.thread.newThread(read('worker'))
        th:start(files,snap,'run',mods,out,control,(i-1)*1000003)
        jobs[#jobs+1]={th=th,out=out,control=control}
    end
    local start=love.timer.getTime()
    local won,lastStats=false,nil
    while love.timer.getTime()-start<cap and not won do
        for _,j in ipairs(jobs) do
            local item=j.out:pop()
            while item do
                assert(not item.fatal,item.fatal)
                if item.stats then
                    lastStats=item.stats
                    if item.stats.status=='won' then won=true end
                end
                item=j.out:pop()
            end
        end
        if won then
            for _,j in ipairs(jobs) do j.control:push(true) end
        end
        love.timer.sleep(0.005)
    end
    for _,j in ipairs(jobs) do j.control:push(true); j.th:wait() end
    assert(not jobs[1].th:getError(),jobs[1].th:getError())
    return won,love.timer.getTime()-start,lastStats
end
local seconds=tonumber(os.getenv('LIMIT') or 60)
local won1,t1,st1=run(1,seconds)
local won2,t2,st2=run(2,seconds)
print(string.format('1 worker : won=%s %.1fs attempts=%d deepest=%d',tostring(won1),t1,st1 and st1.attempts or 0,st1 and st1.deepest or 0))
print(string.format('2 workers: won=%s %.1fs attempts=%d deepest=%d',tostring(won2),t2,st2 and st2.attempts or 0,st2 and st2.deepest or 0))
assert(won1 and won2,'no win found')
