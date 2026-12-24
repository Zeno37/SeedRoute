-- Undo lets the game load one of its own saves. This test plays on from many positions twice, once from the position itself and once
-- after the game has saved and loaded it: the cards, the dice, the money and the shops must be the same all the way.
-- env N: positions, SALT, LEN: steps from each
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local files=dofile('SeedRoute/tests/fixture.lua')
local G=E.G
local K=G.STATES
local step=mod('engine')(E,state,{}).step
local check=mod('check')
local load=dofile('SeedRoute/tests/reload.lua')(E,files)
local N,SALT,LEN=tonumber(os.getenv('N') or 40),tonumber(os.getenv('SALT') or 1),tonumber(os.getenv('LEN') or 40)
local make=dofile('SeedRoute/tests/boards.lua')(E,state,prep,step,mod('hscore')(E))
local function reloaded(s)
    state.mount(s,true)
    E.save_run()
    local saved=G.culled_table
    load(saved)
    E.drain();E.sync()
    assert(G.STATE==s.STATE)
    G.STATE_COMPLETE=true
    return state.capture()
end
local function differs(a,b)
    local x,y=check.read(a,K),check.read(b,K)
    for k,v in pairs(x) do if y[k]~=v then return k..': '..tostring(v)..' / '..tostring(y[k]) end end
    for k in pairs(y) do if x[k]==nil then return k..' is new' end end
    for k,v in pairs(a.GAME.pseudorandom) do if b.GAME.pseudorandom[k]~=v then return 'dice '..k end end
end
local count,steps,kinds,ends={},0,{},0
for id=1,N do
    local rnd=(SALT*1000003+id*7919)%2147483647
    local function draw(k) rnd=(rnd*48271+11)%2147483647;return math.floor(rnd/2147483647*k)+1 end
    local a=make(draw)
    local b=reloaded(a)
    local bad=differs(a,b)
    assert(not bad,'position '..id..' is another after loading: '..tostring(bad))
    for q=1,LEN do
        -- something to do that both can do
        local act
        local n=a.hand and #a.hand.cards or 0
        local m=a.GAME
        if a.STATE==K.SELECTING_HAND then
            local ids,want={},draw(math.min(5,n))
            local free={}
            for i=1,n do free[i]=i;if a.hand.cards[i].ability.forced_selection then ids[1]=i end end
            if ids[1] then table.remove(free,ids[1]) end
            while #ids<want do ids[#ids+1]=table.remove(free,draw(#free)) end
            table.sort(ids)
            act={kind=m.current_round.discards_left>0 and draw(2)==1 and 'discard' or 'play',ids=ids}
            if draw(6)==1 and #a.jokers.cards>0 then
                local i=draw(#a.jokers.cards)
                if not a.jokers.cards[i].ability.eternal then act={kind='sell',zone='jokers',index=i} end
            end
        elseif a.STATE==K.ROUND_EVAL then act={kind='cash'};ends=ends+1
        elseif a.STATE==K.SHOP then act=draw(3)==1 and m.dollars>=m.current_round.reroll_cost and {kind='reroll'} or {kind='next'}
        elseif a.STATE==K.BLIND_SELECT then act={kind='enter'}
        else break end
        local x=step(a,act)
        local y=step(b,act)
        if not x or not y then assert(not x and not y,'only one of them can '..act.kind);break end
        steps=steps+1;kinds[act.kind]=(kinds[act.kind] or 0)+1
        a,b=x,y
        bad=differs(a,b)
        assert(not bad,('position %d, step %d (%s): %s'):format(id,q,act.kind,tostring(bad)))
        if draw(5)==1 and a.STATE==K.SELECTING_HAND then b=reloaded(b);bad=differs(a,b);assert(not bad,'loaded again: '..tostring(bad)) end
    end
end
local l={} for k,v in pairs(kinds) do l[#l+1]=k..' '..v end table.sort(l)
print(('%d positions saved and loaded by the game, %d steps the same afterwards (%s) PASS'):format(N,steps,table.concat(l,', ')))
