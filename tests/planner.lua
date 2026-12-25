-- Whole-run planner: foresight equals the engine, one run is won and replayed on
-- the original rules, a start from every state in which the search can be started, stop.
pcall(function() require('jit.opt').start('maxtrace=8000','maxrecord=8000','sizemcode=128','maxmcode=16384','hotloop=200','hotexit=30') end)
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G,K=E.G,E.G.STATES
local step=mod('engine')(E,state,{}).step
local F=mod('foresight')(E)
local steps=0
local R=mod('planrun')(E,{step=function(s,a) steps=steps+1;return step(s,a) end,aim=mod('aim')(E,mod('hscore')(E)),module=mod})
local clock=os.clock
-- 1) one seed won from the first blind
local seed,root,won
for _,name in ipairs({'U8PNK5RD','D5RJ8NPU','3SZA4TMW'}) do
    seed,root=name,prep(name,8,'b_blue')
    won=R.run(root,{first=60,seconds=60})
    assert(won.errors==0,won.error)
    if won.won then break end
end
assert(won.won and won.best==24 and won.why=='won','no seed won')
assert(steps==won.nodes,'an engine step bypassed deps.step')
assert(R.best().won and R.best().path==won.path)
print(('%s won with %d actions, %d engine steps, %.1f s'):format(seed,#won.path,won.nodes,won.seconds))
-- 2) the same route as a worker publishes it: proven on the original rule functions, and without the orders of the hand that
-- change nothing
local shown
do
    local ready={run=function() return {won=true,path=won.path} end,best=function() return {best=24,path=won.path} end,relieve=function() end}
    local ctx={id=1,count=2,role='plan',rules=E.fastRules}
    local stats,result=mod('search')(E,state,root,{},function(name) return name=='planrun' and function() return ready end or mod(name) end,
        function() end,ctx)
    assert(stats.status=='won' and stats.errors==0 and ctx.rules==E.fastRules,stats.error or stats.status)
    shown=assert(result.first)
    assert(#shown.actions<=#won.path) -- planets that are not needed are left out
end
if E.fastRules then E.fastRules.uninstall() end
local line={root}
local s=root
local plays,named,orders=0,0,0
for i,a in ipairs(won.path) do if a.kind=='play' and a.hand then named=named+1 end end
for i,a in ipairs(shown.actions) do
    local info
    s,info=step(s,a)
    assert(s,'step '..i..' '..a.kind)
    local head,rest=info.text:match('^([^\n]*)(.*)$') -- a remark may stand behind the first line
    local text=shown.steps[i]
    assert(text:sub(1,#head)==head and text:sub(#text-#rest+1)==rest,'another text in step '..i)
    line[i+1]=s
    if a.kind=='play' then plays=plays+1;if a.hand then orders=orders+1 end end
    local names=0
    for _,z in ipairs({'jokers','hand'}) do
        local moved=false
        for p,q in ipairs(a[z] or {}) do if p~=q then moved=true end end
        if moved then names=names+1 end
    end
    local _,written=info.text:gsub('按原位置重排为','')
    assert(written==names,'step '..i..' names '..written..' orders, '..names..' move something')
end
assert(s.STATE==K.ROUND_EVAL and s.GAME.won and s.GAME.blind_on_deck=='Boss','the route does not win')
assert(s.GAME.dollars>=won.state.GAME.dollars,'the published route ends with less money')
assert(orders<=named/2,'most orders of the hand are left')
print(('published and replayed on the original rules, won with $%d; the hand is rearranged for %d of %d plays, planned %d'):format(
    s.GAME.dollars,orders,plays,named))
-- the automation plays it from the first blind to the win and checks the screen before every step
do
    local controls,settle=dofile('SeedRoute/tests/stand.lua')(E)
    local check=mod('check')
    local auto=mod('auto')(check)
    local n=#shown.actions
    assert(#shown.guards==n and shown.finish and shown.cash==s.GAME.dollars+s.GAME.current_round.dollars)
    state.mount(root,true);controls()
    local t=assert(auto.start(G,shown,0))
    local status,why
    for frame=1,n*20 do
        local i=t.index
        status,why=auto.update(G,t,frame/4)
        if status then break end
        if t.index~=i then settle(shown.actions[i] and shown.actions[i].kind or 'cash') end
    end
    assert(status=='done',tostring(why)..' step '..t.index)
    assert(G.GAME.won and G.GAME.dollars==shown.cash)
    print('the automation played all '..n..' steps')
end
-- 3) what foresight says about every shop, reroll, pack and deal of this route
local count={shop=0,pack=0,reroll=0,contents=0,deal=0}
local function same(item,c,cost)
    assert(item.key==c.config.center.key,item.key..' '..c.config.center.key)
    if item.front then assert(item.front==c.config.card_key) end
    if item.set=='Joker' then
        assert((item.edition or false)==(c.edition and c.edition.key or false),item.key..' edition')
        assert(not item.eternal==not c.ability.eternal and not item.perishable==not c.ability.perishable and not item.rental==not c.ability.rental,item.key..' stickers')
    end
    if cost then assert(cost==c.cost,item.key..' cost '..tostring(cost)..' '..tostring(c.cost)) end
end
for i,a in ipairs(shown.actions) do
    local s,n=line[i],line[i+1]
    if a.kind=='cash' then
        local shop=F.shop(s)
        assert(#shop.slots==#n.shop_jokers.cards and #shop.packs==#n.shop_booster.cards)
        for q,c in ipairs(n.shop_jokers.cards) do same(shop.slots[q],c,shop.slots[q].cost);count.shop=count.shop+1 end
        for q,c in ipairs(n.shop_booster.cards) do
            local x,y=shop.packs[q],c.config.center -- the two pictures of a pack are the same pack
            assert(x.kind==y.kind and x.config.extra==y.config.extra and x.config.choose==y.config.choose and shop.packCosts[q]==c.cost,x.key..' '..y.key)
            count.pack=count.pack+1
        end
        local again=n.GAME.dollars>=n.GAME.current_round.reroll_cost and step(n,{kind='reroll'})
        if again then
            local page=F.rerolls(n,1)[1]
            for q,c in ipairs(again.shop_jokers.cards) do same(page[q],c,page[q].cost);count.reroll=count.reroll+1 end
        end
        for q,c in ipairs(n.shop_booster.cards) do
            local open=c.cost<=n.GAME.dollars and step(n,{kind='open',zone='shop_booster',index=q})
            if open then
                local list=F.contents(F.view(n),n.GAME.round_resets.ante,c.config.center)
                assert(#list==#open.pack_cards.cards)
                for x,y in ipairs(open.pack_cards.cards) do same(list[x],y);count.contents=count.contents+1 end
            end
        end
    elseif a.kind=='enter' then
        local order=F.deal(s,s.GAME.round_resets.ante,1)
        local first={}
        for q=1,#n.hand.cards do first[order[q].sort_id]=true end
        for _,c in ipairs(n.hand.cards) do assert(first[c.sort_id],'another card in the first hand') end
        for q=#n.hand.cards+1,#order do assert(order[q].sort_id==n.deck.cards[#order+1-q].sort_id,'another draw order') end
        count.deal=count.deal+1
    end
end
print(('foresight: %d shop cards, %d packs, %d rerolled cards, %d cards in packs, %d deals equal the engine'):format(count.shop,count.pack,count.reroll,count.contents,count.deal))
assert(count.shop>=30 and count.deal>=15 and count.contents>=40)
-- 4) after a lost blind a planner goes on from a line of another worker that leads further. The seed is one on which a
-- hurried planner loses early.
do
    local text='k e p.12345/h23467158/j d.45678 d.2678 p.12345/h13456278 m oB2 tP3 iS1 n e d.25678/j d.12478'
        ..' p.12345/h23456178 m oB1 tP1 n e d.1678/j d.1238 p.12345/h12345678 p.12345/h32786145 p.12345/h12356478 m'
        ..' n e p.12345/h23456178/j d.15678 p.12345/h24567138 d.5678 p.12345/h12356478 m oB2 tP5 n e d.1268/j'
        ..' p.12345/h45271368 d.2346 p.12345/h74856123 p.12345/h25314678 m yS1 r yS1 oB1 tP2 n e'
        ..' p.12345/h12876345/j12 d.12348 d.12468 p.12345/h34567128 m yS2 sJ3 n k tP5 x e d.35678/j12 d.34578'
        ..' p.12345/h56437128 m yS2 oB2 tP2.67 n k tP5.6 tP2.47 e p.12345/h65872134/j123 d.45678 d.378'
        ..' p.1234/h76831245 p.12345/h41523678 m n e d.13456/j123 p.12345/h48567123 m oB1 tP2 oB1 tP1 uC1 uC1 n e'
        ..' d.23568/j123 d.236 p.12345/h35462178 p.12345/h18675234 m oB2 tP2 n e d.23567/j124563 d.1235'
        ..' p.12345/h68157234 p.12345/h78643125 p.12345/h43165278 m sJ5 sJ4 n e d.12368/j123645 p.12345/h46572138 m'
        ..' oB1 tP4 sJ1 oB1 tP3 n k k tP3 sJ3 tP2 e d.45678/j125634 d.2478 p.12345/h24356178 m sJ4 n k e'
        ..' d.2456/j123645 p.12345/h47385126 p.12345/h67853124 d.15678 p.12345/h51423678'
    local base=prep('AXEAOUUD',8,'b_black')
    local cut,far,q={},0,base
    for i,a in ipairs(assert(mod('routes').decode(text))) do
        cut[i]=a
        q=assert(step(q,a),'step '..i..' of the other line')
        if q.STATE==K.ROUND_EVAL and R.slotOf(q)>=19 then far=R.slotOf(q);break end
    end
    local asked,r
    for _,hurry in ipairs{0.3,0.15,0.08,0.04,0.02} do -- how much of a hurry makes it lose depends on the computer
        r=R.run(base,{first=hurry,again=hurry,retry=1,salt=77,seconds=20,stop=function() return R.now.best>=far end,
            other=function(slot) if slot<=far and not asked then asked=slot;return cut end end})
        if asked then break end
    end
    assert(r.errors==0,r.error)
    assert(asked and r.imports==1 and r.best>=9,'the other line was not used: '..tostring(asked)..', blind '..r.best)
    q=base
    for i,a in ipairs(r.path) do q=assert(step(q,a),'step '..i..' '..a.kind) end
    assert(q.STATE==K.ROUND_EVAL and R.slotOf(q)==r.best)
    print(('lost blind %d, went on from the other line behind blind %d and cleared blind %d'):format(asked,far,r.best))
    -- a line that cannot be played from this start changes nothing
    local n=0
    r=R.run(base,{first=0.1,again=0.1,retry=0.2,salt=78,seconds=3,other=function() n=n+1;return {{kind='enter'},{kind='buy',zone='shop_jokers',index=9}} end})
    assert(r.errors==0 and n>0 and not r.imports,tostring(r.error))
end
-- 5) every kind of start
local function valid(s,r,name)
    assert(r.errors==0,name..': '..tostring(r.error))
    local q=s
    for i,a in ipairs(r.path) do q=assert(step(q,a),name..': step '..i..' '..a.kind) end
    if r.best>0 then assert(q.STATE==K.ROUND_EVAL and R.slotOf(q)==r.best and q.GAME.dollars==r.state.GAME.dollars,name..': wrong end') end
end
local function start(name,s,must)
    local r=R.run(s,{seconds=must and 20 or 1.5,first=1,again=1,retry=0.5,salt=7})
    valid(s,r,name)
    if must then assert(r.won,name..': not won from '..R.slotOf(s)..', '..tostring(r.why)) end
    print(('  %-34s from blind %2d: best %2d, %s, %d steps, %.1f s'):format(name,R.slotOf(s),r.best,r.why,r.nodes,r.seconds))
end
local last={}
for i,s in ipairs(line) do
    local kind=s.STATE
    if kind==K.SELECTING_HAND and s.GAME.current_round.hands_played+s.GAME.current_round.discards_used>0 then kind='late' end
    if i<#line and R.slotOf(s)<=24 then last[kind]=s end
end
start('BLIND_SELECT',root)
start('SHOP',last[K.SHOP],true)
-- the same shop as a worker receives it
state.mount(last[K.SHOP],true)
local snap=mod('snapshot').read(G,E.SMODS,E)
start('SHOP from a snapshot',mod('state')(E,snap).read(),true)
start('ROUND_EVAL',last[K.ROUND_EVAL],true)
start('SELECTING_HAND',last[K.SELECTING_HAND],true)
if last.late then start('SELECTING_HAND, begun',last.late,true) end
-- an open pack from the last shop where one can be paid
for i=#line,1,-1 do
    local s=line[i]
    local open
    if s.STATE==K.SHOP then
        for q,c in ipairs(s.shop_booster.cards) do
            open=open or c.cost<=s.GAME.dollars and step(s,{kind='open',zone='shop_booster',index=q})
        end
    end
    if open then start('SMODS_BOOSTER_OPENED, shop',open);break end
end
-- a pack from a tag, in front of a blind
state.mount(root,true)
G.GAME.round_resets.blind_tags.Small='tag_buffoon'
local skipped=assert(step(state.capture(),{kind='skip'}))
assert(skipped.STATE==K.SMODS_BOOSTER_OPENED)
start('SMODS_BOOSTER_OPENED, tag',skipped)
-- consumables in hand: planets and money are used first, a tarot that needs a hand is kept
state.mount(last[K.SHOP],true)
for _,key in ipairs({'c_jupiter','c_strength'}) do
    local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[key],{})
    c:add_to_deck();G.consumeables:emplace(c)
end
E.drain();E.sync()
start('SHOP with consumables',state.capture(),true)
-- jokers that destroy others when a blind starts: Ceremonial Dagger goes to the right end first, Madness is sold unless it
-- is the only one that multiplies
do
    local enter=mod('aim')(E,mod('hscore')(E)).enter
    local function row(keys,grown)
        state.mount(root,true)
        for _,key in ipairs(keys) do
            local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[key],{})
            c:add_to_deck();G.jokers:emplace(c)
            if key=='j_madness' then c.ability.x_mult=grown end
        end
        E.drain();E.sync()
        return state.capture()
    end
    local function keys(s) local t={} for i,c in ipairs(s.jokers.cards) do t[i]=c.config.center_key:sub(3) end return table.concat(t,' ') end
    local q=row({'j_ceremonial','j_cavendish','j_joker'})
    assert(#step(q,{kind='enter'}).jokers.cards==2 and keys(step(q,enter(q)))=='cavendish joker ceremonial')
    assert(not enter(row({'j_joker','j_ceremonial'})).jokers and not enter(row({'j_joker','j_banner'})).jokers)
    for i,x in ipairs({{{'j_ceremonial','j_cavendish','j_joker'},1,'cavendish joker ceremonial'},{{'j_madness','j_cavendish'},2.5,'cavendish'},
        {{'j_madness','j_joker'},1,'joker'},{{'j_madness','j_joker'},2.5,'madness'}}) do
        q=row(x[1],x[2])
        local r=R.run(q,{seconds=1.5,first=1,again=1,retry=0.5,salt=7})
        valid(q,r,x[3])
        assert(r.best>0,x[3])
        for _,a in ipairs(r.path) do
            q=step(q,a)
            if a.kind=='enter' then break end
        end
        local k=keys(q)
        -- a dagger behind another joker has been put there: it may be fed with one of the two on purpose
        assert(k==x[3] or i==1 and (k=='cavendish ceremonial' or k=='joker ceremonial'),i..': '..k)
    end
end
local r=R.run(s,{})
assert(r.why=='already won' and #r.path==0)
-- 6) as a coroutine that yields in every pause; stop is obeyed in the middle of planning
local at,pauses,longest=nil,0,0
local t0=clock()
local mark=t0
local co=coroutine.wrap(function()
    return 'end',R.run(prep('7HWX3BZE',8,'b_blue'),{first=60,pause=function(out) coroutine.yield('pause',out) end,
        stop=function() if clock()-t0>2 then at=at or clock();return true end end})
end)
while true do
    local kind,x=co()
    if kind=='end' then r=x;break end
    assert(R.best()==x.top and x.phase)
    pauses=pauses+1;longest=math.max(longest,clock()-mark);mark=clock()
end
local delay=clock()-at
assert(r.why=='stopped' and not r.won and delay<0.2,delay)
print(('stopped %.3f s after the signal, %d pauses in %.1f s, longest gap %.0f ms'):format(delay,pauses,at-t0,longest*1000))
-- 7) caches can be dropped at any time
local n=0
r=R.run(last[K.SHOP],{seconds=20,pause=function() n=n+1;R.relieve() end})
assert(r.won and n>0,'not won with empty caches')
print('planner PASS')
