-- Standalone state machine. No game, saved profile or other mods required.
local check=dofile('SeedRoute/check.lua')
local auto=dofile('SeedRoute/auto.lua')(check)
local K={SHOP=5,ROUND_EVAL=8,BLIND_SELECT=7,SELECTING_HAND=1,SMODS_BOOSTER_OPENED=12}
local function area() return {cards={}} end
local function item(z,name,cost)
    local c={config={center_key=name},base={},ability={set='Joker'},cost=cost,area=z}
    z.cards[#z.cards+1]=c
    return c
end
local purchases={}
local G={GAME={pseudorandom={seed='SHOPTEST'},blind_on_deck='Big',round_resets={ante=2},
        current_round={reroll_cost=5},dollars=27,bankrupt_at=0,hands={}},STATES=K,STATE=K.SHOP,
    STATE_COMPLETE=true,SETTINGS={},CONTROLLER={locks={}},shop={},shop_jokers=area(),
    shop_booster=area(),shop_vouchers=area(),jokers=area(),consumeables=area(),hand=area(),play=area(),
    FUNCS={check_for_buy_space=function() return true end,
        can_buy=function(e) e.config.button='buy_from_shop' end,
        buy_from_shop=function(e) purchases[#purchases+1]=e.config.ref_table end}}
local row=G.shop_jokers.cards
local a=item(G.shop_jokers,'j_joker',3)
local b=item(G.shop_jokers,'j_joker',5)
b.edition={key='e_foil'}
local buy={kind='buy',zone='shop_jokers',index=2}
local guard=check.read(G,K)
local route={actions={buy},guards={guard},finish={phase=K.ROUND_EVAL}}
local snapshot=dofile('SeedRoute/snapshot.lua')
G.GAME.current_round.hands_left,G.GAME.current_round.discards_left,G.GAME.chips=3,2,0
local stamp=snapshot.stamp(G)
local function match() return check.match(G,K,guard,buy) end
local t=assert(auto.start(G,route,0))
row[2]=nil
assert(auto.update(G,t,1)==nil)
G.CONTROLLER.locks.shop_reroll=true
assert(auto.update(G,t,10)==nil)
G.CONTROLLER.locks.shop_reroll=nil
assert(auto.update(G,t,11)==nil)
G.GAME.dollars=26
row[2]=b
assert(auto.update(G,t,17.2)==nil)
G.GAME.dollars=27
b.edition={type='foil'}
b.base.id=14
assert(match())
assert(auto.update(G,t,18)==nil)
row[1],row[2]=b,a
assert(stamp==snapshot.stamp(G))
local ok,_,slot=match()
assert(ok and slot==1)
assert(auto.update(G,t,18.2)==nil and #purchases==0)
assert(auto.update(G,t,18.4)==nil and #purchases==1 and purchases[1]==b)
assert(t.index==2 and route.actions[1].index==2)
auto.update(G,t,19)
assert(#purchases==1)
print('late locks, partial inventory, stable remap, edition alias, exactly-once PASS')
row[1],row[2]=a,b
for _,test in ipairs({{b,'cost',6},{b,'edition',{key='e_holo'}},{b.ability,'rental',true},
    {b.ability,'eternal',true},{b.ability,'perishable',true},{b.ability,'perish_tally',1},
    {G.GAME,'dollars',26},{G.GAME.current_round,'reroll_cost',6},{b,'seal','Red'}}) do
    local obj,k,v=unpack(test)
    local before=obj[k]
    local attempt=assert(auto.start(G,route,0))
    obj[k]=v
    local same,why,_,diff=match()
    assert(not same and why and diff:find('expected=') and diff:find('actual='))
    assert(auto.update(G,attempt,1)==nil and auto.update(G,attempt,8)=='stop')
    assert(attempt.index==1 and #purchases==1)
    obj[k]=before
end
local c=item(G.shop_jokers,'j_joker',5)
c.edition=b.edition
local triple=check.read(G,K)
row[1],row[2]=b,a
assert(not check.match(G,K,triple,buy))
local away={kind='next'}
assert(check.match(G,K,triple,away))
assert(not check.match(G,K,guard,away))
local x=item(G.jokers,'j_chad',4)
local y=item(G.jokers,'j_photograph',5)
local held=check.read(G,K)
G.jokers.cards[1],G.jokers.cards[2]=y,x
assert(not check.match(G,K,held,away))
print('real mismatches, duplicate target, stock count, held order and no extra purchase PASS')
