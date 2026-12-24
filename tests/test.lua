local function read(path)
    local f = assert(io.open(path,'rb'))
    local src = f:read('*a')
    f:close()
    return src
end
local function module(name) return dofile('SeedRoute/'..name..'.lua') end
local files = module('sources')(function(n) return read('lovely/dump/'..n) end,
    function(n) return read(dofile('SeedRoute/tests/smods.lua')..n) end)
local E = module('bootstrap')(files,{})
local G, S = E.G,E.SMODS
print('init',G.VERSION,#G.P_CENTER_POOLS.Joker,#S.Rank.obj_buffer,#G.handlist)
module('runtime')(E,{})
local m=G.GAME
m.selected_back=E.Back(G.P_CENTERS.b_red)
m.blind=E.Blind()
m.current_scoring_calculation=S.Scoring_Calculations.multiply:new()
m.round_resets.blind_choices.Boss='bl_hook'
m.round_resets.blind_tags={Small='tag_investment',Big='tag_negative'}
m.blind_on_deck='Small'
m.round_resets.hands,m.round_resets.discards,m.round_resets.reroll_cost=4,3,5
m.round,m.dollars,m.preview=0,10,{dollar_tran=0}
m.pseudorandom={seed='SEEDTEST',hashed_seed=E.pseudohash('SEEDTEST')}
m.current_round.voucher=S.get_next_vouchers()
G.playing_cards={}
G.hand,G.play,G.discard,G.deck=E.area('hand',8),E.area('play',5),E.area('discard',52),E.area('deck',52)
G.jokers,G.consumeables,G.vouchers=E.area('joker',5),E.area('joker',2),E.area('voucher',52)
G.STATE=G.STATES.BLIND_SELECT
for _,s in ipairs({'S','H','C','D'}) do
    for r in ('23456789TJQKA'):gmatch('.') do
        local k=s..'_'..r
        G.playing_card=G.playing_card+1
        local c=E.Card(0,0,1,1,assert(G.P_CARDS[k],k),G.P_CENTERS.c_base,{playing_card=G.playing_card})
        c:add_to_deck()
        G.playing_cards[#G.playing_cards+1]=c
        G.deck:emplace(c)
    end
end
E.limits()
E.drain()
print('deck',#G.deck.cards,G.deck.cards[1].base.value)
local rootSnap=module('snapshot').read(G,S,E)
G.blind_select,G.blind_prompt_box=E.ui(),E.ui()
G.FUNCS.select_blind({config={ref_table=G.P_BLINDS.bl_small},UIBox={get_UIE_by_ID=function() end}})
E.drain()
G:update_draw_to_hand(0)
E.drain()
print('hand',#G.hand.cards,m.blind.chips,m.dollars)
local function play()
    local c=G.hand.cards[1]
    print('play',c.base.value,c.base.nominal,c.base.suit,c.ability.name)
    G.hand:add_to_highlighted(c)
    G.FUNCS.play_cards_from_highlighted()
    E.drain()
    print('result',m.chips,m.last_hand_played,m.current_round.hands_left)
    G:update_hand_played(0)
    E.drain()
    if G.STATE==G.STATES.DRAW_TO_HAND then G:update_draw_to_hand(0) E.drain() end
end
play()
m.blind.chips=17
play()
G:update_new_round(0)
E.drain()
G.FUNCS.evaluate_round()
E.drain()
print('cashout',m.current_round.dollars)

G.round_eval=E.ui()
G.FUNCS.cash_out({config={}})
E.drain()
print('next',m.dollars,m.blind_on_deck,m.round_resets.blind_states.Big)
G.UIDEF.shop=function()
    G.shop_jokers=E.area('shop',m.shop.joker_max)
    G.shop_vouchers=E.area('shop',5)
    G.shop_booster=E.area('shop',5)
    return {}
end
G:update_shop(0)
E.drain()
for _,a in ipairs({G.shop_jokers,G.shop_vouchers,G.shop_booster}) do
    for i,c in ipairs(a.cards) do print(i,c.config.center_key,c.ability.name,c.cost) end
end

local E1=module('bootstrap')(files,rootSnap)
module('runtime')(E1,rootSnap)
local state=module('state')(E1,rootSnap)
local root=state.read()
local T=E1.G
print('copy',#root.deck.cards,root.deck.cards[1].config.card_key,root.deck.cards[1].base.value,root.GAME.pseudorandom.seed,root.GAME.round_resets.blind_choices.Boss)
local shopSnap=module('snapshot').read(G,S,E)
local shop=module('state')(E1,shopSnap).read()
local function use(c) T.FUNCS.use_card({config={ref_table=c}},true,true) E1.drain() E1.sync() end
state.mount(shop,true)
use(T.shop_booster.cards[1])
print('open',#T.pack_cards.cards,#T.play.cards,T.GAME.dollars,T.pack_cards.cards[1].ability.name)
use(T.pack_cards.cards[1])
print('take',T.jokers.cards[1].ability.name,T.GAME.dollars,T.STATE,T.STATES.SHOP)
T.FUNCS.sell_card({config={ref_table=T.jokers.cards[1]}})
E1.drain()
print('sale',#T.jokers.cards,T.GAME.dollars)
state.mount(shop,true)
use(T.shop_booster.cards[2])
print('planet',#T.pack_cards.cards,T.pack_cards.cards[1].ability.name)
use(T.pack_cards.cards[1])
T.FUNCS.reroll_shop()
E1.drain()
E1.sync()
print('reroll',T.GAME.dollars,T.shop_jokers.cards[1].ability.name)

local engine=module('engine')(E1,state,{})
local function walk(s,a)
    local out,info=engine.step(s,a)
    assert(out,a.kind..' failed')
    print(info.text)
    return out,info
end
local hand=walk(root,{kind='enter'})
local child=walk(hand,{kind='play',ids={1}})
assert(child.GAME.chips==15 and hand.GAME.chips==0)
local d=walk(hand,{kind='discard',ids={1,2,3,4,5}})
assert(#d.hand.cards==8 and #d.deck.cards==39 and #hand.deck.cards==44)
child.GAME.blind.chips=16
local won=walk(child,{kind='play',ids={1}})
local nxt=walk(won,{kind='cash'})
local exit=walk(nxt,{kind='next'})
local big=walk(exit,{kind='enter'})
local skipper=walk(root,{kind='skip'})
local big2=walk(skipper,{kind='enter'})
local t=os.clock()
for i=1,50 do engine.step(hand,{kind='play',ids={1,2,3,4,5}}) end
print('50 plays',os.clock()-t)

print('jit',jit.status())
local t=os.clock()
for i=1,50 do state.mount(hand,true) end
print('50 clone',os.clock()-t)
t=os.clock()
for i=1,50 do engine.step(hand,{kind='discard',ids={1,2,3,4,5}}) end
print('50 discards',os.clock()-t)
t=os.clock()
for i=1,50 do engine.step(hand,{kind='play',ids={1}}) end
print('50 high cards',os.clock()-t)
local function addJoker(s,k)
    state.mount(s,true)
    local c=E1.Card(0,0,1,1,T.P_CARDS.empty,T.P_CENTERS[k],{})
    c:add_to_deck()
    T.jokers:emplace(c)
    E1.drain()
    E1.sync()
    return state.capture()
end
local jm=addJoker(hand,'j_joker')
local jr=walk(jm,{kind='play',ids={1}})
assert(jr.GAME.chips==75)
for _,j in ipairs({'j_blueprint','j_gros_michel','j_green_joker','j_abstract'}) do jm=addJoker(jm,j) end
local t=os.clock()
for i=1,100 do engine.step(jm,{kind='play',ids={1,2,3,4,5}}) end
print('100 5-jokers',os.clock()-t)

