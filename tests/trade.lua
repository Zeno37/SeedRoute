-- The in-blind solver on a position small enough to count by hand: one hand left, two cards. The king is a gold card ($3 if it is held at the
-- end), the queen has a blue seal (a planet if it is held). Each of them alone makes the 15 points.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local engine=mod('engine')(E,state,{})
local hand=engine.step(prep('CHECK01'),{kind='enter'})
local function position(f)
    state.mount(hand,true)
    local m=G.GAME
    m.dollars=10
    m.blind.chips=15
    m.current_round.hands_left=1
    m.current_round.discards_left=0
    for i=8,3,-1 do G.discard:emplace(G.hand:remove_card(G.hand.cards[i])) end
    local a,b=G.hand.cards[1],G.hand.cards[2]
    a:set_base(G.P_CARDS.S_K)
    b:set_base(G.P_CARDS.H_Q)
    a:set_ability(G.P_CENTERS.m_gold)
    b:set_seal('Blue',true,true)
    if f then f(m) end
    E.sync()
    E.drain()
    return state.capture()
end
local function solve(s,goal)
    local t=os.clock()
    local st,res=mod('inblind')(E,state,s,{},mod,function() return os.clock()-t>20 end,goal,{id=1,count=1})
    assert(st.status=='finished' and st.errors==0 and st.proven=='all',st.error or st.status)
    local r=assert(res.first,'no route')
    print(goal.id,goal.kind or 'any','$'..r.cash,'planets '..r.gains.planets,'mult '..r.gains.mult,table.concat(r.steps,' / '))
    return r
end
-- $10 and 3 for the small blind: the king held 13 + 3 + 2 interest = 18, the queen held 10 + 3 + 2 = 15 and Pluto
local s=position()
local r=solve(s,{id='money'});assert(r.cash==18 and r.gains.planets==0 and r.gains.money==8)
r=solve(s,{id='level'});assert(r.cash==15 and r.gains.planets==1)
r=solve(s,{id='custom',price={planet=4}});assert(r.gains.planets==1)
r=solve(s,{id='custom',price={planet=2}});assert(r.cash==18)
r=solve(s,{id='custom',kind='High Card',price={planet=4}});assert(r.gains.planets==1)
r=solve(s,{id='custom',kind='Flush',price={planet=4}});assert(r.cash==18,'a planet for another hand is only worth what it can be sold for')
-- a joker that grows by 1 mult with the hand: sold it brings its price, $2, and lifts the interest from 2 to 3
local price
local function green(rental,dollars) return position(function(m)
    local j=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS.j_green_joker,{})
    j:add_to_deck()
    j.ability.rental=rental
    G.jokers:emplace(j)
    price=j.sell_cost
    m.dollars=dollars
end) end
s=green(nil,10);assert(price==2)
r=solve(s,{id='money',sell={}});assert(r.cash==18 and r.gains.mult==1 and #r.actions==1,'sold without leave')
r=solve(s,{id='money',sell={1}});assert(r.cash==21 and r.gains.mult==0 and r.actions[1].kind=='sell')
r=solve(s,{id='growth',sell={1}});assert(r.gains.mult==1 and r.cash+3*r.gains.planets==18) -- $3 or a planet: the same
-- at $9 it is only the price: 9 + 3 + 3 + 2 = 17 or 11 + 3 + 3 + 2 = 19. 1 mult is worth $1.5, with another price $2.5
s=green(nil,9)
r=solve(s,{id='even',sell={1}});assert(r.cash+3*r.gains.planets==19 and r.gains.mult==0)
r=solve(s,{id='custom',price={mult=2.5},sell={1}});assert(r.cash+3*r.gains.planets==17 and r.gains.mult==1)
-- a rented one costs 3 more if it stays: 10 + 3 - 3 + 3 + 2 = 15
s=green(true,10)
r=solve(s,{id='money',sell={}});assert(r.cash==15)
r=solve(s,{id='custom',price={mult=2.5},sell={1}});assert(r.cash+3*r.gains.planets==21 and r.gains.mult==0)
print('gold card, blue seal, price list, joker for sale, rent, interest PASS')
