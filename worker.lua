-- mode: 'run' (search.lua) or 'blind' (inblind.lua). goal: what the blind is to bring.
local files,snap,mode,modules,output,control,noise,goal,id,count,inbox,heapLimit,role,first=...
heapLimit=tonumber(heapLimit)
first=tonumber(first) -- LOVE 11.5 turns a number into a string if it is the last start() argument after a table
-- LOVE's JIT settings start ~40 traces per simulated action here and half of them abort. Only compile what is really
-- hot: +30-40% nodes/s with 16 workers. The planner spends its time in its own loops instead of the rules: it wants them
-- compiled early. The collector runs in fewer, larger slices and with less floating garbage, since
-- all Lua states of the process (game and workers) share the 2 GB below 0x80000000.
local function tuned(planner)
    pcall(function()
        local start=require('jit.opt').start
        if planner then start('hotloop=200','hotexit=30','maxside=100','maxtrace=8000','tryside=4')
        else start('hotloop=2000','hotexit=200','maxside=8','maxtrace=8000','tryside=2') end
    end)
end
tuned(role~='search')
collectgarbage('setpause',150)
collectgarbage('setstepmul',800)
-- Each parallel worker gets a different noise stream so its beam explores
-- differently. Seed 913 alone keeps every existing test deterministic.
_G.routeNoise=noise
local timer=require('love.timer')
local start=timer.getTime()
local function main()
    local function module(n)
        return assert(loadstring(modules[n],'=[SeedRoute module '..n..']'))()
    end
    local E=module('bootstrap')(files,snap)
    module('runtime')(E,snap)
    -- Exact shortcuts for the vanilla rules. When any rule function differs from
    -- the verified version it changes nothing and says why.
    local fast=module('fastcalc')(E)
    -- This VM's private copy of the rule sources (2 MB). Every chunk is compiled by now.
    for k in pairs(files) do files[k]=nil end
    local state=module('state')(E,snap)
    local root=state.read()
    local last,revision,stopping=0,-1,false
    local slice=mode=='run' and module('limits').seconds or 0
    local untilTime=start+slice
    local pausedTime=0
    local ctx={id=id or 1,count=count or 1,rules=fast,role=role,first=first,tuned=tuned}
    -- Seconds of work. The time shares of the searches must not count a pause.
    function ctx.clock() return timer.getTime()-pausedTime end
    local function report(stats,result,force)
        stats.slowRules=stats.slowRules or fast.reason
        local now=timer.getTime()
        if control:pop()==true then stopping=true end
        -- A failed allocation inside compiled code cannot be caught: it ends the whole game. Collect early, and when the
        -- live data itself is large, drop the cached states. Every one of them can be simulated again.
        if heapLimit and collectgarbage('count')>heapLimit then
            collectgarbage()
            if collectgarbage('count')>heapLimit*0.65 then
                if ctx.relieve then ctx.relieve() end
                if ctx.clear then ctx.clear() end
                collectgarbage()
                -- What is left is in use. Without more room every tick would collect the whole heap again;
                -- main.lua watches the total and gives up workers if the process gets close to its limit.
                heapLimit=math.max(heapLimit,collectgarbage('count')*1.5)
            end
        end
        if slice>0 and not force and not stopping and not result.first and
            stats.phase~='replay' and now>=untilTime then
            stats.paused=true
            output:push({stats=stats})
            local command=control:demand()
            local resume=timer.getTime()
            pausedTime=pausedTime+resume-now
            stopping=command~='continue'
            untilTime=resume+slice
            now,last,stats.paused=resume,-1,false
        end
        if force or ((now-last>=0.2 or result.revision>revision and now-last>=0.05) and output:getCount()<2) then
            local changed=force or revision~=result.revision
            if inbox and (ctx.receive or ctx.meet) then
                for _=1,16 do
                    local item=inbox:pop()
                    if not item then break end
                    if item.plan then if ctx.meet then ctx.meet(item) end -- a plan of another planner
                    elseif ctx.receive then ctx.receive(item) end
                end
            end
            output:push({stats=stats,results=changed and result.list() or nil,hints=ctx.outbox,plan=ctx.plan})
            ctx.outbox,ctx.plan=nil,nil
            last,revision=now,result.revision
        end
        return stopping
    end
    local stats,result
    if mode=='blind' then stats,result=module('inblind')(E,state,root,snap.names,module,report,goal,ctx)
    else stats,result=module('search')(E,state,root,snap.names,module,report,ctx) end
    report(stats,result,true)
end
local ok,msg=xpcall(main,debug.traceback)
if not ok then output:push({fatal=msg}) end
