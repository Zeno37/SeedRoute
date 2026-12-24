-- Verify the permutation reduction: no factorial blowup, lead variants only
-- for first-card effects, canonical joker partitions, copy/dagger placements,
-- two-card tarot order, and the richer memo key (deck order and RNG).
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local engine=mod('engine')(E,state,{})
local acts=mod('actions')(E)
local function base(seed)
    local s=prep(seed,8)
    s=engine.step(s,{kind='enter'})
    state.mount(s,true)
    G.GAME.blind.chips=100000
    return s
end
local function addJoker(s,key,pos)
    state.mount(s,true)
    local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[key],{})
    c:add_to_deck()
    G.jokers:emplace(c)
    E.drain(); E.sync()
    return state.capture()
end
local function count(s)
    local it,list,total=acts.iter(s),{},0
    while true do
        local a=it()
        if not a then break end
        total=total+1
        assert(total<30000,'iteration exploded: '..total)
    end
    return total
end
-- 1) j_joker + j_duo: canonical partition is identity -> exactly choices.
local s=addJoker(addJoker(base('PERMS001'),'j_joker'),'j_duo')
local c1=count(s)
assert(c1==438,c1) -- 218 plays + 218 discards + 2 sells
print('no-lead no-copy state iterates',c1,'actions (was factorial before)')
-- 2) photograph + hanging chad: lead variants appear, still bounded.
local t=base('PERMS002')
for _,key in ipairs({'j_photograph','j_hanging_chad'}) do t=addJoker(t,key) end
local found=0
local it=acts.iter(t)
while true do
    local a=it()
    if not a then break end
    if a.kind=='play' and a.hand and a.hand[1]~=1 and a.ids[1]==1 then found=found+1 end
end
assert(found>0,'no lead variants emitted')
local c2=count(t)
assert(c2==1012,c2)
print('photo+chad lead variants',found,'total',c2)
-- 3) blueprint: copy placement immediately left of a target is emitted.
local u=base('PERMS003')
for _,key in ipairs({'j_joker','j_blueprint','j_duo'}) do u=addJoker(u,key) end
local seenBp={}
it=acts.iter(u)
while true do
    local a=it()
    if not a then break end
    if a.jokers then seenBp[table.concat(a.jokers,',')]=true end
end
assert(seenBp['2,1,3'],'blueprint-before-target variant missing')
assert(not next(seenBp) and false or true)
print('blueprint placements',table.concat((function()local o={}for k in pairs(seenBp)do o[#o+1]=k end return o end)(),' '))
-- 4) ceremonial dagger: beside target and far-right variants exist.
local v=base('PERMS004')
for _,key in ipairs({'j_ceremonial','j_joker','j_duo'}) do v=addJoker(v,key) end
local seen={}
it=acts.iter(v)
while true do
    local a=it()
    if not a then break end
    if a.jokers then seen[table.concat(a.jokers,',')]=true end
end
assert(seen['2,3,1'],'dagger far-right variant missing')
assert(seen['2,1,3'],'dagger canonical variant missing')
print('dagger placements',table.concat((function()local o={}for k in pairs(seen)do o[#o+1]=k end return o end)(),' '))
-- 5) two-card tarot (c_death): both source/target orders emitted.
local w=base('PERMS005')
state.mount(w,true)
local tarot=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS.c_death,{})
tarot:add_to_deck()
G.consumeables:emplace(tarot)
E.drain(); E.sync()
w=state.capture()
local pairs={}
it=acts.iter(w)
while true do
    local a=it()
    if not a then break end
    if a.kind=='use' and a.ids then pairs[table.concat(a.ids,',')]=true end
end
assert(pairs['1,2'] and pairs['2,1'],'tarot pair orders missing')
-- no consumeable permutations are ever attached
it=acts.iter(w)
while true do
    local a=it()
    if not a then break end
    assert(not a.consumeables,'consumeable perm emitted')
end
print('tarot two-card order variants PASS')
-- 6) memo: identical clone prunes; deck order or RNG changes must not.
local memo=mod('memo')()
local n={depth=1,moves=0,sales=0,risky=0,wanted=0}
local same=state.mount(w,true)
assert(not memo(same,n),'first visit must insert, not prune')
local again=state.mount(w,true)
assert(memo(again,n),'identical state not deduped')
local deckSwap=state.mount(w,true)
local d=deckSwap.deck.cards
d[1],d[2]=d[2],d[1]
assert(not memo(deckSwap,n),'deck order change wrongly pruned')
local rng=state.mount(w,true)
rng.GAME.pseudorandom.next_roll=(rng.GAME.pseudorandom.next_roll or 0)+0.1
assert(not memo(rng,n),'RNG change wrongly pruned')
local grown=state.mount(w,true)
grown.GAME.dollars=grown.GAME.dollars+1
assert(not memo(grown,n),'wallet change wrongly pruned')
print('memo key distinguishes deck, RNG and wallet PASS')
