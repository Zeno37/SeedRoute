-- The page for the blind and the automatic play: every option, a search with real threads, pause and go on.
local T=dofile('SeedRoute/tests/live.lua')
local E,state,mod=T.E,T.state,T.mod
local step=mod('engine')(E,state,{}).step
local check=mod('check')
local K=G.STATES
local function stamp() return mod('snapshot').stamp(G) end
local function position(seed,goal,f)
    state.mount(step(T.prep(seed,8,'b_blue'),{kind='enter'}),true)
    local function give(k,g) local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,k,'x');c:add_to_deck();G.jokers:emplace(c);if g then g(c) end return c end
    f(give)
    G.GAME.blind.chips=goal
    E.sync();E.drain()
    local s=state.capture()
    T.mount(s)
    return s
end
G.handlist={'Straight Flush','Four of a Kind','Full House','Flush','Straight','Three of a Kind','Two Pair','Pair','High Card'}
local s=position('LOOK0001',900,function(give)
    give('j_space');give('j_ride_the_bus',function(c) c:set_rental(true) end);give('j_mail')
    give('j_trousers',function(c) c.ability.eternal=true end);give('j_vagabond')
    for i,c in ipairs(G.playing_cards) do if i%5==0 then c:set_seal(({'Blue','Purple','Gold'})[i%3+1],true,true) end end
    for k,n in pairs{Pair=5,Flush=3} do G.GAME.hands[k].played=n end
end)
T.load(4)
local view=T.view
assert(not view.expanded)
T.see('种子求解器')
T.click('fold')
T.see('回合内求解')
assert(view.tab=='blind')
---------------------------------------------------------------- the options
for _,id in ipairs({'money','level','tarot','growth','custom'}) do T.click('goal:'..id);assert(view.goal==id and T.saved.goal==id) end
for k,p in pairs({tarot=3,planet=3,mult=1.5}) do
    T.click('price:'..k..':1');assert(view.price[k]==p+1 and T.saved[k]==p+1)
    T.click('price:'..k..':-1');T.click('price:'..k..':-1');assert(view.price[k]==p-1)
