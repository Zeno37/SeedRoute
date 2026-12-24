-- Smoke checks across the locally installed vanilla pool. No real saves involved.
local E,state,prep,module=dofile('SeedRoute/tests/common.lua')
local G=E.G
local engine=module('engine')(E,state,{})
local start=prep('ALLCARDS',8)
local base=engine.step(start,{kind='enter'})
local function apply(s,a)
    local t=engine.step(s,a)
    assert(t,'action failed')
    return t
end
local function add(s,k,zone)
    state.mount(s,true)
    local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[k],{})
    c:add_to_deck()
    G[zone]:emplace(c)
    E.sync()
    E.drain()
    return state.capture(),c
end
local tried,failed=0,0
local function test(k,fn)
    tried=tried+1
    local ok,err=pcall(fn)
    if not ok then print('FAIL',k,err); failed=failed+1 end
end
for key,b in pairs(G.P_BLINDS) do
    if b.boss then
        test(key,function()
            local s=state.mount(start,true)
            s.GAME.blind_on_deck='Boss'
            local r=s.GAME.round_resets
            r.blind_choices.Boss=key
            r.blind_states={Small='Defeated',Big='Defeated',Boss='Select'}
            s=add(s,'j_joker','jokers')
            s=apply(s,{kind='enter'})
            if key=='bl_needle' then s.GAME.blind.chips=1 end
            s=apply(s,{kind='play',ids={1,2,3,4,5}})
        end)
    end
end
for _,def in ipairs(G.P_CENTER_POOLS.Joker) do
    test(def.key,function()
        local s=add(base,def.key,'jokers')
        s=apply(s,{kind='discard',ids={1,2,3}})
        s.GAME.blind.chips=1
        s=apply(s,{kind='play',ids={1,2,3,4,5}})
        assert(s.STATE==G.STATES.ROUND_EVAL)
    end)
end
for _,def in ipairs(G.P_CENTER_POOLS.Tarot) do
    test(def.key,function()
        local s=add(base,'j_joker','jokers')
        local pos,c=add(s,def.key,'consumeables')
        pos.GAME.last_tarot_planet='c_pluto'
        local ids={}
        for i=1,c.ability.consumeable.max_highlighted or 0 do ids[i]=i end
        apply(pos,{kind='use',zone='consumeables',index=1,ids=ids})
    end)
end
for _,d in ipairs(G.P_CENTER_POOLS.Tag) do
    test(d.key,function()
        local s=state.mount(start,true)
        s.GAME.round_resets.blind_tags.Small=d.key
        s=apply(s,{kind='skip'})
        if s.STATE==G.STATES.SMODS_BOOSTER_OPENED then s=apply(s,{kind='pass'}) end
        s=apply(s,{kind='enter'})
        s.GAME.blind.chips=1
        s=apply(s,{kind='play',ids={1,2,3,4,5}})
        s=apply(s,{kind='cash'})
    end)
end
print('coverage',tried,failed)
assert(failed==0,'smoke check failures')
