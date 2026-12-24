-- Regressions of the whole-run search. All cases are synthetic, using the ordinary rules offline.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local sim=mod('engine')(E,state,{})
local acts=mod('actions')(E)
local policy=mod('strategy')(E)
local guide=mod('guide')(E,acts,policy)
local function fixed() return 0.5 end
local function firstOptions(s,style)
    return guide(s,fixed,1,{depth=0},style or 'power',false)
end
local function fixture(tarot)
    local hand=sim.step(prep('CHECK001',8,'b_black'),{kind='enter'})
    state.mount(hand,true)
    G.GAME.current_round.hands_left=1
    G.GAME.current_round.discards_left=0
    for i,k in ipairs({'S_A','D_K','C_K','H_K','S_9','D_7','C_5','H_2'}) do
        G.hand.cards[i]:set_base(G.P_CARDS[k])
    end
    if tarot then
        local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[tarot],{})
        c:add_to_deck()
        G.consumeables:emplace(c)
    end
    E.drain();E.sync()
    return state.capture()
end
local root=fixture('c_death')
local best,count=0,0
acts.choices(root,function(a)
    if a.kind=='play' then
        local out,info=sim.step(root,a)
        assert(not out and info.lost)
        count=count+1
        best=math.max(best,info.points)
    end
end)
assert(root.GAME.blind.chips==300 and best==180 and count==218)
local fwd={kind='use',zone='consumeables',index=1,ids={1,2}}
local rev=acts.reversePair(root,fwd)
local first=assert(sim.step(root,fwd))
local other=assert(sim.step(root,rev))
assert(first.hand.cards[1].base.id==13 and first.hand.cards[2].base.id==13)
assert(other.hand.cards[1].base.id==14 and other.hand.cards[2].base.id==14)
local win,info=sim.step(first,{kind='play',ids={1,2,3,4}})
assert(win and info.cleared and info.points==700)
local function targets(s)
    local n=0
    for _,a in ipairs(firstOptions(s)) do if a.kind=='use' then n=n+1 end end
    return n
end
assert(targets(root)==56)
assert(targets(fixture('c_hanged_man'))==36 and targets(fixture('c_chariot'))==8)
do
    local st=mod('search')(E,state,root,{},mod,function(x)
        return x.rollouts>0 or x.attempts>3 or x.nodes>80
    end)
    assert(st.rollouts==1 and st.errors==0,st.error)
    print('Death 180 -> 700 threshold 300 PASS',st.nodes)
end
assert(#root.consumeables.cards==1 and root.GAME.chips==0)
local boss=prep('BOSSROLL',8,'b_black')
boss.GAME.used_vouchers.v_directors_cut=true
boss.GAME.dollars=40
boss.GAME.blind_on_deck='Boss'
boss.GAME.round_resets.blind_choices.Boss='bl_wall'
local reroll=firstOptions(boss,'repair')[1]
assert(reroll.kind=='boss')
local swapped=assert(sim.step(boss,reroll))
assert(swapped.GAME.dollars==30)
for _,a in ipairs(guide(swapped,fixed,1,{action=reroll},'repair')) do assert(a.kind~='boss') end
print('all tarot targets, both copy directions, boss reroll limit PASS')
-- Force a bad opening model suggestion. The independent search of one blind can
-- still find three kings and prove it by actually playing the selected cards.
local bare=fixture()
bare.GAME.blind.chips=170
local function low(name)
    if name~='guide' then return mod(name) end
    return function(...)
        local original,value,score=mod(name)(...)
        return function(s,...)
            if s.STATE==G.STATES.SELECTING_HAND then return {{kind='play',ids={8},model=500,priority=75}} end
            return original(s,...)
        end,value,score
    end
end
local st=mod('search')(E,state,bare,{},low,function(x)
    return x.rollouts>0 or x.attempts>2 or x.nodes>50
end,{id=7,count=8,aim=false})
assert(st.errors==0 and st.rescues==1 and st.rescued==1 and st.exactHands==1,st.error or st.exactHands)
assert(st.rescueNodes<=mod('limits').localBudget*2 and bare.GAME.chips==0)
local eq=mod('memo')('compare')
local copy=state.mount(bare,true)
assert(eq(bare,copy,{},{}))
copy.GAME.pseudorandom.probe=0.25
assert(not eq(bare,copy,{},{}))
print('bounded one-blind fallback, stable input and RNG-sensitive equality PASS')
-- Different prefixes with the same kind of shop can use a weak prior.
-- They cannot fetch each other's deterministic outcomes.
local shop=sim.step(win,{kind='cash'})
local treeStats={}
local tree=mod('tree')(mod('limits'),{id=1,count=1},treeStats,mod('transitions')({}).key)
local profile=policy.profile(shop,{})
local one={depth=1,action={kind='enter'}}
local two={depth=1,action={kind='skip'}}
local leave={kind='next',priority=50}
local choices={leave,{kind='reroll',priority=42}}
local row=tree.select(shop,one,choices,true,nil,profile)
local after={prev=one,action=leave,depth=2}
tree.attach(row,after,leave)
tree.backup(after,0.22)
local another=tree.select(shop,two,choices,true,nil,profile)
assert(treeStats.updates==1 and treeStats.priors==1 and row.row~=another.row)
print('soft experience reuses a prior only PASS')
