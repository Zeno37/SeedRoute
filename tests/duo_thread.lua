-- Run 1..16 live workers of the whole-run search on a deterministic test deck (no window or saves).
local lib=(os.getenv('BALATRO_DIR') or [[C:\Program Files (x86)\Steam\steamapps\common\Balatro]])..'\\love.dll'
love=assert(package.loadlib(lib,'luaopen_love'))()
love.filesystem=require('love.filesystem')
love.thread=require('love.thread')
love.timer=require('love.timer')
local function read(name)
    local f=assert(io.open('SeedRoute/'..name..'.lua','rb'))
    local code=f:read('*a')
    f:close()
    return code
end
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local files=dofile('SeedRoute/tests/fixture.lua')
local mods={}
for _,k in ipairs({'bootstrap','runtime','state','engine','actions','results','guide','search','planner','memo','check','strategy','campaign','transitions','blind','limits','tree','rescue','fastcalc','hscore','aim','foresight','exact','quick','fast','oracle','planrun','relay','deal','siege','routes'}) do mods[k]=read(k) end
local cfg=mod('limits')
local deck=os.getenv('DECK') or 'b_black'
local stake=tonumber(os.getenv('STAKE') or '8')
local seed=os.getenv('SEED') or 'BR04G001'
local cap=tonumber(os.getenv('LIMIT')) or cfg.seconds+60
state.mount(prep(seed,stake,deck),true)
local snap=mod('snapshot').read(E.G,E.SMODS,E,true)
local jobs={}
local workers=tonumber(os.getenv('WORKERS')) or 2
assert(workers>=1 and workers<=16 and workers==math.floor(workers))
local start=love.timer.getTime()
local rank={plan=0,search=0,both=0}
for i=1,workers do
    -- the same roles and seconds as in main.lua: the second of every five workers searches, the others plan the whole run
    local role=workers==1 and 'both' or i%5==2 and 'search' or 'plan'
    rank[role]=rank[role]+1
    local first=role=='plan' and ({60,15,60,60,60,60})[(rank[role]-1)%6+1] or nil
    local out,control=love.thread.newChannel(),love.thread.newChannel()
    local th=love.thread.newThread(read('worker'))
    local inbox=love.thread.newChannel()
    th:start(files,snap,'run',mods,out,control,(i-1)*1000003,nil,rank[role],workers,inbox,nil,role,first)
    jobs[i]={th=th,out=out,control=control,inbox=inbox,st={}}
end
local last=0
local function report(label)
    local totals,ante,blind,ready={},0,0,0
    for _,job in ipairs(jobs) do
        local x=job.st
        ante=math.max(ante,x.deepest or 0)
        blind=math.max(blind,x.best or 0)
        if x.nodes then ready=ready+1 end
        for _,name in ipairs({'nodes','errors','previews','treePicks','backups','hintsUsed','hintsReceived',
            'tacticalRetries','repairs','plans','hits','attempts','rescues','rescued','rescueNodes','exactHands',
            'merged','priors','imports','exports','passes','losses'}) do
            totals[name]=(totals[name] or 0)+(x[name] or 0)
        end
    end
    print(label,seed,deck,stake,('%.2f'):format(love.timer.getTime()-start),
        'ante',ante,'blind',blind,'passes',totals.passes,'losses',totals.losses,'nodes',totals.nodes,'errors',totals.errors,'future',totals.previews,
        'workers',ready,'tree',totals.treePicks,'backup',totals.backups,'tips',totals.hintsUsed,
        'received',totals.hintsReceived,'retry',totals.tacticalRetries,'repairs',totals.repairs,
        'plans',totals.plans,'hits',totals.hits,'attempts',totals.attempts,
        'rescues',totals.rescues,'saved',totals.rescued,'localNodes',totals.rescueNodes,'exact',totals.exactHands,
        'merged',totals.merged,'priors',totals.priors,'imports',totals.imports,'exports',totals.exports)
    io.flush()
end
local result
while not result do
    local paused=0
    for _,j in ipairs(jobs) do
        local it=j.out:pop()
        while it do
            assert(not it.fatal,it.fatal)
            j.st=it.stats
            if it.hints then
                for _,peer in ipairs(jobs) do
                    if peer~=j and peer.inbox:getCount()<3 then peer.inbox:push(it.hints) end
                end
            end
            if it.results and it.results[1] then j.route=it.results[1] end
            if j.st.status=='won' then
                assert(j.route and #j.route.actions==#j.route.guards and j.route.finish)
                result='WON'
            end
            it=j.out:pop()
        end
        assert(not j.th:getError(),j.th:getError())
        if j.st.paused then paused=paused+1 end
    end
    local elapsed=love.timer.getTime()-start
    if paused==workers then result='PAUSED' end
    if elapsed>=cap and not result then result='LIMIT' end
    if elapsed>=last+30 then report('CHECK');last=elapsed end
    love.timer.sleep(0.02)
end
report(result)
for _,j in ipairs(jobs) do j.control:push(true) end
for _,j in ipairs(jobs) do j.th:wait();assert(not j.th:getError(),j.th:getError()) end
