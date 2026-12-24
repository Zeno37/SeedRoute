-- A worker behind real channels, then the page for the whole run in the panel: threads, time limit, going on, stop,
-- a route of the whole run, automatic play over several blinds and shops with pauses. env PART=1: up to the stop, 2: the rest.
local T=dofile('SeedRoute/tests/live.lua')
local E,state,mod=T.E,T.state,T.mod
local step=mod('engine')(E,state,{}).step
local K=G.STATES
local function stamp() return mod('snapshot').stamp(G) end
local ok=love.thread.newThread([[
local c,table=...
local t=require("love.timer")
c:push({t=t.getTime(),ok=table[1].key.test,name='测试'})
]])
local c=love.thread.newChannel()
ok:start(c,{{key={test=true}}})
ok:wait()
assert(not ok:getError(),ok:getError())
local v=c:pop()
print('love',love.getVersion(),v.name,v.ok)
-- Reproduce the loader boundary that the standalone Lua VM normally lacks.
-- Lovely must never see a dump path as a file chunk, even for nested loads.
local guard=[[
local compile=loadstring
loadstring=function(src,label)
    assert(type(label)=='string' and label:find('=[SeedRoute ',1,true)==1 and
        not label:find('.lua',1,true), 'unsafe worker chunk name '..tostring(label))
    return compile(src,label)
end
]]
T.patch=function(p,raw) if p:match('worker%.lua$') then return guard..raw end return raw end

local PART=tonumber(os.getenv('PART') or 0)
T.mount(T.prep('KHKSCMUJ',8,'b_black')) -- a hard one: it must not be solved while the time limit is tested
T.load(2)
local view=T.view
local before=stamp()
math.randomseed(44)
local rnd=math.random()
math.randomseed(44)
T.see('种子求解器')
T.click('fold')
assert(view.tab=='run' and not T.button('tab:blind'),'the page for the blind is open outside of a blind')
---------------------------------------------------------------- threads
T.see('2 / 16')
T.click('cpu:-1');T.see('1 / 16');assert(T.saved.workers==1 and not T.button('cpu:-1'))
for _=1,15 do T.click('cpu:1') end
T.see('16 / 16');assert(T.saved.workers==16 and not T.button('cpu:1'))
for _=1,14 do T.click('cpu:-1') end
T.click('fold');assert(not view.expanded and not T.button('cpu:1'))
T.click('fold');T.see('2 / 16')
print('worker picker, saved config, lower and upper limits PASS')
---------------------------------------------------------------- the time limit. Only this test shortens it.
local short
T.patch=function(p,raw)
    if p:match('worker%.lua$') then return guard..raw end
    if short and p:match('limits%.lua$') then local n;raw,n=raw:gsub('seconds=300,','seconds=0.55,');assert(n==1) end
    return raw
end
for i=1,PART<2 and 2 or 0 do
    short=i==1
    T.click('start:run');T.see('正在求解')
    assert(T.button('stop') and not T.button('tab:blind') and not T.button('start:run'))
    if short then
        T.wait('还没找到通关路线',15)
        local nodes=view.stats.nodes
        assert(nodes>0)
        T.click('resume');T.see('正在求解')
        T.wait('还没找到通关路线',15)
        assert(view.stats.nodes>nodes,'no progress after going on')
        T.click('stop')
    else
        for _=1,20 do T.frame();love.timer.sleep(0.02) end
        T.click('fold');T.see('求解中')
        T.click('fold');T.click('stop')
    end
    T.wait('已停止',8)
    assert(before==stamp() and view.stats.errors==0,view.stats.error)
    T.click('back');T.see('开始求解')
    print(short and 'time limit, going on, stop PASS' or 'folded while searching, stop PASS')
end
assert(math.random()==rnd,'the search has used the random numbers of the game')
T.patch=function(p,raw) return p:match('worker%.lua$') and guard..raw or raw end
if PART==1 then assert(T.keys==0) return end

---------------------------------------------------------------- a whole run
local s=T.prep('SOLVE004')
T.mount(s);T.frame()
assert(not view.mode,'another run: the old result is still there')
before=stamp()
T.click('cpu:1');T.click('cpu:1')
T.click('start:run')
local _,t=T.wait('找到通关路线',60)
T.wait(function() return not view.running end,40)
local r=view.results[1]
T.click('copy');assert(T.clipboard:find('Boss通过',1,true) and T.clipboard:find('整局求解',1,true) and before==stamp())
print(('whole run: route after %.1f s, %d steps'):format(t,#r.steps))
local x=s
for i,a in ipairs(r.actions) do x=assert(step(x,a),'step '..i) end
assert(x.GAME.won and x.GAME.dollars+x.GAME.current_round.dollars==r.cash)
-- the first two dozen steps go through blinds and shops: pauses, moved cards, jokers and consumables
T.mount(s);T.frame()
assert(view.results[1]==r)
T.click('auto')
local n,shops,blinds=0,0,0
local function reverse(m) local p={};for i=1,m do p[i]=m+1-i end return p end
while n<24 do
    assert(T.play(1)==1,tostring(view.halted))
    n=n+1
    if G.STATE==K.SHOP then shops=shops+1 elseif G.STATE==K.SELECTING_HAND then blinds=blinds+1 end
    if n%3~=0 then
        T.click('pause')
        assert(view.index==n+1)
        if n%3==1 then
            for _,k in ipairs({'jokers','consumeables','hand'}) do if G[k] and #G[k].cards>1 then T.drag(G[k],reverse(#G[k].cards)) end end
        end
        now=stamp()
        for _=1,20 do T.frame(0.1) end
        assert(now==stamp())
        T.click('continue');assert(view.auto,view.message)
    end
end
T.click('pause')
assert(shops>0 and blinds>0)
T.click('continue')
local rest=T.play()
assert(view.finished and G.GAME.dollars==r.cash and G.GAME.won,view.halted)
print(('automatic play of the whole run: %d steps, pauses in %d blinds and %d shops PASS'):format(n+rest,blinds,shops))
assert(T.keys==0)
print('run panel tests PASS')
