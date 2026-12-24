-- A route may only contain what the game's own interface offers, and it has to number the cards as the game shows them.
-- The deck of a real run has large card IDs, so shift them before the fixture is read.
local real=dofile
dofile=function(name)
    if name~='SeedRoute/tests/fixture.lua' then return real(name) end
    local files,snap,loadmod=real(name)
    for _,a in pairs(snap.areas) do for _,d in ipairs(a.cards) do d.ID=d.ID+800000;d.unique_val=1-d.ID/1603301 end end
    snap.ID=900000
    return files,snap,loadmod
end
local E,state,prep,mod=real('SeedRoute/tests/common.lua')
dofile=real
local G=E.G
local K=G.STATES
local engine=mod('engine')(E,state,{})
local function edit(s,f) state.mount(s,true);f(G.GAME);return state.capture() end
local function no(s,...) for _,a in ipairs({...}) do assert(engine.step(s,a)==nil,'accepted: '..a.kind..' in state '..s.STATE) end end
local function yes(s,a) return (assert(engine.step(s,a),'refused: '..a.kind)) end

local start=prep('LEGAL001',8,'b_blue')
no(start,{kind='next'},{kind='cash'},{kind='reroll'},{kind='pass'},{kind='play',ids={1}},{kind='boss'})
no(edit(start,function(m) m.dollars=50 end),{kind='boss'}) -- needs the voucher as well
local boss=edit(start,function(m) m.dollars=50;m.used_vouchers.v_directors_cut=true end)
no(yes(boss,{kind='boss'}),{kind='boss'}) -- once per ante
no(edit(boss,function(m) m.dollars=9 end),{kind='boss'})
local hand=yes(start,{kind='enter'})
no(hand,{kind='enter'},{kind='skip'},{kind='next'},{kind='cash'},{kind='reroll'})
local shop=yes(edit(hand,function(m) m.blind.chips=1 end),{kind='play',ids={1,2,3,4,5}})
assert(shop.STATE==K.ROUND_EVAL)
no(shop,{kind='play',ids={1}},{kind='enter'},{kind='next'})
shop=yes(shop,{kind='cash'})
no(shop,{kind='cash'},{kind='enter'},{kind='pass'})
local offers={{kind='buy',zone='shop_jokers',index=1},{kind='open',zone='shop_booster',index=1},{kind='redeem',zone='shop_vouchers',index=1}}
for _,a in ipairs(offers) do
    local price=shop[a.zone].cards[1].cost
    assert(price>0)
    no(edit(shop,function(m) m.dollars=price-1 end),a)
    yes(edit(shop,function(m) m.dollars=price end),a)
    yes(edit(shop,function(m) m.dollars=price-20;m.bankrupt_at=-20 end),a) -- Credit Card
    no(edit(shop,function(m) m.dollars=price-21;m.bankrupt_at=-20 end),a)
end
local cost=shop.GAME.current_round.reroll_cost
no(edit(shop,function(m) m.dollars=cost-1 end),{kind='reroll'})
yes(edit(shop,function(m) m.dollars=cost end),{kind='reroll'})
yes(edit(shop,function(m) m.dollars=0;m.current_round.reroll_cost=0 end),{kind='reroll'})
print('screens and prices PASS')

