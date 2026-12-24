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

-- Benchmark a fully unlocked collection, independent of anyone's save file.
for _,c in pairs(G.P_CENTERS) do c.unlocked=true;c.discovered=true end
local rootSnap=module('snapshot').read(G,S,E)
return files,rootSnap,module
