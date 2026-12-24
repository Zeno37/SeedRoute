local E,state,prep,module=dofile('SeedRoute/tests/common.lua')
local G=E.G
local search=module('search')
local engine=module('engine')(E,state,{})
local root=prep('SOLVE004',8)
local s=engine.step(root,{kind='enter'})
assert(s.GAME.blind.dollars==0 and s.GAME.current_round.discards_left==3)
state.mount(s,true)
local function joker(k)
    local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[k],{})
    c:add_to_deck()
    G.jokers:emplace(c)
    return c
end
joker('j_joker'):set_eternal(true)
joker('j_abstract'):set_rental(true)
local perish=joker('j_misprint')
perish:set_perishable(true)
perish.ability.perish_tally=1
E.sync()
E.drain()
local snap=module('snapshot').read(G,E.SMODS,E)
local check=module('state')(E,snap).read()
assert(check.GAME.stake==8 and check.jokers.cards[1].ability.eternal)
assert(not engine.step(check,{kind='sell',zone='jokers',index=1}),'eternal sold')
check.GAME.blind.chips=1
check.GAME.dollars=10
local out,info=engine.step(check,{kind='play',ids={1}})
print('rental sale cost',check.jokers.cards[2].cost,'dollars',out.GAME.dollars,'expired',out.jokers.cards[3].debuff,info.text)
assert(out.GAME.dollars==7 and out.jokers.cards[3].debuff and out.jokers.cards[3].ability.perish_tally==0)
-- Strong, constructed mid-run example. It is not counted as a fresh-seed win.
local mid=prep('MIDGAME8',8)
state.mount(mid,true)
local m=G.GAME
m.round_resets.ante=7
m.round_resets.blind_ante=7
m.round_resets.blind_choices.Boss='bl_wheel'
m.round=18
m.dollars=25
for _,key in ipairs({'j_blueprint','j_photograph','j_hanging_chad','j_sock_and_buskin','j_tribe'}) do joker(key) end
E.level_up_hand(nil,'Flush',true,9)
E.level_up_hand(nil,'Full House',true,5)
E.sync()
E.drain()
local position=state.capture()
local t=os.clock()
local stats,res=search(E,state,position,{},module,function(st) return os.clock()-t>12 end)
print('gold simulated ante 7 start',stats.status,stats.nodes,stats.errors,stats.error,os.clock()-t,res.first and res.first.depth)
if res.first then print(res.first.steps[#res.first.steps]) end