-- Two cards of the same rank and suit are sorted by age: the one that is added later stands right of its twin.
state.mount(hand,true)
local old=G.hand.cards[1]
local new=E.copy_card(old,nil,nil,G.playing_card)
G.playing_card=G.playing_card+1
new:add_to_deck();G.playing_cards[#G.playing_cards+1]=new
G.hand:emplace(new)
G.hand:sort()
local at={}
for i,c in ipairs(G.hand.cards) do at[c]=i end
assert(new.ID>old.ID and at[new]==at[old]+1,'a new card stands left of its twin')
print('age of new cards PASS')

-- Cerulean Bell chooses a card that cannot be deselected; a Double Tag opens a second pack.
local bell=edit(start,function(m) m.round_resets.blind_choices.Small='bl_final_bell' end)
bell=yes(bell,{kind='enter'})
local forced
for i,c in ipairs(bell.hand.cards) do if c.ability.forced_selection then forced=i end end
assert(forced)
local other=forced==1 and 2 or 1
no(bell,{kind='play',ids={other}},{kind='discard',ids={other}},{kind='play',ids={forced,forced}},{kind='play',ids={}})
yes(bell,{kind='discard',ids={forced}})
local turn={} for i=1,#bell.hand.cards do turn[i]=#bell.hand.cards+1-i end
yes(bell,{kind='discard',ids={turn[forced]},hand=turn}) -- places count after the new order
no(bell,{kind='discard',ids={turn[other]},hand=turn})
turn[1]=turn[2];no(bell,{kind='discard',ids={forced},hand=turn})
-- Copies of that card carry its mark too, but only a selected one is stuck: the original after Cryptid, both after Death.
local function with(s,key) return edit(s,function() local c=E.Card(0,0,1,1,G.P_CARDS.empty,assert(G.P_CENTERS[key]),{});c:add_to_deck();G.consumeables:emplace(c) end) end
local function marks(s)
    local stuck,free={},{}
    for i,c in ipairs(s.hand.cards) do
        if c.ability.forced_selection then local t=c.highlighted and stuck or free;t[#t+1]=i end
    end
    return stuck,free
end
local copied=yes(with(bell,'c_cryptid'),{kind='use',zone='consumeables',index=1,ids={forced}})
local stuck,free=marks(copied)
assert(#stuck==1 and #free==2)
yes(copied,{kind='play',ids=stuck});yes(copied,{kind='discard',ids=stuck})
no(copied,{kind='play',ids=free},{kind='discard',ids={free[1]}})
yes(with(copied,'c_pluto'),{kind='use',zone='consumeables',index=1}) -- and still after a card without targets
local death=with(bell,'c_death')
local left,right=math.min(forced,other),math.max(forced,other)
local turned={} for i=1,#bell.hand.cards do turned[i]=i end
if right==other then turned[left],turned[right]=right,left end -- Death copies the right card: the forced one
local twins=yes(death,{kind='use',zone='consumeables',index=1,ids={left,right},hand=turned})
stuck,free=marks(twins)
assert(#stuck==2 and #free==0)
yes(twins,{kind='play',ids=stuck})
no(twins,{kind='play',ids={stuck[1]}},{kind='discard',ids={stuck[2]}})
local tags=edit(start,function(m) m.round_resets.blind_tags.Small='tag_charm' end)
state.mount(tags,true);E.add_tag(E.Tag('tag_double'));E.drain();tags=state.capture()
tags=yes(tags,{kind='skip'})
assert(tags.STATE==K.SMODS_BOOSTER_OPENED)
no(tags,{kind='enter'},{kind='skip'})
tags=yes(tags,{kind='pass'})
assert(tags.STATE==K.SMODS_BOOSTER_OPENED,'the second pack')
no(tags,{kind='enter'})
assert(yes(tags,{kind='pass'}).STATE==K.BLIND_SELECT)
print('forced card and doubled pack PASS')

-- Orbital Tag and To Do List draw a poker hand from a table without a fixed order. The snapshot brings the order of the live game.
local order={}
for i,k in ipairs(E.hand_order) do order[i]=k end
local function drawn(list)
    for i,k in ipairs(list) do E.hand_order[i]=k end
    state.mount(start,true)
    G.GAME.orbital_choices=nil
    E.create_UIBox_blind_select()
    local k=G.GAME.orbital_choices[1].Small
    local shown={}
    for _,h in ipairs(list) do if G.GAME.hands[h].visible then shown[#shown+1]=h end end
    for i,h in ipairs(shown) do if h==k then return i,k end end
end
local back={} for i,k in ipairs(order) do back[#order+1-i]=k end
local p,one=drawn(order)
local q,two=drawn(back)
assert(p and p==q and one~=two,'the drawn hand does not follow the live order')
drawn(order)
print('order of the poker hands PASS')