end
T.click('price:space:-1');assert(view.price.space==0 and T.saved.space==0 and not T.button('price:space:-1'),'a price below nothing')
for _,k in ipairs({'chips','spectral','cut','gold','lucky','ball','business'}) do assert(not T.button('price:'..k..':1'),k..' cannot come here') end
T.see('最常用 · Mercury（Pair）')
for id in pairs(mod('ui').goals) do T.click('goal:'..id);T.see('想要的星球');assert(T.button('kind:1')) end -- with every goal
T.click('goal:custom')
T.click('kind:-1');T.see('任意')
T.click('kind:1');T.click('kind:1');assert(view.kind=='Straight Flush');T.see('Neptune（Straight Flush）')
T.click('kind:-1')
local ids={}
for i,c in ipairs(G.jokers.cards) do ids[i]=c.sort_id end
assert(not T.button('sell:'..ids[4]),'an eternal joker was offered for sale')
T.click('sell:'..ids[2]);assert(view.sell[ids[2]])
T.click('sell:'..ids[3]);T.click('sell:'..ids[3]);assert(not view.sell[ids[3]])
T.click('cpu:-1');assert(view.workers==3 and T.saved.workers==3)
T.click('cpu:1')
T.click('goal:even');assert(not T.button('price:tarot:1'),'prices outside of 自定义')
print('blind page: goals, prices, poker hand, jokers for sale, threads PASS')
---------------------------------------------------------------- a search
local before=stamp()
math.randomseed(44)
local rnd=math.random()
math.randomseed(44)
T.click('start:blind')
assert(view.running and not T.button('tab:run') and T.button('stop'))
local _,first=T.wait(function() return view.results[1] end,20)
local text,all=T.wait(function() return not view.running end,45)
assert(before==stamp() and math.random()==rnd,'the search has changed the game')
local r=view.results[1]
print(('blind search: first route %.1f s, end %.1f s, %d steps, %s'):format(first,all,#r.steps,text:match('现金[^|]*')))
assert(text:find('求解完成',1,true) or text:find('已是最优',1,true),text)
assert(view.stats.errors==0,view.stats.error)
-- the route on the rules
local function replay(from,route)
    local x=from
    for i,a in ipairs(route.actions) do x=assert(step(x,a),'step '..i) end
    assert(x.STATE==K.ROUND_EVAL and x.GAME.dollars+x.GAME.current_round.dollars==route.cash)
    return x
end
replay(s,r)
for i,a in ipairs(r.actions) do assert(a.kind~='sell' or i>=1) end
T.click('step:1');assert(view.step==2)
T.click('step:-1');assert(view.step==1 and not T.button('step:-1'))
T.mouse={T.at('copy')}
love.wheelmoved(0,-1);T.frame();assert(view.step==2)
love.wheelmoved(0,1);T.frame();assert(view.step==1)
T.click('copy');assert(T.clipboard:find('回合内求解',1,true) and T.clipboard:find('\n2. ',1,true))
-- the other page and back: the result stays
T.click('tab:run');T.see('求解线程');assert(not T.button('auto'));T.click('tab:blind');T.see('自动打牌')
print('blind route: rules, paging, wheel, copy, other page PASS')
---------------------------------------------------------------- automatic play with pauses
local threads=T.threads
local function reverse(n) local p={};for i=1,n do p[i]=n+1-i end return p end
local function fresh() -- the same blind from its start, with the route found above
    T.mount(s)
    T.frame()
    assert(view.results[1]==r,'the same run again: the route was lost')
    view.halted,view.finished,view.route,view.auto,view.index=nil,nil,nil,nil,nil
end
local n=#r.actions
fresh()
T.click('auto');assert(view.auto and T.button('pause') and not T.button('step:1'))
local done=T.play()
assert(done==n+1 and view.finished=='已过关并兑现' and G.GAME.dollars==r.cash and G.STATE==K.SHOP,view.halted or view.message)
print('automatic play without a pause: '..done..' steps PASS')
-- a pause after every step, by the button, with a look at other steps in between
fresh()
T.click('auto')
for i=1,n do
    if i>1 then T.click(i%2==0 and 'continue' or 'fold');if i%2==1 then T.click('continue');T.click('fold') end end
    assert(view.auto and view.auto.index==i,'went on at step '..tostring(view.auto and view.auto.index)..' instead of '..i)
    assert(T.play(1)==1)
    T.click('pause')
    assert(view.halted=='' and not view.auto and view.index==i+1)
    local now=stamp()
    for _=1,40 do T.frame(0.1) end
    assert(now==stamp() and not view.auto,'it went on during a pause')
    if T.button('step:-1') then T.click('step:-1') end
end
T.click('continue');T.play()
assert(view.finished and G.GAME.dollars==r.cash and T.threads==threads,'a pause has cost a new search')
print('pause after each of '..n..' steps, continue, no new search PASS')
-- cards and jokers moved during the pause, another way to sort, a click on the game
fresh()
T.click('auto')
for i=1,n do
    assert(T.play(1)==1,view.halted)
    if i%2==1 then T.click('pause')
    else
        local clicks=T.presses
        love.mousepressed(20,900,1);love.mousereleased(20,900,1)
        assert(T.presses==clicks+1 and view.halted:find('点了游戏画面',1,true))
    end
    if G.STATE==K.SELECTING_HAND then
        T.drag(G.hand,reverse(#G.hand.cards))
        T.drag(G.jokers,reverse(#G.jokers.cards))
        G.hand.config.sort='suit desc'
    end
    T.click('continue');assert(view.auto,view.message)
    assert(G.hand.config.sort==(r.sort or G.hand.config.sort))
end
T.play()
assert(view.finished and G.GAME.dollars==r.cash,view.halted)
print('cards moved, sorted by suit, clicks on the game PASS')
-- a step by hand during the pause
if n>=3 then
    fresh()
    T.click('auto');T.play(1);T.click('pause')
    local a=r.actions[2]
    if a.jokers then T.drag(G.jokers,a.jokers) end
    if a.hand then T.drag(G.hand,a.hand) end
    T.hand(a)
    T.click('continue')
    assert(view.auto and view.auto.index==3,'after a step by hand: '..tostring(view.auto and view.auto.index or view.message))
    T.play();assert(view.finished and G.GAME.dollars==r.cash)
    print('a step by hand in between PASS')
end
-- the run loaded again during the pause
fresh()
T.click('auto');T.play(1);T.click('pause')
T.mount(state.capture());T.frame()
T.click('continue');T.play();assert(view.finished and G.GAME.dollars==r.cash)
fresh()
T.click('auto');T.play(1)
T.mount(state.capture());T.frame()
assert(not view.auto and view.halted,'the automatic play went on in a run loaded again')
T.click('continue');T.play();assert(view.finished and G.GAME.dollars==r.cash)
print('run loaded again PASS')
-- something else than the route: it must say so and do nothing
fresh()
T.click('auto');T.play(1);T.click('pause')
G.GAME.dollars=G.GAME.dollars+1
local now=stamp()
assert(T.button('continue'))
local x,y=T.at('continue')
love.mousepressed(x,y,1);love.mousereleased(x,y,1);T.frame() -- before the panel has noticed
assert(not view.auto and view.message and view.message:find('对不上',1,true),view.message)
T.frame(0.3);T.see('牌局变了');assert(T.button('again') and not T.button('continue') and not T.button('once'))
assert(now==stamp())
G.GAME.dollars=G.GAME.dollars-1
T.frame(0.3);T.click('continue');assert(view.auto)
G.GAME.dollars=G.GAME.dollars+1
for _=1,400 do T.frame(0.05) end
assert(not view.auto and view.halted:find('对不上',1,true) and view.expanded,view.halted)
T.see('已暂停：第 2 步');assert(view.lost and T.button('again')) -- the reason stays on the panel
G.GAME.dollars=G.GAME.dollars-1
T.frame(0.3);T.click('continue');T.play();assert(view.finished)
print('another position than the route: '..'refused PASS')
-- the game's menu
fresh()
T.click('auto');T.play(1)
G.OVERLAY_MENU={}
T.frame();assert(not view.auto and view.halted)
G.OVERLAY_MENU=nil
T.click('continue');T.play();assert(view.finished)
-- the next blind: the old result is gone
G.GAME.round=G.GAME.round+1
T.frame();assert(not view.mode and not view.results[1])
print('menu, next blind PASS')
---------------------------------------------------------------- every goal, a joker for sale, stop by hand
local function solve(goal,secs)
    view.goal=goal
    T.click('start:blind')
    T.wait(function() return view.results[1] end,20)
    local t=love.timer.getTime()
    T.wait(function() return not view.running or love.timer.getTime()-t>secs end,secs+5)
    if view.running then T.click('stop');T.wait(function() return not view.running end,5);T.see('已停止') end
    assert(view.stats.errors==0,view.stats.error)
    local x=view.results[1]
    -- the result page names what comes: the cards, the hands and the jokers
    local text=mod('ui').gains(x.gains)
    T.frame()
    for line in text:gmatch('[^\n]+') do T.see(line:sub(1,30)) end
    if x.gains.tarots>0 then
        assert(#x.gains.made.tarots==x.gains.tarots and text:find('塔罗 +'..x.gains.tarots..'：'..table.concat(x.gains.made.tarots,'、'),1,true))
        assert(table.concat(x.steps,'\n'):find('得到 ',1,true),'no step says which card it brings')
    end
    T.click('back');T.see('开始求解')
    return x
end
local function again(from) -- the replay and the search use the same G here
    T.mount(from);T.frame()
    if view.tab~='blind' then T.click('tab:blind') end
end
local best={}
for _,id in ipairs({'money','level','tarot','growth'}) do
    again(s)
    local x=solve(id,2.5)
    replay(s,x)
    best[id]=x.gains
    print(id,(mod('ui').gains(x.gains):gsub('\n','  ')))
end
assert(best.money.cash>=best.level.cash and best.money.cash>=best.tarot.cash and best.money.cash>=best.growth.cash)
assert(best.tarot.tarots>=best.money.tarots)
view.sell={[ids[2]]=true}
again(s) -- loaded again: the marks of the jokers are gone, their numbers may be others
assert(not next(view.sell))
T.click('sell:'..G.jokers.cards[2].sort_id)
local x=solve('money',2.5)
replay(s,x)
local sold=0
for _,a in ipairs(x.actions) do if a.kind=='sell' then sold=sold+1 end end
assert(x.gains.cash>=best.money.cash,'worse with a joker for sale')
print('with a joker for sale: $'..best.money.cash..' -> $'..x.gains.cash..', sold '..sold)
---------------------------------------------------------------- one step at a time, with the player's own consumables in between
T.saving()
local rich=position('LOOK0001',900,function(give)
    give('j_mail');give('j_green_joker')
    for i,c in ipairs(G.playing_cards) do if i%4==0 then c:set_seal(i%8==0 and 'Purple' or 'Gold',true,true) end end
    for _,k in ipairs({'c_magician','c_pluto'}) do local c=E.create_card('Tarot',G.consumeables,nil,nil,nil,nil,k,'x');c:add_to_deck();G.consumeables:emplace(c) end
end)
again(rich)
E.save_run();T.frame()
view.goal='tarot'
T.click('start:blind')
T.wait(function() return view.results[1] end,20);T.wait(function() return not view.running end,45)
local steps,used,searches=0,0,1
while not view.finished do
    assert(steps<12,'no end')
    local done,at=T.done or 0,view.index or 1
    T.click('once')
    T.play()
    assert(view.finished or view.halted=='' and view.index==at+1 and T.done==done+1,view.halted)
    steps=steps+1
    if not view.finished and #G.consumeables.cards>0 and used<2 then -- the first card: two cards become Lucky; the second: a planet
        local c=G.consumeables.cards[1]
        used=used+1
        T.hand({kind='use',zone='consumeables',index=1,ids=c.config.center_key=='c_magician' and {1,2} or nil})
        T.frame(0.3)
        assert(view.lost and T.button('again'),'the route still fits after '..c.config.center_key)
        T.click('again');assert(view.running and view.goal=='tarot')
        searches=searches+1
        T.wait(function() return view.results[1] end,20)
        T.wait(function() return not view.running end,45)
        assert(view.stats.errors==0,view.stats.error)
    end
end
assert(view.finished=='已过关并兑现' and G.STATE==K.SHOP and used==2)
print(('one step at a time: %d steps, %d consumables of the player, %d searches PASS'):format(steps,used,searches))
-- all of it back to the first hand, and once more by the routes that come back with it
local back=0
T.frame(0.3)
while view.undo do T.click('undo');T.frame(0.3);T.frame(0.3);back=back+1;assert(back<20) end
assert(check.match(G,K,check.read(rich,K)) and back>=steps,'not back at the first hand')
assert(view.current() and not view.lost and view.step==1 and #G.consumeables.cards==2,'the first route has not come back')
local steps2=0
while not view.finished and not view.lost do T.click('once');T.play();T.frame(0.3);steps2=steps2+1;assert(steps2<20) end
assert(view.finished and G.STATE==K.SHOP)
print(('%d times undo back to the first hand, and the first route to its end PASS'):format(back))
T.click('back')
---------------------------------------------------------------- a blind that cannot be won
local hard=position('LOOK0001',1e9,function() end)
hard.GAME.current_round.hands_left,hard.GAME.current_round.discards_left=1,1
again(hard)
T.click('start:blind')
print('no route: '..T.wait(function() return not view.running end,45))
assert(not view.results[1])
T.see('过不了')
T.click('back')
assert(T.keys==0)
print('blind panel tests PASS')
