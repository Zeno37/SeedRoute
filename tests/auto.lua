-- Exercise the same live dispatcher on the stand-in of the game (stand.lua).
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local check=mod('check')
local auto=mod('auto')(check)
local G=E.G
local K=G.STATES
local controls,settle=dofile('SeedRoute/tests/stand.lua')(E)
local seen={}
local function run(root,route,moveShop)
    state.mount(root,true);controls()
    local t=assert(auto.start(G,route,0))
    if moveShop=='cover' then
        local pack=G.shop_booster.cards[1]
        local other=pack.config.center_key=='p_buffoon_normal_1' and 'p_buffoon_normal_2' or 'p_buffoon_normal_1'
        pack:set_ability(G.P_CENTERS[other])
        pack.config.center_key=other
        E.drain();E.sync()
        assert(check.match(G,K,route.guards[1],route.actions[1]))
    elseif moveShop then
        local row=G.shop_jokers.cards
        assert(#row==2 and route.actions[1].index==1)
        row[1],row[2]=row[2],row[1]
        assert(check.match(G,K,route.guards[1],route.actions[1]))
    end
    local kinds={}
    for frame=1,1000 do
        local i=t.index
        local status,msg=auto.update(G,t,frame/4)
        if status then
            if status~='done' then
                local g=route.guards[i] or route.finish
                local now=check.read(G,K)
                for k,v in pairs(g) do if now[k]~=v then print('diff',k,v,now[k]) end end
            end
            assert(status=='done',table.concat(kinds,',')..' step '..i..': '..msg)
            assert(G.GAME.dollars==route.cash and G.STATE==K.SHOP)
            return table.concat(kinds,',')
        end
        if i~=t.index then
            local kind=route.actions[i] and route.actions[i].kind or 'cash'
            seen[kind]=true
            kinds[#kinds+1]=kind
            settle(kind)
        end
    end
    error('no finish')
end
-- A forced path with a joker sale, a targeted consumable and a hand permutation.
local function scripted(root,actions)
    local sim=mod('engine')(E,state,{})
    local s=root
    local r={actions=actions,guards={}}
    for i,a in ipairs(actions) do
        r.guards[i]=check.read(s,K)
        s=assert(sim.step(s,a),a.kind)
    end
    assert(s.STATE==K.ROUND_EVAL)
    r.finish=check.read(s,K)
    r.cash=s.GAME.dollars+s.GAME.current_round.dollars
    -- one step at a time: it stops before the next one, and only the money comes by itself
    state.mount(root,true);controls()
    local at,clock=1,0
    while at<=#actions do
        assert(auto.at(G,r,at)==at,'step '..at..' does not fit')
        local t=assert(auto.start(G,r,clock,at))
        t.once=true
        local sent,status={},nil
        repeat
            clock=clock+0.25
            local i=t.index
            status=auto.update(G,t,clock)
            if i~=t.index then sent[#sent+1]=actions[i] and actions[i].kind or 'cash';settle(sent[#sent]) end
        until status
        local n=#actions
        assert(status==(at<n and 'step' or 'done') and table.concat(sent,' ')==actions[at].kind..(at<n and '' or ' cash'),status..': '..table.concat(sent,' '))
        at=at+1
        assert(t.index==(at>n and n+2 or at))
    end
    assert(G.GAME.dollars==r.cash)
    -- where the game stands: another step, none, or on the move
    state.mount(root,true);controls()
    G.GAME.dollars=G.GAME.dollars+1;assert(auto.at(G,r,1)==false)
    G.GAME.dollars=G.GAME.dollars-1;assert(auto.at(G,r,1)==1 and auto.at(G,r,#actions)==1)
    G.CONTROLLER.locked=true;assert(auto.at(G,r,1)==nil)
    -- another wallet than at the start: the automation refuses to begin, and a running one stops before its first step
    if root.STATE==K.BLIND_SELECT then
        state.mount(root,true);controls()
        local t=assert(auto.start(G,r,0))
        G.GAME.dollars=G.GAME.dollars+1
        assert(not auto.start(G,r,0))
        auto.update(G,t,1)
        assert(auto.update(G,t,5)=='stop' and t.index==1)
    end
    print('custom',run(root,r))
    if root.STATE==K.SHOP and actions[1].kind=='open' then
        print('first Buffoon cover',run(root,r,'cover'))
    elseif root.STATE==K.SHOP then
        print('moved shop',run(root,r,true))
        assert(r.actions[1].index==1,'remapping changed the confirmed route')
    end
end
local function item(area,key)
    local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[key],{})
    c:add_to_deck();area:emplace(c);E.sync();E.drain()
end
local sim=mod('engine')(E,state,{})
local hand=sim.step(prep('CHECK001',8,'b_black'),{kind='enter'})
state.mount(hand,true)
G.GAME.blind.chips=1
item(G.jokers,'j_joker')
item(G.jokers,'j_half')
item(G.consumeables,'c_empress')
local root=state.capture()
scripted(root,{{kind='sell',zone='jokers',index=2,jokers={2,1}},
    {kind='use',zone='consumeables',index=1,ids={2,3}},
    {kind='play',ids={1,2,3},hand={3,2,1,4,5,6,7,8}}})
local plain=prep('SOLVE004',8,'b_black')
plain.GAME.hands['High Card'].chips=10000
scripted(plain,{{kind='enter'},{kind='discard',ids={1,2}},{kind='play',ids={1}}})
local skipped=prep('SKIPTEST',8,'b_black')
skipped.GAME.round_resets.blind_tags.Small='tag_investment'
skipped.GAME.hands['High Card'].chips=10000
scripted(skipped,{{kind='skip'},{kind='enter'},{kind='play',ids={1}}})
local rerolled=prep('BOSSROLL',8,'b_black')
rerolled.GAME.used_vouchers.v_directors_cut=true
rerolled.GAME.dollars=40
rerolled.GAME.hands['High Card'].chips=10000
scripted(rerolled,{{kind='boss'},{kind='enter'},{kind='play',ids={1}}})
local s=sim.step(prep('CHECK001',8,'b_black'),{kind='enter'})
s.GAME.blind.chips=1
s.GAME.dollars=90
local win=sim.step(s,{kind='play',ids={1}})
local shop=sim.step(win,{kind='cash'})
shop.GAME.hands['High Card'].chips=10000
scripted(shop,{{kind='instant',zone='shop_jokers',index=1},
    {kind='buy',zone='shop_jokers',index=1},{kind='redeem',zone='shop_vouchers',index=1},
    {kind='open',zone='shop_booster',index=1},{kind='take',zone='pack_cards',index=1},
    {kind='open',zone='shop_booster',index=1},{kind='pass'},{kind='reroll'},
    {kind='next'},{kind='enter'},{kind='play',ids={1}}})
for _,op in ipairs({'sell','buy','use','open','take','redeem','instant','reroll','skip','play','discard','next','enter','pass','cash','boss'}) do assert(seen[op],op) end
-- Regression for SEHWR5VX. Start at a simulated $8 shop, not a live save.
local deal=sim.step(prep('SEHWR5VX',8,'b_black'),{kind='enter'})
deal.GAME.blind.chips=1
local start=sim.step(sim.step(deal,{kind='play',ids={1}}),{kind='cash'})
start.GAME.dollars=8
start.GAME.hands['High Card'].chips=10000
local open={kind='open',zone='shop_booster',index=1}
local expected=check.read(start,K)
local changed=state.mount(start,true)
local pack=changed.shop_booster.cards[1]
assert(pack.config.center.kind=='Buffoon' and pack.cost==4)
pack.cost=5
assert(not check.match(changed,K,expected,open))
pack.cost=4;pack.ability.choose=2
assert(not check.match(changed,K,expected,open))
pack.ability.choose=1;pack.ability.extra=4
assert(not check.match(changed,K,expected,open))
pack.ability.extra=2;pack.config.center_key='p_buffoon_jumbo_1'
assert(not check.match(changed,K,expected,open))
local content=assert(sim.step(start,open))
assert(content.GAME.dollars==4 and content.pack_cards.cards[1].config.center_key=='j_mime'
    and content.pack_cards.cards[2].config.center_key=='j_marble')
local otherContent=state.mount(content,true)
otherContent.pack_cards.cards[1].config.center_key='j_joker'
assert(not check.match(otherContent,K,check.read(content,K),{kind='take',zone='pack_cards',index=1}))
scripted(start,{open,{kind='take',zone='pack_cards',index=1},{kind='next'},{kind='enter'},{kind='play',ids={1}}})
print('auto callback tests PASS')
