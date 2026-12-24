-- Diagnose black-gold ante 3-4 deaths: what the beam buys, what the blind needs.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local engine=mod('engine')(E,state,{})
local acts=mod('actions')(E)
local policy=mod('strategy')(E)
local picks,value,scorer=mod('guide')(E,acts,policy)
local s=prep(os.getenv('SEED') or 'GOLDB01',8,'b_black')
local seed=913
local function rand()
    seed=seed*48271%2147483647
    return seed/2147483647
end
local styles={'power','growth','cash','combo','explore','growth','power','combo'}
for attempt=1,tonumber(os.getenv('TRIES') or 8) do
    local cur=s
    local node={depth=0,risky=0,wanted=0,sales=0,moves=0,history={},coverage=0}
    local ante=1
    while cur and cur.GAME.round_resets.ante<=tonumber(os.getenv('MAXANTE') or 5) do
        local options=picks(cur,rand,attempt,node,styles[(attempt-1)%#styles+1],false)
        local out,chosen
        for _,a in ipairs(options) do
            local ok
            ok,out=pcall(engine.step,cur,a)
            if ok and out then chosen=a; break end
        end
        if not out then
            local m=cur.GAME
            local jokers={}
            for _,c in ipairs(cur.jokers.cards) do
                local a=c.ability
                jokers[#jokers+1]=c.config.center_key..(a.rental and 'R' or '')..(a.eternal and 'E' or '')..(a.perishable and 'P'..(a.perish_tally or 0) or '')
            end
            print('attempt',attempt,'DIED ante',m.round_resets.ante,m.blind_on_deck,
                'target',m.blind.chips,'got',m.chips,'cash',m.dollars,'hands_left',m.current_round.hands_left)
            print('  jokers['..table.concat(jokers,' ')..']')
            if cur.STATE==G.STATES.SHOP and cur.shop_jokers then
                local shop={}
                for _,c in ipairs(cur.shop_jokers.cards) do shop[#shop+1]=c.config.center_key..'$'..c.cost end
                print('  shop['..table.concat(shop,' ')..']')
            end
            break
        end
        if chosen and chosen.kind=='buy' and chosen.zone=='shop_jokers' and cur.STATE==G.STATES.SHOP then
            local c=cur.shop_jokers.cards[chosen.index]
            print('attempt',attempt,'ante',cur.GAME.round_resets.ante,'buy',c.config.center_key,'$'..c.cost)
        end
        cur=out
        node={depth=node.depth+1,risky=0,wanted=0,sales=0,moves=0,history=node.history,coverage=node.coverage}
    end
end
