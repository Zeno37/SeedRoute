local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local engine=mod('engine')(E,state,{})
local acts=mod('actions')(E)
local planner=mod('planner')(E,acts,{checks=0,hits=0},function() end)
local root=prep('SOLVE004',8,'b_black')
state.mount(root,true)
local snap=mod('snapshot').read(G,E.SMODS,E)
snap.areas.hand.config.card_limits.old_slots=nil
local restored=mod('state')(E,snap).read()
assert(restored.hand.config.card_limits.old_slots==8)
assert(snap.areas.hand.config.card_limits.old_slots==nil)
local hand=assert(engine.step(restored,{kind='enter'}))
assert(#hand.hand.cards==8 and planner.eligible(hand))
local memo=mod('memo')()
local node={depth=2,moves=0,sales=0}
assert(not memo(hand,node))
local clone=state.mount(hand,true)
assert(memo(clone,node),'same state')
clone.GAME.pseudorandom.next_roll=0.456
assert(not memo(clone,node),'different RNG')
local earlier=state.mount(clone,true)
assert(not memo(earlier,{depth=1,moves=0,sales=0}),'shorter path')
print('missing capacity, immutable snapshot, memo comparison PASS')

local samples=0
acts.subsets(#hand.hand.cards,1,5,function(ids)
    local expect=planner.points(hand.hand.cards,ids,hand.GAME.hands)
    local actual,info=engine.step(hand,{kind='play',ids=ids})
    assert(actual and info.points==expect,table.concat(ids,',')..' '..expect..' '..tostring(info and info.points))
    samples=samples+1
end)
assert(samples==218)
print('all 218 current-hand scores match game callbacks')
-- Duplicate ranks, A-low straight, kickers and the special poker hands.
for _,keys in ipairs({'S_A S_2 S_3 S_4 S_5','S_K H_K D_K C_K S_3','S_7 S_7 S_7 S_6 S_6',
    'S_7 S_7 S_7 S_7 S_7','S_A H_A C_A D_A S_A','H_9 H_9 H_9 H_9 H_4','C_A D_A S_K C_K D_2'}) do
    local s=state.mount(hand,true)
    local ids={}
    for key in keys:gmatch('%S+') do
        ids[#ids+1]=#ids+1
        s.hand.cards[#ids]:set_base(G.P_CARDS[key])
    end
    local expect=planner.points(s.hand.cards,ids,s.GAME.hands)
    local _,info=engine.step(s,{kind='play',ids=ids})
    assert(info and info.points==expect,keys..' expected '..expect..' got '..tostring(info and info.points))
end
local one=state.mount(hand,true)
one.GAME.blind.chips=1
local r=planner.plan(one)
assert(#r==1 and r[1].kind=='play' and engine.step(one,planner.resolve(one,r[1])))
local none=state.mount(hand,true)
none.GAME.current_round.hands_left=1
none.GAME.blind.chips=99999
assert(planner.plan(none)==false)
local two=state.mount(hand,true)
two.GAME.current_round.discards_left=0
for i,key in ipairs({'S_A','H_A','S_K','H_K','C_4','D_5','S_9','S_7'}) do two.hand.cards[i]:set_base(G.P_CARDS[key]) end
two.GAME.blind.chips=165
local pair=planner.plan(two)
assert(#pair==2 and pair[1].kind=='play' and pair[2].kind=='play')
local mid,first=engine.step(two,planner.resolve(two,pair[1]))
assert(first.points==pair[1].score)
local out,last=engine.step(mid,planner.resolve(mid,pair[2]))
assert(out.STATE==G.STATES.ROUND_EVAL and last.points==pair[2].score)
local j=state.mount(one,true)
for _,key in ipairs({'j_joker','j_half','j_sly','j_zany','j_clever','j_jolly'}) do
    local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[key],{})
    c:add_to_deck()
    G.jokers:emplace(c)
end
E.sync();E.drain()
j=state.capture()
assert(not planner.eligible(j))
local count=0
local iter=acts.iter(j)
while iter() do count=count+1;assert(count<=442) end
assert(count==442,count)
print('special hands, one/two plays, impossible PASS',count)
local mixed=state.mount(j,true)
G.jokers.cards[1]:set_ability(G.P_CENTERS.j_blueprint)
assert(not acts.independent(mixed))
print('order-sensitive fallback PASS')
