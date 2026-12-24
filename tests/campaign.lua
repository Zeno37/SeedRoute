-- Controlled final boss and planet fallback. Uses a test-only search budget.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local sim=mod('engine')(E,state,{})
local s=prep('BOSSTEST',8,'b_black')
local m=s.GAME
m.round_resets.ante,m.round_resets.blind_ante=8,8
m.round_resets.blind_choices.Boss='bl_wall'
m.blind_on_deck='Boss'
m.round=22
s=sim.step(s,{kind='enter'})
state.mount(s,true)
local m=G.GAME
m.dollars=12
m.blind.chips=350
m.current_round.hands_left=1
m.current_round.discards_left=0
for i,k in ipairs({'S_2','D_3','C_4','H_5','S_6','D_8','C_Q','H_A'}) do G.hand.cards[i]:set_base(G.P_CARDS[k]) end
local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS.c_saturn,{})
c:add_to_deck()
G.consumeables:emplace(c)
E.drain()
E.sync()
local ref=state.capture()
local function solve(s,aim)
    local t=os.clock()
    local st,result=mod('search')(E,state,s,{},mod,function(stats,r) return os.clock()-t>3 or stats.attempts>25 end,{id=1,count=1,aim=aim or false})
    print(st.status,st.width,st.attempts,st.errors,st.hits,st.failedHits,st.reused,st.backtracks,result.first and result.first.risky)
    assert(st.errors==0,st.error)
    return st,result.first
end
local st,r=solve(ref)
assert(st.status=='won' and st.attempts>=4 and st.failedHits>0 and st.retries>0)
assert(r.risky>0 and r.actions[1].kind=='use' and #r.guards==#r.actions)
assert(ref.GAME.hands.Straight.level==1 and #ref.consumeables.cards==1 and ref.GAME.chips==0)
local check=mod('check')
local walk=ref
for i,action in ipairs(r.actions) do
    local now=check.read(walk,G.STATES)
    for k,v in pairs(r.guards[i]) do assert(now[k]==v,k) end
    walk=assert(sim.step(walk,action))
end
assert(walk.GAME.won and walk.STATE==G.STATES.ROUND_EVAL)
local easy=state.mount(ref,true)
easy.GAME.blind.chips=100
local normal,ok=solve(easy)
local lost=state.mount(ref,true)
lost.GAME.blind.chips=999999
local miss,no=solve(lost)

assert(normal.status=='won' and normal.attempts==1 and ok.risky==0 and ok.actions[1].kind=='play')
assert(not no and miss.status=='stopped' and miss.width==mod('limits').widths[4] and miss.backtracks>=24)
print('whole run: normal first, rescue fallback, replay guards, wider retry and cancellation PASS')
-- Even an adversarially low estimate may not reject a real winning move.
local function low(name)
    if name~='guide' then return mod(name) end
    return function(...)
        local picks,value,score=mod(name)(...)
        return function(...)
            local options=picks(...)
            for _,a in ipairs(options) do a.model=1 end
            return options
        end,value,score
    end
end
-- The exact hand planner finds the easy win at once and proves nothing it cannot reach.
local quick,fine=solve(easy,true)
assert(quick.status=='won' and quick.attempts==1 and quick.aimLines==1 and fine.risky==0)
local hopeless,none=solve(lost,true)
assert(not none and hopeless.status=='stopped' and hopeless.aimLost>=1)
print('exact hand planner wins at once and gives up on a hopeless blind PASS')
local bare=state.mount(ref,true)
bare.GAME.blind.chips=100
bare=assert(sim.step(bare,{kind='sell',zone='consumeables',index=1}))
do
    local st,res=mod('search')(E,state,bare,{},low,function(stats) return stats.attempts>2 end)
    assert(st.status=='won' and st.errors==0 and res.first.actions[1].kind=='play')
    local st2=mod('search')(E,state,lost,{},mod,function(stats) return stats.attempts>20 end,{id=1,count=1,aim=false})
    assert(st2.status=='stopped' and st2.width==mod('limits').widths[4])
    print('low estimate and widening PASS',st2.width)
end
-- A winner that cannot be replayed from the original snapshot must never
-- enter the UI or become eligible for automatic execution.
local function mismatch(name)
    if name~='engine' then return mod(name) end
    return function(...)
        local engine=mod(name)(...)
        local original,serial=engine.step,0
        function engine.step(...)
            local s,info=original(...)
            if info and info.done then
                serial=serial+1
                info.text=info.text..' test '..serial
            end
            return s,info
        end
        return engine
    end
end
local rejected,none=mod('search')(E,state,bare,{},mismatch,function(x) return x.errors>0 end)
assert(rejected.errors>0 and rejected.status=='stopped' and not none.first)
print('intentional replay mismatch safely rejected PASS')
