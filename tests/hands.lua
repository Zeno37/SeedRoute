-- The searches work on plain FFI arrays: an index past the end corrupts memory and kills the game later.
-- Run them with arrays that check every index. The exact planner: blinds with more hands than usual (Burglar, Grabber,
-- Nacho Tong), very small and very large decks. Both searches: inside whole plans, with Blue Seals.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local engine=mod('engine')(E,state,{})
local real=require('ffi')
local reads,copies=0,0
local DATA,TYPE={},{}
local function checked(name,arr,size,each)
    local function view(base)
        local function index(i)
            reads=reads+1
            if type(i)~='number' or i%1~=0 or base+i<0 or base+i>=size then
                error(('%s index %s, size %d'):format(name,tostring(i),size-base),3)
            end
            return base+i
        end
        return setmetatable({[DATA]={arr=arr,base=base,size=size,each=each}},{__add=function(_,o) return view(base+o) end,
            __index=function(_,i) return arr[index(i)] end,__newindex=function(_,i,v) arr[index(i)]=v end})
    end
    return view(0)
end
local mock,known={},{}
function mock.typeof(ct,of)
    if known[ct] and not of then return known[ct] end
    of=of and of[TYPE]
    local c=of and real.typeof(ct,of) or real.typeof(ct)
    local one,size=ct:match('^(.*)%[([%d?]+)%]$')
    local each=one and (one=='$' and real.sizeof(of) or real.sizeof(one))
    local t=setmetatable({[TYPE]=c},{__call=function(_,n)
        size=tonumber(size) or size
        if size=='?' then return checked(ct,c(n),n,each) end
        return checked(ct,c(),size,each)
    end})
    if not of then known[ct]=t end
    return t
end
function mock.new(ct,n) return mock.typeof(ct)(n) end
function mock.sizeof(t) return real.sizeof(t[TYPE]) end
function mock.copy(a,b,len)
    copies=copies+1
    a,b=a[DATA],b[DATA]
    for _,x in ipairs{a,b} do
        if len>(x.size-x.base)*x.each then error(('copy of %d bytes, %d are there'):format(len,(x.size-x.base)*x.each),2) end
    end
    real.copy(a.arr+a.base,b.arr+b.base,len)
end
-- the checks themselves
local a=mock.new('int32_t[4]')
a[3]=7;(a+1)[0]=5
assert(a[1]==5 and (a+2)[1]==7 and not pcall(function() return a[4] end) and not pcall(function() (a+2)[2]=1 end) and not pcall(function() return a[-1] end))
local b=mock.typeof('struct { double x; int32_t y; }[?]')(3)
b[2].y=9
assert(b[2].y==9 and not pcall(function() return b[3] end) and not pcall(mock.copy,b,a,24) and pcall(mock.copy,a,b,16))

local X=mod('exact')(E)
package.loaded.ffi=mock
local aim=mod('aim')(E,mod('hscore')(E))
local quick=mod('quick')(E,X)
package.loaded.ffi=real
for _,case in ipairs({{hands=5,discards=2,chips=6000},{hands=8,discards=0,chips=40000},{hands=9,discards=3,chips=40000},
    {hands=4,discards=3,chips=900,cards=3},{hands=4,discards=3,chips=9000,cards=11},{hands=4,discards=4,chips=60000,cards=150}}) do
    local s=prep('HANDS001',8,'b_blue')
    if case.cards then
        state.mount(s,true)
        for i=#G.playing_cards,case.cards+1,-1 do G.playing_cards[i]:remove() end
        for i=#G.playing_cards+1,case.cards do
            G.playing_card=G.playing_card+1
            local c=E.copy_card(G.playing_cards[1+i*7%52],nil,nil,G.playing_card)
            c:add_to_deck();G.playing_cards[i]=c;G.deck:emplace(c)
        end
        E.sync();E.drain()
        s=state.capture()
    end
    state.mount(engine.step(s,{kind='enter'}),true)
    local m=G.GAME
    m.blind.chips,m.current_round.hands_left,m.current_round.discards_left=case.chips,case.hands,case.discards
    for _,key in ipairs({'j_gros_michel','j_half','j_joker'}) do
        local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[key],{})
        c:add_to_deck();G.jokers:emplace(c)
    end
    E.drain();E.sync()
    s=state.capture()
    local best,why=aim.plan(s,{feas=60000,sims=200})
    assert(best,why)
    print(('%d hands, %d discards, %d cards: best line %s of %d'):format(case.hands,case.discards,#s.playing_cards,best.total,case.chips))
end
local before=reads
local O=mod('oracle')(E,mod('foresight')(E),X,mod('fast')(E,X),{quick=quick,aim=aim})
for n,seed in ipairs{'KHKSCMUJ','1U1DWDIT'} do
    state.mount(prep(seed,8,'b_black'),true)
    for i=n,#G.playing_cards,7 do G.playing_cards[i]:set_seal('Blue',true,true) end
    if n==2 then -- a joker that grows with spare discards
        local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS.j_burnt,{})
        c:add_to_deck();G.jokers:emplace(c)
    end
    E.sync();E.drain()
    local t0=os.clock()
    O.improve(state.capture(),{width=3,strict=true,need=0.97,salt=7*n,noise=0.5,tend=n==2,stop=function() return os.clock()-t0>6 end})
    assert(not O.stats.aimError,O.stats.aimError)
end
print(('plans: %d builds, %d searches for lines that keep Blue Seal cards'):format(O.stats.eval,O.stats.save or 0))
assert(reads>before and O.stats.eval>100)
print(('planner arrays, %d checked accesses, %d copies PASS'):format(reads,copies))
