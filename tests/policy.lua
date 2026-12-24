-- Controlled game-callback regressions for shopping, planets and cache keys.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local policy=mod('strategy')(E)
local sim=mod('engine')(E,state,{})
local guide=mod('guide')(E,mod('actions')(E),policy)
local root=sim.step(prep('CHECK001',8,'b_black'),{kind='enter'})
local function add(zone,key)
    local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[key],{})
    c:add_to_deck()
    zone:emplace(c)
    E.drain();E.sync()
end
local function position(cash,known,target,hands)
    state.mount(root,true)
    local m=G.GAME
    m.dollars=cash
    m.hands.Straight.played=known and 4 or 0
    m.blind.chips=target
    m.current_round.hands_left=hands or 1
    m.current_round.discards_left=0
    for i,k in ipairs({'S_2','D_3','C_4','H_5','S_6','D_8','C_Q','H_A'}) do
        G.hand.cards[i]:set_base(G.P_CARDS[k])
    end
    add(G.consumeables,'c_saturn')
    return state.capture()
end
local cheap=state.mount(root,true)
cheap.GAME.blind.chips=1
cheap.GAME.dollars=12
local shop=sim.step(sim.step(cheap,{kind='play',ids={1}}),{kind='cash'})
local c=shop.shop_jokers.cards[1]
assert(c.config.center_key=='c_saturn')
local a={kind='instant',zone='shop_jokers',index=1}
local function proposed(s,allow)
    for _,choice in ipairs(guide(s,function() return 0.5 end,1,{},'growth',allow)) do
        if choice.zone==a.zone and choice.index==1 and choice.kind==a.kind then return true end
    end
    return false
end
for _,amount in ipairs({24,25}) do
    local s=state.mount(shop,true)
    s.GAME.hands.Straight.played=7
    s.GAME.dollars=amount+c.cost
    local p=policy.planet(s,a,{})
    assert(p.common and p.balance==amount and p.wanted==(amount==25))
    assert(proposed(s,false)==p.wanted and proposed(s,true))
end
local cold=state.mount(shop,true)
cold.GAME.dollars=90
assert(not proposed(cold,false) and proposed(cold,true))
local hist={[1]={Flush={7,500},Straight={1,100}}}
cold.GAME.hands.Straight.played=100
cold.GAME.hands.Flush.played=8
assert(not policy.planet(cold,a,{history=hist}).common)
assert(policy.planet(cold,a,{}).common)
print('shop threshold after price and recent play history PASS')
local stats={hits=0,failedHits=0}
local cache=mod('transitions')(stats)
local play={kind='play',ids={2,3}}
cache.put(root,play,0,nil,nil)
assert(cache.get(root,{kind='play',ids={2,3}}) and stats.failedHits==1)
assert(not cache.get(root,{kind='play',ids={3,2}}))
assert(not cache.get(root,{kind='play',ids={2,3},hand={2,1,3,4,5,6,7,8}}))
assert(not cache.get(state.mount(root,true),play))
local memo=mod('memo')()
local node={depth=3,sales=0,moves=0,risky=0,wanted=0}
assert(not memo(root,node))
local poor=state.mount(root,true)
poor.GAME.dollars=poor.GAME.dollars-1
assert(not memo(poor,node))
poor=state.mount(poor,true)
poor.GAME.pseudorandom.next_roll=0.42
assert(not memo(poor,node))
print('failed transition identity, order, money and RNG isolation PASS')
local base=position(25,true,100)
local early=policy.profile(base,{})
assert(policy.weights(early)[1]==40)
local late=state.mount(base,true)
late.GAME.round_resets.ante=7
local last=policy.profile(late,{})
assert(policy.weights(last)[1]==45)
local runner=G.P_CENTERS.j_runner
local joker=E.Card(0,0,1,1,G.P_CARDS.empty,runner,{})
assert(policy.adjust(joker,base,early,'growth')>policy.adjust(joker,late,last,'growth'))
state.mount(base,true)
add(G.jokers,'j_photograph')
add(G.jokers,'j_hanging_chad')
local synergy=state.capture()
local p=policy.profile(synergy,{})
assert(p.combo>early.combo)
local q=policy.adjust(G.jokers.cards[2],synergy,p,'combo')
assert(q>policy.adjust(G.jokers.cards[2],synergy,early,'combo'))
local picks=guide(synergy,function() return 0.5 end,1,{},'combo',false)
assert(#picks>0)
local win=assert(sim.step(synergy,{kind='play',ids={7,1,2,3,4}}))
assert(win.STATE==G.STATES.ROUND_EVAL)
local h=policy.grade(win,{coverage=2.5})
local l=policy.grade(win,{coverage=1.01})
assert(h[1]>l[1])
-- Rules named after an item must name one that exists.
for _,name in ipairs({'guide','strategy','actions','tree','rescue','campaign','siege','planrun'}) do
    local f=assert(io.open('SeedRoute/'..name..'.lua','rb'))
    local text=f:read('*a');f:close()
    for k in text:gmatch('[%a_][%w_]*') do
        if k:match('^[jcvmb]_%l') or k:match('^bl_%l') or k:match('^tag_%l') then
            assert(G.P_CENTERS[k] or G.P_BLINDS[k] or G.P_TAGS[k],name..'.lua: '..k)
        end
    end
end
-- A proposed play or discard puts the jokers that multiply to the right of those that add.
for _,k in ipairs({'j_cavendish','j_flower_pot','j_loyalty_card','j_steel_joker','j_drivers_license','j_caino','j_card_sharp'}) do
    state.mount(root,true)
    add(G.jokers,k);add(G.jokers,'j_joker')
    local order=guide(state.capture(),function() return 0.5 end,1,{},'power',false)[1].jokers
    assert(order and order[1]==2 and order[2]==1,k)
end
print('stage weights, build-aware growth and synergies PASS')
