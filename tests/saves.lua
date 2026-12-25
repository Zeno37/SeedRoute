-- Two things about saved runs: the count of the cards after a new start of the game, and a reroll with Flash Card in the row,
-- which the game saves before the card grows.
MADE_UP=true
local T=dofile('SeedRoute/tests/live.lua')
local E,state,mod=T.E,T.state,T.mod
local G=E.G
local K=G.STATES
local step=mod('engine')(E,state,{}).step
local s=step(T.prep('CHECK001',8,'b_black'),{kind='enter'})
state.mount(s,true);G.GAME.blind.chips=1;s=state.capture()
s=step(step(s,{kind='play',ids={1}}),{kind='cash'})
state.mount(s,true)

local snapshot=mod('snapshot')
local function joker(k) local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,k,'x');c:add_to_deck();G.jokers:emplace(c) return c end
local function highest()
    local top=0
    for _,l in ipairs({G.playing_cards,G.jokers.cards,G.shop_jokers.cards,G.shop_vouchers.cards,G.shop_booster.cards}) do
        for _,c in ipairs(l) do top=math.max(top,c.sort_id) end
    end
    return top
end
local old=joker('j_joker')
old.sort_id=9000 -- from before the new start; the count is far behind
assert(G.sort_id<9000)
snapshot.read(G,E.SMODS,E)
assert(G.sort_id==9000 and highest()==9000,'the count goes on behind the highest number')
local new=joker('j_greedy_joker')
assert(new.sort_id==9001,'a card that comes now is younger than all others')
G.sort_id=9500
snapshot.read(G,E.SMODS,E)
assert(G.sort_id==9500,'a count that is ahead stays as it is')
print('the count of the cards after a new start PASS')

joker('j_flash')
G.GAME.dollars=60;E.sync();E.drain();s=state.capture()
T.saving();save_run=function() return E.save_run() end
T.mount(s);T.load(2);T.frame()
E.save_run();T.frame(0.3);T.frame(0.3)
local function mult() for _,j in ipairs(G.jokers.cards) do if j.config.center_key=='j_flash' then return j.ability.mult end end end
local at={}
for i=1,2 do
    G.FUNCS.reroll_shop({config={}});T.settle('reroll');T.frame(0.3);T.frame(0.3)
    assert(mult()==2*i,'Flash Card +'..tostring(mult())..' after reroll '..i)
    at[i]=mod('check').read(G,K)
end
G.FUNCS.use_card({config={ref_table=G.shop_vouchers.cards[1]}});T.settle('redeem');T.frame(0.3);T.frame(0.3)
if not T.view.expanded then T.click('fold') end
for i=2,1,-1 do
    T.click('undo');T.frame(0.3);T.frame(0.3)
    assert(mult()==2*i,'Flash Card +'..tostring(mult())..' after the undo to reroll '..i)
    local now=mod('check').read(G,K)
    for k,v in pairs(at[i]) do assert(now[k]==v,'undo to reroll '..i..': '..k) end
end
print('undo to a reroll with Flash Card PASS')
